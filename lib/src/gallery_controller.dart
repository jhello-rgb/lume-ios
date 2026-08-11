import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gallery_format.dart';
import 'photo_widgets.dart' show LumeThumbnailCache;
import 'smart_collections.dart';

class AlbumSnapshot {
  const AlbumSnapshot({
    required this.album,
    required this.count,
    required this.covers,
  });

  final AssetPathEntity album;
  final int count;
  final List<AssetEntity> covers;
}

class PhotoMapGroup {
  const PhotoMapGroup({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.assetIds,
    this.placeName,
  });

  final String id;
  final double latitude;
  final double longitude;
  final List<String> assetIds;
  final String? placeName;
}

class CustomGallery {
  const CustomGallery({
    required this.id,
    required this.name,
    required this.assetIds,
    required this.createdAt,
    required this.updatedAt,
    this.coverAssetId,
    this.description = '',
    this.eventDate,
    this.accentValue = 0xFFB8FF5A,
  });

  final String id;
  final String name;
  final List<String> assetIds;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? coverAssetId;
  final String description;
  final DateTime? eventDate;
  final int accentValue;

  CustomGallery copyWith({
    String? name,
    List<String>? assetIds,
    String? coverAssetId,
    bool clearCover = false,
    String? description,
    DateTime? eventDate,
    bool clearEventDate = false,
    int? accentValue,
  }) => CustomGallery(
    id: id,
    name: name ?? this.name,
    assetIds: assetIds ?? this.assetIds,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
    coverAssetId: clearCover ? null : coverAssetId ?? this.coverAssetId,
    description: description ?? this.description,
    eventDate: clearEventDate ? null : eventDate ?? this.eventDate,
    accentValue: accentValue ?? this.accentValue,
  );

  factory CustomGallery.fromJson(Map<String, dynamic> json) => CustomGallery(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Galerie sans titre',
    assetIds: (json['assetIds'] as List<dynamic>? ?? const <dynamic>[])
        .map((id) => '$id')
        .toList(growable: false),
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    updatedAt:
        DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
    coverAssetId: json['coverAssetId'] as String?,
    description: json['description'] as String? ?? '',
    eventDate: DateTime.tryParse(json['eventDate'] as String? ?? ''),
    accentValue: (json['accentValue'] as num?)?.toInt() ?? 0xFFB8FF5A,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'assetIds': assetIds,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'coverAssetId': coverAssetId,
    'description': description,
    'eventDate': eventDate?.toIso8601String(),
    'accentValue': accentValue,
  };
}

class PrivatePhoto {
  const PrivatePhoto({
    required this.id,
    required this.path,
    required this.name,
    required this.createdAt,
  });

  final String id;
  final String path;
  final String name;
  final DateTime createdAt;

  factory PrivatePhoto.fromJson(Map<String, dynamic> json) => PrivatePhoto(
    id: json['id'] as String,
    path: json['path'] as String,
    name: json['name'] as String? ?? 'Photo privée',
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
  );

  factory PrivatePhoto.fromNative(Map<Object?, Object?> map) => PrivatePhoto(
    id: '${map['id']}',
    path: '${map['path']}',
    name: '${map['name'] ?? 'Photo privée'}',
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      (map['timestamp'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    ),
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'path': path,
    'name': name,
    'createdAt': createdAt.toIso8601String(),
  };
}

class _PersonPreference {
  _PersonPreference({
    required this.id,
    this.customName,
    this.hidden = false,
    this.deleted = false,
    this.mergedIntoId,
    this.manual = false,
    Set<String>? excludedAssetIds,
    Set<String>? snapshotAssetIds,
    Set<String>? includedAssetIds,
  }) : excludedAssetIds = excludedAssetIds ?? <String>{},
       snapshotAssetIds = snapshotAssetIds ?? <String>{},
       includedAssetIds = includedAssetIds ?? <String>{};

  final String id;
  String? customName;
  bool hidden;
  bool deleted;
  String? mergedIntoId;
  bool manual;
  final Set<String> excludedAssetIds;
  final Set<String> snapshotAssetIds;
  final Set<String> includedAssetIds;

  factory _PersonPreference.fromJson(Map<String, dynamic> json) =>
      _PersonPreference(
        id: '${json['id']}',
        customName: (json['customName'] as String?)?.trim(),
        hidden: json['hidden'] as bool? ?? false,
        deleted: json['deleted'] as bool? ?? false,
        mergedIntoId: json['mergedIntoId'] as String?,
        manual: json['manual'] as bool? ?? false,
        excludedAssetIds:
            (json['excludedAssetIds'] as List<dynamic>? ?? const <dynamic>[])
                .map((id) => '$id')
                .toSet(),
        includedAssetIds:
            (json['includedAssetIds'] as List<dynamic>? ?? const <dynamic>[])
                .map((id) => '$id')
                .toSet(),
        snapshotAssetIds:
            (json['snapshotAssetIds'] as List<dynamic>? ?? const <dynamic>[])
                .map((id) => '$id')
                .toSet(),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'customName': customName,
    'hidden': hidden,
    'deleted': deleted,
    'mergedIntoId': mergedIntoId,
    'manual': manual,
    'excludedAssetIds': excludedAssetIds.toList()..sort(),
    'snapshotAssetIds': snapshotAssetIds.toList()..sort(),
    'includedAssetIds': includedAssetIds.toList()..sort(),
  };
}

class _SmartIndexInput {
  const _SmartIndexInput({
    required this.assets,
    required this.dates,
    required this.insights,
    required this.includePeople,
  });

  final List<AssetEntity> assets;
  final Map<String, DateTime> dates;
  final Map<String, PhotoInsight> insights;
  final bool includePeople;
}

class _SmartIndexResult {
  const _SmartIndexResult({required this.dailyMoments, required this.people});

  final List<DailyMoment> dailyMoments;
  final List<PeopleCollection> people;
}

class _SmartBundleInput {
  const _SmartBundleInput({
    required this.assets,
    required this.dates,
    required this.insights,
    required this.placeNames,
    required this.dailyMoments,
    required this.people,
  });

  final List<AssetEntity> assets;
  final Map<String, DateTime> dates;
  final Map<String, PhotoInsight> insights;
  final Map<String, String?> placeNames;
  final List<DailyMoment> dailyMoments;
  final List<PeopleCollection> people;
}

class _SmartIsolateRequest {
  const _SmartIsolateRequest({
    required this.replyPort,
    required this.task,
    required this.input,
  });

  final SendPort replyPort;
  final String task;
  final Object input;
}

class _SmartIsolateSuccess {
  const _SmartIsolateSuccess(this.value);

  final Object? value;
}

class _SmartIsolateFailure {
  const _SmartIsolateFailure(this.error, this.stackTrace);

  final String error;
  final String stackTrace;
}

class _SmartAnalysisCancelled implements Exception {
  const _SmartAnalysisCancelled();
}

class _SmartAnalysisTimeout implements Exception {
  const _SmartAnalysisTimeout(this.stage);

  final String stage;

  @override
  String toString() => 'Analyse trop longue ($stage)';
}

class _PendingNativeInsightCall {
  const _PendingNativeInsightCall(this.future, this.startedAt);

