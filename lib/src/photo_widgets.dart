import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import 'gallery_format.dart';
import 'photo_editor.dart';
import 'photo_viewer_media.dart';
import 'video_viewer.dart';

const lumeAccent = Color(0xFFC8FF64);
const lumeBackground = Color(0xFF090A0E);
const lumeSurface = Color(0xFF14161D);
const _galleryActionChannel = MethodChannel('fr.lume.gallery/actions');

class LumeThumbnailCache {
  static const int _maximumEntries = 600;
  static const int _maximumResolvedEntries = 64;
  static const Duration _diskLifetime = Duration(hours: 24);
  static final LinkedHashMap<String, Future<Uint8List?>> _items =
      LinkedHashMap<String, Future<Uint8List?>>();
  static final LinkedHashMap<String, Uint8List> _resolved =
      LinkedHashMap<String, Uint8List>();
  static Future<Directory>? _directoryFuture;
  static int _preloadGeneration = 0;

  static void cancelPreload() {
    _preloadGeneration += 1;
  }

  static String _key(AssetEntity asset, int size, int quality) =>
      '${asset.id}:${asset.modifiedDateSecond ?? 0}:$size:$quality';

  static Future<Uint8List?> load(
    AssetEntity asset, {
    int size = 460,
    int quality = 84,
  }) {
    final key = _key(asset, size, quality);
    final cached = _items.remove(key);
    if (cached != null) {
      _items[key] = cached;
      return cached;
    }
    final future = _loadPersistent(
      asset,
      key: key,
      size: size,
      quality: quality,
    );
    _items[key] = future;
    future.then<void>(
      (bytes) {
        if (bytes == null) return;
        _resolved.remove(key);
        _resolved[key] = bytes;
        while (_resolved.length > _maximumResolvedEntries) {
          _resolved.remove(_resolved.keys.first);
        }
      },
      onError: (Object _, StackTrace _) {
        if (identical(_items[key], future)) _items.remove(key);
      },
    );
    if (_items.length > _maximumEntries) {
      _items.remove(_items.keys.first);
    }
    return future;
  }

  /// Returns the latest visible thumbnail synchronously. It lets a hero route
  /// reuse the exact grid pixels on its very first frame.
  static Uint8List? peek(
    AssetEntity asset, {
    int size = 460,
    int quality = 84,
  }) {
    final key = _key(asset, size, quality);
    final bytes = _resolved.remove(key);
    if (bytes != null) _resolved[key] = bytes;
    return bytes;
  }

  static Future<Directory> _cacheDirectory() {
    return _directoryFuture ??= () async {
      final path = await _galleryActionChannel.invokeMethod<String>(
        'getThumbnailCacheDirectory',
      );
      final directory = Directory(
        path ?? '${Directory.systemTemp.path}/lume_thumbnails_v2',
      );
      await directory.create(recursive: true);
      Future<void>(() async {
        final expiration = DateTime.now().subtract(_diskLifetime);
        await for (final entity in directory.list()) {
          if (entity is! File) continue;
          try {
            if ((await entity.lastModified()).isBefore(expiration)) {
              await entity.delete();
            }
          } catch (_) {
            // Android can clear its cache while Lume is starting.
          }
        }
      });
      return directory;
    }();
  }

  static Future<Uint8List?> _loadPersistent(
    AssetEntity asset, {
    required String key,
    required int size,
    required int quality,
  }) async {
    File? cacheFile;
    try {
      final directory = await _cacheDirectory();
      final fileName = '${sha1.convert(utf8.encode(key))}.thumb';
      cacheFile = File('${directory.path}${Platform.pathSeparator}$fileName');
      if (await cacheFile.exists()) {
        final age = DateTime.now().difference(await cacheFile.lastModified());
        if (age <= _diskLifetime) return cacheFile.readAsBytes();
        await cacheFile.delete();
      }
    } catch (_) {
      cacheFile = null;
    }

    final bytes = await asset.thumbnailDataWithSize(
      ThumbnailSize.square(size),
      quality: quality,
    );
    if (bytes != null && cacheFile != null) {
      File? temporary;
      try {
        temporary = File(
          '${cacheFile.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
        );
        await temporary.writeAsBytes(bytes, flush: false);
        try {
          await temporary.rename(cacheFile.path);
        } on FileSystemException {
          // On Android the rename is atomic. Keep an already valid file if a
          // native background worker won the race; otherwise replace it.
          var keepExisting = false;
          if (await cacheFile.exists()) {
            final age = DateTime.now().difference(
              await cacheFile.lastModified(),
            );
            keepExisting = age <= _diskLifetime && await cacheFile.length() > 0;
          }
          if (!keepExisting) await temporary.copy(cacheFile.path);
        }
      } catch (_) {
        // The in-memory thumbnail is still usable if disk caching fails.
      } finally {
        if (temporary != null && await temporary.exists()) {
          await temporary.delete();
        }
      }
    }
    return bytes;
  }

