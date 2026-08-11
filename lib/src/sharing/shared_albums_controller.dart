import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'shared_album_api.dart';
import 'shared_album_config.dart';
import 'shared_album_models.dart';

enum SharedSignUpResult { signedIn, emailConfirmationRequired }

final class SharedUploadResult {
  const SharedUploadResult({required this.uploaded, required this.failed});

  final int uploaded;
  final List<String> failed;
}

String? extractLumeInviteToken(String value) {
  final match = RegExp(r'[0-9a-fA-F]{48}').firstMatch(value.trim());
  return match?.group(0)?.toLowerCase();
}

final class SharedAlbumsController extends ChangeNotifier {
  SharedAlbumsController({required this.config, AppLinks? appLinks})
    : _appLinks = appLinks ?? AppLinks();

  static const MethodChannel _actionChannel = MethodChannel(
    'fr.lume.gallery/actions',
  );

  final SharedAlbumConfig config;
  SupabaseClient? _client;
  final AppLinks _appLinks;
  SharedAlbumApi? _api;
  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<Uri>? _linkSubscription;
  RealtimeChannel? _realtimeChannel;
  bool _disposed = false;
  bool _refreshQueued = false;
  Future<Directory>? _originalCacheDirectory;
  final Map<String, Future<Uint8List?>> _previewCache =
      <String, Future<Uint8List?>>{};
  final Map<String, List<SharedMedia>> _mediaByAlbum =
      <String, List<SharedMedia>>{};
  final Map<String, List<SharedAlbumMember>> _membersByAlbum =
      <String, List<SharedAlbumMember>>{};
  final Map<String, SharedAlbumRole> _roles = <String, SharedAlbumRole>{};

  bool initialized = false;
  bool refreshing = false;
  bool authenticating = false;
  bool uploading = false;
  int uploadCompleted = 0;
  int uploadTotal = 0;
  String? uploadCurrentName;
  String? error;
  String? pendingInviteToken;
  String displayName = 'Membre Lume';
  List<SharedAlbum> albums = <SharedAlbum>[];

  bool get isEnabled => config.isEnabled;
  SupabaseClient? get client => _client;
  User? get user => _client?.auth.currentUser;
  bool get isSignedIn => user != null;
  String? get email => user?.email;
  double get uploadProgress =>
      uploadTotal == 0 ? 0 : (uploadCompleted / uploadTotal).clamp(0.0, 1.0);

  SharedAlbumRole roleFor(String albumId) =>
      _roles[albumId] ?? SharedAlbumRole.viewer;

  bool canEdit(String albumId) =>
      roleFor(albumId) == SharedAlbumRole.owner ||
      roleFor(albumId) == SharedAlbumRole.editor;

  bool owns(String albumId) => roleFor(albumId) == SharedAlbumRole.owner;

  List<SharedMedia> mediaFor(String albumId) => List<SharedMedia>.unmodifiable(
    _mediaByAlbum[albumId] ?? const <SharedMedia>[],
  );

  List<SharedAlbumMember> membersFor(String albumId) =>
      List<SharedAlbumMember>.unmodifiable(
        _membersByAlbum[albumId] ?? const <SharedAlbumMember>[],
      );

  Future<void> initialize() async {
    if (initialized || _disposed) return;
    if (!config.isEnabled) {
      initialized = true;
      notifyListeners();
      return;
    }
    try {
      _client ??= Supabase.instance.client;
      _api = SharedAlbumApi(config: config, sessionProvider: _sessionForApi);
      _authSubscription = _client!.auth.onAuthStateChange.listen((state) {
        unawaited(_handleAuthChange(state));
      });
      _linkSubscription = _appLinks.uriLinkStream.listen(
        _handleLink,
        onError: (_) {},
      );
      final initialLink = await _appLinks.getInitialLink();
      if (initialLink != null) _handleLink(initialLink);
      if (isSignedIn) {
        await refresh();
        _subscribeRealtime();
      }
    } catch (exception) {
      error = _friendlyError(exception);
    } finally {
      initialized = true;
      if (!_disposed) notifyListeners();
    }
  }

