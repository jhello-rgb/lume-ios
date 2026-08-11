import 'package:flutter_test/flutter_test.dart';
import 'package:lume_gallery/src/photo_viewer_media.dart';

void main() {
  group('viewer progressive media sizing', () {
    test('keeps landscape previews proportional', () {
      final size = previewSizeFor(width: 4000, height: 3000, longEdge: 1440);

      expect(size.width, 1440);
      expect(size.height, 1080);
    });

    test('keeps portrait previews proportional', () {
      final size = previewSizeFor(width: 3000, height: 4000, longEdge: 1440);

      expect(size.width, 1080);
      expect(size.height, 1440);
    });

    test('uses a safe square when metadata is unavailable', () {
      final size = previewSizeFor(width: 0, height: 0, longEdge: 1440);

      expect(size.width, 1440);
      expect(size.height, 1440);
    });

    test('bounds decoded originals for memory safety', () {
      expect(
        viewerDecodeLongEdge(
          logicalWidth: 412,
          logicalHeight: 915,
          devicePixelRatio: 3,
        ),
        3200,
      );
      expect(
        viewerDecodeLongEdge(
          logicalWidth: 320,
          logicalHeight: 480,
          devicePixelRatio: 1,
        ),
        1600,
      );
    });
  });
}