  static Future<bool> preload(
    List<AssetEntity> assets, {
    ValueChanged<double>? onProgress,
  }) async {
    if (assets.isEmpty) {
      onProgress?.call(1);
      return true;
    }
    final generation = ++_preloadGeneration;
    var nextIndex = 0;
    var completed = 0;
    // Les photos les plus récentes correspondent au haut de la photothèque :
    // elles doivent devenir nettes avant les anciennes pendant la préparation.
    final ordered = List<AssetEntity>.of(assets, growable: false);

    Future<void> worker() async {
      while (true) {
        if (generation != _preloadGeneration) return;
        final index = nextIndex;
        if (index >= ordered.length) return;
        nextIndex += 1;
        try {
          await load(ordered[index]);
        } catch (_) {
          // A corrupt photo must not block the rest of the gallery.
        }
        if (generation != _preloadGeneration) return;
        completed += 1;
        if (completed == ordered.length || completed % 8 == 0) {
          onProgress?.call(completed / ordered.length);
        }
      }
    }

    await Future.wait<void>(List<Future<void>>.generate(4, (_) => worker()));
    return generation == _preloadGeneration && completed == ordered.length;
  }
}

class PhotoThumbnail extends StatefulWidget {
  const PhotoThumbnail({
    super.key,
    required this.asset,
    this.onTap,
    this.onLongPress,
    this.borderRadius = 12,
    this.heroEnabled = true,
    this.thumbnailSize = 460,
    this.quality = 84,
    this.selectionMode = false,
    this.selected = false,
  });

  final AssetEntity asset;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double borderRadius;
  final bool heroEnabled;
  final int thumbnailSize;
  final int quality;
  final bool selectionMode;
  final bool selected;

  @override
  State<PhotoThumbnail> createState() => _PhotoThumbnailState();
}

class _PhotoThumbnailState extends State<PhotoThumbnail> {
  late Future<Uint8List?> _thumbnail;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PhotoThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id ||
        oldWidget.thumbnailSize != widget.thumbnailSize ||
        oldWidget.quality != widget.quality) {
      _load();
    }
  }

  void _load() {
    _thumbnail = LumeThumbnailCache.load(
      widget.asset,
      size: widget.thumbnailSize,
      quality: widget.quality,
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget image = FutureBuilder<Uint8List?>(
      future: _thumbnail,
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          return Image.memory(
            snapshot.data!,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.high,
          );
        }
        return const _PhotoPlaceholder();
      },
    );
    if (widget.heroEnabled) {
      image = Hero(
        tag: 'lume-photo-${widget.asset.id}',
        transitionOnUserGestures: true,
        child: image,
      );
    }

    final interactive = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: !interactive ? null : (_) => setState(() => _pressed = true),
      onTapCancel: !interactive ? null : () => setState(() => _pressed = false),
      onTapUp: widget.onTap == null
          ? null
          : (_) {
              setState(() => _pressed = false);
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              setState(() => _pressed = false);
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _pressed ? .965 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ColoredBox(color: lumeSurface, child: image),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                color: widget.selected
                    ? lumeAccent.withValues(alpha: .22)
                    : Colors.transparent,
              ),
              if (widget.selectionMode)
                Positioned(
                  top: 7,
                  right: 7,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 25,
                    height: 25,
                    decoration: BoxDecoration(
                      color: widget.selected
                          ? lumeAccent
                          : const Color(0x99000000),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: widget.selected ? lumeAccent : Colors.white,
                        width: 1.8,
                      ),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(color: Color(0x66000000), blurRadius: 8),
                      ],
                    ),
                    child: widget.selected
                        ? const Icon(
                            Icons.check_rounded,
                            color: Color(0xFF11150C),
                            size: 18,
                          )
                        : null,
                  ),
                ),
              if (widget.asset.type == AssetType.video)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xC9000000),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 13,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          _videoDuration(widget.asset.duration),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[Color(0xFF1E212B), Color(0xFF111319)],
      ),
    ),
    child: const Center(
      child: Icon(Icons.image_outlined, color: Color(0xFF4D5260), size: 24),
    ),
  );
}

