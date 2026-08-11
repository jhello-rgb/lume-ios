import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'shared_album_config.dart';
import 'shared_album_models.dart';

final class SharedAlbumSession {
  const SharedAlbumSession({required this.accessToken, required this.userId});

  final String accessToken;
  final String userId;
}

typedef SharedAlbumSessionProvider = Future<SharedAlbumSession?> Function();

const _maxOriginalBytes = 512 * 1024 * 1024;
const _maxPreviewBytes = 32 * 1024 * 1024;

const _mimeExtensions = <String, List<String>>{
  'image/jpeg': <String>['jpg', 'jpeg'],
  'image/png': <String>['png'],
  'image/webp': <String>['webp'],
  'image/heic': <String>['heic'],
  'image/heif': <String>['heif'],
  'video/mp4': <String>['mp4'],
  'video/quicktime': <String>['mov', 'qt'],
  'video/webm': <String>['webm'],
};

final class SharedAlbumCancellation {
  final Completer<void> _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  void throwIfCancelled() {
    if (isCancelled) throw const SharedAlbumCancelledException();
  }
}

/// Couche reseau des albums partages. Toutes les requetes sont bornees par les
/// policies RLS Supabase et les originaux sont transferes octet pour octet.
final class SharedAlbumApi {
  SharedAlbumApi({
    required this.config,
    required this.sessionProvider,
    HttpClient? httpClient,
    this.connectionTimeout = const Duration(seconds: 15),
    this.responseTimeout = const Duration(seconds: 45),
    this.transferInactivityTimeout = const Duration(seconds: 30),
    this.transferTimeout = const Duration(minutes: 20),
  }) : _httpClient = httpClient ?? HttpClient(),
       _ownsHttpClient = httpClient == null {
    if (_ownsHttpClient) _httpClient.connectionTimeout = connectionTimeout;
  }

  final SharedAlbumConfig config;
  final SharedAlbumSessionProvider sessionProvider;
  final HttpClient _httpClient;
  final bool _ownsHttpClient;
  final Duration connectionTimeout;
  final Duration responseTimeout;
  final Duration transferInactivityTimeout;
  final Duration transferTimeout;

  bool get isEnabled => config.isEnabled;

  Future<List<SharedAlbum>> listAlbums() async {
    final payload = await _jsonRequest(
      'GET',
      config.rest('lume_shared_albums', const <String, String>{
        'select': '*',
        'order': 'updated_at.desc',
      }),
    );
    return _mapList(payload, SharedAlbum.fromJson);
  }

  Future<SharedAlbum> createAlbum({
    required String title,
    String description = '',
  }) async {
    final session = await _requireSession();
    final payload = await _jsonRequest(
      'POST',
      config.rest('lume_shared_albums'),
      body: <String, Object?>{
        'owner_id': session.userId,
        'title': title.trim(),
        'description': description.trim(),
      },
      preferRepresentation: true,
    );
    return SharedAlbum.fromJson(_firstMap(payload));
  }

  Future<SharedAlbum> updateAlbum(
    String albumId, {
    String? title,
    String? description,
    String? coverMediaId,
    bool clearCover = false,
  }) async {
    final changes = <String, Object?>{
      if (title != null) 'title': title.trim(),
      if (description != null) 'description': description.trim(),
      if (coverMediaId != null || clearCover)
        'cover_media_id': clearCover ? null : coverMediaId,
    };
    if (changes.isEmpty) {
      final albums = await listAlbums();
      return albums.firstWhere((album) => album.id == albumId);
    }
    final payload = await _jsonRequest(
      'PATCH',
      config.rest('lume_shared_albums', <String, String>{'id': 'eq.$albumId'}),
      body: changes,
      preferRepresentation: true,
    );
    return SharedAlbum.fromJson(_firstMap(payload));
  }