  Future<SharedAlbumSession?> _sessionForApi() async {
    final auth = _client?.auth;
    if (auth == null) return null;
    var session = auth.currentSession;
    if (session?.isExpired ?? false) {
      try {
        session = (await auth.refreshSession()).session;
      } catch (_) {
        return null;
      }
    }
    if (session == null) return null;
    return SharedAlbumSession(
      accessToken: session.accessToken,
      userId: session.user.id,
    );
  }

  Future<void> _handleAuthChange(AuthState state) async {
    if (_disposed) return;
    if (state.session == null) {
      albums = <SharedAlbum>[];
      _roles.clear();
      _mediaByAlbum.clear();
      _membersByAlbum.clear();
      await _removeRealtime();
      notifyListeners();
      return;
    }
    await refresh();
    _subscribeRealtime();
  }

  void _handleLink(Uri uri) {
    if (uri.scheme.toLowerCase() != 'lume' ||
        uri.host.toLowerCase() != 'join') {
      return;
    }
    final token = extractLumeInviteToken(
      uri.queryParameters['token'] ?? uri.toString(),
    );
    if (token == null || token == pendingInviteToken) return;
    pendingInviteToken = token;
    if (!_disposed) notifyListeners();
  }

  void setPendingInvite(String value) {
    final token = extractLumeInviteToken(value);
    if (token == null) {
      throw const SharedAlbumRequestException(
        400,
        'Ce code d’invitation est incomplet.',
      );
    }
    pendingInviteToken = token;
    notifyListeners();
  }

  void clearPendingInvite() {
    if (pendingInviteToken == null) return;
    pendingInviteToken = null;
    notifyListeners();
  }