Future<void> openPhotoViewer(
  BuildContext context, {
  required List<AssetEntity> photos,
  required int initialIndex,
}) async {
  if (photos.isEmpty || initialIndex < 0 || initialIndex >= photos.length) {
    return;
  }
  final selected = photos[initialIndex];
  HapticFeedback.selectionClick();
  if (selected.type == AssetType.video) {
    for (final nearbyIndex in <int>[initialIndex - 1, initialIndex + 1]) {
      if (nearbyIndex >= 0 && nearbyIndex < photos.length) {
        final nearby = photos[nearbyIndex];
        if (nearby.type == AssetType.video) LumeVideoPreloader.warm(nearby);
      }
    }
    await openLumeVideoViewer(context, asset: selected);
    return;
  }
  final imagePhotos = photos
      .where((asset) => asset.type == AssetType.image)
      .toList(growable: false);
  final imageIndex = imagePhotos.indexWhere((asset) => asset.id == selected.id);
  if (imageIndex < 0) return;
  // Start both progressive layers before the route transition. In most cases
  // the already-cached gallery thumbnail is therefore visible on frame one.
  LumeThumbnailCache.load(selected);
  LumePhotoViewerMedia.warmAround(imagePhotos, imageIndex);
  await Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 360),
      reverseTransitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (_, animation, secondaryAnimation) =>
          PhotoViewer(photos: imagePhotos, initialIndex: imageIndex),
      transitionsBuilder: (_, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ),
          child: child,
        );
      },
    ),
  );
}

String _videoDuration(int totalSeconds) {
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds ~/ 60).remainder(60).toString().padLeft(2, '0');
  final seconds = totalSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

class PhotoViewer extends StatefulWidget {
  const PhotoViewer({
    super.key,
    required this.photos,
    required this.initialIndex,
  });

  final List<AssetEntity> photos;
  final int initialIndex;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> with WidgetsBindingObserver {
  late final PageController _pageController;
  late int _index;
  bool _showChrome = true;
  bool _actionBusy = false;
  bool _appActive = true;

  AssetEntity get _asset => widget.photos[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _pageController = PageController(initialPage: _index);
    WidgetsBinding.instance.addObserver(this);
    LumePhotoViewerMedia.warmAround(widget.photos, _index);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LumePhotoViewerMedia.cancelWarmup();
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_appActive == active) return;
    _appActive = active;
    if (!mounted) return;
    setState(() {});
    if (active) {
      LumePhotoViewerMedia.warmAround(widget.photos, _index);
    } else {
      LumePhotoViewerMedia.cancelWarmup();
    }
  }

