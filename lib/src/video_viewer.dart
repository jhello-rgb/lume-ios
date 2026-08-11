import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

const _accent = Color(0xFFC8FF64);
const _surface = Color(0xE6191B22);
const _actionChannel = MethodChannel('fr.lume.gallery/actions');

/// Starts resolving a local video just before the route animation begins.
/// Keeping only a few futures avoids repeatedly asking MediaStore for the same
/// file while keeping memory and temporary-file usage bounded.
class LumeVideoPreloader {
  LumeVideoPreloader._();

  static const int _maximumEntries = 4;
  static final LinkedHashMap<String, Future<File?>> _files =
      LinkedHashMap<String, Future<File?>>();

  static Future<File?> file(AssetEntity asset) {
    final key = '${asset.id}:${asset.modifiedDateSecond}';
    final cached = _files.remove(key);
    if (cached != null) {
      _files[key] = cached;
      return cached;
    }
    final future = asset.file.timeout(const Duration(seconds: 15));
    _files[key] = future;
    future.catchError((Object _) {
      if (identical(_files[key], future)) _files.remove(key);
      return null;
    });
    while (_files.length > _maximumEntries) {
      _files.remove(_files.keys.first);
    }
    return future;
  }

  static void warm(AssetEntity asset) => unawaited(file(asset));
}

Future<void> openLumeVideoViewer(
  BuildContext context, {
  required AssetEntity asset,
}) {
  final source = LumeVideoPreloader.file(asset);
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, animation, secondaryAnimation) =>
          LumeVideoViewer(asset: asset, source: source),
      transitionsBuilder: (_, animation, secondaryAnimation, child) =>
          FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: child,
          ),
    ),
  );
}

class LumeVideoViewer extends StatefulWidget {
  const LumeVideoViewer({super.key, required this.asset, required this.source});

  final AssetEntity asset;
  final Future<File?> source;

  @override
  State<LumeVideoViewer> createState() => _LumeVideoViewerState();
}