  Future<List<SharedAlbumMembership>> listMemberships() async {
    final session = await _requireSession();
    final payload = await _jsonRequest(
      'GET',
      config.rest('lume_shared_album_members', <String, String>{
        'select': '*',
        'user_id': 'eq.${session.userId}',
        'order': 'joined_at.desc',
      }),
    );
    return _mapList(payload, SharedAlbumMembership.fromJson);
  }

  Future<List<SharedAlbumMember>> listMembers(String albumId) async {
    final membershipPayload = await _jsonRequest(
      'GET',
      config.rest('lume_shared_album_members', <String, String>{
        'select': '*',
        'album_id': 'eq.$albumId',
        'order': 'joined_at.asc',
      }),
    );
    final memberships = _mapList(
      membershipPayload,
      SharedAlbumMembership.fromJson,
    );
    if (memberships.isEmpty) return const <SharedAlbumMember>[];
    final ids = memberships.map((member) => member.userId).join(',');
    final profilePayload = await _jsonRequest(
      'GET',
      config.rest('lume_profiles', <String, String>{
        'select': 'id,display_name',
        'id': 'in.($ids)',
      }),
    );
    final names = <String, String>{};
    if (profilePayload is List) {
      for (final raw in profilePayload) {
        if (raw is! Map) continue;
        final profile = Map<String, dynamic>.from(raw);
        final id = profile['id'] as String?;
        final name = profile['display_name'] as String?;
        if (id != null && name != null) names[id] = name;
      }
    }
    return memberships
        .map(
          (membership) => SharedAlbumMember(
            userId: membership.userId,
            displayName: names[membership.userId] ?? 'Membre Lume',
            role: membership.role,
            joinedAt: membership.joinedAt,
          ),
        )
        .toList(growable: false);
  }

  Future<void> updateProfileName(String displayName) async {
    final session = await _requireSession();
    await _jsonRequest(
      'PATCH',
      config.rest('lume_profiles', <String, String>{
        'id': 'eq.${session.userId}',
      }),
      body: <String, Object?>{'display_name': displayName.trim()},
    );
  }

  Future<List<SharedMedia>> listMedia(String albumId) async {
    final payload = await _jsonRequest(
      'GET',
      config.rest('lume_shared_media', <String, String>{
        'select': '*',
        'album_id': 'eq.$albumId',
        'upload_state': 'eq.ready',
        'order': 'taken_at.desc.nullslast,created_at.desc',
      }),
    );
    return _mapList(payload, SharedMedia.fromJson);
  }

  Future<SharedAlbumInvite> createInvite(
    String albumId, {
    SharedAlbumRole role = SharedAlbumRole.viewer,
    int validHours = 168,
    int maxUses = 20,
  }) async {
    if (role == SharedAlbumRole.owner) {
      throw const SharedAlbumRequestException(400, 'Role invalide');
    }
    final payload = await _jsonRequest(
      'POST',
      config.rpc('lume_create_album_invite'),
      body: <String, Object?>{
        'p_album_id': albumId,
        'p_role': role.name,
        'p_valid_hours': validHours,
        'p_max_uses': maxUses,
      },
    );
    return SharedAlbumInvite.fromJson(_firstMap(payload));
  }

  Future<String> joinWithInvite(String token) async {
    final payload = await _jsonRequest(
      'POST',
      config.rpc('lume_join_shared_album'),
      body: <String, Object?>{'p_token': token.trim()},
    );
    if (payload is! String || payload.isEmpty) {
      throw const SharedAlbumRequestException(
        502,
        'Reponse d invitation invalide',
      );
    }
    return payload;
  }

  Future<void> leaveAlbum(String albumId) async {
    await _jsonRequest(
      'POST',
      config.rpc('lume_leave_shared_album'),
      body: <String, Object?>{'p_album_id': albumId},
    );
  }

  Future<void> removeMember(String albumId, String userId) async {
    await _jsonRequest(
      'POST',
      config.rpc('lume_remove_album_member'),
      body: <String, Object?>{'p_album_id': albumId, 'p_user_id': userId},
    );
  }

