import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:lume_gallery/src/smart_collections.dart';
import 'package:photo_manager/photo_manager.dart';

AssetEntity _asset(
  String id,
  DateTime date, {
  String? title,
  String? relativePath,
}) => AssetEntity(
  id: id,
  typeInt: AssetType.image.index,
  width: 3000,
  height: 2200,
  title: title ?? 'IMG_$id.jpg',
  relativePath: relativePath,
  createDateSecond: date.millisecondsSinceEpoch ~/ 1000,
  modifiedDateSecond: date.millisecondsSinceEpoch ~/ 1000,
);

FaceObservation _face(int axis, int variant, {double quality = .95}) {
  final embedding = List<int>.filled(128, 0);
  embedding[axis] = 120;
  embedding[(axis + 1) % 128] = 16 + variant % 5;
  embedding[(axis + 2) % 128] = -12 + variant % 4;
  return FaceObservation(embedding: embedding, quality: quality);
}

PhotoInsight _insight(
  String id, {
  List<FaceObservation> faces = const <FaceObservation>[],
  double? latitude,
  double? longitude,
  double sharpness = .8,
  double brightness = .5,
  double contrast = .6,
  double saturation = .5,
  String? hash,
  bool cameraCaptured = false,
}) => PhotoInsight(
  assetId: id,
  faces: faces,
  latitude: latitude,
  longitude: longitude,
  sharpness: sharpness,
  brightness: brightness,
  contrast: contrast,
  saturation: saturation,
  perceptualHash: hash,
  cameraCaptured: cameraCaptured,
);

Future<SmartCollectionBundle> _build(
  List<AssetEntity> assets,
  Map<String, PhotoInsight> insights, {
  required DateTime now,
  PlaceNameResolver? resolvePlace,
}) => SmartCollectionsEngine.build(
  assets: assets,
  dateOf: (asset) => asset.createDateTime,
  insights: insights,
  resolvePlace: resolvePlace ?? (_, _) async => null,
  now: now,
);

List<String> _peopleFingerprints(SmartCollectionBundle bundle) {
  final values = bundle.people.map((person) {
    final ids = List<String>.of(person.assetIds)..sort();
    return '${person.id}:${ids.join(',')}';
  }).toList()..sort();
  return values;
}

