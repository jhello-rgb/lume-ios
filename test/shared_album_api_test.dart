import 'package:flutter_test/flutter_test.dart';
import 'package:lume_gallery/src/sharing/shared_album_api.dart';
import 'package:lume_gallery/src/sharing/shared_album_config.dart';
import 'package:lume_gallery/src/sharing/shared_album_models.dart';
import 'package:lume_gallery/src/sharing/shared_albums_controller.dart';

void main() {
  test('le partage est inactif sans configuration', () async {
    var sessionRequested = false;
    final api = SharedAlbumApi(
      config: const SharedAlbumConfig.disabled(),
      sessionProvider: () async {
        sessionRequested = true;
        return null;
      },
    );
    addTearDown(api.close);

    expect(api.isEnabled, isFalse);
    await expectLater(
      api.listAlbums(),
      throwsA(isA<SharedAlbumsDisabledException>()),
    );
    expect(sessionRequested, isFalse);
  });

  test('une URL non chiffree ne peut pas activer le partage', () {
    final config = SharedAlbumConfig(
      projectUrl: Uri.parse('http://example.test'),
      publishableKey: 'cle-publique',
    );

    expect(config.isEnabled, isFalse);
  });

  test('un original prive utilise l endpoint Storage authentifie par JWT', () {
    final config = SharedAlbumConfig(
      projectUrl: Uri.parse('https://projet.supabase.co'),
      publishableKey: 'cle-publique',
    );

    expect(
      config
          .authenticatedObject(
            '00000000-0000-4000-8000-000000000000/originals/'
            '10000000-0000-4000-8000-000000000000',
          )
          .path,
      '/storage/v1/object/lume-shared/'
      '00000000-0000-4000-8000-000000000000/originals/'
      '10000000-0000-4000-8000-000000000000',
    );
  });

  test('les medias partages conservent le chemin de l original', () {
    final media = SharedMedia.fromJson(<String, dynamic>{
      'id': 'media-id',
      'album_id': 'album-id',
      'uploader_id': 'user-id',
      'media_type': 'image',
      'original_name': 'photo.heic',
      'mime_type': 'image/heic',
      'storage_path': 'album-id/originals/media-id',
      'preview_path': 'album-id/previews/media-id',
      'width': 4032,
      'height': 3024,
      'byte_size': 8123456,
      'created_at': '2026-08-10T12:00:00Z',
    });

    expect(media.storagePath, 'album-id/originals/media-id');
    expect(media.previewPath, 'album-id/previews/media-id');
    expect(media.byteSize, 8123456);
  });

  test('un lien Lume restitue exactement le code d invitation', () {
    const token = '0123456789abcdef0123456789abcdef0123456789abcdef';

    expect(extractLumeInviteToken('lume://join?token=$token'), token);
    expect(extractLumeInviteToken('Code : ${token.toUpperCase()}'), token);
    expect(extractLumeInviteToken('code-trop-court'), isNull);
  });

  test('les droits d un membre sont interpretes sans elevation implicite', () {
    final viewer = SharedAlbumMembership.fromJson(<String, dynamic>{
      'album_id': 'album-id',
      'user_id': 'user-id',
      'role': 'viewer',
      'joined_at': '2026-08-10T12:00:00Z',
    });
    final unknown = SharedAlbumMembership.fromJson(<String, dynamic>{
      'album_id': 'album-id',
      'user_id': 'other-user-id',
      'role': 'unexpected',
      'joined_at': '2026-08-10T12:00:00Z',
    });

    expect(viewer.role, SharedAlbumRole.viewer);
    expect(unknown.role, SharedAlbumRole.viewer);
  });
}
