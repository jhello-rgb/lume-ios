import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lume_gallery/src/gallery_controller.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('crée, modifie et supprime une mini-galerie persistante', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final controller = LumeGalleryController();

    final gallery = await controller.createCustomGallery(
      'Vacances',
      assetIds: const <String>['1', '2'],
    );
    expect(controller.customGalleries.single.name, 'Vacances');

    await controller.addPhotosToCustomGallery(gallery.id, const <String>[
      '2',
      '3',
    ]);
    expect(controller.customGalleries.single.assetIds, <String>['2', '3', '1']);

    await controller.renameCustomGallery(gallery.id, 'Été 2024');
    expect(controller.customGalleries.single.name, 'Été 2024');

    await controller.removePhotosFromCustomGallery(gallery.id, const <String>[
      '2',
    ]);
    expect(controller.customGalleries.single.assetIds, <String>['3', '1']);

    await controller.deleteCustomGallery(gallery.id);
    expect(controller.customGalleries, isEmpty);
    controller.dispose();
  });

  test('utilise deux codes réellement indépendants', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final controller = LumeGalleryController();

    await controller.setPin('1234');
    expect(await controller.setPrivatePin('1234'), isFalse);
    expect(await controller.setPrivatePin('9876'), isTrue);

    controller.lockPrivate();
    expect(controller.unlockPrivateWithPin('1234'), isFalse);
    expect(controller.unlockPrivateWithPin('9876'), isTrue);

    controller.lock();
    expect(controller.unlocked, isFalse);
    expect(controller.privateUnlocked, isFalse);
    expect(controller.unlockWithPin('1234'), isTrue);
    expect(controller.privateUnlocked, isFalse);
    final epoch = controller.mainLockEpoch;
    controller.lock();
    controller.lock();
    expect(controller.mainLockEpoch, epoch + 2);
    controller.dispose();
  });

  test(
    'une photo gardée ne revient pas dans une nouvelle session de tri',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final first = LumeGalleryController();
      await first.markPhotosSortReviewed(const <String>['photo-1']);
      first.dispose();

      final second = LumeGalleryController();
      await second.restoreSortReviewHistory();
      final createdAt = DateTime(2026, 8, 11, 12);
      second.photos.addAll(<AssetEntity>[
        AssetEntity(
          id: 'photo-1',
          typeInt: AssetType.image.index,
          width: 1600,
          height: 1200,
          createDateSecond: createdAt.millisecondsSinceEpoch ~/ 1000,
          modifiedDateSecond: createdAt.millisecondsSinceEpoch ~/ 1000,
          title: 'IMG_1.jpg',
        ),
        AssetEntity(
          id: 'photo-2',
          typeInt: AssetType.image.index,
          width: 1600,
          height: 1200,
          createDateSecond: createdAt.millisecondsSinceEpoch ~/ 1000,
          modifiedDateSecond: createdAt.millisecondsSinceEpoch ~/ 1000,
          title: 'IMG_2.jpg',
        ),
      ]);

      expect(second.isPhotoSortReviewed('photo-1'), isTrue);
      expect(
        second.unreviewedSortPhotos.map((photo) => photo.id),
        const <String>['photo-2'],
      );

      await second.unmarkPhotoSortReviewed('photo-1');
      expect(
        second.unreviewedSortPhotos.map((photo) => photo.id),
        const <String>['photo-1', 'photo-2'],
      );
      second.dispose();
    },
  );

  test('supprime une personne sans supprimer ses photos', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final controller = LumeGalleryController();
    final start = DateTime(2025, 5, 1, 12);
    final assets = List<AssetEntity>.generate(
      4,
      (index) => AssetEntity(
        id: 'portrait-$index',
        typeInt: AssetType.image.index,
        width: 1600,
        height: 1200,
        createDateSecond:
            start.add(Duration(days: index)).millisecondsSinceEpoch ~/ 1000,
        modifiedDateSecond:
            start.add(Duration(days: index)).millisecondsSinceEpoch ~/ 1000,
        title: 'IMG_portrait_$index.jpg',
      ),
    );
    controller.photos.addAll(assets);

    final personId = await controller.separatePhotosAsPerson(
      'source-person',
      assets.map((asset) => asset.id),
    );
    expect(personId, isNotNull);
    expect(controller.personById(personId!), isNotNull);

    await controller.deletePerson(personId);

    expect(controller.personById(personId), isNull);
    expect(controller.peopleCollections, isEmpty);
    expect(controller.hiddenPeopleCollections, isEmpty);
    expect(controller.photos.map((asset) => asset.id), hasLength(4));
    controller.dispose();
  });

  test(
    'continue une analyse native quand l app passe en arriere-plan',
    () async {
      const channel = MethodChannel('fr.lume.gallery/actions');
      final nativeCallStarted = Completer<void>();
      final nativeResult = Completer<Object?>();
      var nativeCallCount = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'getSmartAnalysisCapabilities':
                return <String, Object>{'locationAllowed': true};
              case 'getPhotoInsights':
                nativeCallCount += 1;
                if (!nativeCallStarted.isCompleted) {
                  nativeCallStarted.complete();
                }
                return nativeResult.future;
              default:
                return null;
            }
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final now = DateTime(2025, 6, 1, 12);
      final controller = LumeGalleryController()
        ..permission = PermissionState.authorized
        ..unlocked = true
        ..photos.add(
          AssetEntity(
            id: 'pending-native-photo',
            typeInt: AssetType.image.index,
            width: 1600,
            height: 1200,
            createDateSecond: now.millisecondsSinceEpoch ~/ 1000,
            modifiedDateSecond: now.millisecondsSinceEpoch ~/ 1000,
            title: 'IMG_pending.jpg',
          ),
        );

      final analysis = controller.refreshSmartCollections(force: true);
      await Future.any<void>(<Future<void>>[
        nativeCallStarted.future,
        analysis.then<void>((_) {
          throw StateError(
            'Analyse terminée avant Android: '
            '${controller.smartCollectionsError}',
          );
        }),
      ]).timeout(const Duration(seconds: 5));
      controller.setAppActive(false);
      controller.lock();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(
        controller.analyzingCollections,
        isTrue,
        reason: 'Le verrouillage visuel ne doit pas arrêter le travail local.',
      );
      nativeResult.complete(<Object?>[]);
      await analysis.timeout(const Duration(seconds: 2));
      expect(nativeCallCount, 1);
      expect(controller.analyzingCollections, isFalse);
      controller.dispose();
    },
  );
}
