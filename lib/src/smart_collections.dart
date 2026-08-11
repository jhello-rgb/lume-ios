import 'dart:math' as math;

import 'package:photo_manager/photo_manager.dart';

import 'gallery_format.dart';

typedef AssetDateResolver = DateTime Function(AssetEntity asset);
typedef PlaceNameResolver =
    Future<String?> Function(double latitude, double longitude);

enum SmartMemoryKind { place, weekend, trip, nostalgia }

class FaceObservation {
  const FaceObservation({
    required this.embedding,
    this.quality = .5,
    this.confidence = 0,
    this.box = const <double>[],
  });

  final List<int> embedding;
  final double quality;
  final double confidence;
  final List<double> box;

  factory FaceObservation.fromNative(Map<Object?, Object?> value) {
    final embedding =
        (value['embedding'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<num>()
            .map((component) => component.toInt())
            .toList(growable: false);
    final box = (value['box'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<num>()
        .map((component) => component.toDouble())
        .toList(growable: false);
    return FaceObservation(
      embedding: embedding,
      quality: ((value['quality'] as num?)?.toDouble() ?? .5).clamp(0, 1),
      confidence: ((value['confidence'] as num?)?.toDouble() ?? 0).clamp(0, 1),
      box: box.length == 4 ? box : const <double>[],
    );
  }

  bool get isValid =>
      embedding.length == 128 &&
      embedding.every((component) => component >= -127 && component <= 127);
}

class PhotoInsight {
  const PhotoInsight({
    required this.assetId,
    required this.faces,
    this.latitude,
    this.longitude,
    this.sharpness = .5,
    this.brightness = .5,
    this.contrast = .5,
    this.saturation = .5,
    this.perceptualHash,
    this.visionAvailable = true,
    this.cameraCaptured = false,
    this.analysisVersion = 4,
  });

  final String assetId;
  final double? latitude;
  final double? longitude;
  final List<FaceObservation> faces;
  final double sharpness;
  final double brightness;
  final double contrast;
  final double saturation;
  final String? perceptualHash;
  final bool visionAvailable;
  final bool cameraCaptured;
  final int analysisVersion;

  int get faceCount => faces.length;
  bool get hasLocation =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite &&
      latitude! >= -90 &&
      latitude! <= 90 &&
      longitude! >= -180 &&
      longitude! <= 180;
  double get bestFaceQuality =>
      faces.fold<double>(0, (best, face) => math.max(best, face.quality));

  factory PhotoInsight.fromNative(Map<Object?, Object?> value) {
    final rawHash = value['perceptualHash']?.toString().toLowerCase();
    final validHash =
        rawHash != null && RegExp(r'^[0-9a-f]{16}$').hasMatch(rawHash)
        ? rawHash
        : null;
    final faces = (value['faces'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<Object?, Object?>>()
        .map(FaceObservation.fromNative)
        .where((face) => face.isValid)
        .toList(growable: false);
    return PhotoInsight(
      assetId: '${value['id']}',
      latitude: (value['latitude'] as num?)?.toDouble(),
      longitude: (value['longitude'] as num?)?.toDouble(),
      faces: faces,
      sharpness: ((value['sharpness'] as num?)?.toDouble() ?? .5).clamp(0, 1),
      brightness: ((value['brightness'] as num?)?.toDouble() ?? .5).clamp(0, 1),
      contrast: ((value['contrast'] as num?)?.toDouble() ?? .5).clamp(0, 1),
      saturation: ((value['saturation'] as num?)?.toDouble() ?? .5).clamp(0, 1),
      perceptualHash: validHash,
      visionAvailable: value['visionAvailable'] as bool? ?? true,
      cameraCaptured: value['cameraCaptured'] as bool? ?? false,
      analysisVersion: (value['analysisVersion'] as num?)?.toInt() ?? 4,
    );
  }
}

class DailyMoment {
  const DailyMoment({
    required this.date,
    required this.assetIds,
    this.highlightAssetIds = const <String>[],
    this.relevance = 0,
  });

  final DateTime date;
  final List<String> assetIds;
  final List<String> highlightAssetIds;
  final double relevance;
}

class SmartMemory {
  const SmartMemory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.assetIds,
    required this.date,
    required this.kind,
    this.highlightAssetIds = const <String>[],
    this.relevance = 0,
    this.latitude,
    this.longitude,
  });

  final String id;
  final String title;
  final String subtitle;
  final List<String> assetIds;
  final List<String> highlightAssetIds;
  final DateTime date;
  final SmartMemoryKind kind;
  final double relevance;
  final double? latitude;
  final double? longitude;

  String? get coverAssetId =>
      highlightAssetIds.firstOrNull ?? assetIds.firstOrNull;

  SmartMemory withPlaceName(String place) {
    final resolvedTitle = switch (kind) {
      SmartMemoryKind.place => 'Une journée à $place',
      SmartMemoryKind.weekend => 'Week-end à $place',
      SmartMemoryKind.trip => 'Séjour à $place',
      SmartMemoryKind.nostalgia => title,
    };
    return SmartMemory(
      id: id,
      title: resolvedTitle,
      subtitle: subtitle,
      assetIds: assetIds,
      highlightAssetIds: highlightAssetIds,
      date: date,
      kind: kind,
      relevance: relevance,
      latitude: latitude,
      longitude: longitude,
    );
  }
}

class PeopleCollection {
  const PeopleCollection({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.assetIds,
    this.coverAssetId,
    this.coverBox = const <double>[],
    this.confidence = 0,
    this.hidden = false,
    this.isNamed = false,
    this.sourceClusterIds = const <String>[],
  });

  final String id;
  final String title;
  final String subtitle;
  final List<String> assetIds;
  final String? coverAssetId;
  final List<double> coverBox;
  final double confidence;
  final bool hidden;
  final bool isNamed;
  final List<String> sourceClusterIds;
}

class SmartCollectionBundle {
  const SmartCollectionBundle({
    required this.dailyMoments,
    required this.memories,
    required this.people,
    this.reviveToday,
  });

  final List<DailyMoment> dailyMoments;
  final List<SmartMemory> memories;
  final List<PeopleCollection> people;
  final DailyMoment? reviveToday;
}

class SmartCollectionsEngine {
  const SmartCollectionsEngine._();

  static List<_PhotoEvent> _segmentEvents(
    Iterable<AssetEntity> assets,
    AssetDateResolver dateOf,
    Map<String, PhotoInsight> insights,
  ) {
    final entries =
        assets
            .where(
              (asset) =>
                  asset.type == AssetType.image &&
                  !looksLikeUtilityMedia(asset),
            )
            .map(
              (asset) => _AssetEntry(asset, dateOf(asset), insights[asset.id]),
            )
            .toList()
          ..sort((a, b) {
            final date = a.date.compareTo(b.date);
            return date != 0 ? date : a.asset.id.compareTo(b.asset.id);
          });
    final events = <_PhotoEvent>[];
    for (final entry in entries) {
      _PhotoEvent? match;
      var bestPriority = -1;
      for (final event in events.reversed.take(6)) {
        if (galleryDay(event.start) != galleryDay(entry.date)) break;
        if (_belongsToEvent(event, entry)) {
          final priority = _eventContextPriority(event, entry);
          if (priority <= bestPriority) continue;
          match = event;
          bestPriority = priority;
        }
      }
      if (match == null) {
        events.add(_PhotoEvent(entry));
      } else {
        match.add(entry);
      }
    }
    return events;
  }

  static int _eventContextPriority(_PhotoEvent event, _AssetEntry candidate) {
    var priority = math.min(event.entries.length, 5);
    final center = event.locationCenter;
    final insight = candidate.insight;
    if (center != null && (insight?.hasLocation ?? false)) {
      final distance = _distanceKm(
        center.latitude,
        center.longitude,
        insight!.latitude!,
        insight.longitude!,
      );
      if (distance <= 5) {
        priority += 6;
      } else if (distance <= 15) {
        priority += 3;
      }
    }
    priority += _sharedFaceCount(event.recentEntries, candidate) * 4;
    final hash = insight?.perceptualHash;
    final closeHash = event.recentEntries.any((entry) {
      final distance = _hashDistance(entry.insight?.perceptualHash, hash);
      return distance != null && distance <= 10;
    });
    if (closeHash) priority += 2;
    return priority;
  }

  static bool _belongsToEvent(_PhotoEvent event, _AssetEntry candidate) {
    if (galleryDay(candidate.date) != galleryDay(event.start)) return false;
    final gap = candidate.date.difference(event.end);
    if (gap.isNegative || gap > const Duration(hours: 4)) return false;

    var score = switch (gap.inMinutes) {
      <= 3 => 5,
      <= 15 => 4,
      <= 45 => 2,
      <= 90 => 1,
      <= 180 => 1,
      _ => 0,
    };
    final center = event.locationCenter;
    final candidateInsight = candidate.insight;
    double? distance;
    if (center != null && (candidateInsight?.hasLocation ?? false)) {
      distance = _distanceKm(
        center.latitude,
        center.longitude,
        candidateInsight!.latitude!,
        candidateInsight.longitude!,
      );
      if (distance > 80) return false;
      if (distance > 25 && gap > const Duration(minutes: 15)) return false;
      score += switch (distance) {
        <= .75 => 4,
        <= 5 => 3,
        <= 15 => 1,
        > 25 => -5,
        _ => 0,
      };
    }

    final sharedFaces = _sharedFaceCount(event.recentEntries, candidate);
    if (sharedFaces >= 2) {
      score += 4;
    } else if (sharedFaces == 1) {
      score += 3;
    }
    final hash = candidateInsight?.perceptualHash;
    final bestHashDistance = event.recentEntries
        .map((entry) => _hashDistance(entry.insight?.perceptualHash, hash))
        .whereType<int>()
        .fold<int?>(
          null,
          (best, value) => best == null ? value : math.min(best, value),
        );
    if (bestHashDistance != null && bestHashDistance <= 4) {
      score += 4;
    } else if (bestHashDistance != null && bestHashDistance <= 10) {
      score += 2;
    }
    if (_looksExternallyImported(candidate.asset) &&
        _cameraOriginScore(candidate.asset, candidateInsight) < .55 &&
        !(candidateInsight?.hasLocation ?? false) &&
        sharedFaces == 0 &&
        (bestHashDistance == null || bestHashDistance > 10) &&
        gap > const Duration(minutes: 3)) {
      return false;
    }
    if (gap > const Duration(minutes: 90) &&
        sharedFaces == 0 &&
        (bestHashDistance == null || bestHashDistance > 10)) {
      return false;
    }
    return score >= 4;
  }

  static int _sharedFaceCount(
    Iterable<_AssetEntry> context,
    _AssetEntry candidate,
  ) {
    final candidateFaces =
        candidate.insight?.faces
            .where((face) => face.isValid && face.quality >= .23)
            .toList(growable: false) ??
        const <FaceObservation>[];
    if (candidateFaces.isEmpty) return 0;
    final contextFaces = context
        .expand((entry) => entry.insight?.faces ?? const <FaceObservation>[])
        .where((face) => face.isValid && face.quality >= .23)
        .toList(growable: false);
    var matches = 0;
    for (final candidateFace in candidateFaces) {
      if (contextFaces.any((face) => _faceCosine(face, candidateFace) >= .45)) {
        matches += 1;
      }
    }
    return matches;
  }

  static double _faceCosine(FaceObservation a, FaceObservation b) {
    if (!a.isValid || !b.isValid) return -1;
    var dot = 0.0;
    var lengthA = 0.0;
    var lengthB = 0.0;
    for (var index = 0; index < a.embedding.length; index++) {
      final left = a.embedding[index].toDouble();
      final right = b.embedding[index].toDouble();
      dot += left * right;
      lengthA += left * left;
      lengthB += right * right;
    }
    if (lengthA == 0 || lengthB == 0) return -1;
    return dot / math.sqrt(lengthA * lengthB);
  }

  static bool _eventsShareFace(_PhotoEvent a, _PhotoEvent b) =>
      b.entries.any((entry) => _sharedFaceCount(a.recentEntries, entry) > 0);

  static List<DailyMoment> buildDailyMoments(
    List<AssetEntity> assets,
    AssetDateResolver dateOf, {
    Map<String, PhotoInsight> insights = const <String, PhotoInsight>{},
    DateTime? now,
  }) {
    final referenceDay = galleryDay(now ?? DateTime.now());
    final groups = <DateTime, List<AssetEntity>>{};
    for (final asset in assets) {
      if (asset.type != AssetType.image || looksLikeUtilityMedia(asset)) {
        continue;
      }
      groups
          .putIfAbsent(galleryDay(dateOf(asset)), () => <AssetEntity>[])
          .add(asset);
    }
    final candidates = <_DailyMomentCandidate>[];
    for (final entry in groups.entries) {
      // Une journee en cours est incomplete et donne souvent des suggestions
      // etranges (captures ou documents tout juste recus).
      if (!entry.key.isBefore(referenceDay) || entry.value.length < 3) continue;
      final events = _segmentEvents(entry.value, dateOf, insights);
      _DailyMomentCandidate? best;
      for (final event in events) {
        final representatives = _sceneRepresentatives(
          event.assets.where(
            (asset) => _isMemoryWorthyAsset(asset, insights[asset.id]),
          ),
          dateOf,
          insights,
        );
        final score = _momentScore(event, representatives, insights);
        if (score == null || (best != null && score <= best.score)) continue;

        final highlights = _chooseHighlights(representatives, dateOf, insights);
        final highlightIds = highlights.map((asset) => asset.id).toList();
        final remaining = event.assets
            .where((asset) => _isMemoryWorthyAsset(asset, insights[asset.id]))
            .map((asset) => asset.id)
            .where((id) => !highlightIds.contains(id));
        best = _DailyMomentCandidate(
          moment: DailyMoment(
            date: entry.key,
            // Les trois meilleures servent de couverture. La collection garde
            // ensuite toutes les photos pertinentes de cette meme journee.
            assetIds: <String>[...highlightIds, ...remaining],
            highlightAssetIds: highlightIds,
            relevance: score,
          ),
          score: score,
        );
      }
      if (best != null) candidates.add(best);
    }

    candidates.sort((a, b) {
      final score = b.score.compareTo(a.score);
      return score != 0 ? score : b.moment.date.compareTo(a.moment.date);
    });
    if (candidates.length <= 3) {
      return candidates.map((candidate) => candidate.moment).toList();
    }

    // On ne montre que trois belles journees a la fois. Le bloc avance de
    // trois chaque jour civil afin que demain ne repropose pas les memes
    // souvenirs, tant que la bibliotheque offre au moins six bons choix.
    final pool = candidates.take(36).toList(growable: false);
    // Avec seulement quatre ou cinq bonnes journees, deux cartes permettent
    // encore d'avoir un lot entierement different le lendemain.
    final visibleCount = pool.length >= 6 ? 3 : 2;
    final civilDay =
        DateTime.utc(
          referenceDay.year,
          referenceDay.month,
          referenceDay.day,
        ).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    final offset = (civilDay * visibleCount) % pool.length;
    return List<DailyMoment>.generate(
      visibleCount,
      (index) => pool[(offset + index) % pool.length].moment,
      growable: false,
    );
  }

  static double? _momentScore(
    _PhotoEvent event,
    List<AssetEntity> representatives,
    Map<String, PhotoInsight> insights,
  ) {
    if (representatives.length < 3) return null;
    final values = representatives
        .map((asset) => insights[asset.id])
        .whereType<PhotoInsight>()
        .toList(growable: false);
    final favoriteRatio =
        representatives.where((asset) => asset.isFavorite).length /
        representatives.length;
    final faceRatio = values.isEmpty
        ? 0.0
        : values.where((insight) => insight.faceCount > 0).length /
              values.length;
    final locationRatio = values.isEmpty
        ? 0.0
        : values.where((insight) => insight.hasLocation).length / values.length;
    final cameraRatio =
        representatives.fold<double>(
          0,
          (sum, asset) => sum + _cameraOriginScore(asset, insights[asset.id]),
        ) /
        representatives.length;
    final averageQuality =
        representatives.fold<double>(
          0,
          (sum, asset) => sum + _highlightScore(asset, insights),
        ) /
        representatives.length;
    final colorfulRatio = values.isEmpty
        ? .5
        : values
                  .where(
                    (insight) =>
                        insight.saturation >= .16 &&
                        insight.brightness >= .10 &&
                        insight.brightness <= .94,
                  )
                  .length /
              values.length;
    final diversity = math.min(representatives.length / 10, 1.0);
    final duration = event.end.difference(event.start);
    final hasHumanOrPlace = faceRatio > 0 || locationRatio > 0;

    // Sans indice humain, geographique ou photographique solide, mieux vaut
    // ne rien suggerer que transformer des recus ou pochettes en souvenir.
    if (!hasHumanOrPlace &&
        favoriteRatio == 0 &&
        (cameraRatio < .58 || colorfulRatio < .45)) {
      return null;
    }
    if (colorfulRatio < .25 && faceRatio == 0 && favoriteRatio == 0) {
      return null;
    }
    if (duration < const Duration(minutes: 2) &&
        representatives.length < 5 &&
        favoriteRatio == 0) {
      return null;
    }

    final score =
        averageQuality * .27 +
        cameraRatio * .23 +
        faceRatio * .16 +
        locationRatio * .13 +
        diversity * .11 +
        colorfulRatio * .05 +
        favoriteRatio * .05;
    return score >= .40 ? score : null;
  }

  static List<PeopleCollection> buildPeopleCollections(
    List<AssetEntity> assets,
    AssetDateResolver dateOf,
    Map<String, PhotoInsight> insights,
  ) => _buildPeopleCollections(assets, dateOf, insights);

  static Future<SmartCollectionBundle> build({
    required List<AssetEntity> assets,
    required AssetDateResolver dateOf,
    required Map<String, PhotoInsight> insights,
    required PlaceNameResolver resolvePlace,
    List<DailyMoment>? precomputedDailyMoments,
    List<PeopleCollection>? precomputedPeople,
    DateTime? now,
  }) async {
    final referenceNow = now ?? DateTime.now();
    final daily =
        precomputedDailyMoments ??
        buildDailyMoments(
          assets,
          dateOf,
          insights: insights,
          now: referenceNow,
        );
    final locationMemories = await _buildLocationMemories(
      assets,
      dateOf,
      insights,
      resolvePlace,
      referenceNow,
    );
    final covered = locationMemories
        .expand((memory) => memory.assetIds)
        .toSet();
    final temporalMemories = _buildTemporalMemories(
      assets,
      dateOf,
      insights,
      covered,
      referenceNow,
    );
    final nostalgic = _buildNostalgicMemories(
      assets,
      dateOf,
      insights,
      referenceNow,
    );
    final memories = _deduplicateMemories(<SmartMemory>[
      ...locationMemories,
      ...temporalMemories,
      ...nostalgic,
    ]).take(32).toList(growable: false);
    final people =
        precomputedPeople ?? _buildPeopleCollections(assets, dateOf, insights);
    final reviveCandidates = daily
        .where((moment) => moment.assetIds.length >= 5)
        .toList(growable: false);
    final reviveToday = reviveCandidates.isEmpty
        ? null
        : reviveCandidates.reduce(
            (best, candidate) =>
                candidate.relevance > best.relevance ? candidate : best,
          );
    return SmartCollectionBundle(
      dailyMoments: daily,
      memories: memories,
      people: people,
      reviveToday: reviveToday,
    );
  }

  static List<AssetEntity> _chooseHighlights(
    List<AssetEntity> source,
    AssetDateResolver dateOf,
    Map<String, PhotoInsight> insights,
  ) {
    final representatives = _sceneRepresentatives(source, dateOf, insights);
    if (representatives.isEmpty) return const <AssetEntity>[];
    final remaining = List<AssetEntity>.of(representatives);
    remaining.sort((a, b) {
      final score = _highlightScore(
        b,
        insights,
      ).compareTo(_highlightScore(a, insights));
      if (score != 0) return score;
      final date = dateOf(b).compareTo(dateOf(a));
      return date != 0 ? date : a.id.compareTo(b.id);
    });

    final selected = <AssetEntity>[remaining.removeAt(0)];
    while (selected.length < 3 && remaining.isNotEmpty) {
      AssetEntity? best;
      var bestScore = -double.infinity;
      for (final candidate in remaining) {
        final intrinsic = _highlightScore(candidate, insights);
        final temporal = selected
            .map(
              (other) => math.min(
                dateOf(other).difference(dateOf(candidate)).abs().inMinutes /
                    240,
                1.0,
              ),
            )
            .reduce(math.min);
        final visual = selected
            .map(
              (other) => _visualDistance(
                insights[candidate.id]?.perceptualHash,
                insights[other.id]?.perceptualHash,
              ),
            )
            .reduce(math.min);
        final score = intrinsic * .72 + temporal * .17 + visual * .11;
        if (score > bestScore ||
            (score == bestScore &&
                candidate.id.compareTo(best?.id ?? '') < 0)) {
          bestScore = score;
          best = candidate;
        }
      }
      if (best == null) break;
      selected.add(best);
      remaining.remove(best);
    }
    return selected;
  }

  static List<AssetEntity> _sceneRepresentatives(
    Iterable<AssetEntity> source,
    AssetDateResolver dateOf,
    Map<String, PhotoInsight> insights,
  ) {
    final sorted = source.toList()
      ..sort((a, b) {
        final date = dateOf(a).compareTo(dateOf(b));
        return date != 0 ? date : a.id.compareTo(b.id);
      });
    final groups = <_VisualGroup>[];
    for (final candidate in sorted) {
      _VisualGroup? match;
      for (final group in groups.reversed) {
        final timeGap = dateOf(candidate).difference(group.lastDate).abs();
        if (timeGap > const Duration(minutes: 30) &&
            !_sameVisualScene(
              candidate,
              group.representative,
              dateOf,
              insights,
            )) {
          break;
        }
        if (_sameVisualScene(
          candidate,
          group.representative,
          dateOf,
          insights,
        )) {
          match = group;
          break;
        }
      }
      if (match == null) {
        groups.add(_VisualGroup(candidate, dateOf(candidate)));
      } else {
        match.lastDate = dateOf(candidate);
        if (_highlightScore(candidate, insights) >
            _highlightScore(match.representative, insights)) {
          match.representative = candidate;
        }
      }
    }
    return groups.map((group) => group.representative).toList(growable: false);
  }

  static bool _sameVisualScene(
    AssetEntity a,
    AssetEntity b,
    AssetDateResolver dateOf,
    Map<String, PhotoInsight> insights,
  ) {
    final timeGap = dateOf(a).difference(dateOf(b)).abs();
    final hashA = insights[a.id]?.perceptualHash;
    final hashB = insights[b.id]?.perceptualHash;
    final hamming = _hashDistance(hashA, hashB);
    if (hamming != null && hamming <= 4) return true;
    if (hamming != null &&
        hamming <= 14 &&
        timeGap <= const Duration(seconds: 15)) {
      return true;
    }
    return hamming == null &&
        timeGap <= const Duration(milliseconds: 1500) &&
        a.width == b.width &&
        a.height == b.height;
  }

  static double _highlightScore(
    AssetEntity asset,
    Map<String, PhotoInsight> insights,
  ) {
    final insight = insights[asset.id];
    final megapixels = asset.width * asset.height / 1000000;
    final resolution = (math.log(1 + megapixels) / math.log(13)).clamp(0, 1);
    if (insight == null) {
      return .38 + resolution * .18 + (asset.isFavorite ? .18 : 0);
    }
    final exposure = (1 - (insight.brightness - .52).abs() * 2.1).clamp(0, 1);
    final color = (1 - (insight.saturation - .48).abs() * 1.35).clamp(0, 1);
    var score =
        insight.sharpness * .28 +
        exposure * .22 +
        insight.bestFaceQuality * .12 +
        insight.contrast * .10 +
        resolution * .08 +
        color * .05 +
        (asset.isFavorite ? .15 : 0);
    if (insight.brightness < .07 || insight.brightness > .97) score *= .4;
    if (insight.sharpness < .10) score *= .5;
    return score.clamp(0, 1);
  }

  static Future<List<SmartMemory>> _buildLocationMemories(
    List<AssetEntity> assets,
    AssetDateResolver dateOf,
    Map<String, PhotoInsight> insights,
    PlaceNameResolver resolvePlace,
    DateTime now,
  ) async {
    final eligible = assets
        .where(
          (asset) =>
              asset.type == AssetType.image && !looksLikeUtilityMedia(asset),
        )
        .map((asset) => _AssetEntry(asset, dateOf(asset), insights[asset.id]))
        .toList(growable: false);
    final photoEvents = _segmentEvents(assets, dateOf, insights);
    final located = eligible
        .where((entry) => entry.insight?.hasLocation ?? false)
        .map(
          (entry) => _LocatedEntry(
            entry,
            entry.insight!.latitude!,
            entry.insight!.longitude!,
          ),
        )
        .toList();
    if (located.isEmpty) return const <SmartMemory>[];

    final byDay = <DateTime, List<_LocatedEntry>>{};
    for (final entry in located) {
      byDay.putIfAbsent(galleryDay(entry.entry.date), () => []).add(entry);
    }
    final geoDays =
        byDay.entries
            .map((entry) => _buildGeoDay(entry.key, entry.value))
            .whereType<_GeoDay>()
            .toList()
          ..sort((a, b) => a.day.compareTo(b.day));
    if (geoDays.isEmpty) return const <SmartMemory>[];
    final home = _inferHome(geoDays);

    final locatedEvents = photoEvents
        .where((event) => event.locationCenter != null)
        .toList(growable: false);
    final initialSessions = <List<_PhotoEvent>>[];
    for (final event in locatedEvents) {
      List<_PhotoEvent>? match;
      var bestDistance = double.infinity;
      var bestSharesFace = false;
      for (final candidate in initialSessions.reversed.take(10)) {
        final previous = candidate.last;
        final previousDay = _eventGeoDay(previous);
        final nextDay = _eventGeoDay(event);
        final differentDay =
            galleryDay(previous.start) != galleryDay(event.start);
        final distance = _distanceKm(
          previous.locationCenter!.latitude,
          previous.locationCenter!.longitude,
          event.locationCenter!.latitude,
          event.locationCenter!.longitude,
        );
        final sharesFace = _eventsShareFace(previous, event);
        final joinsTrip =
            previousDay != null &&
            nextDay != null &&
            differentDay &&
            _tripEventsAreContinuous(previous, event) &&
            _joinGeoDays(previousDay, nextDay, home) &&
            (distance <= 110 || sharesFace);
        final isBetter =
            distance < bestDistance - .1 ||
            ((distance - bestDistance).abs() <= .1 &&
                sharesFace &&
                !bestSharesFace);
        if (joinsTrip && isBetter) {
          match = candidate;
          bestDistance = distance;
          bestSharesFace = sharesFace;
        }
      }
      (match ?? (initialSessions..add(<_PhotoEvent>[])).last).add(event);
    }
    final sessions = _mergeCompatibleStaySessions(initialSessions, home);

    final memories = <SmartMemory>[];
    for (final session in sessions) {
      final attached = session.expand((event) => event.entries).toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      if (attached.isEmpty) continue;
      final representatives = _sceneRepresentatives(
        attached.map((entry) => entry.asset),
        dateOf,
        insights,
      );
      final activeDays = representatives
          .map((asset) => galleryDay(dateOf(asset)))
          .toSet();
      final first = attached.first.date;
      final last = attached.last.date;
      if (now.difference(last) < const Duration(hours: 48)) continue;
      final calendarDays =
          galleryDay(last).difference(galleryDay(first)).inDays + 1;
      final longEnough = switch (calendarDays) {
        <= 1 =>
          representatives.length >= 5 &&
              (last.difference(first) >= const Duration(minutes: 30) ||
                  representatives.length >= 8),
        <= 4 => representatives.length >= 8 && activeDays.length >= 2,
        _ => representatives.length >= 12 && activeDays.length >= 3,
      };
      if (!longEnough) continue;

      final center = _medoid(
        attached
            .where((entry) => entry.insight?.hasLocation ?? false)
            .map(
              (entry) => _GeoPoint(
                entry.insight!.latitude!,
                entry.insight!.longitude!,
              ),
            )
            .toList(),
      );
      if (center == null) continue;
      final distanceFromHome = home == null
          ? double.infinity
          : _distanceKm(
              home.latitude,
              home.longitude,
              center.latitude,
              center.longitude,
            );
      if (distanceFromHome <= 30 && calendarDays > 4) continue;

      String? place;
      try {
        place = await resolvePlace(center.latitude, center.longitude);
      } catch (_) {
        place = null;
      }
      final isWeekend = _isWeekendPeriod(first, last);
      final kind = calendarDays <= 1
          ? SmartMemoryKind.place
          : (isWeekend && calendarDays <= 4
                ? SmartMemoryKind.weekend
                : SmartMemoryKind.trip);
      final title = switch (kind) {
        SmartMemoryKind.place =>
          place == null ? 'Une journée à redécouvrir' : 'Une journée à $place',
        SmartMemoryKind.weekend =>
          place == null ? 'Un week-end à redécouvrir' : 'Week-end à $place',
        SmartMemoryKind.trip =>
          place == null ? 'Un séjour à redécouvrir' : 'Séjour à $place',
        SmartMemoryKind.nostalgia => 'Souvenir',
      };
      final chosen = _chooseHighlights(
        attached.map((entry) => entry.asset).toList(growable: false),
        dateOf,
        insights,
      );
      final chosenIds = chosen.map((asset) => asset.id).toList(growable: false);
      final remaining = attached
          .map((entry) => entry.asset.id)
          .where((id) => !chosenIds.contains(id))
          .toList(growable: false);
      final favoriteRatio = attached.isEmpty
          ? 0.0
          : attached.where((entry) => entry.asset.isFavorite).length /
                attached.length;
      final relevance =
          (math.log(1 + representatives.length) / math.log(25)) * .55 +
          math.min(activeDays.length / 5, 1) * .15 +
          favoriteRatio * .15 +
          (distanceFromHome.isFinite
              ? math.min(distanceFromHome / 150, 1) * .15
              : .08);
      memories.add(
        SmartMemory(
          id: 'place-${_dayKey(first)}-${first.hour.toString().padLeft(2, '0')}${first.minute.toString().padLeft(2, '0')}-${_geoCell(center.latitude, center.longitude)}',
          title: title,
          subtitle: calendarDays <= 1
              ? '${galleryLongDate(first)} · ${attached.length} photos'
              : '${galleryShortDate(first)} – ${galleryShortDate(last)} · ${attached.length} photos',
          assetIds: <String>[...chosenIds, ...remaining],
          highlightAssetIds: chosenIds,
          date: last,
          kind: kind,
          relevance: relevance.clamp(0, 1),
          latitude: center.latitude,
          longitude: center.longitude,
        ),
      );
    }
    return memories;
  }

  static _GeoDay? _buildGeoDay(DateTime day, List<_LocatedEntry> values) {
    if (values.isEmpty) return null;
    _LocatedEntry? seed;
    var bestNeighbors = -1;
    var bestDistance = double.infinity;
    for (final candidate in values) {
      final distances = values
          .map(
            (other) => _distanceKm(
              candidate.latitude,
              candidate.longitude,
              other.latitude,
              other.longitude,
            ),
          )
          .toList();
      final neighbors = distances.where((distance) => distance <= 35).length;
      final total = distances.fold<double>(
        0,
        (sum, value) => sum + math.min(value, 200),
      );
      if (neighbors > bestNeighbors ||
          (neighbors == bestNeighbors && total < bestDistance)) {
        seed = candidate;
        bestNeighbors = neighbors;
        bestDistance = total;
      }
    }
    if (seed == null) return null;
    final inliers = values
        .where(
          (entry) =>
              _distanceKm(
                seed!.latitude,
                seed.longitude,
                entry.latitude,
                entry.longitude,
              ) <=
              45,
        )
        .toList();
    final center = _medoid(
      inliers
          .map((entry) => _GeoPoint(entry.latitude, entry.longitude))
          .toList(),
    );
    if (center == null) return null;
    return _GeoDay(day, inliers, center.latitude, center.longitude);
  }

  static _GeoDay? _eventGeoDay(_PhotoEvent event) {
    final located = event.entries
        .where((entry) => entry.insight?.hasLocation ?? false)
        .map(
          (entry) => _LocatedEntry(
            entry,
            entry.insight!.latitude!,
            entry.insight!.longitude!,
          ),
        )
        .toList(growable: false);
    if (located.isEmpty) return null;
    final center = event.locationCenter!;
    return _GeoDay(
      galleryDay(event.start),
      located,
      center.latitude,
      center.longitude,
    );
  }

  static _GeoPoint? _inferHome(List<_GeoDay> days) {
    if (days.length < 15) return null;
    final span = days.last.day.difference(days.first.day);
    if (span < const Duration(days: 21)) return null;
    final groups = <_IncrementalGeoGroup>[];
    final buckets = <String, List<_IncrementalGeoGroup>>{};
    for (final day in days) {
      final point = _GeoPoint(day.latitude, day.longitude);
      final bucket = _homeBucket(point);
      _IncrementalGeoGroup? best;
      var bestDistance = double.infinity;
      for (var north = bucket.$1 - 2; north <= bucket.$1 + 2; north++) {
        for (var east = bucket.$2 - 2; east <= bucket.$2 + 2; east++) {
          for (final group
              in buckets[_homeBucketKey(north, east)] ??
                  const <_IncrementalGeoGroup>[]) {
            final center = group.center;
            final candidateDistance = _distanceKm(
              center.latitude,
              center.longitude,
              day.latitude,
              day.longitude,
            );
            if (candidateDistance <= 20 && candidateDistance < bestDistance) {
              best = group;
              bestDistance = candidateDistance;
            }
          }
        }
      }
      if (best == null) {
        final created = _IncrementalGeoGroup(point);
        groups.add(created);
        final createdBucket = _homeBucket(created.center);
        buckets
            .putIfAbsent(
              _homeBucketKey(createdBucket.$1, createdBucket.$2),
              () => <_IncrementalGeoGroup>[],
            )
            .add(created);
        continue;
      }
      final previousBucket = _homeBucket(best.center);
      best.add(point);
      final nextBucket = _homeBucket(best.center);
      if (previousBucket != nextBucket) {
        buckets[_homeBucketKey(previousBucket.$1, previousBucket.$2)]?.remove(
          best,
        );
        buckets
            .putIfAbsent(
              _homeBucketKey(nextBucket.$1, nextBucket.$2),
              () => <_IncrementalGeoGroup>[],
            )
            .add(best);
      }
    }
    groups.sort((a, b) => b.count.compareTo(a.count));
    final winner = groups.first;
    if (winner.count < 15) return null;
    return winner.center;
  }

  static (int, int) _homeBucket(_GeoPoint point) {
    const bucketSizeKm = 25.0;
    final north = (point.latitude * 111.32 / bucketSizeKm).floor();
    final longitudeScale = math.max(
      math.cos(_radians(point.latitude)).abs(),
      .15,
    );
    final east = (point.longitude * 111.32 * longitudeScale / bucketSizeKm)
        .floor();
    return (north, east);
  }

  static String _homeBucketKey(int north, int east) => '$north:$east';

  static bool _joinGeoDays(_GeoDay previous, _GeoDay next, _GeoPoint? home) {
    final dayGap = next.day.difference(previous.day).inDays;
    if (dayGap <= 0 || dayGap > 2) return false;
    final distance = _distanceKm(
      previous.latitude,
      previous.longitude,
      next.latitude,
      next.longitude,
    );
    if (dayGap == 2) return distance <= 50;
    if (distance <= 85) return true;
    if (distance > 450) return false;
    if (home == null) return true;
    final previousAway = _distanceKm(
      home.latitude,
      home.longitude,
      previous.latitude,
      previous.longitude,
    );
    final nextAway = _distanceKm(
      home.latitude,
      home.longitude,
      next.latitude,
      next.longitude,
    );
    return previousAway > 35 && nextAway > 35;
  }

  static bool _tripEventsAreContinuous(_PhotoEvent previous, _PhotoEvent next) {
    final dayGap = galleryDay(
      next.start,
    ).difference(galleryDay(previous.start)).inDays;
    if (dayGap <= 0 || dayGap > 2) return false;
    final elapsed = next.start.difference(previous.end);
    return elapsed <=
        (dayGap == 1 ? const Duration(hours: 42) : const Duration(hours: 68));
  }

  static List<List<_PhotoEvent>> _mergeCompatibleStaySessions(
    List<List<_PhotoEvent>> source,
    _GeoPoint? home,
  ) {
    final ordered = source.where((session) => session.isNotEmpty).toList()
      ..sort((a, b) => a.first.start.compareTo(b.first.start));
    final merged = <List<_PhotoEvent>>[];
    for (final session in ordered) {
      List<_PhotoEvent>? best;
      var bestScore = -double.infinity;
      for (final candidate in merged.reversed.take(12)) {
        final score = _stayMergeScore(candidate, session, home);
        if (score != null && score > bestScore) {
          best = candidate;
          bestScore = score;
        }
      }
      if (best == null) {
        merged.add(List<_PhotoEvent>.of(session));
      } else {
        best.addAll(session);
        best.sort((a, b) => a.start.compareTo(b.start));
      }
    }
    return merged;
  }

  static double? _stayMergeScore(
    List<_PhotoEvent> a,
    List<_PhotoEvent> b,
    _GeoPoint? home,
  ) {
    final days = <DateTime>{
      for (final event in a) galleryDay(event.start),
      for (final event in b) galleryDay(event.start),
    };
    if (days.length < 2) return null;
    final firstA = a.first.start;
    final lastA = a.last.end;
    final firstB = b.first.start;
    final lastB = b.last.end;
    final gap = firstB.isAfter(lastA)
        ? firstB.difference(lastA)
        : (firstA.isAfter(lastB) ? firstA.difference(lastB) : Duration.zero);
    if (gap > const Duration(hours: 68)) return null;

    final centerA = _sessionCenter(a);
    final centerB = _sessionCenter(b);
    if (centerA == null || centerB == null) return null;
    final distance = _distanceKm(
      centerA.latitude,
      centerA.longitude,
      centerB.latitude,
      centerB.longitude,
    );
    final sharesFace = a.any(
      (left) => b.any((right) => _eventsShareFace(left, right)),
    );
    final daysA = a.map((event) => galleryDay(event.start)).toSet();
    final daysB = b.map((event) => galleryDay(event.start)).toSet();
    final overlappingDays = daysA.intersection(daysB).length;
    final parallelLongStay =
        days.length >= 3 && overlappingDays >= 2 && distance <= 35;
    final sameStay =
        distance <= 8 || (sharesFace && distance <= 220) || parallelLongStay;
    if (!sameStay) return null;

    // Deux chronologies au domicile ne doivent pas devenir artificiellement
    // un voyage uniquement parce qu'elles se chevauchent.
    if (home != null && days.length > 4 && !sharesFace) {
      final distanceHome = _distanceKm(
        home.latitude,
        home.longitude,
        centerA.latitude,
        centerA.longitude,
      );
      if (distanceHome <= 30) return null;
    }
    return (sharesFace ? 1000 : 0) - distance - gap.inHours * .02;
  }

  static _GeoPoint? _sessionCenter(List<_PhotoEvent> session) => _medoid(
    session
        .map((event) => event.locationCenter)
        .whereType<_GeoPoint>()
        .toList(),
  );

  static List<SmartMemory> _buildTemporalMemories(
    List<AssetEntity> assets,
    AssetDateResolver dateOf,
    Map<String, PhotoInsight> insights,
    Set<String> coveredIds,
    DateTime now,
  ) {
    final events = _segmentEvents(
      assets.where((asset) => !coveredIds.contains(asset.id)),
      dateOf,
      insights,
    );
    final runs = <List<_AssetEntry>>[];
    var currentEvents = <_PhotoEvent>[];
    for (final event in events) {
      final previous = currentEvents.lastOrNull;
      final dayGap = previous == null
          ? 0
          : galleryDay(
              event.start,
            ).difference(galleryDay(previous.start)).inDays;
      final coherentNextDay =
          previous != null &&
          dayGap == 1 &&
          event.start.difference(previous.end) <= const Duration(hours: 26) &&
          _eventLocationsCompatible(previous, event) &&
          _eventsShareFace(previous, event);
      if (currentEvents.isNotEmpty && !coherentNextDay) {
        runs.add(
          currentEvents.expand((item) => item.entries).toList(growable: false),
        );
        currentEvents = <_PhotoEvent>[];
      }
      currentEvents.add(event);
    }
    if (currentEvents.isNotEmpty) {
      runs.add(
        currentEvents.expand((item) => item.entries).toList(growable: false),
      );
    }

    final memories = <SmartMemory>[];
    for (final run in runs) {
      final representatives = _sceneRepresentatives(
        run.map((entry) => entry.asset),
        dateOf,
        insights,
      );
      if (representatives.isEmpty) continue;
      final activeDays = representatives
          .map((asset) => galleryDay(dateOf(asset)))
          .toSet();
      final first = run.first.date;
      final last = run.last.date;
      if (now.difference(last) < const Duration(hours: 48)) continue;
      final dayCount =
          galleryDay(last).difference(galleryDay(first)).inDays + 1;
      final qualifies = dayCount <= 1
          ? representatives.length >= 5 &&
                (last.difference(first) >= const Duration(minutes: 30) ||
                    representatives.length >= 8)
          : representatives.length >= 8 &&
                activeDays.length >= 2 &&
                representatives.length / activeDays.length >= 4;
      if (!qualifies) continue;
      final chosen = _chooseHighlights(
        run.map((entry) => entry.asset).toList(growable: false),
        dateOf,
        insights,
      );
      final chosenIds = chosen.map((asset) => asset.id).toList(growable: false);
      final allIds = run.map((entry) => entry.asset.id).toList(growable: false);
      final weekend = _isWeekendPeriod(first, last) && dayCount <= 4;
      memories.add(
        SmartMemory(
          id: 'time-${_dayKey(first)}-${first.hour.toString().padLeft(2, '0')}${first.minute.toString().padLeft(2, '0')}-${_dayKey(last)}',
          title: weekend
              ? 'Un week-end à redécouvrir'
              : (dayCount == 1
                    ? 'Une journée à redécouvrir'
                    : 'Quelques jours à redécouvrir'),
          subtitle: dayCount == 1
              ? '${galleryLongDate(first)} · ${run.length} photos'
              : '${galleryShortDate(first)} – ${galleryShortDate(last)} · ${run.length} photos',
          assetIds: <String>[
            ...chosenIds,
            ...allIds.where((id) => !chosenIds.contains(id)),
          ],
          highlightAssetIds: chosenIds,
          date: last,
          kind: weekend ? SmartMemoryKind.weekend : SmartMemoryKind.place,
          relevance: (.45 + math.min(representatives.length / 30, .25)).clamp(
            0,
            1,
          ),
        ),
      );
    }
    return memories.take(10).toList(growable: false);
  }

  static bool _eventLocationsCompatible(_PhotoEvent a, _PhotoEvent b) {
    final left = a.locationCenter;
    final right = b.locationCenter;
    if (left == null || right == null) return true;
    return _distanceKm(
          left.latitude,
          left.longitude,
          right.latitude,
          right.longitude,
        ) <=
        85;
  }

  static List<SmartMemory> _buildNostalgicMemories(
    List<AssetEntity> assets,
    AssetDateResolver dateOf,
    Map<String, PhotoInsight> insights,
    DateTime now,
  ) {
    final byDay = <DateTime, List<AssetEntity>>{};
    final today = DateTime(now.year, now.month, now.day);
    for (final asset in assets) {
      if (asset.type != AssetType.image || looksLikeUtilityMedia(asset)) {
        continue;
      }
      final date = dateOf(asset);
      if (date.year >= now.year) continue;
      final anniversary = _anniversaryInYear(date, now.year);
      if (anniversary.difference(today).inDays.abs() > 2) continue;
      byDay.putIfAbsent(galleryDay(date), () => <AssetEntity>[]).add(asset);
    }
    final result = <SmartMemory>[];
    for (final entry in byDay.entries) {
      final events = _segmentEvents(entry.value, dateOf, insights);
      for (final event in events) {
        final representatives = _sceneRepresentatives(
          event.assets,
          dateOf,
          insights,
        );
        if (representatives.length < 3) continue;
        final years = now.year - entry.key.year;
        final chosen = _chooseHighlights(event.assets, dateOf, insights);
        final chosenIds = chosen
            .map((asset) => asset.id)
            .toList(growable: false);
        result.add(
          SmartMemory(
            id: 'nostalgia-${_dayKey(entry.key)}-${event.start.hour.toString().padLeft(2, '0')}${event.start.minute.toString().padLeft(2, '0')}',
            title: years == 1 ? 'Il y a un an' : 'Il y a $years ans',
            subtitle:
                '${event.entries.length} souvenirs du ${galleryShortDate(entry.key)}',
            assetIds: <String>[
              ...chosenIds,
              ...event.assets
                  .map((asset) => asset.id)
                  .where((id) => !chosenIds.contains(id)),
            ],
            highlightAssetIds: chosenIds,
            date: today,
            kind: SmartMemoryKind.nostalgia,
            relevance: (.48 + math.min(representatives.length / 40, .18)).clamp(
              0,
              1,
            ),
          ),
        );
      }
    }
    return result;
  }

  static DateTime _anniversaryInYear(DateTime source, int year) {
    if (source.month == 2 && source.day == 29 && !_isLeapYear(year)) {
      return DateTime(year, 2, 28);
    }
    return DateTime(year, source.month, source.day);
  }

  static bool _isLeapYear(int year) =>
      year % 400 == 0 || (year % 4 == 0 && year % 100 != 0);

  static List<SmartMemory> _deduplicateMemories(List<SmartMemory> source) {
    source.sort((a, b) {
      final relevance = b.relevance.compareTo(a.relevance);
      if (relevance != 0) return relevance;
      final date = b.date.compareTo(a.date);
      return date != 0 ? date : a.id.compareTo(b.id);
    });
    final selected = <SmartMemory>[];
    for (final candidate in source) {
      final candidateIds = candidate.assetIds.toSet();
      final overlaps = selected.any((other) {
        final otherIds = other.assetIds.toSet();
        final intersection = candidateIds.intersection(otherIds).length;
        return intersection / math.min(candidateIds.length, otherIds.length) >
            .6;
      });
      if (!overlaps) selected.add(candidate);
    }
    return selected;
  }

  static List<PeopleCollection> _buildPeopleCollections(
    List<AssetEntity> assets,
    AssetDateResolver dateOf,
    Map<String, PhotoInsight> insights,
  ) {
    final assetById = <String, AssetEntity>{
      for (final asset in assets) asset.id: asset,
    };
    final samples = <_FaceSample>[];
    for (final asset in assets) {
      final faces = insights[asset.id]?.faces ?? const <FaceObservation>[];
      for (var index = 0; index < faces.length; index++) {
        final face = faces[index];
        if (!face.isValid || face.quality < .23) continue;
        samples.add(
          _FaceSample(
            assetId: asset.id,
            faceIndex: index,
            vector: _normalized(face.embedding),
            quality: face.quality,
            day: galleryDay(dateOf(asset)),
            box: face.box,
          ),
        );
      }
    }
    samples.sort((a, b) {
      final quality = b.quality.compareTo(a.quality);
      if (quality != 0) return quality;
      final asset = a.assetId.compareTo(b.assetId);
      return asset != 0 ? asset : a.faceIndex.compareTo(b.faceIndex);
    });

    final clusters = <_FaceCluster>[];
    final clusterIndex = <int, List<_FaceCluster>>{};
    for (final sample in samples) {
      _FaceCluster? best;
      var bestScore = -1.0;
      var secondScore = -1.0;
      final candidates = <_FaceCluster>{
        for (final key in _coarseFaceKeys(sample.vector))
          ...clusterIndex[key] ?? const <_FaceCluster>[],
        ...clusters.where((cluster) => cluster.assetIds.length >= 3),
      };
      for (final cluster in candidates) {
        if (cluster.assetIds.contains(sample.assetId)) continue;
        final score = cluster.similarityTo(sample);
        if (score > bestScore) {
          secondScore = bestScore;
          bestScore = score;
          best = cluster;
        } else if (score > secondScore) {
          secondScore = score;
        }
      }
      final difficult = sample.quality < .38;
      final threshold = difficult
          ? .50
          : ((best?.prototypes.length ?? 0) <= 1 ? .46 : .42);
      final hasMargin = secondScore < 0 || bestScore - secondScore >= .06;
      if (best != null &&
          bestScore >= threshold &&
          (hasMargin || bestScore >= (difficult ? .66 : .61))) {
        best.add(sample);
        for (final key in best.coarseKeys) {
          final bucket = clusterIndex.putIfAbsent(key, () => <_FaceCluster>[]);
          if (!bucket.contains(best)) bucket.add(best);
        }
      } else {
        if (difficult) continue;
        final created = _FaceCluster(sample);
        clusters.add(created);
        for (final key in created.coarseKeys) {
          clusterIndex.putIfAbsent(key, () => <_FaceCluster>[]).add(created);
        }
      }
    }

    clusters.sort((a, b) => b.assetIds.length.compareTo(a.assetIds.length));
    final clusterPositions = <_FaceCluster, int>{
      for (var index = 0; index < clusters.length; index++)
        clusters[index]: index,
    };
    final mergeIndex = <int, List<_FaceCluster>>{};
    for (final cluster in clusters) {
      for (final key in cluster.coarseKeys) {
        mergeIndex.putIfAbsent(key, () => <_FaceCluster>[]).add(cluster);
      }
    }
    final frequent = clusters
        .where((cluster) => cluster.assetIds.length >= 8)
        .toList(growable: false);
    final removed = <_FaceCluster>{};
    for (var first = 0; first < clusters.length; first++) {
      final a = clusters[first];
      if (removed.contains(a)) continue;
      final candidates = <_FaceCluster>{
        for (final key in a.coarseKeys)
          ...mergeIndex[key] ?? const <_FaceCluster>[],
        ...frequent,
      };
      for (final b in candidates) {
        if ((clusterPositions[b] ?? -1) <= first) continue;
        if (removed.contains(b) ||
            a.assetIds.intersection(b.assetIds).isNotEmpty) {
          continue;
        }
        if (a.assetIds.length < 2 && b.assetIds.length < 2) continue;
        if (a.coarseKeys.intersection(b.coarseKeys).isEmpty &&
            math.max(a.assetIds.length, b.assetIds.length) < 8) {
          continue;
        }
        final similarities = <double>[
          for (final left in a.prototypes)
            for (final right in b.prototypes)
              _cosine(left.vector, right.vector),
        ]..sort((x, y) => y.compareTo(x));
        final strongest = similarities.firstOrNull ?? -1;
        final support = similarities.length > 1 ? similarities[1] : -1;
        if (strongest >= .54 || (strongest >= .50 && support >= .45)) {
          a.absorb(b);
          removed.add(b);
        }
      }
    }

    final eligible =
        clusters
            .where((cluster) => !removed.contains(cluster))
            .where(
              (cluster) =>
                  cluster.assetIds.length >= 8 &&
                  (cluster.days.length >= 2 || cluster.assetIds.length >= 12) &&
                  cluster.averageCohesion >=
                      (cluster.assetIds.length < 12 ? .47 : .42),
            )
            .toList()
          ..sort((a, b) {
            final size = b.assetIds.length.compareTo(a.assetIds.length);
            return size != 0 ? size : a.stableId.compareTo(b.stableId);
          });
    const titles = <String>[
      'Un visage familier',
      'De beaux moments ensemble',
      'Une personne qui compte',
      'Complices au fil du temps',
    ];
    return eligible
        .take(60)
        .toList()
        .asMap()
        .entries
        .map((entry) {
          final cluster = entry.value;
          final ids = cluster.assetIds.toList()
            ..sort((a, b) {
              final assetA = assetById[a];
              final assetB = assetById[b];
              if (assetA == null || assetB == null) return a.compareTo(b);
              final date = dateOf(assetB).compareTo(dateOf(assetA));
              return date != 0 ? date : a.compareTo(b);
            });
          return PeopleCollection(
            id: cluster.stableId,
            title: titles[entry.key % titles.length],
            subtitle: '${ids.length} photos · analyse privée sur cet appareil',
            assetIds: ids,
            coverAssetId: cluster.bestSample.assetId,
            coverBox: cluster.bestSample.box,
            confidence: cluster.averageCohesion,
          );
        })
        .toList(growable: false);
  }

  static List<double> _normalized(List<int> embedding) {
    var lengthSquared = 0.0;
    for (final component in embedding) {
      lengthSquared += component * component;
    }
    final length = math.sqrt(lengthSquared).clamp(1e-9, double.infinity);
    return embedding
        .map((component) => component / length)
        .toList(growable: false);
  }

  static Set<int> _coarseFaceKeys(List<double> vector) {
    final indices = List<int>.generate(vector.length, (index) => index)
      ..sort((a, b) => vector[b].abs().compareTo(vector[a].abs()));
    return indices
        .take(8)
        .map((index) => index * 2 + (vector[index] >= 0 ? 1 : 0))
        .toSet();
  }

  static double _cosine(List<double> a, List<double> b) {
    if (a.length != b.length || a.isEmpty) return -1;
    var result = 0.0;
    for (var index = 0; index < a.length; index++) {
      result += a[index] * b[index];
    }
    return result.clamp(-1, 1);
  }

  static bool looksLikeUtilityMedia(AssetEntity asset) {
    final source = '${asset.title ?? ''} ${asset.relativePath ?? ''}'
        .toLowerCase();
    return source.contains('screenshot') ||
        source.contains('screen shot') ||
        source.contains('screencap') ||
        source.contains('capture d’écran') ||
        source.contains("capture d'ecran") ||
        source.contains("capture d'écran") ||
        source.contains('screenrecord') ||
        source.contains('screen_record') ||
        source.contains('screen recording') ||
        source.contains('enregistrement d’écran') ||
        source.contains('scan') ||
        source.contains('document') ||
        source.contains('receipt') ||
        source.contains('ticket de caisse') ||
        source.contains('facture') ||
        source.contains('invoice') ||
        source.contains('albumart') ||
        source.contains('album_art') ||
        source.contains('album art') ||
        source.contains('/music/') ||
        source.contains('\\music\\') ||
        RegExp(r'(^|[\\/ ])(cover|folder)[-_. (]').hasMatch(source);
  }

  static bool _isMemoryWorthyAsset(AssetEntity asset, PhotoInsight? insight) {
    if (looksLikeUtilityMedia(asset)) return false;
    final pixels = asset.width * asset.height;
    if (pixels > 0 &&
        pixels < 500000 &&
        !(insight?.hasLocation ?? false) &&
        (insight?.faceCount ?? 0) == 0) {
      return false;
    }
    if (_looksExternallyImported(asset) &&
        _cameraOriginScore(asset, insight) < .45 &&
        !(insight?.hasLocation ?? false) &&
        (insight?.faceCount ?? 0) == 0 &&
        !asset.isFavorite) {
      return false;
    }
    if (insight != null &&
        insight.saturation < .07 &&
        insight.bestFaceQuality == 0 &&
        !insight.hasLocation &&
        !asset.isFavorite) {
      return false;
    }
    return true;
  }

  static double _cameraOriginScore(AssetEntity asset, PhotoInsight? insight) {
    final title = (asset.title ?? '').toLowerCase();
    final path = (asset.relativePath ?? '').replaceAll('\\', '/').toLowerCase();
    var score = .12;
    if (insight?.cameraCaptured ?? false) score += .72;
    if (path.contains('dcim/') ||
        path.contains('/camera') ||
        path.startsWith('camera')) {
      score += .55;
    }
    if (RegExp(
      r'^(img|dsc|dscn|pxl|mvimg|pict|photo|sam|wp)[-_.]',
    ).hasMatch(title)) {
      // Le nom d'origine survit souvent a un telechargement ou un transfert.
      score += .48;
    } else if (RegExp(r'^(19|20)\d{6}[-_]').hasMatch(title)) {
      score += .30;
    }
    if (insight?.hasLocation ?? false) score += .24;
    if ((insight?.faceCount ?? 0) > 0) score += .08;
    if (asset.width * asset.height >= 3000000) score += .08;
    if (_looksExternallyImported(asset) && score < .5) score -= .18;
    return score.clamp(0, 1);
  }

  static bool _looksExternallyImported(AssetEntity asset) {
    final source = '${asset.title ?? ''} ${asset.relativePath ?? ''}'
        .toLowerCase();
    return source.contains('download') ||
        source.contains('whatsapp') ||
        source.contains('telegram') ||
        source.contains('messenger') ||
        source.contains('instagram') ||
        source.contains('snapchat') ||
        source.contains('discord') ||
        source.contains('bluetooth') ||
        source.contains('received');
  }

  static bool _isWeekendPeriod(DateTime start, DateTime end) {
    for (
      var day = galleryDay(start);
      !day.isAfter(galleryDay(end));
      day = day.add(const Duration(days: 1))
    ) {
      if (day.weekday == DateTime.saturday || day.weekday == DateTime.sunday) {
        return true;
      }
    }
    return false;
  }

  static _GeoPoint? _medoid(List<_GeoPoint> points) {
    if (points.isEmpty) return null;
    _GeoPoint? best;
    var bestTotal = double.infinity;
    for (final candidate in points) {
      final total = points.fold<double>(
        0,
        (sum, point) =>
            sum +
            math.min(
              _distanceKm(
                candidate.latitude,
                candidate.longitude,
                point.latitude,
                point.longitude,
              ),
              1000,
            ),
      );
      if (total < bestTotal) {
        best = candidate;
        bestTotal = total;
      }
    }
    return best;
  }

  static double _visualDistance(String? hashA, String? hashB) {
    final hamming = _hashDistance(hashA, hashB);
    return hamming == null ? .5 : (hamming / 24).clamp(0, 1);
  }

  static int? _hashDistance(String? hashA, String? hashB) {
    if (hashA == null || hashB == null) return null;
    final a = int.tryParse(hashA, radix: 16);
    final b = int.tryParse(hashB, radix: 16);
    if (a == null || b == null) return null;
    var value = a ^ b;
    var count = 0;
    while (value != 0) {
      count += value & 1;
      value >>= 1;
    }
    return count;
  }

  static String _dayKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}'
      '${date.month.toString().padLeft(2, '0')}'
      '${date.day.toString().padLeft(2, '0')}';

  static String _geoCell(double latitude, double longitude) =>
      '${(latitude * 20).round()}_${(longitude * 20).round()}';

  static double _distanceKm(
    double latitudeA,
    double longitudeA,
    double latitudeB,
    double longitudeB,
  ) {
    const earthRadius = 6371.0;
    final dLatitude = _radians(latitudeB - latitudeA);
    final dLongitude = _radians(longitudeB - longitudeA);
    final a =
        math.sin(dLatitude / 2) * math.sin(dLatitude / 2) +
        math.cos(_radians(latitudeA)) *
            math.cos(_radians(latitudeB)) *
            math.sin(dLongitude / 2) *
            math.sin(dLongitude / 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _radians(double value) => value * math.pi / 180;
}

class _VisualGroup {
  _VisualGroup(this.representative, this.lastDate);

  AssetEntity representative;
  DateTime lastDate;
}

class _DailyMomentCandidate {
  const _DailyMomentCandidate({required this.moment, required this.score});

  final DailyMoment moment;
  final double score;
}

class _AssetEntry {
  const _AssetEntry(this.asset, this.date, this.insight);

  final AssetEntity asset;
  final DateTime date;
  final PhotoInsight? insight;
}

class _PhotoEvent {
  _PhotoEvent(_AssetEntry first) : entries = <_AssetEntry>[first] {
    _addLocation(first);
  }

  final List<_AssetEntry> entries;
  double _latitudeTotal = 0;
  double _longitudeTotal = 0;
  int _locationCount = 0;

  DateTime get start => entries.first.date;
  DateTime get end => entries.last.date;
  List<AssetEntity> get assets =>
      entries.map((entry) => entry.asset).toList(growable: false);
  Iterable<_AssetEntry> get recentEntries =>
      entries.skip(math.max(0, entries.length - 12));
  _GeoPoint? get locationCenter => _locationCount == 0
      ? null
      : _GeoPoint(
          _latitudeTotal / _locationCount,
          _longitudeTotal / _locationCount,
        );

  void add(_AssetEntry entry) {
    entries.add(entry);
    _addLocation(entry);
  }

  void _addLocation(_AssetEntry entry) {
    final insight = entry.insight;
    if (insight == null || !insight.hasLocation) return;
    _latitudeTotal += insight.latitude!;
    _longitudeTotal += insight.longitude!;
    _locationCount += 1;
  }
}

class _LocatedEntry {
  const _LocatedEntry(this.entry, this.latitude, this.longitude);

  final _AssetEntry entry;
  final double latitude;
  final double longitude;
}

class _GeoDay {
  const _GeoDay(this.day, this.inliers, this.latitude, this.longitude);

  final DateTime day;
  final List<_LocatedEntry> inliers;
  final double latitude;
  final double longitude;
}

class _GeoPoint {
  const _GeoPoint(this.latitude, this.longitude);

  final double latitude;
  final double longitude;
}

class _IncrementalGeoGroup {
  _IncrementalGeoGroup(_GeoPoint first)
    : _latitudeTotal = first.latitude,
      _longitudeTotal = first.longitude;

  double _latitudeTotal;
  double _longitudeTotal;
  int count = 1;

  _GeoPoint get center =>
      _GeoPoint(_latitudeTotal / count, _longitudeTotal / count);

  void add(_GeoPoint point) {
    _latitudeTotal += point.latitude;
    _longitudeTotal += point.longitude;
    count += 1;
  }
}

class _FaceSample {
  const _FaceSample({
    required this.assetId,
    required this.faceIndex,
    required this.vector,
    required this.quality,
    required this.day,
    required this.box,
  });

  final String assetId;
  final int faceIndex;
  final List<double> vector;
  final double quality;
  final DateTime day;
  final List<double> box;
}

class _FaceCluster {
  _FaceCluster(_FaceSample sample)
    : prototypes = <_FaceSample>[sample],
      _samples = <_FaceSample>[sample],
      assetIds = <String>{sample.assetId},
      days = <DateTime>{sample.day};

  final List<_FaceSample> prototypes;
  final List<_FaceSample> _samples;
  final Set<String> assetIds;
  final Set<DateTime> days;

  _FaceSample get bestSample =>
      _samples.reduce((a, b) => a.quality >= b.quality ? a : b);

  Set<int> get coarseKeys => prototypes
      .expand(
        (prototype) => SmartCollectionsEngine._coarseFaceKeys(prototype.vector),
      )
      .toSet();

  double similarityTo(_FaceSample sample) {
    final similarities =
        prototypes
            .map(
              (prototype) => SmartCollectionsEngine._cosine(
                prototype.vector,
                sample.vector,
              ),
            )
            .toList()
          ..sort((a, b) => b.compareTo(a));
    if (similarities.length == 1) return similarities.first;
    return similarities[0] * .75 + similarities[1] * .25;
  }

  void add(_FaceSample sample) {
    if (!assetIds.add(sample.assetId)) return;
    _samples.add(sample);
    days.add(sample.day);
    if (prototypes.length < 5) {
      prototypes.add(sample);
      return;
    }
    final nearest = prototypes
        .map(
          (prototype) =>
              SmartCollectionsEngine._cosine(prototype.vector, sample.vector),
        )
        .reduce(math.max);
    final weakest = prototypes.reduce((a, b) => a.quality <= b.quality ? a : b);
    if (nearest < .72 && sample.quality > weakest.quality * .88) {
      prototypes[prototypes.indexOf(weakest)] = sample;
    }
  }

  void absorb(_FaceCluster other) {
    for (final sample in other._samples) {
      if (!assetIds.contains(sample.assetId)) add(sample);
    }
  }

  String get stableId {
    final ids = assetIds.toList()..sort();
    final orderedSamples = List<_FaceSample>.of(_samples)
      ..sort((a, b) => a.assetId.compareTo(b.assetId));
    final centroid = List<double>.filled(128, 0);
    for (final sample in orderedSamples) {
      for (var index = 0; index < centroid.length; index++) {
        centroid[index] += sample.vector[index];
      }
    }
    final magnitude = math.sqrt(
      centroid.fold<double>(0, (sum, value) => sum + value * value),
    );
    final faceSignature = centroid
        .map((value) => magnitude == 0 ? 0 : (value / magnitude * 64).round())
        .join(',');
    return 'person-${_stableHash('${ids.take(24).join('|')}#$faceSignature')}';
  }

  double get averageCohesion {
    if (_samples.length < 2) return 0;
    var total = 0.0;
    var count = 0;
    for (final sample in _samples) {
      final others = prototypes
          .where((prototype) => prototype != sample)
          .toList();
      if (others.isEmpty) continue;
      total += others
          .map(
            (prototype) =>
                SmartCollectionsEngine._cosine(prototype.vector, sample.vector),
          )
          .reduce(math.max);
      count += 1;
    }
    return count == 0 ? 0 : (total / count).clamp(0, 1);
  }
}

String _stableHash(String value) {
  var hash = 0xcbf29ce484222325;
  const prime = 0x100000001b3;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * prime) & 0x7fffffffffffffff;
  }
  return hash.toRadixString(36);
}