  Future<void> deleteMedia(SharedMedia media) async {
    await _jsonRequest(
      'DELETE',
      config.rest('lume_shared_media', <String, String>{
        'id': 'eq.${media.id}',
      }),
    );
    await _bestEffortDeleteObjects(<String>[
      media.storagePath,
      if (media.previewPath != null) media.previewPath!,
    ]);
  }

  Future<void> deleteAlbum(String albumId) async {
    final media = await listMedia(albumId);
    for (final item in media) {
      await deleteMedia(item);
    }
    await _jsonRequest(
      'DELETE',
      config.rest('lume_shared_albums', <String, String>{'id': 'eq.$albumId'}),
    );
  }

  /// Reserve la ligne SQL puis envoie l'original sans compression. Un apercu
  /// leger peut etre fourni separement pour rendre la grille rapide.
  Future<SharedMedia> uploadMedia(
    SharedMediaUpload upload, {
    SharedAlbumCancellation? cancellation,
  }) async {
    cancellation?.throwIfCancelled();
    _requireUuid(upload.albumId, 'Album invalide');
    final session = await _requireSession();
    _requireUuid(session.userId, 'Session utilisateur invalide');
    final original = File(upload.originalPath);
    if (!await original.exists()) {
      throw const SharedAlbumRequestException(400, 'Original introuvable');
    }
    final preview = upload.previewPath == null
        ? null
        : File(upload.previewPath!);
    if (preview != null && !await preview.exists()) {
      throw const SharedAlbumRequestException(400, 'Apercu introuvable');
    }

    final mimeType = _validatedMimeType(upload.mimeType, upload.type);
    final originalName = _canonicalFileName(upload.originalName, mimeType);
    final byteSize = await original.length();
    if (byteSize < 1 || byteSize > _maxOriginalBytes) {
      throw const SharedAlbumRequestException(
        413,
        'Le fichier doit faire moins de 512 Mo',
      );
    }
    if (upload.width <= 0 || upload.height <= 0) {
      throw const SharedAlbumRequestException(400, 'Dimensions invalides');
    }
    if (upload.type == SharedMediaType.image && upload.durationMs != null) {
      throw const SharedAlbumRequestException(400, 'Duree image invalide');
    }
    if (upload.type == SharedMediaType.video &&
        (upload.durationMs == null || upload.durationMs! <= 0)) {
      throw const SharedAlbumRequestException(400, 'Duree video invalide');
    }
    if (!await _matchesFileSignature(original, mimeType)) {
      throw const SharedAlbumRequestException(
        415,
        'Le contenu ne correspond pas au type du fichier',
      );
    }

    final previewMimeType = preview == null
        ? null
        : _validatedPreviewMimeType(upload.previewMimeType);
    final previewByteSize = preview == null ? null : await preview.length();
    if (previewByteSize != null &&
        (previewByteSize < 1 || previewByteSize > _maxPreviewBytes)) {
      throw const SharedAlbumRequestException(
        413,
        'L apercu doit faire moins de 32 Mo',
      );
    }
    if (preview != null &&
        !await _matchesFileSignature(preview, previewMimeType!)) {
      throw const SharedAlbumRequestException(
        415,
        'Le contenu de l apercu est invalide',
      );
    }

    final mediaId = _uuidV4();
    final originalObject = '${upload.albumId}/originals/$mediaId';
    final previewObject = preview == null
        ? null
        : '${upload.albumId}/previews/$mediaId';
    final digest = await _withCancellation(
      sha256
          .bind(original.openRead().timeout(transferInactivityTimeout))
          .first
          .timeout(transferTimeout),
      cancellation,
    );
    cancellation?.throwIfCancelled();

    final payload = await _jsonRequest(
      'POST',
      config.rest('lume_shared_media'),
      body: <String, Object?>{
        'id': mediaId,
        'album_id': upload.albumId,
        'uploader_id': session.userId,
        'media_type': upload.type.name,
        'original_name': originalName,
        'mime_type': mimeType,
        'storage_path': originalObject,
        'preview_path': previewObject,
        'preview_mime_type': previewMimeType,
        'preview_byte_size': previewByteSize,
        'width': upload.width,
        'height': upload.height,
        'duration_ms': upload.durationMs,
        'taken_at': upload.takenAt?.toUtc().toIso8601String(),
        'checksum_sha256': digest.toString(),
        'byte_size': byteSize,
      },
      preferRepresentation: true,
    );
    final media = SharedMedia.fromJson(_firstMap(payload));
    final reservedObjects = <String>[
      media.storagePath,
      if (media.previewPath != null) media.previewPath!,
    ];
    try {
      await _uploadObject(
        media.storagePath,
        original,
        mimeType,
        cancellation: cancellation,
      );
      if (preview != null && media.previewPath != null) {
        await _uploadObject(
          media.previewPath!,
          preview,
          previewMimeType!,
          cancellation: cancellation,
        );
      }
      cancellation?.throwIfCancelled();
      return await _markMediaReady(media.id);
    } catch (_) {
      await _bestEffortDeleteObjects(reservedObjects);
      await _bestEffortDeleteMedia(media.id);
      rethrow;
    }
  }