  Future<SharedSignUpResult> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    final auth = _client?.auth;
    if (auth == null) throw const SharedAlbumsDisabledException();
    authenticating = true;
    error = null;
    notifyListeners();
    try {
      final response = await auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: 'lume://auth-callback',
        data: <String, dynamic>{'display_name': name.trim()},
      );
      displayName = name.trim();
      if (response.session != null) {
        await refresh();
        return SharedSignUpResult.signedIn;
      }
      return SharedSignUpResult.emailConfirmationRequired;
    } catch (exception) {
      error = _friendlyError(exception);
      rethrow;
    } finally {
      authenticating = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> signIn({required String email, required String password}) async {
    final auth = _client?.auth;
    if (auth == null) throw const SharedAlbumsDisabledException();
    authenticating = true;
    error = null;
    notifyListeners();
    try {
      await auth.signInWithPassword(email: email.trim(), password: password);
      await refresh();
    } catch (exception) {
      error = _friendlyError(exception);
      rethrow;
    } finally {
      authenticating = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> signOut() async {
    await _client?.auth.signOut();
  }

  Future<void> updateDisplayName(String value) async {
    final name = value.trim();
    if (name.isEmpty || name.length > 48) {
      throw const SharedAlbumRequestException(400, 'Nom invalide.');
    }
    await _apiOrThrow.updateProfileName(name);
    await _client?.auth.updateUser(
      UserAttributes(data: <String, dynamic>{'display_name': name}),
    );
    displayName = name;
    notifyListeners();
  }

  Future<void> refresh() async {
    if (!isEnabled || !isSignedIn || _disposed) return;
    if (refreshing) {
      _refreshQueued = true;
      return;
    }
    refreshing = true;
    error = null;
    notifyListeners();
    try {
      do {
        _refreshQueued = false;
        final results = await Future.wait<Object>(<Future<Object>>[
          _apiOrThrow.listAlbums(),
          _apiOrThrow.listMemberships(),
        ]);
        albums = results[0] as List<SharedAlbum>;
        final memberships = results[1] as List<SharedAlbumMembership>;
        _roles
          ..clear()
          ..addEntries(
            memberships.map(
              (membership) => MapEntry<String, SharedAlbumRole>(
                membership.albumId,
                membership.role,
              ),
            ),
          );
        final metadata = user?.userMetadata;
        final name = metadata?['display_name'];
        if (name is String && name.trim().isNotEmpty) {
          displayName = name.trim();
        }
      } while (_refreshQueued && !_disposed);
    } catch (exception) {
      error = _friendlyError(exception);
    } finally {
      refreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<SharedAlbum> createAlbum({
    required String title,
    String description = '',
  }) async {
    error = null;
    try {
      final album = await _apiOrThrow.createAlbum(
        title: title,
        description: description,
      );
      albums = <SharedAlbum>[album, ...albums];
      _roles[album.id] = SharedAlbumRole.owner;
      notifyListeners();
      return album;
    } catch (exception) {
      error = _friendlyError(exception);
      notifyListeners();
      rethrow;
    }
  }

  Future<SharedAlbum> updateAlbum(
    String albumId, {
    String? title,
    String? description,
    String? coverMediaId,
    bool clearCover = false,
  }) async {
    final updated = await _apiOrThrow.updateAlbum(
      albumId,
      title: title,
      description: description,
      coverMediaId: coverMediaId,
      clearCover: clearCover,
    );
    _replaceAlbum(updated);
    return updated;
  }

  Future<void> deleteAlbum(String albumId) async {
    await _apiOrThrow.deleteAlbum(albumId);
    albums = albums.where((album) => album.id != albumId).toList();
    _roles.remove(albumId);
    _mediaByAlbum.remove(albumId);
    _membersByAlbum.remove(albumId);
    notifyListeners();
  }

  Future<void> leaveAlbum(String albumId) async {
    await _apiOrThrow.leaveAlbum(albumId);
    albums = albums.where((album) => album.id != albumId).toList();
    _roles.remove(albumId);
    _mediaByAlbum.remove(albumId);
    _membersByAlbum.remove(albumId);
    notifyListeners();
  }

  Future<void> removeMember(String albumId, String userId) async {
    if (!owns(albumId)) {
      throw const SharedAlbumRequestException(
        403,
        'Seul le propriétaire peut retirer un membre.',
      );
    }
    await _apiOrThrow.removeMember(albumId, userId);
    final members = _membersByAlbum[albumId] ?? const <SharedAlbumMember>[];
    _membersByAlbum[albumId] = members
        .where((member) => member.userId != userId)
        .toList(growable: false);
    notifyListeners();
  }

  Future<String> joinPendingInvite([String? rawToken]) async {
    final token = extractLumeInviteToken(rawToken ?? pendingInviteToken ?? '');
    if (token == null) {
      throw const SharedAlbumRequestException(
        400,
        'Ce code d’invitation est incomplet.',
      );
    }
    final albumId = await _apiOrThrow.joinWithInvite(token);
    pendingInviteToken = null;
    await refresh();
    return albumId;
  }

  Future<SharedAlbumInvite> createInvite(
    SharedAlbum album, {
    SharedAlbumRole role = SharedAlbumRole.editor,
  }) => _apiOrThrow.createInvite(album.id, role: role);

  String inviteLink(SharedAlbumInvite invite) =>
      'lume://join?token=${invite.token}';

  Future<void> shareInvite(SharedAlbum album, SharedAlbumInvite invite) async {
    final text =
        'Rejoins mon album « ${album.title} » sur Lume.\n'
        '${inviteLink(invite)}\n\n'
        'Code à copier si le lien ne s’ouvre pas : ${invite.token}';
    await _actionChannel.invokeMethod<void>('shareText', <String, Object>{
      'text': text,
      'subject': 'Album Lume · ${album.title}',
    });
  }

  Future<void> loadAlbum(String albumId) async {
    final results = await Future.wait<Object>(<Future<Object>>[
      _apiOrThrow.listMedia(albumId),
      _apiOrThrow.listMembers(albumId),
    ]);
    _mediaByAlbum[albumId] = results[0] as List<SharedMedia>;
    _membersByAlbum[albumId] = results[1] as List<SharedAlbumMember>;
    if (!_disposed) notifyListeners();
  }

  Future<SharedUploadResult> uploadAssets(
    String albumId,
    List<AssetEntity> assets,
  ) async {
    if (assets.isEmpty) {
      return const SharedUploadResult(uploaded: 0, failed: <String>[]);
    }
    if (!canEdit(albumId)) {
      throw const SharedAlbumRequestException(
        403,
        'Cet album est disponible en lecture uniquement.',
      );
    }
    uploading = true;
    uploadCompleted = 0;
    uploadTotal = assets.length;
    uploadCurrentName = null;
    notifyListeners();
    var uploaded = 0;
    final failed = <String>[];
    try {
      for (final asset in assets) {
        final name = (asset.title ?? await asset.titleAsync).trim();
        uploadCurrentName = name.isEmpty ? 'Photo' : name;
        notifyListeners();
        File? preview;
        try {
          final original = await asset.originFile ?? await asset.file;
          if (original == null) {
            throw const SharedAlbumRequestException(
              400,
              'Original inaccessible.',
            );
          }
          final bytes = await asset.thumbnailDataWithSize(
            const ThumbnailSize.square(1280),
            quality: 86,
          );
          if (bytes != null) {
            final directory = await _sharedCacheDirectory('previews');
            preview = File(
              '${directory.path}${Platform.pathSeparator}'
              '${asset.id}-${DateTime.now().microsecondsSinceEpoch}.jpg',
            );
            await preview.writeAsBytes(bytes, flush: false);
          }
          final type = asset.type == AssetType.video
              ? SharedMediaType.video
              : SharedMediaType.image;
          final mime = await _mediaMimeType(asset, name, type);
          await _apiOrThrow.uploadMedia(
            SharedMediaUpload(
              albumId: albumId,
              originalPath: original.path,
              originalName: name.isEmpty
                  ? (type == SharedMediaType.video ? 'video.mp4' : 'photo.jpg')
                  : name,
              mimeType: mime,
              type: type,
              width: asset.orientatedWidth,
              height: asset.orientatedHeight,
              durationMs: type == SharedMediaType.video
                  ? asset.duration * 1000
                  : null,
              takenAt: asset.createDateTime,
              previewPath: preview?.path,
            ),
          );
          uploaded += 1;
        } catch (_) {
          failed.add(uploadCurrentName ?? name);
        } finally {
          if (preview != null && await preview.exists()) {
            await preview.delete();
          }
          uploadCompleted += 1;
          if (!_disposed) notifyListeners();
        }
      }
      await loadAlbum(albumId);
      await refresh();
      return SharedUploadResult(uploaded: uploaded, failed: failed);
    } finally {
      uploading = false;
      uploadCurrentName = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> deleteMedia(SharedMedia media) async {
    await _apiOrThrow.deleteMedia(media);
    final current = _mediaByAlbum[media.albumId] ?? const <SharedMedia>[];
    _mediaByAlbum[media.albumId] = current
        .where((item) => item.id != media.id)
        .toList(growable: false);
    _previewCache.remove(media.id);
    final album = albums.cast<SharedAlbum?>().firstWhere(
      (item) => item?.id == media.albumId,
      orElse: () => null,
    );
    if (album?.coverMediaId == media.id) {
      _replaceAlbum(album!.copyWith(clearCover: true));
    }
    notifyListeners();
  }

  Future<Uint8List?> previewFor(SharedMedia media) {
    return _previewCache.putIfAbsent(
      media.id,
      () => _apiOrThrow.downloadPreview(media),
    );
  }

  Future<File> originalFor(SharedMedia media) async {
    final directory = await _sharedCacheDirectory('originals');
    final extension = media.originalName.contains('.')
        ? '.${media.originalName.split('.').last.toLowerCase()}'
        : '';
    final destination = File(
      '${directory.path}${Platform.pathSeparator}${media.id}$extension',
    );
    if (await destination.exists()) {
      if (await destination.length() == media.byteSize) return destination;
      await destination.delete();
    }
    return _apiOrThrow.downloadOriginal(media, destination);
  }

  Future<bool> saveToDevice(SharedMedia media) async {
    final source = await originalFor(media);
    final saved = await _actionChannel
        .invokeMethod<bool>('saveSharedMedia', <String, Object?>{
          'path': source.path,
          'name': media.originalName,
          'mimeType': media.mimeType,
          'isVideo': media.type == SharedMediaType.video,
          'takenAt': media.takenAt?.millisecondsSinceEpoch,
        });
    return saved ?? false;
  }

  Future<Directory> _sharedCacheDirectory(String child) async {
    _originalCacheDirectory ??= () async {
      final root = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'lume_shared_media',
      );
      await root.create(recursive: true);
      return root;
    }();
    final root = await _originalCacheDirectory!;
    final directory = Directory('${root.path}${Platform.pathSeparator}$child');
    await directory.create(recursive: true);
    return directory;
  }

  Future<String> _mediaMimeType(
    AssetEntity asset,
    String name,
    SharedMediaType type,
  ) async {
    final reported = (asset.mimeType ?? await asset.mimeTypeAsync)
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    const supported = <String>{
      'image/jpeg',
      'image/png',
      'image/webp',
      'image/heic',
      'image/heif',
      'video/mp4',
      'video/quicktime',
      'video/webm',
    };
    if (reported != null && supported.contains(reported)) return reported;
    final extension = name.split('.').last.toLowerCase();
    return switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      'mov' || 'qt' => 'video/quicktime',
      'webm' => 'video/webm',
      'mp4' => 'video/mp4',
      _ when type == SharedMediaType.video => 'video/mp4',
      _ => 'image/jpeg',
    };
  }

  void _replaceAlbum(SharedAlbum updated) {
    final index = albums.indexWhere((album) => album.id == updated.id);
    if (index < 0) {
      albums = <SharedAlbum>[updated, ...albums];
    } else {
      final next = List<SharedAlbum>.of(albums);
      next[index] = updated;
      albums = next;
    }
    notifyListeners();
  }

  void _subscribeRealtime() {
    final client = _client;
    if (client == null || !isSignedIn || _realtimeChannel != null) return;
    Timer? debounce;
    void changed(PostgresChangePayload _) {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 450), () {
        if (!_disposed) unawaited(_refreshVisibleAlbums());
      });
    }

    _realtimeChannel = client
        .channel('lume-shared-${user!.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'lume_shared_albums',
          callback: changed,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'lume_shared_media',
          callback: changed,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'lume_shared_album_members',
          callback: changed,
        )
        .subscribe();
  }

  Future<void> _refreshVisibleAlbums() async {
    await refresh();
    final loadedIds = _mediaByAlbum.keys.toList(growable: false);
    for (final albumId in loadedIds) {
      try {
        await loadAlbum(albumId);
      } catch (_) {
        // Le prochain rafraichissement manuel retentera sans casser la page.
      }
    }
  }

  Future<void> _removeRealtime() async {
    final channel = _realtimeChannel;
    _realtimeChannel = null;
    if (channel != null) await _client?.removeChannel(channel);
  }

  SharedAlbumApi get _apiOrThrow {
    final value = _api;
    if (value == null) throw const SharedAlbumsDisabledException();
    return value;
  }

  @override
  void dispose() {
    _disposed = true;
    _authSubscription?.cancel();
    _linkSubscription?.cancel();
    unawaited(_removeRealtime());
    _api?.close();
    super.dispose();
  }
}

String _friendlyError(Object exception) {
  if (exception is SharedAlbumRequestException) return exception.message;
  if (exception is AuthException) {
    final message = exception.message.toLowerCase();
    if (message.contains('invalid login credentials')) {
      return 'Adresse e-mail ou mot de passe incorrect.';
    }
    if (message.contains('email not confirmed')) {
      return 'Confirme d’abord ton adresse e-mail.';
    }
    if (message.contains('already registered')) {
      return 'Un compte existe déjà avec cette adresse.';
    }
    if (message.contains('password')) {
      return 'Choisis un mot de passe d’au moins 8 caractères.';
    }
    return exception.message;
  }
  if (exception is SocketException) {
    return 'Connexion internet indisponible.';
  }
  return 'Le service de partage est momentanément indisponible.';
}
