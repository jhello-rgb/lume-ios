import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:photo_manager/photo_manager.dart';

/// A deliberately small cache for the photo viewer.
///
/// The gallery thumbnail remains the instant first frame. This cache starts a
/// sharper, aspect-ratio-preserving preview and resolves the local original in
/// parallel. Keeping only the current photo and its closest neighbours avoids
/// making MediaStore export a whole page of originals at once.
class LumePhotoViewerMedia {
  LumePhotoViewerMedia._();

  static const int _previewLongEdge = 1440;
  static const int _maximumPreviewEntries = 7;
  static const int _maximumFileEntries = 5;
  static const Duration _fileTimeout = Duration(seconds: 20);

  static final LinkedHashMap<String, Future<Uint8List?>> _previews =
      LinkedHashMap<String, Future<Uint8List?>>();
  static final LinkedHashMap<String, Future<File?>> _files =
      LinkedHashMap<String, Future<File?>>();
  static int _warmGeneration = 0;

  static String _key(AssetEntity asset) =>
      '${asset.id}:${asset.modifiedDateSecond}';

  static Future<Uint8List?> preview(AssetEntity asset) {
    final key = _key(asset);
    final cached = _previews.remove(key);
    if (cached != null) {
      _previews[key] = cached;
      return cached;
    }

    final size = previewSizeFor(
      width: asset.width,
      height: asset.height,
      longEdge: _previewLongEdge,
    );
    final future = asset
        .thumbnailDataWithSize(size, quality: 90)
        .timeout(const Duration(seconds: 8));
    _previews[key] = future;
    future.catchError((Object _) {
      if (identical(_previews[key], future)) _previews.remove(key);
      return null;
    });
    _trim(_previews, _maximumPreviewEntries);
    return future;
  }

  static Future<File?> file(AssetEntity asset) {
    final key = _key(asset);
    final cached = _files.remove(key);
    if (cached != null) {
      _files[key] = cached;
      return cached;
    }

    final future = asset.file.timeout(_fileTimeout);
    _files[key] = future;
    future.catchError((Object _) {
      if (identical(_files[key], future)) _files.remove(key);
      return null;
    });
    _trim(_files, _maximumFileEntries);
    return future;
  }

  /// Starts the selected photo immediately, then warms only its direct
  /// neighbours. Work is sequential so MediaStore and the image decoder are
  /// not flooded when the user opens or rapidly swipes through the viewer.
  static void warmAround(List<AssetEntity> photos, int index) {
    if (index < 0 || index >= photos.length) return;
    final generation = ++_warmGeneration;
    unawaited(preview(photos[index]));
    unawaited(file(photos[index]));
    unawaited(_warmNeighbours(photos, index, generation));
  }

  static void cancelWarmup() {
    _warmGeneration += 1;
  }

  static Future<void> _warmNeighbours(
    List<AssetEntity> photos,
    int index,
    int generation,
  ) async {
    for (final neighbour in <int>[index - 1, index + 1]) {
      if (generation != _warmGeneration) return;
      if (neighbour < 0 || neighbour >= photos.length) continue;
      final asset = photos[neighbour];
      try {
        await preview(asset);
        if (generation != _warmGeneration) return;
        await file(asset);
      } catch (_) {
        // One unavailable photo must never prevent the viewer from opening.
      }
    }
  }

  static void _trim<T>(LinkedHashMap<String, Future<T>> cache, int maximum) {
    while (cache.length > maximum) {
      cache.remove(cache.keys.first);
    }
  }
}

/// Returns a thumbnail request that keeps the source ratio. This is important
/// on Android where square requests can be cropped by the media provider.
ThumbnailSize previewSizeFor({
  required int width,
  required int height,
  required int longEdge,
}) {
  if (longEdge <= 0) return const ThumbnailSize.square(1);
  if (width <= 0 || height <= 0) return ThumbnailSize.square(longEdge);
  if (width >= height) {
    return ThumbnailSize(
      longEdge,
      (longEdge * height / width).round().clamp(1, longEdge),
    );
  }
  return ThumbnailSize(
    (longEdge * width / height).round().clamp(1, longEdge),
    longEdge,
  );
}

/// Caps decoded originals to a crisp screen-sized image instead of decoding a
/// 50 MP photo into hundreds of MB. The file itself always stays untouched.
int viewerDecodeLongEdge({
  required double logicalWidth,
  required double logicalHeight,
  required double devicePixelRatio,
  int minimum = 1600,
  int maximum = 3200,
}) {
  final physicalLongEdge =
      (logicalWidth > logicalHeight ? logicalWidth : logicalHeight) *
      devicePixelRatio;
  return (physicalLongEdge * 1.6).round().clamp(minimum, maximum);
}