  /// Telecharge le fichier original prive, sans resize ni baisse de qualite.
  /// Le flux est ecrit sur disque pour ne pas saturer la memoire avec une video.
  Future<File> downloadOriginal(
    SharedMedia media,
    File destination, {
    SharedAlbumCancellation? cancellation,
  }) async {
    cancellation?.throwIfCancelled();
    if (await destination.exists()) {
      throw const SharedAlbumRequestException(
        409,
        'Un fichier existe deja a cet emplacement',
      );
    }
    await destination.parent.create(recursive: true);
    final temporary = File(
      '${destination.path}.lume-${DateTime.now().microsecondsSinceEpoch}.part',
    );
    final request = await _authorizedRequest(
      'GET',
      config.authenticatedObject(media.storagePath),
    );
    final response = await _closeRequest(request);
    if (!_isSuccess(response.statusCode)) {
      await _throwResponse(response);
    }
    if (response.contentLength > 0 &&
        response.contentLength != media.byteSize) {
      request.abort();
      throw const SharedAlbumRequestException(
        422,
        'Taille de l original incoherente',
      );
    }
    try {
      await _withCancellation(
        response
            .timeout(transferInactivityTimeout)
            .pipe(temporary.openWrite())
            .timeout(transferTimeout),
        cancellation,
        onCancel: request.abort,
      );
      final downloadedSize = await temporary.length();
      if (downloadedSize != media.byteSize) {
        throw const SharedAlbumRequestException(
          422,
          'Telechargement incomplet',
        );
      }
      final expectedChecksum = media.checksumSha256;
      if (expectedChecksum != null) {
        final actualChecksum = await _withCancellation(
          sha256
              .bind(temporary.openRead().timeout(transferInactivityTimeout))
              .first
              .timeout(transferTimeout),
          cancellation,
          onCancel: request.abort,
        );
        if (actualChecksum.toString() != expectedChecksum) {
          throw const SharedAlbumRequestException(
            422,
            'Original corrompu pendant le telechargement',
          );
        }
      }
      return await temporary.rename(destination.path);
    } on TimeoutException {
      request.abort();
      if (await temporary.exists()) {
        await temporary.delete();
      }
      throw const SharedAlbumRequestException(408, 'Telechargement trop long');
    } catch (_) {
      request.abort();
      if (await temporary.exists()) {
        await temporary.delete();
      }
      rethrow;
    }
  }

