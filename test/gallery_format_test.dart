import 'package:flutter_test/flutter_test.dart';
import 'package:lume_gallery/src/gallery_format.dart';

void main() {
  group('libellés de la timeline', () {
    final now = DateTime(2026, 8, 9, 18, 30);

    test('utilise des libellés naturels pour les jours récents', () {
      expect(galleryDayLabel(DateTime(2026, 8, 9), now: now), 'Aujourd’hui');
      expect(galleryDayLabel(DateTime(2026, 8, 8), now: now), 'Hier');
    });

    test('affiche le jour et l’année lorsque nécessaire', () {
      expect(
        galleryDayLabel(DateTime(2025, 12, 24), now: now),
        'Mercredi 24 décembre 2025',
      );
    });

    test('accorde correctement le nombre de photos', () {
      expect(galleryCountLabel(1), '1 photo');
      expect(galleryCountLabel(28), '28 photos');
      expect(gallerySectionCountLabel(1), '1 souvenir');
      expect(gallerySectionCountLabel(3), '3 souvenirs');
    });

    test('traduit les dossiers système en noms naturels', () {
      expect(friendlyAlbumName('Camera'), 'Appareil photo');
      expect(friendlyAlbumName('Screenshots'), 'Captures d’écran');
      expect(friendlyAlbumName('Download'), 'Téléchargements');
      expect(friendlyAlbumName('WhatsApp Images'), 'WhatsApp');
    });
  });

  group('date intelligente des téléchargements', () {
    test('récupère une date originale dans un nom WhatsApp', () {
      final result = galleryBestDate(
        DateTime(2026, 7, 29, 18, 42),
        fileName: 'IMG-20200729-WA0012.jpg',
        hasTakenMetadata: false,
      );

      expect(result, DateTime(2020, 7, 29, 18, 42));
    });

    test('récupère aussi l’heure encodée dans une capture', () {
      final result = galleryBestDate(
        DateTime(2026, 8, 9),
        fileName: 'Screenshot_2022-11-19_143512.png',
        hasTakenMetadata: false,
      );

      expect(result, DateTime(2022, 11, 19, 14, 35, 12));
    });

    test('respecte toujours une vraie métadonnée de prise de vue', () {
      final metadata = DateTime(2024, 5, 6, 12, 30);
      final result = galleryBestDate(
        metadata,
        fileName: 'IMG-20200729-WA0012.jpg',
        hasTakenMetadata: true,
      );

      expect(result, metadata);
    });

    test('donne priorite a la date EXIF d un telechargement', () {
      final exif = DateTime(2024, 5, 6, 12, 30);
      final result = galleryEffectiveDate(
        DateTime(2026, 8, 9),
        fileName: 'IMG-20200729-WA0012.jpg',
        relativePath: 'Download/',
        reliableTakenMilliseconds: exif.millisecondsSinceEpoch,
      );

      expect(result, exif);
    });

    test('utilise le nom si un telechargement n a plus d EXIF', () {
      final result = galleryEffectiveDate(
        DateTime(2026, 8, 9, 18, 42),
        fileName: 'IMG-20200729-WA0012.jpg',
        relativePath: 'Pictures/WhatsApp/',
      );

      expect(result, DateTime(2020, 7, 29, 18, 42));
    });

    test('une date choisie dans Lume reste prioritaire', () {
      final manual = DateTime(2023, 1, 2, 10, 15);
      final result = galleryEffectiveDate(
        DateTime(2026, 8, 9),
        fileName: 'IMG-20200729-WA0012.jpg',
        relativePath: 'Download/',
        reliableTakenMilliseconds: DateTime(2024, 5, 6).millisecondsSinceEpoch,
        manualOverrideMilliseconds: manual.millisecondsSinceEpoch,
      );

      expect(result, manual);
    });
  });
}