void main() {
  test('le calcul intelligent peut quitter l isolate de l interface', () async {
    final start = DateTime(2025, 1, 1, 10);
    final assets = List<AssetEntity>.generate(
      4,
      (index) => _asset('isolate-$index', start.add(Duration(minutes: index))),
    );
    final insights = <String, PhotoInsight>{
      for (final asset in assets)
        asset.id: _insight(
          asset.id,
          hash: asset.id.endsWith('1')
              ? '0000000000000001'
              : 'f0f0f0f0f0f0f0f0',
        ),
    };

    final bundle = await Isolate.run(
      () => SmartCollectionsEngine.build(
        assets: assets,
        dateOf: (asset) => asset.createDateTime,
        insights: insights,
        resolvePlace: (_, _) async => null,
        now: DateTime(2025, 3, 1),
      ),
    );

    expect(bundle.dailyMoments, hasLength(1));
  });

  test('décode uniquement les observations faciales 128d valides', () {
    final valid = List<int>.generate(128, (index) => index.isEven ? 100 : -100);
    final tooShort = List<int>.filled(127, 0);
    final outOfRange = List<int>.filled(128, 0)..[12] = 128;
    final insight = PhotoInsight.fromNative(<Object?, Object?>{
      'id': 'photo-1',
      'sharpness': .82,
      'brightness': .48,
      'contrast': .67,
      'saturation': .55,
      'perceptualHash': '0f0f0f0f0f0f0f0f',
      'cameraCaptured': true,
      'faces': <Object?>[
        <Object?, Object?>{'embedding': valid, 'quality': .91},
        <Object?, Object?>{'embedding': tooShort, 'quality': .9},
        <Object?, Object?>{'embedding': outOfRange, 'quality': .9},
      ],
    });

    expect(insight.faces, hasLength(1));
    expect(insight.faces.single.embedding, valid);
    expect(insight.faces.single.quality, closeTo(.91, .001));
    expect(insight.sharpness, closeTo(.82, .001));
    expect(insight.perceptualHash, '0f0f0f0f0f0f0f0f');
    expect(insight.cameraCaptured, isTrue);
  });

  test('le regroupement des personnes est indépendant de l’ordre', () async {
    final start = DateTime(2025, 1, 1);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    for (var index = 0; index < 20; index++) {
      for (final person in <int>[0, 32]) {
        final id = 'p$person-$index';
        final asset = _asset(
          id,
          start.add(Duration(hours: index * 2 + person)),
        );
        assets.add(asset);
        insights[id] = _insight(
          id,
          faces: <FaceObservation>[_face(person, index)],
        );
      }
    }
    final normal = await _build(assets, insights, now: DateTime(2025, 3, 1));
    final reversed = await _build(
      assets.reversed.toList(),
      insights,
      now: DateTime(2025, 3, 1),
    );

    expect(normal.people, hasLength(2));
    expect(
      normal.people.every((person) => person.assetIds.length == 20),
      isTrue,
    );
    expect(_peopleFingerprints(reversed), _peopleFingerprints(normal));
  });

  test(
    'deux personnes toujours ensemble gardent des identites distinctes',
    () async {
      final start = DateTime(2025, 1, 1);
      final assets = <AssetEntity>[];
      final insights = <String, PhotoInsight>{};
      for (var index = 0; index < 24; index++) {
        final id = 'couple-$index';
        assets.add(_asset(id, start.add(Duration(days: index))));
        insights[id] = _insight(
          id,
          faces: <FaceObservation>[_face(0, index), _face(48, index)],
        );
      }

      final bundle = await _build(assets, insights, now: DateTime(2025, 3, 1));

      expect(bundle.people, hasLength(2));
      expect(bundle.people.map((person) => person.id).toSet(), hasLength(2));
      expect(
        bundle.people.every((person) => person.assetIds.length == 24),
        isTrue,
      );
    },
  );

  test('propose aussi une personne presente sur huit photos', () async {
    final start = DateTime(2025, 1, 1);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    for (var index = 0; index < 8; index++) {
      final id = 'friend-$index';
      assets.add(_asset(id, start.add(Duration(days: index))));
      insights[id] = _insight(id, faces: <FaceObservation>[_face(12, index)]);
    }

    final bundle = await _build(assets, insights, now: DateTime(2025, 3, 1));

    expect(bundle.people, hasLength(1));
    expect(bundle.people.single.assetIds, hasLength(8));
  });

  test('un visage de mauvaise qualité ne pollue pas une personne', () async {
    final start = DateTime(2025, 1, 1);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    for (var index = 0; index < 20; index++) {
      final id = 'good-$index';
      assets.add(_asset(id, start.add(Duration(days: index))));
      insights[id] = _insight(id, faces: <FaceObservation>[_face(0, index)]);
    }
    assets.add(_asset('noise', start.add(const Duration(days: 21))));
    insights['noise'] = _insight(
      'noise',
      faces: <FaceObservation>[_face(0, 2, quality: .05)],
    );

    final bundle = await _build(assets, insights, now: DateTime(2025, 3, 1));
    expect(bundle.people, hasLength(1));
    expect(bundle.people.single.assetIds, hasLength(20));
    expect(bundle.people.single.assetIds, isNot(contains('noise')));
  });

  test(
    'deux visages identiques dans une photo ne comptent qu’une photo',
    () async {
      final start = DateTime(2025, 1, 1);
      final assets = <AssetEntity>[];
      final insights = <String, PhotoInsight>{};
      for (var index = 0; index < 7; index++) {
        final id = 'photo-$index';
        assets.add(_asset(id, start.add(Duration(days: index))));
        insights[id] = _insight(
          id,
          faces: index == 6
              ? <FaceObservation>[_face(0, index), _face(0, index)]
              : <FaceObservation>[_face(0, index)],
        );
      }

      final bundle = await _build(assets, insights, now: DateTime(2025, 3, 1));
      expect(bundle.people, isEmpty);
    },
  );

  test('déduplique une rafale avec le hash perceptuel', () {
    final day = DateTime(2025, 7, 18, 8);
    final assets = <AssetEntity>[
      _asset('best', day),
      _asset('burst', day.add(const Duration(minutes: 1))),
      _asset('other-a', day.add(const Duration(minutes: 10))),
      _asset('other-b', day.add(const Duration(minutes: 20))),
    ];
    final insights = <String, PhotoInsight>{
      'best': _insight('best', sharpness: .96, hash: '0000000000000000'),
      'burst': _insight('burst', sharpness: .18, hash: '0000000000000001'),
      'other-a': _insight('other-a', hash: 'f0f0f0f0f0f0f0f0'),
      'other-b': _insight('other-b', hash: '0f0f0f0f0f0f0f0f'),
    };
    final moments = SmartCollectionsEngine.buildDailyMoments(
      assets,
      (asset) => asset.createDateTime,
      insights: insights,
    );

    expect(moments, hasLength(1));
    expect(
      moments.single.assetIds,
      unorderedEquals(<String>['best', 'burst', 'other-a', 'other-b']),
    );
    expect(
      moments.single.highlightAssetIds,
      unorderedEquals(<String>['best', 'other-a', 'other-b']),
    );
  });

  test(
    'ne propose que trois belles journees et les renouvelle demain',
    () async {
      const hashes = <String>[
        '0000000000000000',
        'ffffffffffffffff',
        'aaaaaaaaaaaaaaaa',
        '5555555555555555',
        'f0f0f0f0f0f0f0f0',
        '0f0f0f0f0f0f0f0f',
      ];
      final assets = <AssetEntity>[];
      final insights = <String, PhotoInsight>{};
      for (var day = 0; day < 9; day++) {
        final start = DateTime(2024, 1, day + 1, 10);
        for (var index = 0; index < hashes.length; index++) {
          final id = 'strong-$day-$index';
          assets.add(_asset(id, start.add(Duration(minutes: index * 12))));
          insights[id] = _insight(
            id,
            faces: <FaceObservation>[_face(day, index)],
            latitude: 45.75 + day * .001,
            longitude: 4.83,
            hash: hashes[index],
          );
        }
      }

      final today = SmartCollectionsEngine.buildDailyMoments(
        assets,
        (asset) => asset.createDateTime,
        insights: insights,
        now: DateTime(2025, 3, 10),
      );
      final tomorrow = SmartCollectionsEngine.buildDailyMoments(
        assets,
        (asset) => asset.createDateTime,
        insights: insights,
        now: DateTime(2025, 3, 11),
      );

      expect(today, hasLength(3));
      expect(tomorrow, hasLength(3));
      expect(
        today
            .map((moment) => moment.date)
            .toSet()
            .intersection(tomorrow.map((moment) => moment.date).toSet()),
        isEmpty,
      );
      expect(today.every((moment) => moment.assetIds.length == 6), isTrue);
      expect(
        today.every((moment) => moment.highlightAssetIds.length == 3),
        isTrue,
      );
      final bundle = await _build(assets, insights, now: DateTime(2025, 3, 10));
      expect(bundle.reviveToday, isNotNull);
      expect(bundle.reviveToday!.assetIds, hasLength(6));
      expect(
        bundle.dailyMoments.map((moment) => moment.date),
        contains(bundle.reviveToday!.date),
      );
    },
  );

  test(
    'ecarte recus et pochettes mais garde une photo appareil telechargee',
    () {
      const hashes = <String>[
        '0000000000000000',
        'ffffffffffffffff',
        'aaaaaaaaaaaaaaaa',
        '5555555555555555',
        'f0f0f0f0f0f0f0f0',
      ];
      final assets = <AssetEntity>[];
      final insights = <String, PhotoInsight>{};
      final receiptDay = DateTime(2024, 2, 2, 12);
      for (var index = 0; index < 5; index++) {
        final receiptId = 'receipt-$index';
        assets.add(
          _asset(
            receiptId,
            receiptDay.add(Duration(minutes: index * 5)),
            title: 'receipt_$index.jpg',
          ),
        );
        insights[receiptId] = _insight(
          receiptId,
          saturation: .03,
          hash: hashes[index],
        );
      }
      final coverDay = DateTime(2024, 2, 3, 12);
      for (var index = 0; index < 5; index++) {
        final coverId = 'cover-$index';
        assets.add(
          _asset(
            coverId,
            coverDay.add(Duration(minutes: index * 5)),
            title: 'cover_$index.jpg',
            relativePath: 'Download/Music/',
          ),
        );
        insights[coverId] = _insight(coverId, hash: hashes[index]);
      }
      final cameraDay = DateTime(2024, 2, 4, 12);
      for (var index = 0; index < 5; index++) {
        final cameraId = 'camera-download-$index';
        assets.add(
          _asset(
            cameraId,
            cameraDay.add(Duration(minutes: index * 8)),
            title: 'vacances_recue_$index.jpg',
            relativePath: 'Download/',
          ),
        );
        insights[cameraId] = _insight(
          cameraId,
          hash: hashes[index],
          cameraCaptured: true,
        );
      }

      final moments = SmartCollectionsEngine.buildDailyMoments(
        assets,
        (asset) => asset.createDateTime,
        insights: insights,
        now: DateTime(2025, 3, 10),
      );

      expect(moments, hasLength(1));
      expect(
        moments.single.assetIds,
        everyElement(startsWith('camera-download-')),
      );
      expect(moments.single.assetIds, hasLength(5));
    },
  );

  test('ne fabrique aucun moment fort avec du contenu faible', () {
    final day = DateTime(2024, 3, 3, 11);
    final assets = List<AssetEntity>.generate(
      6,
      (index) => _asset(
        'invoice-$index',
        day.add(Duration(minutes: index * 4)),
        title: 'invoice_$index.jpg',
        relativePath: 'Documents/',
      ),
    );
    final moments = SmartCollectionsEngine.buildDailyMoments(
      assets,
      (asset) => asset.createDateTime,
      insights: <String, PhotoInsight>{
        for (final asset in assets)
          asset.id: _insight(asset.id, saturation: .02),
      },
      now: DateTime(2025, 3, 10),
    );

    expect(moments, isEmpty);
  });

  test('un point GPS aberrant ne casse pas le souvenir', () async {
    final now = DateTime(2025, 7, 20, 12);
    final start = DateTime(2025, 7, 10, 8);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    final localIds = <String>[];
    for (var index = 0; index < 8; index++) {
      final id = 'lyon-$index';
      localIds.add(id);
      assets.add(_asset(id, start.add(Duration(hours: index * 3))));
      insights[id] = _insight(
        id,
        faces: <FaceObservation>[_face(0, index)],
        latitude: 45.75 + (index % 3) * .002,
        longitude: 4.83 + (index % 2) * .002,
      );
    }
    assets.add(_asset('gps-error', start.add(const Duration(hours: 10))));
    insights['gps-error'] = _insight(
      'gps-error',
      latitude: 40.7128,
      longitude: -74.006,
    );
    assets.add(
      _asset('without-gps', start.add(const Duration(hours: 9, minutes: 10))),
    );
    insights['without-gps'] = _insight('without-gps');

    final bundle = await _build(
      assets.reversed.toList(),
      insights,
      now: now,
      resolvePlace: (latitude, longitude) async =>
          latitude > 45 && longitude > 4 && longitude < 5.5
          ? 'Lyon'
          : 'New York',
    );
    final lyon = bundle.memories.firstWhere(
      (memory) => memory.title.contains('Lyon'),
    );
    expect(lyon.assetIds, containsAll(localIds));
    expect(lyon.assetIds, contains('without-gps'));
    expect(lyon.assetIds, isNot(contains('gps-error')));
  });

  test('un souvenir de moins de deux jours reste en attente', () async {
    final now = DateTime(2025, 7, 20, 12);
    final start = now.subtract(const Duration(hours: 36));
    final assets = List<AssetEntity>.generate(
      8,
      (index) => _asset('recent-$index', start.add(Duration(hours: index * 2))),
    );
    final insights = <String, PhotoInsight>{
      for (final asset in assets)
        asset.id: _insight(asset.id, latitude: 45.764, longitude: 4.8357),
    };
    final bundle = await _build(
      assets,
      insights,
      now: now,
      resolvePlace: (_, _) async => 'Lyon',
    );

    expect(
      bundle.memories.where(
        (memory) => memory.kind != SmartMemoryKind.nostalgia,
      ),
      isEmpty,
    );
  });

  test('un week-end dense existe même sans GPS', () async {
    final now = DateTime(2025, 8, 20);
    final start = DateTime(2025, 7, 12, 9);
    final assets = List<AssetEntity>.generate(
      12,
      (index) =>
          _asset('weekend-$index', start.add(Duration(hours: index * 3))),
    );
    final insights = <String, PhotoInsight>{
      for (var index = 0; index < assets.length; index++)
        assets[index].id: _insight(
          assets[index].id,
          faces: <FaceObservation>[_face(0, index)],
        ),
    };
    final bundle = await _build(assets, insights, now: now);
    final expectedIds = assets.map((asset) => asset.id).toSet();

    expect(
      bundle.memories.any(
        (memory) => expectedIds.every(memory.assetIds.contains),
      ),
      isTrue,
    );
  });

  test('deux evenements au meme endroit restent separes', () async {
    final day = DateTime(2025, 6, 14, 9);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    for (var index = 0; index < 6; index++) {
      final morningId = 'morning-$index';
      final eveningId = 'evening-$index';
      assets.add(_asset(morningId, day.add(Duration(minutes: index * 10))));
      assets.add(
        _asset(eveningId, day.add(Duration(hours: 9, minutes: index * 10))),
      );
      insights[morningId] = _insight(
        morningId,
        latitude: 45.764,
        longitude: 4.8357,
      );
      insights[eveningId] = _insight(
        eveningId,
        latitude: 45.764,
        longitude: 4.8357,
      );
    }
    assets.add(_asset('unrelated', day.add(const Duration(hours: 4))));
    insights['unrelated'] = _insight('unrelated');

    final bundle = await _build(
      assets.reversed.toList(),
      insights,
      now: DateTime(2025, 8, 1),
      resolvePlace: (_, _) async => 'Lyon',
    );
    final morning = bundle.memories.firstWhere(
      (memory) => memory.assetIds.contains('morning-0'),
    );

    expect(morning.assetIds, isNot(contains('unrelated')));
    expect(morning.assetIds.where((id) => id.startsWith('evening-')), isEmpty);
  });

  test(
    'une image telechargee sans rapport reste hors de l evenement',
    () async {
      final start = DateTime(2025, 6, 14, 9);
      final assets = <AssetEntity>[];
      final insights = <String, PhotoInsight>{};
      for (var index = 0; index < 6; index++) {
        final id = 'event-$index';
        assets.add(_asset(id, start.add(Duration(minutes: index * 10))));
        insights[id] = _insight(id, latitude: 45.764, longitude: 4.8357);
      }
      assets.add(
        _asset(
          'downloaded-noise',
          start.add(const Duration(minutes: 25)),
          title: 'random-meme.jpg',
          relativePath: 'Download/',
        ),
      );
      insights['downloaded-noise'] = _insight('downloaded-noise');

      final bundle = await _build(
        assets,
        insights,
        now: DateTime(2025, 8, 1),
        resolvePlace: (_, _) async => 'Lyon',
      );
      final event = bundle.memories.firstWhere(
        (memory) => memory.assetIds.contains('event-0'),
      );

      expect(event.assetIds, isNot(contains('downloaded-noise')));
    },
  );

  test(
    'deux seances sans GPS et sans personne commune ne fusionnent pas',
    () async {
      final day = DateTime(2025, 6, 14, 9);
      final assets = <AssetEntity>[];
      final insights = <String, PhotoInsight>{};
      for (var index = 0; index < 6; index++) {
        final firstId = 'first-$index';
        final secondId = 'second-$index';
        assets.add(_asset(firstId, day.add(Duration(minutes: index * 10))));
        assets.add(
          _asset(secondId, day.add(Duration(hours: 4, minutes: index * 10))),
        );
        insights[firstId] = _insight(
          firstId,
          faces: <FaceObservation>[_face(0, index)],
        );
        insights[secondId] = _insight(
          secondId,
          faces: <FaceObservation>[_face(40, index)],
        );
      }

      final bundle = await _build(assets, insights, now: DateTime(2025, 8, 1));
      final first = bundle.memories.firstWhere(
        (memory) => memory.assetIds.contains('first-0'),
      );

      expect(first.assetIds.where((id) => id.startsWith('second-')), isEmpty);
    },
  );

  test('apparie chaque lieu avec le bon lieu le jour suivant', () async {
    final firstDay = DateTime(2025, 6, 14, 9);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    final aIds = <String>[];
    final bIds = <String>[];
    for (var day = 0; day < 2; day++) {
      for (var index = 0; index < 6; index++) {
        final aId = 'a-$day-$index';
        final bId = 'b-$day-$index';
        aIds.add(aId);
        bIds.add(bId);
        assets.add(
          _asset(aId, firstDay.add(Duration(days: day, minutes: index * 10))),
        );
        assets.add(
          _asset(
            bId,
            firstDay.add(Duration(days: day, hours: 9, minutes: index * 10)),
          ),
        );
        insights[aId] = _insight(aId, latitude: 45.764, longitude: 4.8357);
        insights[bId] = _insight(bId, latitude: 45.764, longitude: 4.95);
      }
    }

    final bundle = await _build(
      assets.reversed.toList(),
      insights,
      now: DateTime(2025, 8, 1),
      resolvePlace: (_, longitude) async => longitude < 4.9 ? 'A' : 'B',
    );
    final aMemory = bundle.memories.firstWhere(
      (memory) => memory.assetIds.contains('a-0-0'),
    );

    expect(aMemory.assetIds, containsAll(aIds));
    expect(aMemory.assetIds.where(bIds.contains), isEmpty);
  });

  test('une longue chronologie au domicile ne devient pas un séjour', () async {
    final start = DateTime(2025, 1, 1, 12);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    for (var day = 0; day < 180; day++) {
      final id = 'home-$day';
      assets.add(_asset(id, start.add(Duration(days: day))));
      insights[id] = _insight(
        id,
        latitude: 45.764 + (day % 3 - 1) * .0005,
        longitude: 4.8357 + (day % 5 - 2) * .0005,
      );
    }

    final bundle = await _build(
      assets,
      insights,
      now: DateTime(2025, 8, 20),
      resolvePlace: (_, _) async => 'Maison',
    );

    expect(
      bundle.memories.where(
        (memory) => memory.kind != SmartMemoryKind.nostalgia,
      ),
      isEmpty,
    );
  });

  test('le fallback temporel respecte une contradiction GPS', () async {
    final firstDay = DateTime(2025, 6, 14, 9);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    for (var index = 0; index < 4; index++) {
      final parisId = 'paris-$index';
      final newYorkId = 'new-york-$index';
      assets.add(_asset(parisId, firstDay.add(Duration(minutes: index * 10))));
      assets.add(
        _asset(newYorkId, firstDay.add(Duration(days: 1, minutes: index * 10))),
      );
      insights[parisId] = _insight(
        parisId,
        faces: <FaceObservation>[_face(0, index)],
        latitude: 48.8566,
        longitude: 2.3522,
      );
      insights[newYorkId] = _insight(
        newYorkId,
        faces: <FaceObservation>[_face(0, index + 4)],
        latitude: 40.7128,
        longitude: -74.006,
      );
    }

    final bundle = await _build(assets, insights, now: DateTime(2025, 8, 1));

    expect(
      bundle.memories.any(
        (memory) =>
            memory.assetIds.contains('paris-0') &&
            memory.assetIds.contains('new-york-0'),
      ),
      isFalse,
    );
  });

  test(
    'le GPS seul ne fusionne pas deux activités séparées de plus de 90 minutes',
    () async {
      final start = DateTime(2025, 6, 14, 9);
      final assets = <AssetEntity>[];
      final insights = <String, PhotoInsight>{};
      for (var index = 0; index < 6; index++) {
        final firstId = 'same-place-first-$index';
        final secondId = 'same-place-second-$index';
        assets.add(_asset(firstId, start.add(Duration(minutes: index * 10))));
        assets.add(
          _asset(secondId, start.add(Duration(hours: 3, minutes: index * 10))),
        );
        insights[firstId] = _insight(
          firstId,
          latitude: 45.764,
          longitude: 4.8357,
        );
        insights[secondId] = _insight(
          secondId,
          latitude: 45.764,
          longitude: 4.8357,
        );
      }

      final bundle = await _build(
        assets,
        insights,
        now: DateTime(2025, 8, 1),
        resolvePlace: (_, _) async => 'Lyon',
      );
      final first = bundle.memories.firstWhere(
        (memory) => memory.assetIds.contains('same-place-first-0'),
      );

      expect(
        first.assetIds.where((id) => id.startsWith('same-place-second-')),
        isEmpty,
      );
    },
  );

  test('fusionne les deux fils photo d un meme sejour', () async {
    final start = DateTime(2025, 5, 5, 9);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    final expectedIds = <String>[];
    for (var day = 0; day < 3; day++) {
      for (var index = 0; index < 6; index++) {
        final morningId = 'stay-morning-$day-$index';
        final eveningId = 'stay-evening-$day-$index';
        expectedIds.addAll(<String>[morningId, eveningId]);
        assets.add(
          _asset(
            morningId,
            start.add(Duration(days: day, minutes: index * 10)),
          ),
        );
        assets.add(
          _asset(
            eveningId,
            start.add(Duration(days: day, hours: 6, minutes: index * 10)),
          ),
        );
        insights[morningId] = _insight(
          morningId,
          latitude: 45.764,
          longitude: 4.8357,
        );
        insights[eveningId] = _insight(
          eveningId,
          latitude: 45.94,
          longitude: 4.85,
        );
      }
    }

    final bundle = await _build(
      assets,
      insights,
      now: DateTime(2025, 7, 1),
      resolvePlace: (_, _) async => 'Lyon',
    );
    final stay = bundle.memories.firstWhere(
      (memory) => memory.assetIds.contains('stay-morning-0-0'),
    );

    expect(stay.kind, SmartMemoryKind.trip);
    expect(stay.assetIds, containsAll(expectedIds));
    expect(
      bundle.memories
          .where((memory) => expectedIds.any(memory.assetIds.contains))
          .length,
      1,
    );
  });

  test('un jour peu photographie ne coupe plus le sejour', () async {
    final start = DateTime(2025, 5, 1, 9);
    final assets = <AssetEntity>[];
    final insights = <String, PhotoInsight>{};
    for (final day in <int>[0, 2]) {
      for (var index = 0; index < 6; index++) {
        final id = 'sparse-$day-$index';
        assets.add(
          _asset(id, start.add(Duration(days: day, minutes: index * 10))),
        );
        insights[id] = _insight(id, latitude: 43.2965, longitude: 5.3698);
      }
    }

    final bundle = await _build(
      assets,
      insights,
      now: DateTime(2025, 7, 1),
      resolvePlace: (_, _) async => 'Marseille',
    );
    final stays = bundle.memories.where(
      (memory) => memory.assetIds.any((id) => id.startsWith('sparse-')),
    );

    expect(stays, hasLength(1));
    expect(stays.single.assetIds, hasLength(12));
  });
}