  /// Les apercus restent bornes en memoire. La consultation de l'original passe
  /// toujours par [downloadOriginal].
  Future<Uint8List?> downloadPreview(
    SharedMedia media, {
    int maxBytes = _maxPreviewBytes,
    SharedAlbumCancellation? cancellation,
  }) async {
    cancellation?.throwIfCancelled();
    final path = media.previewPath;
    if (path == null) return null;
    final request = await _authorizedRequest(
      'GET',
      config.authenticatedObject(path),
    );
    final response = await _closeRequest(request);
    if (!_isSuccess(response.statusCode)) {
      await _throwResponse(response);
    }
    try {
      final bytes = BytesBuilder(copy: false);
      await _withCancellation(
        () async {
          await for (final chunk in response.timeout(
            transferInactivityTimeout,
          )) {
            if (bytes.length + chunk.length > maxBytes) {
              throw const SharedAlbumRequestException(
                413,
                'Apercu trop volumineux',
              );
            }
            bytes.add(chunk);
          }
        }().timeout(transferTimeout),
        cancellation,
        onCancel: request.abort,
      );
      return bytes.takeBytes();
    } on TimeoutException {
      request.abort();
      throw const SharedAlbumRequestException(408, 'Chargement trop long');
    } catch (_) {
      request.abort();
      rethrow;
    }
  }

  Future<void> _uploadObject(
    String objectPath,
    File source,
    String mimeType, {
    SharedAlbumCancellation? cancellation,
  }) async {
    cancellation?.throwIfCancelled();
    final request = await _authorizedRequest(
      'POST',
      config.storageObject(objectPath),
    );
    request.headers
      ..set(HttpHeaders.contentTypeHeader, mimeType)
      ..set('cache-control', '31536000')
      ..set('x-upsert', 'false');
    request.contentLength = await source.length();
    try {
      await _withCancellation(
        request
            .addStream(source.openRead().timeout(transferInactivityTimeout))
            .timeout(transferTimeout),
        cancellation,
        onCancel: request.abort,
      );
    } on TimeoutException {
      request.abort();
      throw const SharedAlbumRequestException(408, 'Envoi trop long');
    }
    final response = await _closeRequest(request);
    if (!_isSuccess(response.statusCode)) {
      await _throwResponse(response);
    }
    await _drainResponse(response);
  }

  Future<SharedMedia> _markMediaReady(String mediaId) async {
    final payload = await _jsonRequest(
      'PATCH',
      config.rest('lume_shared_media', <String, String>{'id': 'eq.$mediaId'}),
      body: const <String, Object?>{'upload_state': 'ready'},
      preferRepresentation: true,
    );
    return SharedMedia.fromJson(_firstMap(payload));
  }