  final Future<List<dynamic>?> future;
  final DateTime startedAt;
}

void _smartIsolateEntry(_SmartIsolateRequest request) async {
  try {
    final value = switch (request.task) {
      'index' => _buildSmartIndex(request.input as _SmartIndexInput),
      'bundle' => await _buildSmartBundle(request.input as _SmartBundleInput),
      _ => throw StateError('Tâche isolée inconnue: ${request.task}'),
    };
    request.replyPort.send(_SmartIsolateSuccess(value));
  } catch (error, stackTrace) {
    request.replyPort.send(_SmartIsolateFailure('$error', '$stackTrace'));
  }
}

Future<SmartCollectionBundle> _buildSmartBundle(_SmartBundleInput input) =>
    SmartCollectionsEngine.build(
      assets: input.assets,
      dateOf: (asset) => input.dates[asset.id] ?? asset.createDateTime,
      insights: input.insights,
      resolvePlace: (latitude, longitude) async {
        final key =
            '${latitude.toStringAsFixed(2)}:${longitude.toStringAsFixed(2)}';
        return input.placeNames[key];
      },
      precomputedDailyMoments: input.dailyMoments,
      precomputedPeople: input.people,
    );

_SmartIndexResult _buildSmartIndex(_SmartIndexInput input) {
  DateTime dateOf(AssetEntity asset) =>
      input.dates[asset.id] ?? asset.createDateTime;
  return _SmartIndexResult(
    dailyMoments: SmartCollectionsEngine.buildDailyMoments(
      input.assets,
      dateOf,
      insights: input.insights,
    ),
    people: input.includePeople
        ? SmartCollectionsEngine.buildPeopleCollections(
            input.assets,
            dateOf,
            input.insights,
          )
        : const <PeopleCollection>[],
  );
}

class LumeGalleryController extends ChangeNotifier {
  static const int pageSize = 180;
  static const String _galleryStorageKey = 'lume_custom_galleries_v1';
  static const String _privateStorageKey = 'lume_private_photos_v1';
  static const String _pinHashKey = 'lume_pin_hash_v1';
  static const String _pinSaltKey = 'lume_pin_salt_v1';
  static const String _privatePinHashKey = 'lume_private_pin_hash_v1';
  static const String _privatePinSaltKey = 'lume_private_pin_salt_v1';
  static const String _manualDateIdsKey = 'lume_manual_date_ids_v1';
  static const String _manualDateOverridesKey = 'lume_manual_date_overrides_v2';
  static const String _peopleStorageKey = 'lume_people_preferences_v2';
  static const String _placeStorageKey = 'lume_place_names_v1';
  static const String _sortReviewedIdsKey = 'lume_sort_reviewed_ids_v1';
  static const String _dailyHomeStorageKey = 'lume_daily_home_v1';
  static const MethodChannel _actionChannel = MethodChannel(
    'fr.lume.gallery/actions',
  );
  static const PermissionRequestOption _permissionOption =
      PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: RequestType.common,
          mediaLocation: true,
        ),
      );

  PermissionState? permission;
  AssetPathEntity? allPhotosAlbum;
  final List<AssetEntity> photos = <AssetEntity>[];
  final List<AlbumSnapshot> albums = <AlbumSnapshot>[];
  final List<CustomGallery> customGalleries = <CustomGallery>[];
  final List<PrivatePhoto> privatePhotos = <PrivatePhoto>[];
  final Set<String> selectedPhotoIds = <String>{};
  final Map<String, AssetEntity> _selectedEntities = <String, AssetEntity>{};
  bool starting = true;
  bool loadingLibrary = false;
  bool loadingMore = false;
  bool loadingAll = false;
  bool hasMore = false;
  int totalPhotos = 0;
  Object? error;
  bool hasPin = false;
  bool unlocked = false;
  bool hasPrivatePin = false;
  bool privateUnlocked = false;
  int mainLockEpoch = 0;
  int privateLockEpoch = 0;
  bool preparingThumbnails = false;
  double thumbnailProgress = 0;
  bool analyzingCollections = false;
  double collectionAnalysisProgress = 0;
  bool smartCollectionsUnavailable = false;
  bool smartLocationAccess = true;
  Object? smartCollectionsError;
  final List<DailyMoment> dailyMoments = <DailyMoment>[];
  DailyMoment? reviveToday;
  final List<SmartMemory> smartMemories = <SmartMemory>[];
  final List<PeopleCollection> peopleCollections = <PeopleCollection>[];
  final List<PeopleCollection> hiddenPeopleCollections = <PeopleCollection>[];
  final Map<String, PhotoInsight> _photoInsights = <String, PhotoInsight>{};
  final List<PeopleCollection> _detectedPeopleCollections =
      <PeopleCollection>[];
  final Map<String, _PersonPreference> _personPreferences =
      <String, _PersonPreference>{};
  final Map<String, String> _clusterPreferenceIds = <String, String>{};
  final Map<String, String?> _placeNameCache = <String, String?>{};
  final Set<String> _sortReviewedIds = <String>{};
  Future<void> _sortHistoryWrites = Future<void>.value();
  String? _dailyHomeJson;
  String? _dailyHomeDayKey;
  Timer? _dailyHomeTimer;

  String? _pinHash;
  String? _pinSalt;
  String? _privatePinHash;
  String? _privatePinSalt;
  final Map<String, int> _takenDateMilliseconds = <String, int>{};
  final Set<String> _manualDateIds = <String>{};
  final Map<String, int> _manualDateOverrides = <String, int>{};
  final Map<String, DateTime> _effectivePhotoDates = <String, DateTime>{};

  int _page = 0;
  bool _smartRefreshQueued = false;
  bool _thumbnailRefreshQueued = false;
  String? _activeThumbnailFingerprint;
  String? _preparedThumbnailFingerprint;
  bool _appActive = true;
  bool _disposed = false;
  int _smartAnalysisEpoch = 0;
  Completer<void>? _smartAnalysisCancellation;
  Isolate? _activeSmartIsolate;
  _PendingNativeInsightCall? _pendingNativeInsightCall;
  _PendingNativeInsightCall? _timedOutNativeInsightCall;
  String _libraryFingerprint = '';
  String? _activeAnalysisFingerprint;
  String? _lastSmartFingerprint;
  Timer? _changeDebounce;
  void _changeCallback(MethodCall call) {
    _changeDebounce?.cancel();
    _changeDebounce = Timer(const Duration(milliseconds: 700), refresh);
  }

  bool get hasAccess => permission?.hasAccess ?? false;
  bool get hasLimitedAccess => permission?.isLimited ?? false;
  bool get selectionMode => selectedPhotoIds.isNotEmpty;
  int get selectedCount => selectedPhotoIds.length;

  List<AssetEntity> get unreviewedSortPhotos => photos
      .where((photo) => !_sortReviewedIds.contains(photo.id))
      .toList(growable: false);

  bool isPhotoSortReviewed(String photoId) =>
      _sortReviewedIds.contains(photoId);

  Future<void> markPhotosSortReviewed(Iterable<String> photoIds) async {
    var changed = false;
    for (final id in photoIds) {
      if (id.isNotEmpty) changed = _sortReviewedIds.add(id) || changed;
    }
    if (changed) await _saveSortReviewHistory();
  }

  Future<void> unmarkPhotoSortReviewed(String photoId) async {
    if (_sortReviewedIds.remove(photoId)) await _saveSortReviewHistory();
  }

  Future<void> restoreSortReviewHistory() async {
    final preferences = await SharedPreferences.getInstance();
    _sortReviewedIds
      ..clear()
      ..addAll(
        preferences.getStringList(_sortReviewedIdsKey) ?? const <String>[],
      );
  }

  Future<void> _saveSortReviewHistory() {
    final snapshot = _sortReviewedIds.toList(growable: false)..sort();
    _sortHistoryWrites = _sortHistoryWrites
        .catchError((Object _) {})
        .then<void>((_) async {
          final preferences = await SharedPreferences.getInstance();
          await preferences.setStringList(_sortReviewedIdsKey, snapshot);
        });
    return _sortHistoryWrites;
  }

  List<AssetEntity> assetsForIds(Iterable<String> ids) {
    final byId = <String, AssetEntity>{
      for (final asset in photos) asset.id: asset,
    };
    return ids.map((id) => byId[id]).whereType<AssetEntity>().toList();
  }

  List<PhotoMapGroup> get photoMapGroups {
    final assetsById = <String, AssetEntity>{
      for (final photo in photos) photo.id: photo,
    };
    final buckets = <String, List<PhotoInsight>>{};
    for (final insight in _photoInsights.values) {
      if (!insight.hasLocation || !assetsById.containsKey(insight.assetId)) {
        continue;
      }
      final key =
          '${(insight.latitude! * 12).round()}:${(insight.longitude! * 12).round()}';
      buckets.putIfAbsent(key, () => <PhotoInsight>[]).add(insight);
    }
    return buckets.entries
        .map((entry) {
          final items = entry.value;
          final latitude =
              items.fold<double>(0, (sum, item) => sum + item.latitude!) /
              items.length;
          final longitude =
              items.fold<double>(0, (sum, item) => sum + item.longitude!) /
              items.length;
          final placeKey =
              '${latitude.toStringAsFixed(2)}:${longitude.toStringAsFixed(2)}';
          final nearbyName =
              _placeNameCache[placeKey] ??
              _closestKnownPlace(latitude, longitude);
          final orderedIds =
              items.map((item) => item.assetId).toList(growable: false)
                ..sort((a, b) {
                  final left = assetsById[a];
                  final right = assetsById[b];
                  if (left == null || right == null) return 0;
                  return photoDate(right).compareTo(photoDate(left));
                });
          return PhotoMapGroup(
            id: entry.key,
            latitude: latitude,
            longitude: longitude,
            assetIds: orderedIds,
            placeName: nearbyName,
          );
        })
        .toList(growable: false)
      ..sort((a, b) => b.assetIds.length.compareTo(a.assetIds.length));
  }

  String? _closestKnownPlace(double latitude, double longitude) {
    String? closest;
    var best = double.infinity;
    for (final entry in _placeNameCache.entries) {
      final parts = entry.key.split(':');
      final lat = parts.isEmpty ? null : double.tryParse(parts.first);
      final lon = parts.length < 2 ? null : double.tryParse(parts[1]);
      final name = entry.value;
      if (lat == null || lon == null || name == null || name.trim().isEmpty) {
        continue;
      }
      final distance =
          math.pow(lat - latitude, 2) + math.pow(lon - longitude, 2);
      if (distance < best && distance < .08) {
        best = distance.toDouble();
        closest = name.trim();
      }
    }
    return closest;
  }

  List<String> get knownPlaceNames =>
      _placeNameCache.values
          .whereType<String>()
          .map((name) => name.trim())
          .where((name) => name.isNotEmpty)
          .toSet()
          .toList(growable: false)
        ..sort();

  List<AssetEntity> searchPhotos(String rawQuery) {
    final query = _searchNormalize(rawQuery);
    if (query.isEmpty) return photos.take(48).toList(growable: false);
    final terms = query
        .split(RegExp(r'\s+'))
        .where((term) => term.isNotEmpty)
        .toList();
    final personIds = peopleCollections
        .where(
          (person) => terms.any(
            (term) => _searchNormalize(person.title).contains(term),
          ),
        )
        .expand((person) => person.assetIds)
        .toSet();
    final placeIds = <String>{};
    for (final group in photoMapGroups) {
      final place = _searchNormalize(group.placeName ?? '');
      if (terms.any(place.contains)) placeIds.addAll(group.assetIds);
    }
    final today = galleryDay(DateTime.now());
    return photos
        .where((photo) {
          final date = photoDate(photo);
          final source = _searchNormalize(
            '${photo.title ?? ''} ${photo.relativePath ?? ''} ${galleryLongDate(date)}',
          );
          final isScreenshot =
              source.contains('screenshot') ||
              source.contains('capture d ecran') ||
              source.contains('screenshots');
          final isScreenRecording =
              photo.type == AssetType.video &&
              (source.contains('screenrecord') ||
                  source.contains('screen record') ||
                  source.contains('enregistrement ecran'));
          bool matches(String term) {
            if (source.contains(term)) return true;
            if (personIds.contains(photo.id) || placeIds.contains(photo.id)) {
              return true;
            }
            if (<String>{'favori', 'favoris', 'favorite'}.contains(term)) {
              return photo.isFavorite;
            }
            if (<String>{'video', 'videos'}.contains(term)) {
              return photo.type == AssetType.video;
            }
            if (<String>{'photo', 'photos'}.contains(term)) {
              return photo.type == AssetType.image;
            }
            if (<String>{'capture', 'captures', 'screenshot'}.contains(term)) {
              return isScreenshot;
            }
            if (<String>{'ecran', 'enregistrement'}.contains(term)) {
              return isScreenRecording || isScreenshot;
            }
            if (<String>{'portrait', 'portraits'}.contains(term)) {
              return photo.type == AssetType.image &&
                  photo.height > photo.width * 1.18;
            }
            if (<String>{'aujourd', 'hui', 'aujourdhui'}.contains(term)) {
              return galleryDay(date) == today;
            }
            if (term == 'hier') {
              return galleryDay(date) ==
                  today.subtract(const Duration(days: 1));
            }
            return false;
          }

          return terms.every(matches);
        })
        .toList(growable: false);
  }

  String _searchNormalize(String value) {
    const accents = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœ';
    const plain = 'aaaaaaceeeeiiiinooooouuuuyyo';
    final buffer = StringBuffer();
    for (final rune in value.toLowerCase().runes) {
      final character = String.fromCharCode(rune);
      final index = accents.indexOf(character);
      buffer.write(index < 0 ? character : plain[index]);
    }
    return buffer.toString().replaceAll(RegExp(r"[^a-z0-9]+"), ' ').trim();
  }

  String _homeDayKey([DateTime? value]) {
    final date = value ?? DateTime.now();
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  bool get _homeLockedForToday => _dailyHomeDayKey == _homeDayKey();

  Future<void> _loadDailyHomePreference() async {
    final preferences = await SharedPreferences.getInstance();
    _dailyHomeJson = preferences.getString(_dailyHomeStorageKey);
  }

  void _restoreDailyHomeSnapshot() {
    final encoded = _dailyHomeJson;
    if (encoded == null || encoded.isEmpty || photos.isEmpty) {
      _scheduleDailyHomeRefresh();
      return;
    }
    try {
      final json = jsonDecode(encoded) as Map<String, dynamic>;
      if (json['day'] != _homeDayKey()) {
        _dailyHomeDayKey = null;
        _scheduleDailyHomeRefresh();
        return;
      }
      final validIds = photos.map((photo) => photo.id).toSet();
      List<String> idsOf(Object? raw) =>
          (raw as List<dynamic>? ?? const <dynamic>[])
              .map((value) => '$value')
              .where(validIds.contains)
              .toList(growable: false);
      DailyMoment? decodeMoment(Object? raw) {
        if (raw is! Map<String, dynamic>) return null;
        final ids = idsOf(raw['assetIds']);
        final date = DateTime.tryParse('${raw['date'] ?? ''}');
        if (ids.isEmpty || date == null) return null;
        return DailyMoment(
          date: date,
          assetIds: ids,
          highlightAssetIds: idsOf(raw['highlightAssetIds']),
          relevance: (raw['relevance'] as num?)?.toDouble() ?? 0,
        );
      }

      SmartMemory? decodeMemory(Object? raw) {
        if (raw is! Map<String, dynamic>) return null;
        final ids = idsOf(raw['assetIds']);
        final date = DateTime.tryParse('${raw['date'] ?? ''}');
        final kind = SmartMemoryKind.values
            .where((value) => value.name == raw['kind'])
            .firstOrNull;
        if (ids.isEmpty || date == null || kind == null) return null;
        return SmartMemory(
          id: '${raw['id']}',
          title: '${raw['title']}',
          subtitle: '${raw['subtitle']}',
          assetIds: ids,
          highlightAssetIds: idsOf(raw['highlightAssetIds']),
          date: date,
          kind: kind,
          relevance: (raw['relevance'] as num?)?.toDouble() ?? 0,
          latitude: (raw['latitude'] as num?)?.toDouble(),
          longitude: (raw['longitude'] as num?)?.toDouble(),
        );
      }

      final restoredDaily =
          (json['daily'] as List<dynamic>? ?? const <dynamic>[])
              .map(decodeMoment)
              .whereType<DailyMoment>()
              .toList(growable: false);
      final restoredRevive = decodeMoment(json['revive']);
      final restoredMemories =
          (json['memories'] as List<dynamic>? ?? const <dynamic>[])
              .map(decodeMemory)
              .whereType<SmartMemory>()
              .toList(growable: false);
      if (restoredDaily.isEmpty &&
          restoredRevive == null &&
          restoredMemories.isEmpty) {
        _dailyHomeDayKey = null;
      } else {
        dailyMoments
          ..clear()
          ..addAll(restoredDaily);
        reviveToday = restoredRevive;
        smartMemories
          ..clear()
          ..addAll(restoredMemories);
        _dailyHomeDayKey = '${json['day']}';
        _preloadDailyHomeCovers();
      }
    } catch (_) {
      _dailyHomeDayKey = null;
    }
    _scheduleDailyHomeRefresh();
  }

  Map<String, dynamic> _encodeDailyMoment(DailyMoment moment) =>
      <String, dynamic>{
        'date': moment.date.toIso8601String(),
        'assetIds': moment.assetIds,
        'highlightAssetIds': moment.highlightAssetIds,
        'relevance': moment.relevance,
      };

  Map<String, dynamic> _encodeSmartMemory(SmartMemory memory) =>
      <String, dynamic>{
        'id': memory.id,
        'title': memory.title,
        'subtitle': memory.subtitle,
        'assetIds': memory.assetIds,
        'highlightAssetIds': memory.highlightAssetIds,
        'date': memory.date.toIso8601String(),
        'kind': memory.kind.name,
        'relevance': memory.relevance,
        'latitude': memory.latitude,
        'longitude': memory.longitude,
      };

  Future<void> _saveDailyHomeSnapshot() async {
    final encoded = jsonEncode(<String, dynamic>{
      'day': _homeDayKey(),
      'daily': dailyMoments.map(_encodeDailyMoment).toList(growable: false),
      'revive': reviveToday == null ? null : _encodeDailyMoment(reviveToday!),
      'memories': smartMemories
          .take(12)
          .map(_encodeSmartMemory)
          .toList(growable: false),
    });
    _dailyHomeJson = encoded;
    _dailyHomeDayKey = _homeDayKey();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_dailyHomeStorageKey, encoded);
    _preloadDailyHomeCovers();
    _scheduleDailyHomeRefresh();
  }

  void _preloadDailyHomeCovers() {
    Iterable<String> momentCovers(DailyMoment moment, int count) =>
        (moment.highlightAssetIds.isEmpty
                ? moment.assetIds
                : moment.highlightAssetIds)
            .take(count);
    Iterable<String> memoryCovers(SmartMemory memory, int count) =>
        (memory.highlightAssetIds.isEmpty
                ? memory.assetIds
                : memory.highlightAssetIds)
            .take(count);
    final ids = <String>{
      if (reviveToday != null) ...momentCovers(reviveToday!, 3),
      for (final moment in dailyMoments.take(3)) ...momentCovers(moment, 2),
      for (final memory in smartMemories.take(6)) ...memoryCovers(memory, 3),
    };
    for (final asset in assetsForIds(ids)) {
      unawaited(LumeThumbnailCache.load(asset, size: 960, quality: 92));
    }
  }

  void _scheduleDailyHomeRefresh() {
    _dailyHomeTimer?.cancel();
    final now = DateTime.now();
    final nextDay = DateTime(now.year, now.month, now.day + 1);
    _dailyHomeTimer = Timer(
      nextDay.difference(now) + const Duration(seconds: 1),
      () {
        if (_disposed) return;
        _dailyHomeDayKey = null;
        unawaited(refreshSmartCollections(force: true));
      },
    );
  }

  DateTime? get selectedAnchorDate {
    if (_selectedEntities.isEmpty) return null;
    return _selectedEntities.values
        .map(photoDate)
        .reduce((a, b) => a.isBefore(b) ? a : b);
  }

  DateTime photoDate(AssetEntity photo) {
    return _effectivePhotoDates.putIfAbsent(photo.id, () {
      return galleryEffectiveDate(
        photo.createDateTime,
        fileName: photo.title,
        relativePath: photo.relativePath,
        reliableTakenMilliseconds: _takenDateMilliseconds[photo.id],
        manualOverrideMilliseconds: _manualDateOverrides[photo.id],
        legacyManualOverride: _manualDateIds.contains(photo.id),
      );
    });
  }

  bool isSelected(AssetEntity photo) => selectedPhotoIds.contains(photo.id);

  void selectPhoto(AssetEntity photo) {
    _selectedEntities[photo.id] = photo;
    if (selectedPhotoIds.add(photo.id)) notifyListeners();
  }

  void togglePhotoSelection(AssetEntity photo) {
    if (selectedPhotoIds.remove(photo.id)) {
      _selectedEntities.remove(photo.id);
    } else {
      selectedPhotoIds.add(photo.id);
      _selectedEntities[photo.id] = photo;
    }
    notifyListeners();
  }

  void toggleGroupSelection(Iterable<AssetEntity> group) {
    final ids = group.map((photo) => photo.id).toSet();
    if (ids.every(selectedPhotoIds.contains)) {
      selectedPhotoIds.removeAll(ids);
      for (final id in ids) {
        _selectedEntities.remove(id);
      }
    } else {
      for (final photo in group) {
        selectedPhotoIds.add(photo.id);
        _selectedEntities[photo.id] = photo;
      }
    }
    notifyListeners();
  }

  void selectAllLoaded() {
    final loadedIds = photos.map((photo) => photo.id);
    if (photos.isNotEmpty && photos.every(isSelected)) {
      selectedPhotoIds.clear();
      _selectedEntities.clear();
    } else {
      selectedPhotoIds.addAll(loadedIds);
      for (final photo in photos) {
        _selectedEntities[photo.id] = photo;
      }
    }
    notifyListeners();
  }

  void clearSelection() {
    if (selectedPhotoIds.isEmpty) return;
    selectedPhotoIds.clear();
    _selectedEntities.clear();
    notifyListeners();
  }

  Future<void> shareSelection() async {
    if (selectedPhotoIds.isEmpty) return;
    await _actionChannel.invokeMethod<void>('shareMedia', <String, Object>{
      'items': _selectedEntities.values
          .map(
            (asset) => <String, Object>{
              'id': asset.id,
              'isVideo': asset.type == AssetType.video,
            },
          )
          .toList(growable: false),
    });
  }

  Future<void> setSecureWindow(bool enabled) =>
      _actionChannel.invokeMethod<void>('setSecureWindow', <String, Object>{
        'enabled': enabled,
      });

  Future<int> deleteSelection() async {
    if (selectedPhotoIds.isEmpty) return 0;
    final ids = selectedPhotoIds.toList(growable: false);
    final deletedIds = await PhotoManager.editor.deleteWithIds(ids);
    if (deletedIds.isNotEmpty) {
      selectedPhotoIds.removeAll(deletedIds);
      var datesChanged = false;
      for (final id in deletedIds) {
        _selectedEntities.remove(id);
        datesChanged = _manualDateIds.remove(id) || datesChanged;
        datesChanged = _manualDateOverrides.remove(id) != null || datesChanged;
        _photoInsights.remove(id);
        for (final preference in _personPreferences.values) {
          preference.excludedAssetIds.remove(id);
          preference.snapshotAssetIds.remove(id);
          preference.includedAssetIds.remove(id);
        }
      }
      if (datesChanged) await _saveManualDatePreferences();
      await _savePeoplePreferences();
      await refresh();
    }
    notifyListeners();
    return deletedIds.length;
  }

  Future<AssetEntity> setPhotoFavorite(
    AssetEntity photo, {
    required bool favorite,
  }) async {
    final updated = Platform.isIOS
        ? await PhotoManager.editor.darwin.favoriteAsset(
            entity: photo,
            favorite: favorite,
          )
        : Platform.isAndroid
        ? await PhotoManager.editor.android.favoriteAsset(
            entity: photo,
            favorite: favorite,
          )
        : photo;
    final index = photos.indexWhere((item) => item.id == photo.id);
    if (index >= 0) photos[index] = updated;
    if (_selectedEntities.containsKey(photo.id)) {
      _selectedEntities[photo.id] = updated;
    }
    notifyListeners();
    return updated;
  }

  Future<int> deletePhotoIds(Iterable<String> photoIds) async {
    final requestedIds = photoIds.toSet();
    if (requestedIds.isEmpty) return 0;
    final deletedIds = await PhotoManager.editor.deleteWithIds(
      requestedIds.toList(growable: false),
    );
    if (deletedIds.isEmpty) return 0;

    final deletedSet = deletedIds.toSet();
    selectedPhotoIds.removeAll(deletedSet);
    var datesChanged = false;
    for (final id in deletedSet) {
      _selectedEntities.remove(id);
      datesChanged = _manualDateIds.remove(id) || datesChanged;
      datesChanged = _manualDateOverrides.remove(id) != null || datesChanged;
      _effectivePhotoDates.remove(id);
      _photoInsights.remove(id);
      for (final preference in _personPreferences.values) {
        preference.excludedAssetIds.remove(id);
        preference.snapshotAssetIds.remove(id);
        preference.includedAssetIds.remove(id);
      }
    }
    if (datesChanged) await _saveManualDatePreferences();

    var galleriesChanged = false;
    for (var index = 0; index < customGalleries.length; index++) {
      final gallery = customGalleries[index];
      final remaining = gallery.assetIds
          .where((id) => !deletedSet.contains(id))
          .toList(growable: false);
      if (remaining.length == gallery.assetIds.length) continue;
      galleriesChanged = true;
      customGalleries[index] = gallery.copyWith(
        assetIds: remaining,
        clearCover:
            gallery.coverAssetId != null &&
            deletedSet.contains(gallery.coverAssetId),
      );
    }
    if (galleriesChanged) await _saveCustomGalleries();
    await _savePeoplePreferences();
    await refresh();
    return deletedIds.length;
  }

  Future<void> initialize() async {
    starting = true;
    notifyListeners();
    try {
      await Future.wait(<Future<void>>[
        _loadCustomGalleries(),
        _loadPrivatePhotos(),
        _loadSecurity(),
        _loadPeoplePreferences(),
        _loadPlaceNames(),
        restoreSortReviewHistory(),
        _loadDailyHomePreference(),
      ]);
      permission = await PhotoManager.getPermissionState(
        requestOption: _permissionOption,
      );
      if (hasAccess) {
        await _loadLibrary();
        _restoreDailyHomeSnapshot();
        unawaited(_prepareAllThumbnails());
        PhotoManager.addChangeCallback(_changeCallback);
        await PhotoManager.startChangeNotify();
      }
    } catch (exception) {
      error = exception;
    } finally {
      starting = false;
      notifyListeners();
    }
    if (hasAccess) _scheduleSmartAnalysis();
  }

  Future<void> requestAccess() async {
    starting = true;
    error = null;
    notifyListeners();
    try {
      permission = await PhotoManager.requestPermissionExtend(
        requestOption: _permissionOption,
      );
      if (hasAccess) {
        await _loadLibrary();
        _restoreDailyHomeSnapshot();
        unawaited(_prepareAllThumbnails());
        PhotoManager.removeChangeCallback(_changeCallback);
        PhotoManager.addChangeCallback(_changeCallback);
        await PhotoManager.startChangeNotify();
      }
    } catch (exception) {
      error = exception;
    } finally {
      starting = false;
      notifyListeners();
    }
    if (hasAccess) _scheduleSmartAnalysis(force: true);
  }

  Future<void> openSettings() => PhotoManager.openSetting();

  Future<void> extendLimitedSelection() async {
    await PhotoManager.presentLimited(type: RequestType.common);
    await refresh();
  }

  Future<void> refresh() async {
    if (!hasAccess || loadingLibrary) return;
    await _loadLibrary();
    unawaited(_prepareAllThumbnails());
    unawaited(refreshSmartCollections());
  }

  void setAppActive(bool active) {
    if (_appActive == active || _disposed) return;
    _appActive = active;
    if (active && hasAccess) {
      unawaited(_prepareAllThumbnails());
      if (_dailyHomeDayKey != null && !_homeLockedForToday) {
        _dailyHomeDayKey = null;
        _scheduleSmartAnalysis(force: true);
      } else {
        _scheduleSmartAnalysis();
      }
    } else if (!active && hasAccess) {
      LumeThumbnailCache.cancelPreload();
      unawaited(_scheduleBackgroundPreparation());
    }
  }

  Future<void> _scheduleBackgroundPreparation() async {
    try {
      await _actionChannel.invokeMethod<bool>('scheduleBackgroundPreparation');
    } catch (_) {
      // La préparation Dart reprendra au prochain affichage si Android refuse
      // exceptionnellement de programmer la tâche persistante.
    }
  }

  void _scheduleSmartAnalysis({bool force = false}) {
    Future<void>.delayed(const Duration(milliseconds: 450), () {
      if (_disposed || !hasAccess) return;
      unawaited(refreshSmartCollections(force: force));
    });
  }

  Future<void> refreshSmartCollections({bool force = false}) async {
    if (_disposed || !hasAccess || photos.isEmpty) {
      if (force) _smartRefreshQueued = true;
      return;
    }
    final requestedFingerprint = _libraryFingerprint;
    if (!force &&
        requestedFingerprint.isNotEmpty &&
        requestedFingerprint == _lastSmartFingerprint &&
        !_smartRefreshQueued &&
        !smartCollectionsUnavailable) {
      return;
    }
    if (analyzingCollections) {
      if (force || requestedFingerprint != _activeAnalysisFingerprint) {
        _smartRefreshQueued = true;
      }
      return;
    }
    _smartRefreshQueued = false;
    final analysisEpoch = ++_smartAnalysisEpoch;
    final analysisCancellation = Completer<void>();
    _smartAnalysisCancellation = analysisCancellation;
    _activeAnalysisFingerprint = requestedFingerprint;
    analyzingCollections = true;
    smartCollectionsUnavailable = false;
    smartCollectionsError = null;
    collectionAnalysisProgress = 0;
    final librarySnapshot = List<AssetEntity>.of(photos);
    final dates = <String, DateTime>{
      for (final asset in librarySnapshot) asset.id: photoDate(asset),
    };
    try {
      final initialIndex = await _runSmartIsolate<_SmartIndexResult>(
        epoch: analysisEpoch,
        stage: 'index initial',
        timeout: const Duration(seconds: 45),
        task: 'index',
        input: _SmartIndexInput(
          assets: librarySnapshot,
          dates: dates,
          insights: Map<String, PhotoInsight>.of(_photoInsights),
          includePeople: false,
        ),
      );
      if (_smartRunCancelled(analysisEpoch)) return;
      if (!_homeLockedForToday) {
        dailyMoments
          ..clear()
          ..addAll(initialIndex.dailyMoments);
      }
      notifyListeners();
      final capabilities = await _awaitSmartOperation(
        _actionChannel.invokeMethod<Map<Object?, Object?>>(
          'getSmartAnalysisCapabilities',
        ),
        epoch: analysisEpoch,
        timeout: const Duration(seconds: 12),
        stage: 'capacités de l’analyse',
      );
      if (_smartRunCancelled(analysisEpoch)) return;
      smartLocationAccess =
          capabilities?['locationAllowed'] as bool? ?? smartLocationAccess;
      final images = librarySnapshot
          .where((asset) => asset.type == AssetType.image)
          .toList(growable: false);
      for (var start = 0; start < images.length;) {
        if (_smartRunCancelled(analysisEpoch)) return;
        // Une fois Lume minimisée, des lots plus grands réduisent les allers-
        // retours avec Flutter et laissent davantage de travail au thread
        // Android qui continue même si l'interface est mise en veille.
        final batchSize = _appActive ? 8 : 24;
        final end = math.min(start + batchSize, images.length);
        final batch = images.sublist(start, end);
        final raw = await _getPhotoInsightsBatch(
          batch
              .map(
                (asset) => <String, Object>{
                  'id': asset.id,
                  'modified': asset.modifiedDateSecond ?? 0,
                  'isVideo': false,
                },
              )
              .toList(growable: false),
          epoch: analysisEpoch,
        );
        if (_smartRunCancelled(analysisEpoch)) return;
        for (final item in raw ?? const <dynamic>[]) {
          if (item is Map<Object?, Object?>) {
            final insight = PhotoInsight.fromNative(item);
            _photoInsights[insight.assetId] = insight;
          }
        }
        collectionAnalysisProgress = images.isEmpty ? 1 : end / images.length;
        notifyListeners();
        start = end;
      }

      final computedIndex = await _runSmartIsolate<_SmartIndexResult>(
        epoch: analysisEpoch,
        stage: 'regroupement des personnes',
        timeout: const Duration(minutes: 3),
        task: 'index',
        input: _SmartIndexInput(
          assets: librarySnapshot,
          dates: dates,
          insights: Map<String, PhotoInsight>.of(_photoInsights),
          includePeople: true,
        ),
      );
      if (_smartRunCancelled(analysisEpoch)) return;
      if (!_homeLockedForToday) {
        dailyMoments
          ..clear()
          ..addAll(computedIndex.dailyMoments);
      }
      _detectedPeopleCollections
        ..clear()
        ..addAll(computedIndex.people);
      await _reconcileAndComposePeople();
      if (_smartRunCancelled(analysisEpoch)) return;

      var placeCacheChanged = false;
      Future<String?> resolvePlace(double latitude, double longitude) async {
        final key =
            '${latitude.toStringAsFixed(2)}:${longitude.toStringAsFixed(2)}';
        if (_placeNameCache.containsKey(key)) return _placeNameCache[key];
        final name = await _awaitSmartOperation(
          _actionChannel.invokeMethod<String>('resolvePlace', <String, Object>{
            'latitude': latitude,
            'longitude': longitude,
          }),
          epoch: analysisEpoch,
          timeout: const Duration(seconds: 20),
          stage: 'nom du lieu',
        );
        _placeNameCache[key] = name;
        placeCacheChanged = true;
        return name;
      }

      final placeCacheSnapshot = Map<String, String?>.of(_placeNameCache);
      final insightsSnapshot = Map<String, PhotoInsight>.of(_photoInsights);
      final bundle = await _runSmartIsolate<SmartCollectionBundle>(
        epoch: analysisEpoch,
        stage: 'création des souvenirs',
        timeout: const Duration(minutes: 2),
        task: 'bundle',
        input: _SmartBundleInput(
          assets: librarySnapshot,
          dates: dates,
          insights: insightsSnapshot,
          placeNames: placeCacheSnapshot,
          dailyMoments: computedIndex.dailyMoments,
          people: computedIndex.people,
        ),
      );
      if (_smartRunCancelled(analysisEpoch)) return;
      final resolvedMemories = <SmartMemory>[];
      for (final memory in bundle.memories) {
        var resolved = memory;
        final latitude = memory.latitude;
        final longitude = memory.longitude;
        if (latitude != null && longitude != null) {
          final place = await resolvePlace(latitude, longitude);
          if (_smartRunCancelled(analysisEpoch)) return;
          if (place != null && place.trim().isNotEmpty) {
            resolved = memory.withPlaceName(place.trim());
          }
        }
        resolvedMemories.add(resolved);
      }
      if (!_homeLockedForToday) {
        dailyMoments
          ..clear()
          ..addAll(bundle.dailyMoments);
        reviveToday = bundle.reviveToday;
        smartMemories
          ..clear()
          ..addAll(resolvedMemories);
        await _saveDailyHomeSnapshot();
      }
      _detectedPeopleCollections
        ..clear()
        ..addAll(bundle.people);
      await _reconcileAndComposePeople();
      if (placeCacheChanged) await _savePlaceNames();
      _lastSmartFingerprint = requestedFingerprint;
    } catch (exception) {
      if (!_smartRunCancelled(analysisEpoch)) {
        smartCollectionsUnavailable = true;
        smartCollectionsError = exception;
      }
    } finally {
      analyzingCollections = false;
      _activeAnalysisFingerprint = null;
      if (identical(_smartAnalysisCancellation, analysisCancellation)) {
        _smartAnalysisCancellation = null;
      }
      if (!_smartRunCancelled(analysisEpoch)) collectionAnalysisProgress = 1;
      if (!_disposed) notifyListeners();
      if (_smartRefreshQueued && !_disposed) {
        _smartRefreshQueued = false;
        _scheduleSmartAnalysis(force: true);
      }
    }
  }

  bool _smartRunCancelled(int epoch) =>
      _disposed ||
      epoch != _smartAnalysisEpoch ||
      (_activeAnalysisFingerprint != null &&
          _libraryFingerprint != _activeAnalysisFingerprint);

  void _cancelActiveSmartAnalysis({required bool queueRefresh}) {
    _smartAnalysisEpoch += 1;
    if (queueRefresh && analyzingCollections) _smartRefreshQueued = true;
    final cancellation = _smartAnalysisCancellation;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete();
    }
    _activeSmartIsolate?.kill(priority: Isolate.immediate);
    _activeSmartIsolate = null;
  }

  Future<T> _runSmartIsolate<T>({
    required int epoch,
    required String stage,
    required Duration timeout,
    required String task,
    required Object input,
  }) async {
    if (_smartRunCancelled(epoch)) throw const _SmartAnalysisCancelled();
    final resultPort = ReceivePort();
    final errorPort = ReceivePort();
    final result = Completer<T>();
    late final StreamSubscription<dynamic> resultSubscription;
    late final StreamSubscription<dynamic> errorSubscription;
    Isolate? worker;

    resultSubscription = resultPort.listen((message) {
      if (result.isCompleted) return;
      if (message is _SmartIsolateSuccess) {
        try {
          result.complete(message.value as T);
        } catch (error, stackTrace) {
          result.completeError(error, stackTrace);
        }
      } else if (message is _SmartIsolateFailure) {
        result.completeError(
          StateError('${message.error}\n${message.stackTrace}'),
        );
      }
    });
    errorSubscription = errorPort.listen((message) {
      if (result.isCompleted) return;
      if (message is List<dynamic> && message.isNotEmpty) {
        final stackTrace = message.length > 1 ? '\n${message[1]}' : '';
        result.completeError(StateError('${message.first}$stackTrace'));
      } else {
        result.completeError(StateError('Échec de l’analyse isolée: $message'));
      }
    });

    var acceptSpawnedWorker = true;
    try {
      final spawn = Isolate.spawn<_SmartIsolateRequest>(
        _smartIsolateEntry,
        _SmartIsolateRequest(
          replyPort: resultPort.sendPort,
          task: task,
          input: input,
        ),
        onError: errorPort.sendPort,
        errorsAreFatal: true,
        debugName: 'lume-$stage',
      );
      unawaited(
        spawn.then<void>((spawned) {
          if (!acceptSpawnedWorker) {
            spawned.kill(priority: Isolate.immediate);
          }
        }, onError: (Object _, StackTrace _) {}),
      );
      worker = await _awaitSmartOperation(
        spawn,
        epoch: epoch,
        timeout: const Duration(seconds: 8),
        stage: '$stage/démarrage',
      );
      if (_smartRunCancelled(epoch)) {
        throw const _SmartAnalysisCancelled();
      }
      _activeSmartIsolate = worker;
      final waits = <Future<T>>[result.future];
      final cancellation = _smartAnalysisCancellation;
      if (cancellation != null) {
        waits.add(
          cancellation.future.then<T>(
            (_) => throw const _SmartAnalysisCancelled(),
          ),
        );
      }
      return await Future.any(
        waits,
      ).timeout(timeout, onTimeout: () => throw _SmartAnalysisTimeout(stage));
    } finally {
      acceptSpawnedWorker = false;
      if (identical(_activeSmartIsolate, worker)) {
        _activeSmartIsolate = null;
      }
      worker?.kill(priority: Isolate.immediate);
      await resultSubscription.cancel();
      await errorSubscription.cancel();
      resultPort.close();
      errorPort.close();
    }
  }

  Future<T> _awaitSmartOperation<T>(
    Future<T> operation, {
    required int epoch,
    required Duration timeout,
    required String stage,
  }) {
    if (_smartRunCancelled(epoch)) {
      return Future<T>.error(const _SmartAnalysisCancelled());
    }
    final waits = <Future<T>>[operation];
    final cancellation = _smartAnalysisCancellation;
    if (cancellation != null) {
      waits.add(
        cancellation.future.then<T>(
          (_) => throw const _SmartAnalysisCancelled(),
        ),
      );
    }
    return Future.any(
      waits,
    ).timeout(timeout, onTimeout: () => throw _SmartAnalysisTimeout(stage));
  }

  Future<List<dynamic>?> _getPhotoInsightsBatch(
    List<Map<String, Object>> items, {
    required int epoch,
  }) async {
    const callTimeout = Duration(seconds: 75);
    var pending = _pendingNativeInsightCall;
    if (pending != null) {
      final elapsed = DateTime.now().difference(pending.startedAt);
      final remaining = callTimeout - elapsed;
      if (remaining <= Duration.zero) {
        _timedOutNativeInsightCall = pending;
        throw const _SmartAnalysisTimeout('analyse photo native');
      }
      try {
        await _awaitSmartOperation<List<dynamic>?>(
          pending.future,
          epoch: epoch,
          timeout: remaining,
          stage: 'analyse photo native précédente',
        );
        _finishNativeInsightCall(pending);
      } on _SmartAnalysisCancelled {
        rethrow;
      } on _SmartAnalysisTimeout {
        if (identical(_pendingNativeInsightCall, pending)) {
          _timedOutNativeInsightCall = pending;
        }
        rethrow;
      } catch (_) {
        _finishNativeInsightCall(pending);
        rethrow;
      }
    }

    pending = _timedOutNativeInsightCall;
    if (pending != null) {
      throw const _SmartAnalysisTimeout('analyse photo native en attente');
    }
    if (_smartRunCancelled(epoch)) throw const _SmartAnalysisCancelled();

    final future = _actionChannel.invokeMethod<List<dynamic>>(
      'getPhotoInsights',
      <String, Object>{'items': items},
    );
    final call = _PendingNativeInsightCall(future, DateTime.now());
    _pendingNativeInsightCall = call;
    unawaited(
      future.then<void>(
        (_) => _finishNativeInsightCall(call),
        onError: (Object _, StackTrace _) => _finishNativeInsightCall(call),
      ),
    );
    try {
      final value = await _awaitSmartOperation<List<dynamic>?>(
        future,
        epoch: epoch,
        timeout: callTimeout,
        stage: 'analyse photo native',
      );
      _finishNativeInsightCall(call);
      return value;
    } on _SmartAnalysisCancelled {
      // Android ne permet pas d’annuler cet appel déjà parti. Il reste suivi
      // et toute reprise attendra sa fin avant d’en envoyer un autre.
      rethrow;
    } on _SmartAnalysisTimeout {
      if (identical(_pendingNativeInsightCall, call)) {
        _timedOutNativeInsightCall = call;
      }
      rethrow;
    } catch (_) {
      _finishNativeInsightCall(call);
      rethrow;
    }
  }

  void _finishNativeInsightCall(_PendingNativeInsightCall call) {
    if (identical(_pendingNativeInsightCall, call)) {
      _pendingNativeInsightCall = null;
    }
    if (identical(_timedOutNativeInsightCall, call)) {
      _timedOutNativeInsightCall = null;
    }
  }

  Future<void> _loadPeoplePreferences() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_peopleStorageKey);
    if (encoded == null || encoded.isEmpty) return;
    try {
      final decoded = jsonDecode(encoded) as List<dynamic>;
      _personPreferences
        ..clear()
        ..addEntries(
          decoded.whereType<Map<String, dynamic>>().map((value) {
            final preference = _PersonPreference.fromJson(value);
            return MapEntry(preference.id, preference);
          }),
        );
    } catch (_) {
      _personPreferences.clear();
    }
  }

  Future<void> _savePeoplePreferences() async {
    final preferences = await SharedPreferences.getInstance();
    final values = _personPreferences.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    await preferences.setString(
      _peopleStorageKey,
      jsonEncode(values.map((value) => value.toJson()).toList()),
    );
  }

  Future<void> _loadPlaceNames() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_placeStorageKey);
    if (encoded == null || encoded.isEmpty) return;
    try {
      final decoded = jsonDecode(encoded) as Map<String, dynamic>;
      _placeNameCache
        ..clear()
        ..addEntries(
          decoded.entries.map(
            (entry) => MapEntry(entry.key, entry.value as String?),
          ),
        );
    } catch (_) {
      _placeNameCache.clear();
    }
  }

  Future<void> _savePlaceNames() async {
    if (_placeNameCache.length > 400) {
      final keys = _placeNameCache.keys.toList();
      for (final key in keys.take(_placeNameCache.length - 400)) {
        _placeNameCache.remove(key);
      }
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_placeStorageKey, jsonEncode(_placeNameCache));
  }

  Future<void> _reconcileAndComposePeople() async {
    _clusterPreferenceIds.clear();
    final usedPreferenceIds = <String>{};
    for (final detected in _detectedPeopleCollections) {
      var preference = _personPreferences[detected.id];
      if (preference != null &&
          !preference.deleted &&
          usedPreferenceIds.contains(preference.id)) {
        preference = null;
      }
      if (preference == null) {
        _PersonPreference? best;
        var bestOverlap = 0.0;
        final detectedIds = detected.assetIds.toSet();
        for (final candidate in _personPreferences.values) {
          if (candidate.manual ||
              (!candidate.deleted &&
                  usedPreferenceIds.contains(candidate.id)) ||
              candidate.snapshotAssetIds.isEmpty) {
            continue;
          }
          final intersection = detectedIds
              .intersection(candidate.snapshotAssetIds)
              .length;
          final overlap =
              intersection /
              math.min(detectedIds.length, candidate.snapshotAssetIds.length);
          if (overlap > bestOverlap) {
            best = candidate;
            bestOverlap = overlap;
          }
        }
        final requiredOverlap = (best?.deleted ?? false) ? .35 : .55;
        if (bestOverlap >= requiredOverlap) preference = best;
      }
      if (preference == null) {
        var candidateId = detected.id;
        var suffix = 2;
        while (_personPreferences.containsKey(candidateId) ||
            usedPreferenceIds.contains(candidateId)) {
          candidateId = '${detected.id}-$suffix';
          suffix += 1;
        }
        preference = _PersonPreference(id: candidateId);
      }
      _personPreferences.putIfAbsent(preference.id, () => preference!);
      if (preference.deleted) {
        preference.snapshotAssetIds.addAll(detected.assetIds);
      } else {
        preference.snapshotAssetIds
          ..clear()
          ..addAll(detected.assetIds);
        usedPreferenceIds.add(preference.id);
      }
      _clusterPreferenceIds[detected.id] = preference.id;
    }
    _composePeople();
    await _savePeoplePreferences();
  }

  _PersonPreference _personRoot(String id) {
    var current = _personPreferences.putIfAbsent(
      id,
      () => _PersonPreference(id: id),
    );
    final visited = <String>{current.id};
    while (current.mergedIntoId != null) {
      final nextId = current.mergedIntoId!;
      if (!visited.add(nextId)) {
        current.mergedIntoId = null;
        break;
      }
      current = _personPreferences.putIfAbsent(
        nextId,
        () => _PersonPreference(id: nextId),
      );
    }
    return current;
  }

  void _composePeople() {
    final assetById = <String, AssetEntity>{
      for (final asset in photos) asset.id: asset,
    };
    final grouped = <String, List<PeopleCollection>>{};
    for (final detected in _detectedPeopleCollections) {
      final preferenceId = _clusterPreferenceIds[detected.id] ?? detected.id;
      final root = _personRoot(preferenceId);
      if (root.deleted) continue;
      grouped.putIfAbsent(root.id, () => <PeopleCollection>[]).add(detected);
    }
    for (final preference in _personPreferences.values.where(
      (value) =>
          value.manual && !value.deleted && value.includedAssetIds.isNotEmpty,
    )) {
      final existingIds = preference.includedAssetIds
          .where(assetById.containsKey)
          .toList(growable: false);
      if (existingIds.isEmpty) continue;
      final root = _personRoot(preference.id);
      grouped
          .putIfAbsent(root.id, () => <PeopleCollection>[])
          .add(
            PeopleCollection(
              id: preference.id,
              title: preference.customName?.trim().isNotEmpty ?? false
                  ? preference.customName!.trim()
                  : 'Nouvelle personne',
              subtitle: '${existingIds.length} photos séparées manuellement',
              assetIds: existingIds,
              coverAssetId: existingIds.first,
              confidence: 1,
              isNamed: preference.customName?.trim().isNotEmpty ?? false,
              sourceClusterIds: <String>[preference.id],
            ),
          );
    }
    final composed = <PeopleCollection>[];
    for (final entry in grouped.entries) {
      final root = _personRoot(entry.key);
      final sourcePreferenceIds = entry.value
          .map((person) => _clusterPreferenceIds[person.id] ?? person.id)
          .toSet();
      final excluded = <String>{...root.excludedAssetIds};
      for (final sourceId in sourcePreferenceIds) {
        excluded.addAll(
          _personPreferences[sourceId]?.excludedAssetIds ?? const <String>{},
        );
      }
      final assetIds =
          entry.value
              .expand((person) => person.assetIds)
              .where((id) => !excluded.contains(id))
              .toSet()
              .toList()
            ..sort((a, b) {
              final assetA = assetById[a];
              final assetB = assetById[b];
              if (assetA == null || assetB == null) return a.compareTo(b);
              return photoDate(assetB).compareTo(photoDate(assetA));
            });
      if (assetIds.isEmpty) continue;
      final primary = entry.value.reduce(
        (a, b) => a.assetIds.length >= b.assetIds.length ? a : b,
      );
      final rootName = root.customName?.trim();
      final inheritedName = sourcePreferenceIds
          .map((id) => _personPreferences[id]?.customName?.trim())
          .whereType<String>()
          .where((name) => name.isNotEmpty)
          .firstOrNull;
      final customName = rootName != null && rootName.isNotEmpty
          ? rootName
          : inheritedName;
      final cover = entry.value
          .map((person) => person.coverAssetId)
          .whereType<String>()
          .where(assetIds.contains)
          .firstOrNull;
      final coverBox =
          entry.value
              .where((person) => person.coverAssetId == cover)
              .map((person) => person.coverBox)
              .firstOrNull ??
          const <double>[];
      final confidence =
          entry.value.fold<double>(
            0,
            (sum, person) => sum + person.confidence * person.assetIds.length,
          ) /
          entry.value.fold<int>(
            0,
            (sum, person) => sum + person.assetIds.length,
          );
      composed.add(
        PeopleCollection(
          id: root.id,
          title: customName == null || customName.isEmpty
              ? primary.title
              : customName,
          subtitle: customName == null || customName.isEmpty
              ? '${assetIds.length} photos · à confirmer et personnaliser'
              : '${assetIds.length} photos avec $customName',
          assetIds: assetIds,
          coverAssetId: cover ?? assetIds.first,
          coverBox: coverBox,
          confidence: confidence,
          hidden: root.hidden,
          isNamed: customName != null && customName.isNotEmpty,
          sourceClusterIds: entry.value
              .map((person) => person.id)
              .toSet()
              .toList(),
        ),
      );
    }
    composed.sort((a, b) {
      if (a.isNamed != b.isNamed) return a.isNamed ? -1 : 1;
      final size = b.assetIds.length.compareTo(a.assetIds.length);
      return size != 0 ? size : a.title.compareTo(b.title);
    });
    peopleCollections
      ..clear()
      ..addAll(composed.where((person) => !person.hidden));
    hiddenPeopleCollections
      ..clear()
      ..addAll(composed.where((person) => person.hidden));
  }

  PeopleCollection? personById(String id) => <PeopleCollection>[
    ...peopleCollections,
    ...hiddenPeopleCollections,
  ].where((person) => person.id == id).firstOrNull;

  Future<void> renamePerson(String personId, String? name) async {
    final root = _personRoot(personId);
    final cleaned = name?.trim();
    root.customName = cleaned == null || cleaned.isEmpty ? null : cleaned;
    _composePeople();
    await _savePeoplePreferences();
    notifyListeners();
  }

  Future<void> setPersonHidden(String personId, bool hidden) async {
    _personRoot(personId).hidden = hidden;
    _composePeople();
    await _savePeoplePreferences();
    notifyListeners();
  }

  Future<void> deletePerson(String personId) async {
    final person = personById(personId);
    final root = _personRoot(personId);
    final members = _mergedPreferenceMembers(root.id);
    for (final preference in members) {
      preference.deleted = true;
      preference.hidden = false;
      preference.customName = null;
      preference.includedAssetIds.clear();
      if (person != null) {
        preference.snapshotAssetIds.addAll(person.assetIds);
      }
    }
    root.deleted = true;
    root.hidden = false;
    root.customName = null;
    if (person != null) root.snapshotAssetIds.addAll(person.assetIds);
    _composePeople();
    await _savePeoplePreferences();
    notifyListeners();
  }

  Future<void> mergePeople({
    required String sourceId,
    required String targetId,
  }) async {
    final source = _personRoot(sourceId);
    final target = _personRoot(targetId);
    if (source.id == target.id) return;
    source.mergedIntoId = target.id;
    _composePeople();
    await _savePeoplePreferences();
    notifyListeners();
  }

  Future<void> unmergePerson(String sourceId) async {
    final source = _personPreferences[sourceId];
    if (source == null || source.mergedIntoId == null) return;
    source.mergedIntoId = null;
    _composePeople();
    await _savePeoplePreferences();
    notifyListeners();
  }

  Future<void> unmergePeopleGroup(String personId) async {
    final rootId = _personRoot(personId).id;
    final members = _personPreferences.values
        .where(
          (preference) =>
              preference.mergedIntoId != null &&
              _personRoot(preference.id).id == rootId,
        )
        .toList(growable: false);
    if (members.isEmpty) return;
    for (final preference in members) {
      preference.mergedIntoId = null;
    }
    _composePeople();
    await _savePeoplePreferences();
    notifyListeners();
  }

  Future<void> excludePhotosFromPerson(
    String personId,
    Iterable<String> assetIds,
  ) async {
    final ids = assetIds.toSet();
    for (final preference in _mergedPreferenceMembers(personId)) {
      final knownIds = <String>{
        ...preference.snapshotAssetIds,
        ...preference.includedAssetIds,
      };
      preference.excludedAssetIds.addAll(ids.intersection(knownIds));
    }
    _personRoot(personId).excludedAssetIds.addAll(ids);
    _composePeople();
    await _savePeoplePreferences();
    notifyListeners();
  }

  Future<String?> separatePhotosAsPerson(
    String sourcePersonId,
    Iterable<String> assetIds,
  ) async {
    final validIds = assetIds
        .where((id) => photos.any((asset) => asset.id == id))
        .toSet();
    if (validIds.isEmpty) return null;
    for (final preference in _mergedPreferenceMembers(sourcePersonId)) {
      final knownIds = <String>{
        ...preference.snapshotAssetIds,
        ...preference.includedAssetIds,
      };
      preference.excludedAssetIds.addAll(validIds.intersection(knownIds));
    }
    _personRoot(sourcePersonId).excludedAssetIds.addAll(validIds);
    final id = 'manual-person-${DateTime.now().microsecondsSinceEpoch}';
    _personPreferences[id] = _PersonPreference(
      id: id,
      manual: true,
      snapshotAssetIds: <String>{...validIds},
      includedAssetIds: <String>{...validIds},
    );
    _composePeople();
    await _savePeoplePreferences();
    notifyListeners();
    return id;
  }

  Future<void> restorePhotosToPerson(
    String personId,
    Iterable<String> assetIds,
  ) async {
    final ids = assetIds.toSet();
    for (final preference in _mergedPreferenceMembers(personId)) {
      preference.excludedAssetIds.removeAll(ids);
    }
    _composePeople();
    await _savePeoplePreferences();
    notifyListeners();
  }

  List<_PersonPreference> _mergedPreferenceMembers(String personId) {
    final rootId = _personRoot(personId).id;
    return _personPreferences.values
        .where((preference) => _personRoot(preference.id).id == rootId)
        .toList(growable: false);
  }

  Future<void> reanalyzePeople() async {
    if (analyzingCollections) return;
    await _actionChannel.invokeMethod<bool>('clearPhotoInsights');
    _photoInsights.clear();
    _lastSmartFingerprint = null;
    await refreshSmartCollections(force: true);
  }

  Future<void> _loadLibrary() async {
    loadingLibrary = true;
    error = null;
    _page = 0;
    notifyListeners();

    try {
      final filter = FilterOptionGroup(
        imageOption: const FilterOption(needTitle: true),
        videoOption: const FilterOption(needTitle: true),
        orders: const <OrderOption>[
          OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      );
      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.common,
        hasAll: true,
        filterOption: filter,
      );

      allPhotosAlbum = paths.cast<AssetPathEntity?>().firstWhere(
        (path) => path?.isAll ?? false,
        orElse: () => paths.isEmpty ? null : paths.first,
      );
      photos.clear();
      albums.clear();
      _takenDateMilliseconds.clear();
      _effectivePhotoDates.clear();

      final previousFingerprint = _libraryFingerprint;
      final root = allPhotosAlbum;
      if (root != null) {
        totalPhotos = await root.assetCountAsync;
        final allAssets = await root.getAssetListRange(
          start: 0,
          end: totalPhotos,
          type: RequestType.common,
        );
        photos.addAll(allAssets);
        _libraryFingerprint = _fingerprintAssets(photos);
        await _loadTakenDateMetadata();
        _sortPhotos();
        hasMore = false;
      } else {
        totalPhotos = 0;
        hasMore = false;
        _libraryFingerprint = '';
      }
      if (analyzingCollections && previousFingerprint != _libraryFingerprint) {
        _cancelActiveSmartAnalysis(queueRefresh: true);
      }

      final folderPaths = paths.where((path) => !path.isAll).toList();
      final snapshots = await Future.wait(
        folderPaths.map((path) async {
          final results = await Future.wait<Object>([
            path.assetCountAsync,
            path.getAssetListPaged(page: 0, size: 4, type: RequestType.common),
          ]);
          return AlbumSnapshot(
            album: path,
            count: results[0] as int,
            covers: results[1] as List<AssetEntity>,
          );
        }),
      );
      snapshots.sort((a, b) {
        final coverA = a.covers.firstOrNull;
        final coverB = b.covers.firstOrNull;
        final dateA = coverA == null ? null : photoDate(coverA);
        final dateB = coverB == null ? null : photoDate(coverB);
        if (dateA == null && dateB == null) {
          return a.album.name.compareTo(b.album.name);
        }
        if (dateA == null) return 1;
        if (dateB == null) return -1;
        return dateB.compareTo(dateA);
      });
      albums.addAll(snapshots.where((album) => album.count > 0));
    } catch (exception) {
      error = exception;
    } finally {
      loadingLibrary = false;
      notifyListeners();
    }
  }

  String _fingerprintAssets(Iterable<AssetEntity> assets) {
    var hash = 0x811c9dc5;
    for (final asset in assets) {
      final value = '${asset.id}:${asset.modifiedDateSecond ?? 0};';
      for (final unit in value.codeUnits) {
        hash ^= unit;
        hash = (hash * 0x01000193) & 0x7fffffff;
      }
    }
    return '${photos.length}-${hash.toRadixString(36)}';
  }

  Future<void> _prepareAllThumbnails() async {
    if (photos.isEmpty || _disposed) return;
    if (_preparedThumbnailFingerprint == _libraryFingerprint) return;
    if (preparingThumbnails) {
      if (_activeThumbnailFingerprint != _libraryFingerprint) {
        _thumbnailRefreshQueued = true;
      }
      return;
    }
    preparingThumbnails = true;
    thumbnailProgress = 0;
    notifyListeners();
    try {
      do {
        _thumbnailRefreshQueued = false;
        var lastNotifiedProgress = 0.0;
        final snapshot = List<AssetEntity>.of(photos);
        final snapshotFingerprint = _libraryFingerprint;
        _activeThumbnailFingerprint = snapshotFingerprint;
        final completed = await LumeThumbnailCache.preload(
          snapshot,
          onProgress: (progress) {
            if (_disposed) return;
            thumbnailProgress = progress;
            if (progress == 1 || progress - lastNotifiedProgress >= .015) {
              lastNotifiedProgress = progress;
              notifyListeners();
            }
          },
        );
        if (!completed) break;
        if (snapshotFingerprint == _libraryFingerprint) {
          _preparedThumbnailFingerprint = snapshotFingerprint;
        } else {
          _thumbnailRefreshQueued = true;
        }
      } while (_thumbnailRefreshQueued && !_disposed);
    } catch (_) {
      // Une miniature corrompue ou un cache nettoyé par Android ne doit jamais
      // empêcher Lume de s'ouvrir ni les autres photos de se préparer.
    } finally {
      thumbnailProgress = 1;
      preparingThumbnails = false;
      _activeThumbnailFingerprint = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> loadMore() async {
    final root = allPhotosAlbum;
    if (root == null || !hasMore || loadingMore || loadingLibrary) return;
    loadingMore = true;
    notifyListeners();
    try {
      _page += 1;
      final next = await root.getAssetListPaged(
        page: _page,
        size: pageSize,
        type: RequestType.common,
      );
      next.sort((a, b) {
        final byDate = b.createDateTime.compareTo(a.createDateTime);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
      final knownIds = photos.map((photo) => photo.id).toSet();
      photos.addAll(next.where((photo) => knownIds.add(photo.id)));
      hasMore = photos.length < totalPhotos && next.isNotEmpty;
    } catch (exception) {
      _page -= 1;
      error = exception;
    } finally {
      loadingMore = false;
      notifyListeners();
    }
  }

  void _sortPhotos() {
    photos.sort((a, b) {
      final byDate = photoDate(b).compareTo(photoDate(a));
      return byDate != 0 ? byDate : b.id.compareTo(a.id);
    });
  }

  Future<void> _loadTakenDateMetadata() async {
    try {
      final raw = await _actionChannel.invokeMethod<Map<Object?, Object?>>(
        'getImageTakenDates',
      );
      if (raw == null) return;
      for (final entry in raw.entries) {
        final value = entry.value;
        if (value is num) {
          _takenDateMilliseconds['${entry.key}'] = value.toInt();
        }
      }
    } on PlatformException {
      // Filename dates remain available as a safe fallback.
    }
  }

  Future<void> loadAll() async {
    if (loadingAll || loadingLibrary) return;
    loadingAll = true;
    notifyListeners();
    try {
      while (hasMore) {
        final previousLength = photos.length;
        await loadMore();
        if (photos.length == previousLength) break;
      }
    } finally {
      loadingAll = false;
      notifyListeners();
    }
  }

  Future<void> _loadCustomGalleries() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_galleryStorageKey);
    if (encoded == null || encoded.isEmpty) return;
    try {
      final decoded = jsonDecode(encoded) as List<dynamic>;
      customGalleries
        ..clear()
        ..addAll(
          decoded.whereType<Map<String, dynamic>>().map(CustomGallery.fromJson),
        );
    } catch (_) {
      customGalleries.clear();
    }
  }

  Future<void> _saveCustomGalleries() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _galleryStorageKey,
      jsonEncode(customGalleries.map((gallery) => gallery.toJson()).toList()),
    );
  }

  Future<CustomGallery> createCustomGallery(
    String name, {
    Iterable<String> assetIds = const <String>[],
  }) async {
    final now = DateTime.now();
    final gallery = CustomGallery(
      id: 'gallery-${now.microsecondsSinceEpoch}',
      name: name.trim().isEmpty ? 'Nouvelle galerie' : name.trim(),
      assetIds: assetIds.toSet().toList(growable: false),
      createdAt: now,
      updatedAt: now,
      accentValue: 0xFFB8FF5A,
    );
    customGalleries.insert(0, gallery);
    await _saveCustomGalleries();
    notifyListeners();
    return gallery;
  }

  Future<void> renameCustomGallery(String id, String name) async {
    final index = customGalleries.indexWhere((gallery) => gallery.id == id);
    if (index < 0 || name.trim().isEmpty) return;
    customGalleries[index] = customGalleries[index].copyWith(name: name.trim());
    await _saveCustomGalleries();
    notifyListeners();
  }

  Future<void> customizeCustomGallery(
    String id, {
    required String name,
    required String description,
    DateTime? eventDate,
    String? coverAssetId,
    required int accentValue,
  }) async {
    final index = customGalleries.indexWhere((gallery) => gallery.id == id);
    if (index < 0 || name.trim().isEmpty) return;
    customGalleries[index] = customGalleries[index].copyWith(
      name: name.trim(),
      description: description.trim(),
      eventDate: eventDate,
      clearEventDate: eventDate == null,
      coverAssetId: coverAssetId,
      clearCover: coverAssetId == null,
      accentValue: accentValue,
    );
    await _saveCustomGalleries();
    notifyListeners();
  }

  Future<void> deleteCustomGallery(String id) async {
    customGalleries.removeWhere((gallery) => gallery.id == id);
    await _saveCustomGalleries();
    notifyListeners();
  }

  Future<void> addPhotosToCustomGallery(String id, Iterable<String> ids) async {
    final index = customGalleries.indexWhere((gallery) => gallery.id == id);
    if (index < 0) return;
    final merged = <String>{
      ...ids,
      ...customGalleries[index].assetIds,
    }.toList();
    customGalleries[index] = customGalleries[index].copyWith(assetIds: merged);
    await _saveCustomGalleries();
    notifyListeners();
  }

  Future<void> addSelectionToCustomGallery(String id) async {
    await addPhotosToCustomGallery(id, selectedPhotoIds);
    clearSelection();
  }

  Future<void> removePhotosFromCustomGallery(
    String id,
    Iterable<String> ids,
  ) async {
    final index = customGalleries.indexWhere((gallery) => gallery.id == id);
    if (index < 0) return;
    final removedIds = ids.toSet();
    final remaining = customGalleries[index].assetIds
        .where((assetId) => !removedIds.contains(assetId))
        .toList(growable: false);
    customGalleries[index] = customGalleries[index].copyWith(
      assetIds: remaining,
    );
    await _saveCustomGalleries();
    notifyListeners();
  }

  CustomGallery? customGalleryById(String id) => customGalleries
      .cast<CustomGallery?>()
      .firstWhere((gallery) => gallery?.id == id, orElse: () => null);

  Future<List<AssetEntity>> resolveCustomGalleryPhotos(
    CustomGallery gallery, {
    int? limit,
  }) async {
    final orderedIds = <String>[
      if (gallery.coverAssetId != null) gallery.coverAssetId!,
      ...gallery.assetIds.where((id) => id != gallery.coverAssetId),
    ];
    final ids = limit == null ? orderedIds : orderedIds.take(limit);
    final resolved = await Future.wait(ids.map(AssetEntity.fromId));
    final assets = resolved.whereType<AssetEntity>().toList();
    assets.sort((a, b) {
      if (a.id == gallery.coverAssetId) return -1;
      if (b.id == gallery.coverAssetId) return 1;
      return photoDate(b).compareTo(photoDate(a));
    });
    return assets;
  }

  Future<List<AssetEntity>> loadDeviceAlbum(AssetPathEntity album) async {
    final count = await album.assetCountAsync;
    final assets = await album.getAssetListRange(
      start: 0,
      end: count,
      type: RequestType.common,
    );
    assets.sort((a, b) => photoDate(b).compareTo(photoDate(a)));
    return assets;
  }

  Future<bool> moveSelectionToDeviceFolder(String targetPath) async {
    if (_selectedEntities.isEmpty) return false;
    var moved = false;
    if (Platform.isIOS) {
      final name = _cleanFolderName(
        _cleanDevicePath(targetPath).split('/').last,
      );
      if (name.isEmpty) return false;
      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.common,
        hasAll: false,
      );
      var album = paths.cast<AssetPathEntity?>().firstWhere(
        (path) => path?.name == name,
        orElse: () => null,
      );
      album ??= await PhotoManager.editor.darwin.createAlbum(name);
      if (album == null) return false;
      for (final asset in _selectedEntities.values) {
        await PhotoManager.editor.copyAssetToPath(
          asset: asset,
          pathEntity: album,
        );
      }
      moved = true;
    } else if (Platform.isAndroid) {
      moved = await PhotoManager.editor.android.moveAssetsToPath(
        entities: _selectedEntities.values.toList(growable: false),
        targetPath: _cleanDevicePath(targetPath),
      );
    }
    if (moved) {
      clearSelection();
      await refresh();
    }
    return moved;
  }

  Future<bool> renameDeviceAlbum(AssetPathEntity album, String newName) async {
    final name = _cleanFolderName(newName);
    if (name.isEmpty) return false;
    final assets = await loadDeviceAlbum(album);
    if (Platform.isIOS) {
      final target = await PhotoManager.editor.darwin.createAlbum(name);
      if (target == null) return false;
      for (final asset in assets) {
        await PhotoManager.editor.copyAssetToPath(
          asset: asset,
          pathEntity: target,
        );
      }
      final moved = await PhotoManager.editor.darwin.deletePath(album);
      if (moved) await refresh();
      return moved;
    }
    if (!Platform.isAndroid || assets.isEmpty) return false;
    final currentPath = _cleanDevicePath(
      await album.relativePathAsync ?? 'Pictures/${album.name}',
    );
    final segments = currentPath.split('/');
    if (segments.isNotEmpty) segments.removeLast();
    final targetPath = <String>[...segments, name].join('/');
    final moved = await PhotoManager.editor.android.moveAssetsToPath(
      entities: assets,
      targetPath: targetPath,
    );
    if (moved) await refresh();
    return moved;
  }

  Future<int> deleteDeviceAlbum(AssetPathEntity album) async {
    final assets = await loadDeviceAlbum(album);
    if (Platform.isIOS) {
      final deleted = await PhotoManager.editor.darwin.deletePath(album);
      if (deleted) await refresh();
      return deleted ? assets.length : 0;
    }
    if (!Platform.isAndroid || assets.isEmpty) return 0;
    final deleted = await PhotoManager.editor.deleteWithIds(
      assets.map((asset) => asset.id).toList(growable: false),
    );
    if (deleted.isNotEmpty) await refresh();
    return deleted.length;
  }

  String suggestedDevicePath(String name) => Platform.isIOS
      ? _cleanFolderName(name)
      : 'Pictures/Lume/${_cleanFolderName(name)}';

  String _cleanFolderName(String value) => value
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '-')
      .replaceAll(RegExp(r'\s+'), ' ');

  String _cleanDevicePath(String value) => value
      .replaceAll('\\', '/')
      .replaceAll(RegExp(r'/+'), '/')
      .replaceAll(RegExp(r'^/+|/+$'), '');

  Future<void> _loadPrivatePhotos() async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_privateStorageKey);
    if (encoded == null || encoded.isEmpty) return;
    try {
      final decoded = jsonDecode(encoded) as List<dynamic>;
      privatePhotos
        ..clear()
        ..addAll(
          decoded
              .whereType<Map<String, dynamic>>()
              .map(PrivatePhoto.fromJson)
              .where((photo) => File(photo.path).existsSync()),
        );
      privatePhotos.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (_) {
      privatePhotos.clear();
    }
  }

  Future<void> _savePrivatePhotos() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _privateStorageKey,
      jsonEncode(privatePhotos.map((photo) => photo.toJson()).toList()),
    );
  }

  Future<int> importSelectionToPrivate() async {
    if (selectedPhotoIds.isEmpty) return 0;
    final imageIds = _selectedEntities.values
        .where((asset) => asset.type == AssetType.image)
        .map((asset) => asset.id)
        .toList(growable: false);
    if (imageIds.isEmpty) return 0;
    final imported =
        await _actionChannel.invokeMethod<List<dynamic>>(
          'importPrivateImages',
          <String, Object>{'ids': imageIds},
        ) ??
        const <dynamic>[];
    final photos = imported
        .whereType<Map<Object?, Object?>>()
        .map(PrivatePhoto.fromNative)
        .toList();
    if (photos.isNotEmpty) {
      privatePhotos.insertAll(0, photos);
      await _savePrivatePhotos();
      selectedPhotoIds.removeAll(imageIds);
      for (final id in imageIds) {
        _selectedEntities.remove(id);
      }
      await refresh();
      notifyListeners();
    }
    return photos.length;
  }

  Future<bool> restorePrivatePhoto(PrivatePhoto photo) async {
    final restored =
        await _actionChannel
            .invokeMethod<bool>('restorePrivateImage', <String, Object>{
              'path': photo.path,
              'name': photo.name,
              'timestamp': photo.createdAt.millisecondsSinceEpoch,
            }) ??
        false;
    if (restored) {
      await deletePrivatePhoto(photo);
      await refresh();
    }
    return restored;
  }

  Future<void> deletePrivatePhoto(PrivatePhoto photo) async {
    final file = File(photo.path);
    if (await file.exists()) await file.delete();
    privatePhotos.removeWhere((item) => item.id == photo.id);
    await _savePrivatePhotos();
    notifyListeners();
  }

  Future<void> _loadSecurity() async {
    final preferences = await SharedPreferences.getInstance();
    _pinHash = preferences.getString(_pinHashKey);
    _pinSalt = preferences.getString(_pinSaltKey);
    hasPin = _pinHash != null && _pinSalt != null;
    _privatePinHash = preferences.getString(_privatePinHashKey);
    _privatePinSalt = preferences.getString(_privatePinSaltKey);
    hasPrivatePin = _privatePinHash != null && _privatePinSalt != null;
    _manualDateIds
      ..clear()
      ..addAll(
        preferences.getStringList(_manualDateIdsKey) ?? const <String>[],
      );
    _manualDateOverrides.clear();
    final encodedOverrides = preferences.getString(_manualDateOverridesKey);
    if (encodedOverrides != null && encodedOverrides.isNotEmpty) {
      try {
        final decoded = jsonDecode(encodedOverrides) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final value = entry.value;
          if (value is num && value.toInt() > 0) {
            _manualDateOverrides[entry.key] = value.toInt();
          }
        }
      } catch (_) {
        _manualDateOverrides.clear();
      }
    }
    unlocked = false;
    privateUnlocked = false;
  }

  Future<void> _saveManualDatePreferences() async {
    final preferences = await SharedPreferences.getInstance();
    await Future.wait(<Future<bool>>[
      preferences.setStringList(
        _manualDateIdsKey,
        _manualDateIds.toList(growable: false),
      ),
      preferences.setString(
        _manualDateOverridesKey,
        jsonEncode(_manualDateOverrides),
      ),
    ]);
  }

  Future<void> setPin(String pin) async {
    final saltBytes = List<int>.generate(
      24,
      (_) => math.Random.secure().nextInt(256),
    );
    final salt = base64UrlEncode(saltBytes);
    final hash = _hashPin(pin, salt);
    final preferences = await SharedPreferences.getInstance();
    await Future.wait(<Future<bool>>[
      preferences.setString(_pinSaltKey, salt),
      preferences.setString(_pinHashKey, hash),
    ]);
    _pinSalt = salt;
    _pinHash = hash;
    hasPin = true;
    unlocked = true;
    notifyListeners();
    _scheduleSmartAnalysis(force: true);
  }

  bool unlockWithPin(String pin) {
    final salt = _pinSalt;
    final expected = _pinHash;
    if (salt == null || expected == null || _hashPin(pin, salt) != expected) {
      return false;
    }
    unlocked = true;
    notifyListeners();
    _scheduleSmartAnalysis();
    return true;
  }

  Future<bool> setPrivatePin(String pin) async {
    if (unlockMatchesMainPin(pin)) return false;
    final saltBytes = List<int>.generate(
      24,
      (_) => math.Random.secure().nextInt(256),
    );
    final salt = base64UrlEncode(saltBytes);
    final hash = _hashPrivatePin(pin, salt);
    final preferences = await SharedPreferences.getInstance();
    await Future.wait(<Future<bool>>[
      preferences.setString(_privatePinSaltKey, salt),
      preferences.setString(_privatePinHashKey, hash),
    ]);
    _privatePinSalt = salt;
    _privatePinHash = hash;
    hasPrivatePin = true;
    privateUnlocked = true;
    notifyListeners();
    return true;
  }

  bool unlockPrivateWithPin(String pin) {
    final salt = _privatePinSalt;
    final expected = _privatePinHash;
    if (salt == null ||
        expected == null ||
        _hashPrivatePin(pin, salt) != expected) {
      return false;
    }
    privateUnlocked = true;
    notifyListeners();
    return true;
  }

  bool unlockMatchesMainPin(String pin) {
    final salt = _pinSalt;
    final expected = _pinHash;
    return salt != null && expected != null && _hashPin(pin, salt) == expected;
  }

  void lockPrivate() {
    if (_disposed) return;
    privateLockEpoch += 1;
    privateUnlocked = false;
    notifyListeners();
  }

  void lock() {
    if (_disposed) return;
    mainLockEpoch += 1;
    privateLockEpoch += 1;
    unlocked = false;
    privateUnlocked = false;
    clearSelection();
    notifyListeners();
  }

  String _hashPin(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin:lume')).toString();

  String _hashPrivatePin(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin:lume-private')).toString();

  Future<int> changeSelectionYear(int year) async {
    final updates = _selectedEntities.values
        .map((photo) {
          final original = photoDate(photo);
          final maxDay = DateTime(year, original.month + 1, 0).day;
          final changed = DateTime(
            year,
            original.month,
            math.min(original.day, maxDay),
            original.hour,
            original.minute,
            original.second,
            original.millisecond,
          );
          return <String, Object>{
            'id': photo.id,
            'isVideo': photo.type == AssetType.video,
            'timestamp': changed.millisecondsSinceEpoch,
          };
        })
        .toList(growable: false);
    return _applyDateUpdates(updates);
  }

  Future<int> moveSelectionToDate(DateTime targetDate) async {
    if (_selectedEntities.isEmpty) return 0;
    final ordered = _selectedEntities.values.toList()
      ..sort((a, b) => photoDate(a).compareTo(photoDate(b)));
    final first = photoDate(ordered.first);
    final sourceAnchor = DateTime(first.year, first.month, first.day);
    final targetAnchor = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final updates = ordered
        .map((photo) {
          final changed = targetAnchor.add(
            photoDate(photo).difference(sourceAnchor),
          );
          return <String, Object>{
            'id': photo.id,
            'isVideo': photo.type == AssetType.video,
            'timestamp': changed.millisecondsSinceEpoch,
          };
        })
        .toList(growable: false);
    return _applyDateUpdates(updates);
  }

  Future<int> _applyDateUpdates(List<Map<String, Object>> updates) async {
    if (updates.isEmpty) return 0;
    final changedIds = <String>{};
    if (Platform.isIOS) {
      for (final update in updates) {
        final id = '${update['id']}';
        final entity = _selectedEntities[id] ?? await AssetEntity.fromId(id);
        if (entity == null) continue;
        try {
          await PhotoManager.editor.darwin.updateCreationDate(
            entity: entity,
            creationDate: DateTime.fromMillisecondsSinceEpoch(
              (update['timestamp'] as num).toInt(),
            ),
          );
          changedIds.add(id);
        } catch (_) {
          // iOS peut refuser un média partagé ou synchronisé qui n’est plus
          // disponible localement ; les autres éléments restent modifiables.
        }
      }
    } else {
      final changedRaw = await _actionChannel.invokeMethod<List<Object?>>(
        'updateImageDates',
        <String, Object>{'updates': updates},
      );
      changedIds.addAll(
        changedRaw?.map((value) => '$value').where((id) => id.isNotEmpty) ??
            const <String>[],
      );
    }
    if (changedIds.isNotEmpty) {
      final timestamps = <String, int>{
        for (final update in updates)
          if (changedIds.contains('${update['id']}'))
            '${update['id']}': (update['timestamp'] as num).toInt(),
      };
      _manualDateIds.removeAll(changedIds);
      _manualDateOverrides.addAll(timestamps);
      await _saveManualDatePreferences();
      clearSelection();
      await refresh();
    }
    return changedIds.length;
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelActiveSmartAnalysis(queueRefresh: false);
    _changeDebounce?.cancel();
    _dailyHomeTimer?.cancel();
    PhotoManager.removeChangeCallback(_changeCallback);
    unawaited(_stopChangeNotificationsSafely());
    super.dispose();
  }

  Future<void> _stopChangeNotificationsSafely() async {
    try {
      await PhotoManager.stopChangeNotify();
    } catch (_) {
      // The plugin can already be detached while Android is closing the app.
    }
  }
}