class _LumeVideoViewerState extends State<LumeVideoViewer>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  late AssetEntity _asset;
  Uint8List? _poster;
  Object? _error;
  Timer? _hideControlsTimer;
  Duration? _scrubPosition;
  Duration? _gesturePosition;
  Duration _gestureStartPosition = Duration.zero;
  bool _showControls = true;
  bool _muted = false;
  bool _fullScreen = false;
  bool _resumeAfterSeek = false;
  bool _closing = false;
  bool _actionBusy = false;
  bool _appActive = true;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _asset = widget.asset;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadPoster());
    unawaited(_load(widget.source));
  }

  Future<void> _loadPoster() async {
    try {
      final poster = await widget.asset.thumbnailDataWithSize(
        const ThumbnailSize.square(900),
        quality: 88,
      );
      if (mounted) setState(() => _poster = poster);
    } catch (_) {
      // A missing poster never prevents video playback.
    }
  }

  Future<void> _load(Future<File?> source) async {
    final generation = ++_loadGeneration;
    final previous = _controller;
    _controller = null;
    if (previous != null) await previous.dispose();
    if (mounted) setState(() => _error = null);

    VideoPlayerController? controller;
    try {
      final file = await source;
      if (file == null) throw const FileSystemException('Vidéo inaccessible');
      controller = VideoPlayerController.file(
        file,
        videoPlayerOptions: VideoPlayerOptions(
          mixWithOthers: false,
          allowBackgroundPlayback: false,
        ),
      );
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (!mounted || generation != _loadGeneration) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(false);
      await controller.setVolume(1);
      _controller = controller;
      setState(() {});
      if (_appActive) {
        await controller.play();
        _scheduleControlsHide();
      }
    } catch (error) {
      if (identical(controller, _controller)) _controller = null;
      if (controller != null) {
        await controller.dispose();
      }
      if (mounted && generation == _loadGeneration) {
        setState(() => _error = error);
      }
    }
  }

  Future<void> _retry() =>
      _load(widget.asset.file.timeout(const Duration(seconds: 15)));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    if (state != AppLifecycleState.resumed) {
      _hideControlsTimer?.cancel();
      unawaited(_controller?.pause());
      if (mounted) {
        setState(() {
          _showControls = true;
          _resumeAfterSeek = false;
        });
      }
    }
  }

  void _scheduleControlsHide() {
    _hideControlsTimer?.cancel();
    if (!(_controller?.value.isPlaying ?? false)) return;
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && (_controller?.value.isPlaying ?? false)) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleControlsHide();
  }

  Future<void> _togglePlayback() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      await controller.pause();
      _hideControlsTimer?.cancel();
      if (mounted) setState(() => _showControls = true);
      return;
    }
    if (controller.value.isCompleted ||
        controller.value.position >= controller.value.duration) {
      await controller.seekTo(Duration.zero);
    }
    await controller.play();
    if (mounted) {
      setState(() => _showControls = true);
      _scheduleControlsHide();
    }
  }

  Future<void> _seekBy(Duration delta) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final target = _boundedPosition(
      controller.value.position + delta,
      controller.value.duration,
    );
    await controller.seekTo(target);
    HapticFeedback.selectionClick();
    if (mounted) {
      setState(() {
        _gesturePosition = target;
        _showControls = true;
      });
      Timer(const Duration(milliseconds: 520), () {
        if (mounted) setState(() => _gesturePosition = null);
      });
      _scheduleControlsHide();
    }
  }

  void _startGestureSeek(DragStartDetails details) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    _resumeAfterSeek = controller.value.isPlaying;
    _gestureStartPosition = controller.value.position;
    _gesturePosition = _gestureStartPosition;
    unawaited(controller.pause());
    setState(() => _showControls = true);
  }

  void _updateGestureSeek(DragUpdateDetails details) {
    final controller = _controller;
    if (controller == null || _gesturePosition == null) return;
    final width = MediaQuery.sizeOf(context).width.clamp(1, 2000);
    final milliseconds = (details.primaryDelta! / width * 90000).round();
    setState(() {
      _gesturePosition = _boundedPosition(
        _gesturePosition! + Duration(milliseconds: milliseconds),
        controller.value.duration,
      );
    });
  }

  Future<void> _finishGestureSeek(DragEndDetails details) async {
    final controller = _controller;
    final target = _gesturePosition;
    if (controller == null || target == null) return;
    await controller.seekTo(target);
    if (_resumeAfterSeek) await controller.play();
    _resumeAfterSeek = false;
    if (mounted) {
      setState(() => _gesturePosition = null);
      _scheduleControlsHide();
    }
  }

  Future<void> _cancelGestureSeek() async {
    final controller = _controller;
    _gesturePosition = null;
    if (controller != null && _resumeAfterSeek && _appActive) {
      await controller.play();
    }
    _resumeAfterSeek = false;
    if (mounted) {
      setState(() {});
      _scheduleControlsHide();
    }
  }

  Future<void> _toggleMute() async {
    final controller = _controller;
    if (controller == null) return;
    final muted = !_muted;
    await controller.setVolume(muted ? 0 : 1);
    if (mounted) setState(() => _muted = muted);
  }

  Future<void> _toggleFullScreen() async {
    final enter = !_fullScreen;
    setState(() => _fullScreen = enter);
    if (enter) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      final landscape = (_controller?.value.aspectRatio ?? 1) >= 1.05;
      await SystemChrome.setPreferredOrientations(
        landscape
            ? const <DeviceOrientation>[
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const <DeviceOrientation>[DeviceOrientation.portraitUp],
      );
    } else {
      await _restoreSystemUi();
    }
    _scheduleControlsHide();
  }

  Future<void> _restoreSystemUi() async {
    await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _share() async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      await _actionChannel.invokeMethod<void>('shareMedia', <String, Object>{
        'items': <Map<String, Object>>[
          <String, Object>{'id': _asset.id, 'isVideo': true},
        ],
      });
    } catch (_) {
      if (mounted) _showMessage('Impossible de partager cette vidéo.');
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _toggleFavorite() async {
    if (_actionBusy || (!Platform.isAndroid && !Platform.isIOS)) return;
    setState(() => _actionBusy = true);
    try {
      final updated = Platform.isIOS
          ? await PhotoManager.editor.darwin.favoriteAsset(
              entity: _asset,
              favorite: !_asset.isFavorite,
            )
          : await PhotoManager.editor.android.favoriteAsset(
              entity: _asset,
              favorite: !_asset.isFavorite,
            );
      if (mounted) {
        setState(() => _asset = updated);
        _showMessage(
          updated.isFavorite ? 'Ajoutée aux favoris' : 'Retirée des favoris',
        );
      }
    } catch (_) {
      if (mounted) _showMessage('Impossible de modifier les favoris.');
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _delete() async {
    if (_actionBusy) return;
    await _controller?.pause();
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: const Text('Supprimer cette vidéo ?'),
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
    if (confirmed != true || !mounted) {
      if (mounted && _appActive) await _controller?.play();
      return;
    }
    setState(() => _actionBusy = true);
    try {
      final deleted = await PhotoManager.editor.deleteWithIds(<String>[
        _asset.id,
      ]);
      if (deleted.isNotEmpty && mounted) await _close();
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 1)),
    );
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    await _controller?.pause();
    if (_fullScreen) {
      await _restoreSystemUi();
      _fullScreen = false;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _loadGeneration += 1;
    WidgetsBinding.instance.removeObserver(this);
    _hideControlsTimer?.cancel();
    unawaited(_controller?.dispose());
    if (_fullScreen) unawaited(_restoreSystemUi());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_close());
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _VideoCanvas(
              controller: controller,
              poster: _poster,
              error: _error,
              onRetry: _retry,
            ),
            if (controller != null && controller.value.isInitialized)
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _toggleControls,
                onDoubleTapDown: (details) {
                  final goBack =
                      details.localPosition.dx <
                      MediaQuery.sizeOf(context).width / 2;
                  unawaited(_seekBy(Duration(seconds: goBack ? -10 : 10)));
                },
                onHorizontalDragStart: _startGestureSeek,
                onHorizontalDragUpdate: _updateGestureSeek,
                onHorizontalDragEnd: _finishGestureSeek,
                onHorizontalDragCancel: _cancelGestureSeek,
              ),
            if (_gesturePosition != null)
              Center(child: _TimeBubble(position: _gesturePosition!)),
            _ViewerChrome(
              controller: controller,
              asset: _asset,
              visible: _showControls,
              muted: _muted,
              fullScreen: _fullScreen,
              actionBusy: _actionBusy,
              scrubPosition: _scrubPosition,
              onBack: _close,
              onPlayPause: _togglePlayback,
              onSeekBack: () => _seekBy(const Duration(seconds: -10)),
              onSeekForward: () => _seekBy(const Duration(seconds: 10)),
              onMute: _toggleMute,
              onFullScreen: _toggleFullScreen,
              onShare: _share,
              onFavorite: _toggleFavorite,
              onDelete: _delete,
              onScrubStart: (value) {
                if (controller == null) return;
                _resumeAfterSeek = controller.value.isPlaying;
                unawaited(controller.pause());
                setState(() => _scrubPosition = value);
              },
              onScrub: (value) => setState(() => _scrubPosition = value),
              onScrubEnd: (value) async {
                if (controller == null) return;
                await controller.seekTo(value);
                if (_resumeAfterSeek) await controller.play();
                _resumeAfterSeek = false;
                if (mounted) {
                  setState(() => _scrubPosition = null);
                  _scheduleControlsHide();
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoCanvas extends StatelessWidget {
  const _VideoCanvas({
    required this.controller,
    required this.poster,
    required this.error,
    required this.onRetry,
  });

  final VideoPlayerController? controller;
  final Uint8List? poster;
  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.video_file_outlined,
                color: Colors.white54,
                size: 48,
              ),
              const SizedBox(height: 16),
              const Text(
                'Impossible de lire cette vidéo',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              const Text(
                'Le fichier est peut-être indisponible ou dans un format non pris en charge.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54, height: 1.35),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Réessayer'),
              ),
            ],
          ),
        ),
      );
    }
    if (controller == null || !controller!.value.isInitialized) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (poster != null)
            Image.memory(poster!, fit: BoxFit.contain, gaplessPlayback: true),
          ColoredBox(color: Colors.black.withValues(alpha: .32)),
          const Center(
            child: SizedBox.square(
              dimension: 32,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: _accent,
              ),
            ),
          ),
        ],
      );
    }
    return Center(
      child: AspectRatio(
        aspectRatio: controller!.value.aspectRatio,
        child: VideoPlayer(controller!),
      ),
    );
  }
}