  Future<Object?> _jsonRequest(
    String method,
    Uri uri, {
    Object? body,
    bool preferRepresentation = false,
  }) async {
    final request = await _authorizedRequest(method, uri);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (preferRepresentation) {
      request.headers.set('Prefer', 'return=representation');
    }
    if (body != null) {
      final encoded = utf8.encode(jsonEncode(body));
      request.headers.contentType = ContentType.json;
      request.contentLength = encoded.length;
      request.add(encoded);
    }
    final response = await _closeRequest(request);
    final text = await _readResponseText(response);
    if (!_isSuccess(response.statusCode)) {
      throw SharedAlbumRequestException(
        response.statusCode,
        _errorMessage(text),
      );
    }
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      throw const SharedAlbumRequestException(502, 'Reponse serveur invalide');
    }
  }

  Future<HttpClientRequest> _authorizedRequest(String method, Uri uri) async {
    if (!config.isEnabled) throw const SharedAlbumsDisabledException();
    final session = await _requireSession();
    late final HttpClientRequest request;
    try {
      request = await _httpClient
          .openUrl(method, uri)
          .timeout(connectionTimeout);
    } on TimeoutException {
      throw const SharedAlbumRequestException(408, 'Connexion trop longue');
    }
    request.headers
      ..set('apikey', config.publishableKey)
      ..set(HttpHeaders.authorizationHeader, 'Bearer ${session.accessToken}')
      ..set('x-client-info', 'lume-gallery/2.0');
    return request;
  }

  Future<SharedAlbumSession> _requireSession() async {
    if (!config.isEnabled) throw const SharedAlbumsDisabledException();
    late final SharedAlbumSession? session;
    try {
      session = await sessionProvider().timeout(connectionTimeout);
    } on TimeoutException {
      throw const SharedAlbumAuthenticationException();
    }
    if (session == null ||
        session.accessToken.trim().isEmpty ||
        session.userId.trim().isEmpty) {
      throw const SharedAlbumAuthenticationException();
    }
    return session;
  }

  Future<Never> _throwResponse(HttpClientResponse response) async {
    final body = await _readResponseText(response, maxBytes: 64 * 1024);
    throw SharedAlbumRequestException(response.statusCode, _errorMessage(body));
  }

  Future<HttpClientResponse> _closeRequest(HttpClientRequest request) async {
    try {
      return await request.close().timeout(responseTimeout);
    } on TimeoutException {
      request.abort();
      throw const SharedAlbumRequestException(408, 'Serveur trop lent');
    }
  }

  Future<String> _readResponseText(
    HttpClientResponse response, {
    int maxBytes = 2 * 1024 * 1024,
  }) async {
    final bytes = BytesBuilder(copy: false);
    try {
      await () async {
        await for (final chunk in response.timeout(transferInactivityTimeout)) {
          if (bytes.length + chunk.length > maxBytes) {
            throw const SharedAlbumRequestException(
              413,
              'Reponse serveur trop volumineuse',
            );
          }
          bytes.add(chunk);
        }
      }().timeout(responseTimeout);
    } on TimeoutException {
      throw const SharedAlbumRequestException(408, 'Serveur trop lent');
    }
    return utf8.decode(bytes.takeBytes(), allowMalformed: true);
  }

  Future<void> _drainResponse(HttpClientResponse response) async {
    try {
      await response
          .timeout(transferInactivityTimeout)
          .drain<void>()
          .timeout(responseTimeout);
    } on TimeoutException {
      throw const SharedAlbumRequestException(408, 'Serveur trop lent');
    }
  }

  Future<void> _bestEffortDeleteObjects(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _jsonRequest(
        'DELETE',
        config.storageBatch(),
        body: <String, Object?>{'prefixes': paths},
      );
    } catch (_) {
      // La policy SELECT les rend deja inaccessibles apres suppression SQL.
    }
  }

  Future<void> _bestEffortDeleteMedia(String mediaId) async {
    try {
      await _jsonRequest(
        'DELETE',
        config.rest('lume_shared_media', <String, String>{'id': 'eq.$mediaId'}),
      );
    } catch (_) {
      // Une tache serveur pourra nettoyer cette reservation incomplete.
    }
  }

  void close() {
    if (_ownsHttpClient) _httpClient.close(force: true);
  }
}

final class SharedAlbumAuthenticationException implements Exception {
  const SharedAlbumAuthenticationException();

  @override
  String toString() => 'Connexion requise pour consulter cet album.';
}

final class SharedAlbumCancelledException implements Exception {
  const SharedAlbumCancelledException();

  @override
  String toString() => 'Operation annulee.';
}

final class SharedAlbumRequestException implements Exception {
  const SharedAlbumRequestException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

bool _isSuccess(int statusCode) => statusCode >= 200 && statusCode < 300;

String _errorMessage(String body) {
  try {
    final value = jsonDecode(body);
    if (value is Map<String, dynamic>) {
      return value['message'] as String? ??
          value['error_description'] as String? ??
          value['error'] as String? ??
          'Erreur du service de partage';
    }
  } on FormatException {
    // Le serveur peut retourner du texte brut.
  }
  return body.trim().isEmpty ? 'Erreur du service de partage' : body.trim();
}

Map<String, dynamic> _firstMap(Object? value) {
  if (value is List && value.isNotEmpty && value.first is Map) {
    return Map<String, dynamic>.from(value.first as Map);
  }
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const SharedAlbumRequestException(502, 'Reponse serveur invalide');
}

List<T> _mapList<T>(Object? value, T Function(Map<String, dynamic>) fromJson) {
  if (value is! List) {
    throw const SharedAlbumRequestException(502, 'Reponse serveur invalide');
  }
  return value
      .map((item) => fromJson(Map<String, dynamic>.from(item as Map)))
      .toList(growable: false);
}

void _requireUuid(String value, String message) {
  if (!RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value)) {
    throw SharedAlbumRequestException(400, message);
  }
}