  Future<void> _shareAsset() async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      await _galleryActionChannel.invokeMethod<void>(
        'shareImages',
        <String, Object>{
          'ids': <String>[_asset.id],
        },
      );
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible de partager cette photo.')),
        );
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _toggleFavorite() async {
    if (_actionBusy || (!Platform.isAndroid && !Platform.isIOS)) return;
    final current = _asset;
    setState(() => _actionBusy = true);
    try {
      final updated = Platform.isIOS
          ? await PhotoManager.editor.darwin.favoriteAsset(
              entity: current,
              favorite: !current.isFavorite,
            )
          : await PhotoManager.editor.android.favoriteAsset(
              entity: current,
              favorite: !current.isFavorite,
            );
      if (!mounted) return;
      setState(() => widget.photos[_index] = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated.isFavorite ? 'Ajoutée aux favoris' : 'Retirée des favoris',
          ),
          duration: const Duration(seconds: 1),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible de modifier les favoris.')),
        );
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _editAsset() async {
    if (_actionBusy) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => PhotoEditorPage(asset: _asset)),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nouvelle photo enregistrée dans Lume › Éditions'),
        ),
      );
    }
  }

  Future<void> _deleteAsset() async {
    if (_actionBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: const Text('Supprimer cette photo ?'),
        content: Text(
          Platform.isIOS
              ? 'Elle sera supprimée de Photos après la confirmation Apple.'
              : 'Elle sera supprimée de ce téléphone après la confirmation Android.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF6B7A),
              foregroundColor: Colors.black,
            ),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _actionBusy = true);
    try {
      final deleted = await PhotoManager.editor.deleteWithIds(<String>[
        _asset.id,
      ]);
      if (deleted.isNotEmpty && mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          PageView.builder(
            controller: _pageController,
            itemCount: widget.photos.length,
            onPageChanged: (value) {
              HapticFeedback.selectionClick();
              setState(() => _index = value);
              LumePhotoViewerMedia.warmAround(widget.photos, value);
            },
            itemBuilder: (context, index) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _showChrome = !_showChrome),
              child: _FullResolutionPhoto(
                key: ValueKey<String>(widget.photos[index].id),
                asset: widget.photos[index],
                heroEnabled: index == widget.initialIndex,
                active: _appActive && index == _index,
              ),
            ),
          ),
          IgnorePointer(
            ignoring: !_showChrome,
            child: AnimatedOpacity(
              opacity: _showChrome ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              child: _ViewerTopBar(
                index: _index,
                total: widget.photos.length,
                onBack: () => Navigator.of(context).pop(),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              ignoring: !_showChrome,
              child: AnimatedSlide(
                offset: _showChrome ? Offset.zero : const Offset(0, .3),
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: _showChrome ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: Container(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      60,
                      24,
                      18 + bottomPadding,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[Colors.transparent, Color(0xE6000000)],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _ViewerActionBar(
                          asset: _asset,
                          disabled: _actionBusy,
                          onShare: _shareAsset,
                          onFavorite: _toggleFavorite,
                          onEdit: _editAsset,
                          onDelete: _deleteAsset,
                        ),
                        const SizedBox(height: 18),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _PhotoMeta(asset: _asset),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FullResolutionPhoto extends StatefulWidget {
  const _FullResolutionPhoto({
    super.key,
    required this.asset,
    required this.heroEnabled,
    required this.active,
  });

  final AssetEntity asset;
  final bool heroEnabled;
  final bool active;

  @override
  State<_FullResolutionPhoto> createState() => _FullResolutionPhotoState();
}

class _FullResolutionPhotoState extends State<_FullResolutionPhoto> {
  Uint8List? _initialThumbnail;
  late Future<Uint8List?> _thumbnail;
  late Future<Uint8List?> _preview;
  Future<File?>? _file;

  @override
  void initState() {
    super.initState();
    _loadMedia(reset: true);
  }

  @override
  void didUpdateWidget(covariant _FullResolutionPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _loadMedia(reset: true);
    } else if (widget.active && !oldWidget.active) {
      _file ??= LumePhotoViewerMedia.file(widget.asset);
    } else if (!widget.active && oldWidget.active) {
      _file = null;
    }
  }

  void _loadMedia({required bool reset}) {
    _initialThumbnail = LumeThumbnailCache.peek(widget.asset);
    _thumbnail = LumeThumbnailCache.load(widget.asset);
    _preview = LumePhotoViewerMedia.preview(widget.asset);
    if (reset) _file = null;
    if (widget.active) _file = LumePhotoViewerMedia.file(widget.asset);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final decodeLongEdge = viewerDecodeLongEdge(
      logicalWidth: media.size.width,
      logicalHeight: media.size.height,
      devicePixelRatio: media.devicePixelRatio,
    );
    final landscape = widget.asset.width >= widget.asset.height;
    final sourceLongEdge = landscape ? widget.asset.width : widget.asset.height;
    final boundedLongEdge = sourceLongEdge <= 0
        ? decodeLongEdge
        : (sourceLongEdge < decodeLongEdge ? sourceLongEdge : decodeLongEdge);

    Widget content = InteractiveViewer(
      minScale: 1,
      maxScale: 5,
      clipBehavior: Clip.none,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const _PhotoPlaceholder(),
          _ViewerMemoryLayer(
            future: _thumbnail,
            initialData: _initialThumbnail,
            duration: const Duration(milliseconds: 100),
          ),
          _ViewerMemoryLayer(
            future: _preview,
            duration: const Duration(milliseconds: 180),
          ),
          if (widget.active && _file != null)
            FutureBuilder<File?>(
              future: _file,
              builder: (context, snapshot) {
                final file = snapshot.data;
                if (file == null) return const SizedBox.shrink();
                return Image.file(
                  file,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  gaplessPlayback: true,
                  cacheWidth: landscape ? boundedLongEdge : null,
                  cacheHeight: landscape ? null : boundedLongEdge,
                  frameBuilder: _viewerFrameBuilder(
                    const Duration(milliseconds: 220),
                  ),
                  errorBuilder: (_, error, stack) => const SizedBox.shrink(),
                );
              },
            ),
        ],
      ),
    );

    if (widget.heroEnabled) {
      content = Hero(
        tag: 'lume-photo-${widget.asset.id}',
        transitionOnUserGestures: true,
        child: content,
      );
    }
    return ColoredBox(color: Colors.black, child: content);
  }
}

class _ViewerMemoryLayer extends StatelessWidget {
  const _ViewerMemoryLayer({
    required this.future,
    required this.duration,
    this.initialData,
  });

  final Future<Uint8List?> future;
  final Duration duration;
  final Uint8List? initialData;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: future,
    initialData: initialData,
    builder: (context, snapshot) {
      final bytes = snapshot.data;
      if (bytes == null) return const SizedBox.shrink();
      return Image.memory(
        bytes,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        frameBuilder: _viewerFrameBuilder(duration),
        errorBuilder: (_, error, stack) => const SizedBox.shrink(),
      );
    },
  );
}

ImageFrameBuilder _viewerFrameBuilder(Duration duration) {
  return (context, child, frame, wasSynchronouslyLoaded) {
    if (wasSynchronouslyLoaded) return child;
    return AnimatedOpacity(
      opacity: frame == null ? 0 : 1,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: child,
    );
  };
}

class _ViewerTopBar extends StatelessWidget {
  const _ViewerTopBar({
    required this.index,
    required this.total,
    required this.onBack,
  });

  final int index;
  final int total;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: Container(
      padding: EdgeInsets.fromLTRB(
        12,
        MediaQuery.paddingOf(context).top + 8,
        16,
        26,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xD9000000), Colors.transparent],
        ),
      ),
      child: Row(
        children: <Widget>[
          _GlassIconButton(icon: Icons.arrow_back_rounded, onTap: onBack),
          const Spacer(),
          Text(
            '${index + 1} / $total',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: .3,
            ),
          ),
        ],
      ),
    ),
  );
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: .1),
    shape: const CircleBorder(),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: SizedBox.square(
        dimension: 46,
        child: Icon(icon, color: Colors.white, size: 23),
      ),
    ),
  );
}