class _ViewerChrome extends StatelessWidget {
  const _ViewerChrome({
    required this.controller,
    required this.asset,
    required this.visible,
    required this.muted,
    required this.fullScreen,
    required this.actionBusy,
    required this.scrubPosition,
    required this.onBack,
    required this.onPlayPause,
    required this.onSeekBack,
    required this.onSeekForward,
    required this.onMute,
    required this.onFullScreen,
    required this.onShare,
    required this.onFavorite,
    required this.onDelete,
    required this.onScrubStart,
    required this.onScrub,
    required this.onScrubEnd,
  });

  final VideoPlayerController? controller;
  final AssetEntity asset;
  final bool visible;
  final bool muted;
  final bool fullScreen;
  final bool actionBusy;
  final Duration? scrubPosition;
  final Future<void> Function() onBack;
  final Future<void> Function() onPlayPause;
  final Future<void> Function() onSeekBack;
  final Future<void> Function() onSeekForward;
  final Future<void> Function() onMute;
  final Future<void> Function() onFullScreen;
  final Future<void> Function() onShare;
  final Future<void> Function() onFavorite;
  final Future<void> Function() onDelete;
  final ValueChanged<Duration> onScrubStart;
  final ValueChanged<Duration> onScrub;
  final ValueChanged<Duration> onScrubEnd;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !visible,
    child: AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 190),
      child: Stack(
        children: <Widget>[
          _TopControls(
            asset: asset,
            muted: muted,
            fullScreen: fullScreen,
            onBack: onBack,
            onMute: onMute,
            onFullScreen: onFullScreen,
          ),
          if (controller != null && controller!.value.isInitialized)
            Center(
              child: ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: controller!,
                builder: (context, value, child) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _RoundControl(
                      icon: Icons.replay_10_rounded,
                      size: 46,
                      onTap: onSeekBack,
                    ),
                    const SizedBox(width: 22),
                    _RoundControl(
                      icon: value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 68,
                      emphasized: true,
                      onTap: onPlayPause,
                    ),
                    const SizedBox(width: 22),
                    _RoundControl(
                      icon: Icons.forward_10_rounded,
                      size: 46,
                      onTap: onSeekForward,
                    ),
                  ],
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _BottomControls(
              controller: controller,
              asset: asset,
              disabled: actionBusy,
              scrubPosition: scrubPosition,
              onShare: onShare,
              onFavorite: onFavorite,
              onDelete: onDelete,
              onScrubStart: onScrubStart,
              onScrub: onScrub,
              onScrubEnd: onScrubEnd,
            ),
          ),
        ],
      ),
    ),
  );
}