String _validatedMimeType(String value, SharedMediaType type) {
  final mime = value.split(';').first.trim().toLowerCase();
  final allowed =
      _mimeExtensions.containsKey(mime) &&
      (type == SharedMediaType.image
          ? mime.startsWith('image/')
          : mime.startsWith('video/'));
  if (!allowed) {
    throw const SharedAlbumRequestException(415, 'Type de fichier refuse');
  }
  return mime;
}

String _validatedPreviewMimeType(String value) {
  final mime = value.split(';').first.trim().toLowerCase();
  if (mime != 'image/jpeg' && mime != 'image/png' && mime != 'image/webp') {
    throw const SharedAlbumRequestException(415, 'Type d apercu refuse');
  }
  return mime;
}

String _canonicalFileName(String value, String mimeType) {
  var name = value.trim();
  if (name.isEmpty) name = 'media';
  if (name.contains('/') ||
      name.contains(r'\') ||
      name.codeUnits.any((unit) => unit < 32 || unit == 127)) {
    throw const SharedAlbumRequestException(400, 'Nom de fichier invalide');
  }
  final extensions = _mimeExtensions[mimeType]!;
  final hasValidExtension = extensions.any(
    (extension) => name.toLowerCase().endsWith('.$extension'),
  );
  final suffix = '.${extensions.first}';
  if (!hasValidExtension) name = '$name$suffix';
  if (name.length > 240) {
    name = '${name.substring(0, 240 - suffix.length)}$suffix';
  }
  return name;
}

Future<bool> _matchesFileSignature(File file, String mimeType) async {
  final handle = await file.open();
  late final Uint8List bytes;
  try {
    bytes = await handle.read(16);
  } finally {
    await handle.close();
  }
  if (mimeType == 'image/jpeg') {
    return bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff;
  }
  if (mimeType == 'image/png') {
    const signature = <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
    return bytes.length >= signature.length &&
        Iterable<int>.generate(
          signature.length,
        ).every((index) => bytes[index] == signature[index]);
  }
  if (mimeType == 'image/webp') {
    return bytes.length >= 12 &&
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP';
  }
  if (mimeType == 'video/webm') {
    return bytes.length >= 4 &&
        bytes[0] == 0x1a &&
        bytes[1] == 0x45 &&
        bytes[2] == 0xdf &&
        bytes[3] == 0xa3;
  }
  if (bytes.length < 12 ||
      ascii.decode(bytes.sublist(4, 8), allowInvalid: true) != 'ftyp') {
    return false;
  }
  final brand = ascii.decode(bytes.sublist(8, 12), allowInvalid: true);
  const heifBrands = <String>{'heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1'};
  if (mimeType == 'image/heic' || mimeType == 'image/heif') {
    return heifBrands.contains(brand);
  }
  return !heifBrands.contains(brand);
}

Future<T> _withCancellation<T>(
  Future<T> operation,
  SharedAlbumCancellation? cancellation, {
  void Function()? onCancel,
}) {
  if (cancellation == null) return operation;
  cancellation.throwIfCancelled();
  return Future.any<T>(<Future<T>>[
    operation,
    cancellation.whenCancelled.then<T>((_) {
      onCancel?.call();
      throw const SharedAlbumCancelledException();
    }),
  ]);
}

String _uuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0'));
  final value = hex.join();
  return '${value.substring(0, 8)}-'
      '${value.substring(8, 12)}-'
      '${value.substring(12, 16)}-'
      '${value.substring(16, 20)}-'
      '${value.substring(20)}';
}