class _ViewerActionBar extends StatelessWidget {
  const _ViewerActionBar({
    required this.asset,
    required this.disabled,
    required this.onShare,
    required this.onFavorite,
    required this.onEdit,
    required this.onDelete,
  });

  final AssetEntity asset;
  final bool disabled;
  final VoidCallback onShare;
  final VoidCallback onFavorite;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
    height: 66,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: Colors.white.withValues(alpha: .09)),
    ),
    child: Row(
      children: <Widget>[
        _ViewerAction(
          icon: Icons.share_rounded,
          label: 'Partager',
          onTap: disabled ? null : onShare,
        ),
        _ViewerAction(
          icon: asset.isFavorite
              ? Icons.star_rounded
              : Icons.star_outline_rounded,
          label: asset.isFavorite ? 'Favori' : 'Ajouter',
          color: asset.isFavorite ? lumeAccent : Colors.white,
          onTap: disabled ? null : onFavorite,
        ),
        _ViewerAction(
          icon: Icons.tune_rounded,
          label: 'Modifier',
          color: const Color(0xFFB8A4FF),
          onTap: disabled ? null : onEdit,
        ),
        _ViewerAction(
          icon: Icons.delete_outline_rounded,
          label: 'Supprimer',
          color: const Color(0xFFFF9AA4),
          onTap: disabled ? null : onDelete,
        ),
      ],
    ),
  );
}

class _ViewerAction extends StatelessWidget {
  const _ViewerAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = Colors.white,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, color: onTap == null ? Colors.white24 : color, size: 22),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: onTap == null ? Colors.white24 : color,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PhotoMeta extends StatelessWidget {
  const _PhotoMeta({required this.asset});

  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    final title = asset.title;
    final path = asset.relativePath?.replaceAll('/', ' › ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (title != null && title.isNotEmpty)
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -.35,
            ),
          ),
        const SizedBox(height: 5),
        Text(
          galleryLongDate(asset.createDateTime),
          style: const TextStyle(color: Colors.white70, fontSize: 13.5),
        ),
        const SizedBox(height: 4),
        Text(
          '${asset.width} × ${asset.height}${path == null ? '' : '  ·  $path'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white54, fontSize: 12.5),
        ),
      ],
    );
  }
}