class _TopControls extends StatelessWidget {
  const _TopControls({
    required this.asset,
    required this.muted,
    required this.fullScreen,
    required this.onBack,
    required this.onMute,
    required this.onFullScreen,
  });

  final AssetEntity asset;
  final bool muted;
  final bool fullScreen;
  final VoidCallback onBack;
  final VoidCallback onMute;
  final VoidCallback onFullScreen;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: Container(
      padding: EdgeInsets.fromLTRB(
        12,
        MediaQuery.paddingOf(context).top + 8,
        12,
        34,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xE6000000), Colors.transparent],
        ),
      ),
      child: Row(
        children: <Widget>[
          _RoundControl(
            icon: Icons.arrow_back_rounded,
            size: 44,
            onTap: onBack,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  asset.title?.trim().isNotEmpty == true
                      ? asset.title!.trim()
                      : 'Vidéo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  MaterialLocalizations.of(
                    context,
                  ).formatFullDate(asset.createDateTime),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
          _RoundControl(
            icon: muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            size: 44,
            onTap: onMute,
          ),
          const SizedBox(width: 7),
          _RoundControl(
            icon: fullScreen
                ? Icons.fullscreen_exit_rounded
                : Icons.screen_rotation_rounded,
            size: 44,
            onTap: onFullScreen,
          ),
        ],
      ),
    ),
  );
}

class _BottomControls extends StatelessWidget {
  const _BottomControls({
    required this.controller,
    required this.asset,
    required this.disabled,
    required this.scrubPosition,
    required this.onShare,
    required this.onFavorite,
    required this.onDelete,
    required this.onScrubStart,
    required this.onScrub,
    required this.onScrubEnd,
  });

  final VideoPlayerController? controller;
  final AssetEntity asset;
  final bool disabled;
  final Duration? scrubPosition;
  final VoidCallback onShare;
  final VoidCallback onFavorite;
  final VoidCallback onDelete;
  final ValueChanged<Duration> onScrubStart;
  final ValueChanged<Duration> onScrub;
  final ValueChanged<Duration> onScrubEnd;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(
      14,
      42,
      14,
      12 + MediaQuery.paddingOf(context).bottom,
    ),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Colors.transparent, Color(0xF2000000)],
      ),
    ),
    child: controller == null || !controller!.value.isInitialized
        ? const SizedBox(height: 74)
        : ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller!,
            builder: (context, value, child) {
              final duration = value.duration;
              final position = scrubPosition ?? value.position;
              final maxMs = duration.inMilliseconds <= 0
                  ? 1.0
                  : duration.inMilliseconds.toDouble();
              final currentMs = position.inMilliseconds
                  .clamp(0, maxMs.round())
                  .toDouble();
              return Container(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .09),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        SizedBox(
                          width: 44,
                          child: Text(
                            _formatDuration(position),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 10.5,
                              fontFeatures: <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: _accent,
                              inactiveTrackColor: Colors.white24,
                              thumbColor: _accent,
                              overlayColor: _accent.withValues(alpha: .16),
                              trackHeight: 3,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 15,
                              ),
                            ),
                            child: Slider(
                              min: 0,
                              max: maxMs,
                              value: currentMs,
                              onChangeStart: (milliseconds) => onScrubStart(
                                Duration(milliseconds: milliseconds.round()),
                              ),
                              onChanged: (milliseconds) => onScrub(
                                Duration(milliseconds: milliseconds.round()),
                              ),
                              onChangeEnd: (milliseconds) => onScrubEnd(
                                Duration(milliseconds: milliseconds.round()),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: Text(
                            _formatDuration(duration),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 10.5,
                              fontFeatures: <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (value.isBuffering)
                      const LinearProgressIndicator(
                        minHeight: 1.5,
                        color: _accent,
                        backgroundColor: Colors.transparent,
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: <Widget>[
                        _SmallAction(
                          icon: Icons.share_rounded,
                          label: 'Partager',
                          onTap: disabled ? null : onShare,
                        ),
                        _SmallAction(
                          icon: asset.isFavorite
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          label: asset.isFavorite ? 'Favori' : 'Ajouter',
                          color: asset.isFavorite ? _accent : Colors.white,
                          onTap: disabled ? null : onFavorite,
                        ),
                        _SmallAction(
                          icon: Icons.delete_outline_rounded,
                          label: 'Supprimer',
                          color: const Color(0xFFFFA0AA),
                          onTap: disabled ? null : onDelete,
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
  );
}

class _RoundControl extends StatelessWidget {
  const _RoundControl({
    required this.icon,
    required this.size,
    required this.onTap,
    this.emphasized = false,
  });

  final IconData icon;
  final double size;
  final VoidCallback onTap;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Material(
    color: emphasized ? Colors.white : Colors.black.withValues(alpha: .48),
    shape: const CircleBorder(),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: SizedBox.square(
        dimension: size,
        child: Icon(
          icon,
          size: emphasized ? 36 : 22,
          color: emphasized ? Colors.black : Colors.white,
        ),
      ),
    ),
  );
}

class _SmallAction extends StatelessWidget {
  const _SmallAction({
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
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 20, color: onTap == null ? Colors.white24 : color),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: onTap == null ? Colors.white24 : color,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );
}

class _TimeBubble extends StatelessWidget {
  const _TimeBubble({required this.position});

  final Duration position;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xE61A1C22),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white12),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      child: Text(
        _formatDuration(position),
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 16,
          fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

Duration _boundedPosition(Duration value, Duration duration) {
  if (value.isNegative) return Duration.zero;
  if (value > duration) return duration;
  return value;
}

String _formatDuration(Duration duration) {
  final totalSeconds = duration.inSeconds.clamp(0, 359999);
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds ~/ 60).remainder(60).toString().padLeft(2, '0');
  final seconds = totalSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}
