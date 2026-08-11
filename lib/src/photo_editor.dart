import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

const _editorBackground = Color(0xFF090A0E);
const _editorSurface = Color(0xFF171920);
const _editorAccent = Color(0xFFC8FF64);
const _editorChannel = MethodChannel('fr.lume.gallery/actions');

enum _EditorPanel { filters, light, color, crop }

enum _PhotoFilter {
  original('Original'),
  pop('Pop'),
  warm('Chaud'),
  cool('Froid'),
  film('Film'),
  mono('Mono'),
  noir('Noir'),
  fade('Doux');

  const _PhotoFilter(this.label);
  final String label;
}

class PhotoEditorPage extends StatefulWidget {
  const PhotoEditorPage({super.key, required this.asset});

  final AssetEntity asset;

  @override
  State<PhotoEditorPage> createState() => _PhotoEditorPageState();
}

class _PhotoEditorPageState extends State<PhotoEditorPage> {
  late final Future<File?> _file = widget.asset.file;
  _EditorPanel _panel = _EditorPanel.filters;
  _PhotoFilter _filter = _PhotoFilter.original;
  double _brightness = 0;
  double _contrast = 0;
  double _saturation = 0;
  double _warmth = 0;
  double _vignette = 0;
  int _rotation = 0;
  bool _flipHorizontal = false;
  double? _cropAspect;
  Rect? _freeCropRect;
  double _cropX = .5;
  double _cropY = .5;
  bool _saving = false;
  bool _showOriginal = false;

  bool get _hasEdits =>
      _filter != _PhotoFilter.original ||
      _brightness != 0 ||
      _contrast != 0 ||
      _saturation != 0 ||
      _warmth != 0 ||
      _vignette != 0 ||
      _rotation != 0 ||
      _flipHorizontal ||
      _cropAspect != null ||
      _freeCropRect != null;

  void _reset() {
    HapticFeedback.mediumImpact();
    setState(() {
      _filter = _PhotoFilter.original;
      _brightness = 0;
      _contrast = 0;
      _saturation = 0;
      _warmth = 0;
      _vignette = 0;
      _rotation = 0;
      _flipHorizontal = false;
      _cropAspect = null;
      _freeCropRect = null;
      _cropX = .5;
      _cropY = .5;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final uri = await _editorChannel
          .invokeMethod<String>('editImage', <String, Object?>{
            'id': widget.asset.id,
            'brightness': _brightness,
            'contrast': _contrast,
            'saturation': _saturation,
            'warmth': _warmth,
            'vignette': _vignette,
            'filter': _filter.name,
            'rotation': _rotation,
            'flipHorizontal': _flipHorizontal,
            'cropAspect': _cropAspect,
            'cropX': _cropX,
            'cropY': _cropY,
            'cropLeft': _freeCropRect?.left,
            'cropTop': _freeCropRect?.top,
            'cropRight': _freeCropRect?.right,
            'cropBottom': _freeCropRect?.bottom,
            'timestamp': widget.asset.createDateTime.millisecondsSinceEpoch,
          });
      if (!mounted) return;
      if (uri != null) Navigator.of(context).pop(true);
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message ?? 'Impossible d’enregistrer cette modification.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openFreeCrop({double? lockedAspect}) async {
    final file = await _file;
    if (file == null || !mounted) return;
    final rotatedAspect = _rotation.isOdd
        ? widget.asset.height / widget.asset.width
        : widget.asset.width / widget.asset.height;
    final keepCurrentFrame =
        _freeCropRect != null &&
        ((_cropAspect == null && lockedAspect == null) ||
            (_cropAspect != null && lockedAspect == _cropAspect));
    final result = await Navigator.of(context).push<Rect>(
      MaterialPageRoute<Rect>(
        builder: (_) => _FreeCropPage(
          file: file,
          rotation: _rotation,
          flipHorizontal: _flipHorizontal,
          originalAspect: widget.asset.width / widget.asset.height,
          initialRect: keepCurrentFrame
              ? _freeCropRect
              : _initialCropRect(rotatedAspect, lockedAspect),
          lockedAspect: lockedAspect,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _freeCropRect = result;
      _cropAspect = lockedAspect;
      _cropX = .5;
      _cropY = .5;
    });
  }

  Rect _initialCropRect(double sourceAspect, double? targetAspect) {
    if (targetAspect == null) return const Rect.fromLTRB(.06, .06, .94, .94);
    final normalizedRatio = targetAspect / sourceAspect;
    var width = .88;
    var height = .88;
    if (normalizedRatio >= 1) {
      height = width / normalizedRatio;
    } else {
      width = height * normalizedRatio;
    }
    return Rect.fromCenter(
      center: const Offset(.5, .5),
      width: width,
      height: height,
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: !_saving,
    child: Scaffold(
      backgroundColor: _editorBackground,
      appBar: AppBar(
        backgroundColor: _editorBackground,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: 'Annuler',
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Studio',
              style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: -.5),
            ),
            Text(
              'L’original reste intact',
              style: TextStyle(color: Colors.white38, fontSize: 10.5),
            ),
          ],
        ),
        actions: <Widget>[
          if (_hasEdits)
            IconButton(
              tooltip: 'Réinitialiser',
              onPressed: _saving ? null : _reset,
              icon: const Icon(Icons.restart_alt_rounded),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: _editorAccent,
                foregroundColor: const Color(0xFF11150C),
                visualDensity: VisualDensity.compact,
              ),
              child: _saving
                  ? const SizedBox.square(
                      dimension: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF11150C),
                      ),
                    )
                  : const Text('Enregistrer'),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: FutureBuilder<File?>(
              future: _file,
              builder: (context, snapshot) {
                if (snapshot.hasData && snapshot.data != null) {
                  return Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      _EditorPreview(
                        file: snapshot.data!,
                        filter: _showOriginal ? _PhotoFilter.original : _filter,
                        brightness: _showOriginal ? 0 : _brightness,
                        contrast: _showOriginal ? 0 : _contrast,
                        saturation: _showOriginal ? 0 : _saturation,
                        warmth: _showOriginal ? 0 : _warmth,
                        vignette: _showOriginal ? 0 : _vignette,
                        rotation: _showOriginal ? 0 : _rotation,
                        flipHorizontal: _showOriginal ? false : _flipHorizontal,
                        cropAspect: _showOriginal ? null : _cropAspect,
                        freeCropRect: _showOriginal ? null : _freeCropRect,
                        cropX: _showOriginal ? .5 : _cropX,
                        cropY: _showOriginal ? .5 : _cropY,
                        originalAspect:
                            widget.asset.width / widget.asset.height,
                      ),
                      Positioned(
                        top: 12,
                        right: 12,
                        child: GestureDetector(
                          onTapDown: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _showOriginal = true);
                          },
                          onTapUp: (_) => setState(() => _showOriginal = false),
                          onTapCancel: () =>
                              setState(() => _showOriginal = false),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _showOriginal
                                  ? _editorAccent
                                  : Colors.black.withValues(alpha: .58),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: _showOriginal
                                    ? _editorAccent
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              _showOriginal ? 'Avant' : 'Maintenir · Avant',
                              style: TextStyle(
                                color: _showOriginal
                                    ? const Color(0xFF11150C)
                                    : Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }
                if (snapshot.hasError) {
                  return const Center(
                    child: Text(
                      'Impossible d’ouvrir cette photo',
                      style: TextStyle(color: Colors.white54),
                    ),
                  );
                }
                return const Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _editorAccent,
                  ),
                );
              },
            ),
          ),
          _EditorPanelPicker(
            selected: _panel,
            onSelected: (panel) {
              HapticFeedback.selectionClick();
              setState(() => _panel = panel);
            },
          ),
          Container(
            height: 228,
            decoration: const BoxDecoration(
              color: _editorSurface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
            ),
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 8),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: switch (_panel) {
                  _EditorPanel.filters => _FiltersPanel(
                    key: const ValueKey<String>('filters'),
                    selected: _filter,
                    onSelected: (filter) => setState(() => _filter = filter),
                  ),
                  _EditorPanel.light => _LightPanel(
                    key: const ValueKey<String>('light'),
                    brightness: _brightness,
                    contrast: _contrast,
                    vignette: _vignette,
                    onBrightness: (value) =>
                        setState(() => _brightness = value),
                    onContrast: (value) => setState(() => _contrast = value),
                    onVignette: (value) => setState(() => _vignette = value),
                  ),
                  _EditorPanel.color => _ColorPanel(
                    key: const ValueKey<String>('color'),
                    saturation: _saturation,
                    warmth: _warmth,
                    onSaturation: (value) =>
                        setState(() => _saturation = value),
                    onWarmth: (value) => setState(() => _warmth = value),
                  ),
                  _EditorPanel.crop => _CropPanel(
                    key: const ValueKey<String>('crop'),
                    aspect: _cropAspect,
                    cropX: _cropX,
                    cropY: _cropY,
                    rotation: _rotation,
                    flipHorizontal: _flipHorizontal,
                    freeCropActive:
                        _freeCropRect != null && _cropAspect == null,
                    frameActive: _freeCropRect != null,
                    onAspect: (value) {
                      if (value == null) {
                        setState(() {
                          _cropAspect = null;
                          _freeCropRect = null;
                          _cropX = .5;
                          _cropY = .5;
                        });
                      } else {
                        _openFreeCrop(lockedAspect: value);
                      }
                    },
                    onCropX: (value) => setState(() => _cropX = value),
                    onCropY: (value) => setState(() => _cropY = value),
                    onFreeCrop: () => _openFreeCrop(),
                    onRotate: () => setState(() {
                      _rotation = (_rotation + 1) % 4;
                      _freeCropRect = null;
                    }),
                    onFlip: () =>
                        setState(() => _flipHorizontal = !_flipHorizontal),
                  ),
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _EditorPreview extends StatelessWidget {
  const _EditorPreview({
    required this.file,
    required this.filter,
    required this.brightness,
    required this.contrast,
    required this.saturation,
    required this.warmth,
    required this.vignette,
    required this.rotation,
    required this.flipHorizontal,
    required this.cropAspect,
    required this.freeCropRect,
    required this.cropX,
    required this.cropY,
    required this.originalAspect,
  });

  final File file;
  final _PhotoFilter filter;
  final double brightness;
  final double contrast;
  final double saturation;
  final double warmth;
  final double vignette;
  final int rotation;
  final bool flipHorizontal;
  final double? cropAspect;
  final Rect? freeCropRect;
  final double cropX;
  final double cropY;
  final double originalAspect;

  @override
  Widget build(BuildContext context) {
    final rotatedAspect = rotation.isOdd ? 1 / originalAspect : originalAspect;
    final activeFreeCrop = freeCropRect;
    final aspect = activeFreeCrop == null
        ? cropAspect ?? rotatedAspect
        : rotatedAspect * activeFreeCrop.width / activeFreeCrop.height;
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: AspectRatio(
            aspectRatio: aspect,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ColorFiltered(
                    colorFilter: ColorFilter.matrix(
                      _previewColorMatrix(
                        filter: filter,
                        brightness: brightness,
                        contrast: contrast,
                        saturation: saturation,
                        warmth: warmth,
                      ),
                    ),
                    child: activeFreeCrop == null
                        ? RotatedBox(
                            quarterTurns: rotation,
                            child: Transform.flip(
                              flipX: flipHorizontal,
                              child: Image.file(
                                file,
                                fit: BoxFit.cover,
                                alignment: Alignment(
                                  cropX * 2 - 1,
                                  cropY * 2 - 1,
                                ),
                                filterQuality: FilterQuality.high,
                              ),
                            ),
                          )
                        : _FreeCropPreviewImage(
                            file: file,
                            rect: activeFreeCrop,
                            rotation: rotation,
                            flipHorizontal: flipHorizontal,
                          ),
                  ),
                  if (vignette > 0 || _filterTone(filter)[4] > 0)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            radius: .78,
                            colors: <Color>[
                              Colors.transparent,
                              Colors.black.withValues(
                                alpha:
                                    ((vignette + _filterTone(filter)[4]) * .58)
                                        .clamp(0, .72),
                              ),
                            ],
                            stops: const <double>[.5, 1],
                          ),
                        ),
                      ),
                    ),
                  if (cropAspect != null || activeFreeCrop != null)
                    IgnorePointer(
                      child: CustomPaint(painter: const _CropGridPainter()),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FreeCropPreviewImage extends StatelessWidget {
  const _FreeCropPreviewImage({
    required this.file,
    required this.rect,
    required this.rotation,
    required this.flipHorizontal,
  });

  final File file;
  final Rect rect;
  final int rotation;
  final bool flipHorizontal;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Stack(
      clipBehavior: Clip.hardEdge,
      children: <Widget>[
        Positioned(
          left: -rect.left * constraints.maxWidth / rect.width,
          top: -rect.top * constraints.maxHeight / rect.height,
          width: constraints.maxWidth / rect.width,
          height: constraints.maxHeight / rect.height,
          child: RotatedBox(
            quarterTurns: rotation,
            child: Transform.flip(
              flipX: flipHorizontal,
              child: Image.file(
                file,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _CropGridPainter extends CustomPainter {
  const _CropGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .34)
      ..strokeWidth = .8;
    canvas.drawLine(
      Offset(size.width / 3, 0),
      Offset(size.width / 3, size.height),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 2 / 3, 0),
      Offset(size.width * 2 / 3, size.height),
      paint,
    );
    canvas.drawLine(
      Offset(0, size.height / 3),
      Offset(size.width, size.height / 3),
      paint,
    );
    canvas.drawLine(
      Offset(0, size.height * 2 / 3),
      Offset(size.width, size.height * 2 / 3),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

enum _CropDragMode { move, topLeft, topRight, bottomLeft, bottomRight, none }

class _FreeCropPage extends StatefulWidget {
  const _FreeCropPage({
    required this.file,
    required this.rotation,
    required this.flipHorizontal,
    required this.originalAspect,
    this.initialRect,
    this.lockedAspect,
  });

  final File file;
  final int rotation;
  final bool flipHorizontal;
  final double originalAspect;
  final Rect? initialRect;
  final double? lockedAspect;

  @override
  State<_FreeCropPage> createState() => _FreeCropPageState();
}

class _FreeCropPageState extends State<_FreeCropPage> {
  late Rect _crop =
      widget.initialRect ?? const Rect.fromLTRB(.06, .06, .94, .94);
  Rect _imageRect = Rect.zero;
  Rect _dragStartRect = Rect.zero;
  Offset _dragStart = Offset.zero;
  _CropDragMode _dragMode = _CropDragMode.none;

  double get _rotatedAspect =>
      widget.rotation.isOdd ? 1 / widget.originalAspect : widget.originalAspect;

  void _startDrag(DragStartDetails details) {
    if (_imageRect.isEmpty ||
        !_imageRect.inflate(24).contains(details.localPosition)) {
      return;
    }
    final cropPixels = Rect.fromLTRB(
      _imageRect.left + _crop.left * _imageRect.width,
      _imageRect.top + _crop.top * _imageRect.height,
      _imageRect.left + _crop.right * _imageRect.width,
      _imageRect.top + _crop.bottom * _imageRect.height,
    );
    const radius = 34.0;
    final point = details.localPosition;
    if ((point - cropPixels.topLeft).distance <= radius) {
      _dragMode = _CropDragMode.topLeft;
    } else if ((point - cropPixels.topRight).distance <= radius) {
      _dragMode = _CropDragMode.topRight;
    } else if ((point - cropPixels.bottomLeft).distance <= radius) {
      _dragMode = _CropDragMode.bottomLeft;
    } else if ((point - cropPixels.bottomRight).distance <= radius) {
      _dragMode = _CropDragMode.bottomRight;
    } else if (cropPixels.contains(point)) {
      _dragMode = _CropDragMode.move;
    } else {
      _dragMode = _CropDragMode.none;
    }
    _dragStart = point;
    _dragStartRect = _crop;
    if (_dragMode != _CropDragMode.none) HapticFeedback.selectionClick();
  }

  void _updateDrag(DragUpdateDetails details) {
    if (_dragMode == _CropDragMode.none || _imageRect.isEmpty) return;
    final dx = (details.localPosition.dx - _dragStart.dx) / _imageRect.width;
    final dy = (details.localPosition.dy - _dragStart.dy) / _imageRect.height;
    const minimum = .1;
    var next = _dragStartRect;
    switch (_dragMode) {
      case _CropDragMode.move:
        final left = (_dragStartRect.left + dx)
            .clamp(0.0, 1 - _dragStartRect.width)
            .toDouble();
        final top = (_dragStartRect.top + dy)
            .clamp(0.0, 1 - _dragStartRect.height)
            .toDouble();
        next = Rect.fromLTWH(
          left,
          top,
          _dragStartRect.width,
          _dragStartRect.height,
        );
        break;
      case _CropDragMode.topLeft:
        next = Rect.fromLTRB(
          (_dragStartRect.left + dx)
              .clamp(0.0, _dragStartRect.right - minimum)
              .toDouble(),
          (_dragStartRect.top + dy)
              .clamp(0.0, _dragStartRect.bottom - minimum)
              .toDouble(),
          _dragStartRect.right,
          _dragStartRect.bottom,
        );
        break;
      case _CropDragMode.topRight:
        next = Rect.fromLTRB(
          _dragStartRect.left,
          (_dragStartRect.top + dy)
              .clamp(0.0, _dragStartRect.bottom - minimum)
              .toDouble(),
          (_dragStartRect.right + dx)
              .clamp(_dragStartRect.left + minimum, 1.0)
              .toDouble(),
          _dragStartRect.bottom,
        );
        break;
      case _CropDragMode.bottomLeft:
        next = Rect.fromLTRB(
          (_dragStartRect.left + dx)
              .clamp(0.0, _dragStartRect.right - minimum)
              .toDouble(),
          _dragStartRect.top,
          _dragStartRect.right,
          (_dragStartRect.bottom + dy)
              .clamp(_dragStartRect.top + minimum, 1.0)
              .toDouble(),
        );
        break;
      case _CropDragMode.bottomRight:
        next = Rect.fromLTRB(
          _dragStartRect.left,
          _dragStartRect.top,
          (_dragStartRect.right + dx)
              .clamp(_dragStartRect.left + minimum, 1.0)
              .toDouble(),
          (_dragStartRect.bottom + dy)
              .clamp(_dragStartRect.top + minimum, 1.0)
              .toDouble(),
        );
        break;
      case _CropDragMode.none:
        return;
    }
    if (widget.lockedAspect != null && _dragMode != _CropDragMode.move) {
      next = _lockRatio(next);
    }
    setState(() => _crop = next);
  }

  Rect _lockRatio(Rect candidate) {
    final ratio = widget.lockedAspect! / _rotatedAspect;
    late final Offset anchor;
    late final bool extendsLeft;
    late final bool extendsUp;
    switch (_dragMode) {
      case _CropDragMode.topLeft:
        anchor = _dragStartRect.bottomRight;
        extendsLeft = true;
        extendsUp = true;
        break;
      case _CropDragMode.topRight:
        anchor = _dragStartRect.bottomLeft;
        extendsLeft = false;
        extendsUp = true;
        break;
      case _CropDragMode.bottomLeft:
        anchor = _dragStartRect.topRight;
        extendsLeft = true;
        extendsUp = false;
        break;
      case _CropDragMode.bottomRight:
        anchor = _dragStartRect.topLeft;
        extendsLeft = false;
        extendsUp = false;
        break;
      case _CropDragMode.move:
      case _CropDragMode.none:
        return candidate;
    }
    final maximumWidth = extendsLeft ? anchor.dx : 1 - anchor.dx;
    final maximumHeight = extendsUp ? anchor.dy : 1 - anchor.dy;
    final allowedWidth = math.min(maximumWidth, maximumHeight * ratio);
    final minimumWidth = math.min(allowedWidth, math.max(.08, .08 * ratio));
    final requestedWidth = math.max(candidate.width, candidate.height * ratio);
    final width = requestedWidth.clamp(minimumWidth, allowedWidth).toDouble();
    final height = width / ratio;
    return Rect.fromLTRB(
      extendsLeft ? anchor.dx - width : anchor.dx,
      extendsUp ? anchor.dy - height : anchor.dy,
      extendsLeft ? anchor.dx : anchor.dx + width,
      extendsUp ? anchor.dy : anchor.dy + height,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rotatedAspect = _rotatedAspect;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.lockedAspect == null
                  ? 'Recadrage libre'
                  : 'Recadrage ${_ratioName(widget.lockedAspect!)}',
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            Text(
              widget.lockedAspect == null
                  ? 'Déplacez le cadre ou tirez ses coins'
                  : 'Proportions verrouillées · cadre librement ajustable',
              style: const TextStyle(color: Colors.white54, fontSize: 10.5),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(_crop),
            child: const Text(
              'Terminé',
              style: TextStyle(
                color: _editorAccent,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final available = Size(constraints.maxWidth, constraints.maxHeight);
          final imageSize = available.aspectRatio > rotatedAspect
              ? Size(available.height * rotatedAspect, available.height)
              : Size(available.width, available.width / rotatedAspect);
          _imageRect = Rect.fromCenter(
            center: Offset(available.width / 2, available.height / 2),
            width: imageSize.width,
            height: imageSize.height,
          );
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: () => setState(
              () => _crop =
                  widget.initialRect ?? const Rect.fromLTRB(.06, .06, .94, .94),
            ),
            onPanStart: _startDrag,
            onPanUpdate: _updateDrag,
            onPanEnd: (_) => _dragMode = _CropDragMode.none,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Positioned.fromRect(
                  rect: _imageRect,
                  child: RotatedBox(
                    quarterTurns: widget.rotation,
                    child: Transform.flip(
                      flipX: widget.flipHorizontal,
                      child: Image.file(
                        widget.file,
                        fit: BoxFit.fill,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                  ),
                ),
                CustomPaint(
                  painter: _FreeCropOverlayPainter(
                    imageRect: _imageRect,
                    crop: _crop,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _ratioName(double aspect) {
    if ((aspect - 1).abs() < .001) return '1:1';
    if ((aspect - .8).abs() < .001) return '4:5';
    if ((aspect - .75).abs() < .001) return '3:4';
    if ((aspect - 16 / 9).abs() < .001) return '16:9';
    if ((aspect - 9 / 16).abs() < .001) return '9:16';
    if ((aspect - 1.91).abs() < .001) return '1.91:1';
    return aspect.toStringAsFixed(2);
  }
}

class _FreeCropOverlayPainter extends CustomPainter {
  const _FreeCropOverlayPainter({required this.imageRect, required this.crop});

  final Rect imageRect;
  final Rect crop;

  Rect get cropPixels => Rect.fromLTRB(
    imageRect.left + crop.left * imageRect.width,
    imageRect.top + crop.top * imageRect.height,
    imageRect.left + crop.right * imageRect.width,
    imageRect.top + crop.bottom * imageRect.height,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final selected = cropPixels;
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(selected);
    canvas.drawPath(
      shade,
      Paint()..color = Colors.black.withValues(alpha: .62),
    );
    canvas.drawRect(
      selected,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: .38)
      ..strokeWidth = .8;
    for (var index = 1; index < 3; index++) {
      final x = selected.left + selected.width * index / 3;
      final y = selected.top + selected.height * index / 3;
      canvas.drawLine(
        Offset(x, selected.top),
        Offset(x, selected.bottom),
        grid,
      );
      canvas.drawLine(
        Offset(selected.left, y),
        Offset(selected.right, y),
        grid,
      );
    }
    final handle = Paint()..color = _editorAccent;
    for (final point in <Offset>[
      selected.topLeft,
      selected.topRight,
      selected.bottomLeft,
      selected.bottomRight,
    ]) {
      canvas.drawCircle(point, 7, handle);
      canvas.drawCircle(
        point,
        11,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FreeCropOverlayPainter oldDelegate) =>
      oldDelegate.crop != crop || oldDelegate.imageRect != imageRect;
}

class _EditorPanelPicker extends StatelessWidget {
  const _EditorPanelPicker({required this.selected, required this.onSelected});

  final _EditorPanel selected;
  final ValueChanged<_EditorPanel> onSelected;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: _editorBackground,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      child: Row(
        children: <Widget>[
          _EditorTab(
            icon: Icons.auto_awesome_rounded,
            label: 'Filtres',
            selected: selected == _EditorPanel.filters,
            onTap: () => onSelected(_EditorPanel.filters),
          ),
          _EditorTab(
            icon: Icons.light_mode_outlined,
            label: 'Lumière',
            selected: selected == _EditorPanel.light,
            onTap: () => onSelected(_EditorPanel.light),
          ),
          _EditorTab(
            icon: Icons.palette_outlined,
            label: 'Couleur',
            selected: selected == _EditorPanel.color,
            onTap: () => onSelected(_EditorPanel.color),
          ),
          _EditorTab(
            icon: Icons.crop_rounded,
            label: 'Recadrer',
            selected: selected == _EditorPanel.crop,
            onTap: () => onSelected(_EditorPanel.crop),
          ),
        ],
      ),
    ),
  );
}

class _EditorTab extends StatelessWidget {
  const _EditorTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: selected
          ? _editorAccent.withValues(alpha: .12)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                icon,
                color: selected ? _editorAccent : Colors.white54,
                size: 21,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: selected ? _editorAccent : Colors.white54,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _FiltersPanel extends StatelessWidget {
  const _FiltersPanel({
    super.key,
    required this.selected,
    required this.onSelected,
  });
  final _PhotoFilter selected;
  final ValueChanged<_PhotoFilter> onSelected;

  @override
  Widget build(BuildContext context) => ListView.separated(
    padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
    scrollDirection: Axis.horizontal,
    itemCount: _PhotoFilter.values.length,
    separatorBuilder: (_, _) => const SizedBox(width: 10),
    itemBuilder: (_, index) {
      final filter = _PhotoFilter.values[index];
      final active = selected == filter;
      final color = switch (filter) {
        _PhotoFilter.original => const Color(0xFF4B4E58),
        _PhotoFilter.pop => const Color(0xFFFF6B8A),
        _PhotoFilter.warm => const Color(0xFFFFB65C),
        _PhotoFilter.cool => const Color(0xFF61C8FF),
        _PhotoFilter.film => const Color(0xFFC7A77B),
        _PhotoFilter.mono => const Color(0xFFB9BBC2),
        _PhotoFilter.noir => const Color(0xFF5F6270),
        _PhotoFilter.fade => const Color(0xFFC6A9D8),
      };
      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onSelected(filter);
        },
        child: Column(
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 170),
              width: 76,
              height: 106,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    color.withValues(alpha: .9),
                    color.withValues(alpha: .22),
                    const Color(0xFF111218),
                  ],
                ),
                border: Border.all(
                  color: active ? _editorAccent : Colors.white10,
                  width: active ? 2.5 : 1,
                ),
              ),
              child: Icon(
                filter == _PhotoFilter.original
                    ? Icons.image_outlined
                    : Icons.auto_awesome_rounded,
                color: Colors.white.withValues(alpha: .8),
                size: 26,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              filter.label,
              style: TextStyle(
                color: active ? _editorAccent : Colors.white60,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _LightPanel extends StatelessWidget {
  const _LightPanel({
    super.key,
    required this.brightness,
    required this.contrast,
    required this.vignette,
    required this.onBrightness,
    required this.onContrast,
    required this.onVignette,
  });
  final double brightness;
  final double contrast;
  final double vignette;
  final ValueChanged<double> onBrightness;
  final ValueChanged<double> onContrast;
  final ValueChanged<double> onVignette;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
    children: <Widget>[
      _EditorSlider(
        icon: Icons.brightness_6_rounded,
        label: 'Luminosité',
        value: brightness,
        onChanged: onBrightness,
      ),
      _EditorSlider(
        icon: Icons.contrast_rounded,
        label: 'Contraste',
        value: contrast,
        onChanged: onContrast,
      ),
      _EditorSlider(
        icon: Icons.vignette_rounded,
        label: 'Vignette',
        value: vignette,
        min: 0,
        onChanged: onVignette,
      ),
    ],
  );
}

class _ColorPanel extends StatelessWidget {
  const _ColorPanel({
    super.key,
    required this.saturation,
    required this.warmth,
    required this.onSaturation,
    required this.onWarmth,
  });
  final double saturation;
  final double warmth;
  final ValueChanged<double> onSaturation;
  final ValueChanged<double> onWarmth;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
    children: <Widget>[
      _EditorSlider(
        icon: Icons.water_drop_outlined,
        label: 'Saturation',
        value: saturation,
        onChanged: onSaturation,
      ),
      _EditorSlider(
        icon: Icons.thermostat_rounded,
        label: 'Chaleur',
        value: warmth,
        onChanged: onWarmth,
        coldColor: const Color(0xFF69C8FF),
        warmColor: const Color(0xFFFFA85C),
      ),
    ],
  );
}

class _EditorSlider extends StatelessWidget {
  const _EditorSlider({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = -1,
    this.coldColor,
    this.warmColor,
  });
  final IconData icon;
  final String label;
  final double value;
  final double min;
  final ValueChanged<double> onChanged;
  final Color? coldColor;
  final Color? warmColor;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      SizedBox(
        width: 104,
        child: Row(
          children: <Widget>[
            Icon(icon, color: Colors.white54, size: 19),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
      Expanded(
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: warmColor ?? _editorAccent,
            inactiveTrackColor:
                coldColor?.withValues(alpha: .35) ?? Colors.white12,
            thumbColor: Colors.white,
            trackHeight: 3,
          ),
          child: Slider(value: value, min: min, max: 1, onChanged: onChanged),
        ),
      ),
      SizedBox(
        width: 40,
        child: Text(
          '${(value * 100).round()}',
          textAlign: TextAlign.right,
          style: const TextStyle(
            color: Colors.white38,
            fontSize: 11.5,
            fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  );
}

class _CropPanel extends StatelessWidget {
  const _CropPanel({
    super.key,
    required this.aspect,
    required this.cropX,
    required this.cropY,
    required this.rotation,
    required this.flipHorizontal,
    required this.freeCropActive,
    required this.frameActive,
    required this.onAspect,
    required this.onCropX,
    required this.onCropY,
    required this.onRotate,
    required this.onFlip,
    required this.onFreeCrop,
  });
  final double? aspect;
  final double cropX;
  final double cropY;
  final int rotation;
  final bool flipHorizontal;
  final bool freeCropActive;
  final bool frameActive;
  final ValueChanged<double?> onAspect;
  final ValueChanged<double> onCropX;
  final ValueChanged<double> onCropY;
  final VoidCallback onRotate;
  final VoidCallback onFlip;
  final VoidCallback onFreeCrop;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
    children: <Widget>[
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            _CropChip(
              label: 'Libre',
              selected: freeCropActive,
              onTap: onFreeCrop,
            ),
            _CropChip(
              label: 'Original',
              selected: aspect == null && !freeCropActive,
              onTap: () => onAspect(null),
            ),
            _CropChip(
              label: 'Instagram 1:1',
              selected: aspect == 1,
              onTap: () => onAspect(1),
            ),
            _CropChip(
              label: 'Post 4:5',
              selected: aspect == .8,
              onTap: () => onAspect(.8),
            ),
            _CropChip(
              label: 'Photo 3:4',
              selected: aspect == .75,
              onTap: () => onAspect(.75),
            ),
            _CropChip(
              label: 'YouTube 16:9',
              selected: aspect == 16 / 9,
              onTap: () => onAspect(16 / 9),
            ),
            _CropChip(
              label: 'Story/Reel 9:16',
              selected: aspect == 9 / 16,
              onTap: () => onAspect(9 / 16),
            ),
            _CropChip(
              label: 'Post large 1.91:1',
              selected: aspect == 1.91,
              onTap: () => onAspect(1.91),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton.icon(
              onPressed: onRotate,
              icon: const Icon(Icons.rotate_90_degrees_cw_rounded),
              label: Text('Rotation ${rotation * 90}°'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: onFlip,
              icon: const Icon(Icons.flip_rounded),
              label: Text(flipHorizontal ? 'Miroir actif' : 'Miroir'),
            ),
          ),
        ],
      ),
      if (frameActive)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: FilledButton.icon(
            onPressed: aspect == null ? onFreeCrop : () => onAspect(aspect),
            icon: Icon(
              aspect == null ? Icons.crop_free_rounded : Icons.lock_rounded,
            ),
            label: Text(
              aspect == null
                  ? 'Ajuster le cadre libre'
                  : 'Ajuster le cadre · ratio verrouillé',
            ),
          ),
        )
      else if (aspect != null) ...<Widget>[
        const SizedBox(height: 5),
        _CompactPositionSlider(
          label: 'Horizontal',
          value: cropX,
          onChanged: onCropX,
        ),
        _CompactPositionSlider(
          label: 'Vertical',
          value: cropY,
          onChanged: onCropY,
        ),
      ],
    ],
  );
}

class _CropChip extends StatelessWidget {
  const _CropChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 7),
    child: ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: _editorAccent,
      labelStyle: TextStyle(
        color: selected ? Colors.black : Colors.white70,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _CompactPositionSlider extends StatelessWidget {
  const _CompactPositionSlider({
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 34,
    child: Row(
      children: <Widget>[
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white54, fontSize: 11.5),
          ),
        ),
        Expanded(
          child: Slider(
            value: value,
            onChanged: onChanged,
            activeColor: _editorAccent,
          ),
        ),
      ],
    ),
  );
}

List<double> _filterTone(_PhotoFilter filter) => switch (filter) {
  _PhotoFilter.pop => <double>[.03, .16, .28, .03, .05],
  _PhotoFilter.warm => <double>[.03, .06, .08, .38, .04],
  _PhotoFilter.cool => <double>[.01, .08, .08, -.38, .06],
  _PhotoFilter.film => <double>[.07, -.08, -.24, .22, .32],
  _PhotoFilter.mono => <double>[0, .06, -1, 0, .08],
  _PhotoFilter.noir => <double>[-.04, .42, -1, 0, .38],
  _PhotoFilter.fade => <double>[.10, -.20, -.12, .10, .12],
  _ => <double>[0, 0, 0, 0, 0],
};

List<double> _previewColorMatrix({
  required _PhotoFilter filter,
  required double brightness,
  required double contrast,
  required double saturation,
  required double warmth,
}) {
  final tone = _filterTone(filter);
  final b = (brightness + tone[0]).clamp(-1.0, 1.0);
  final c = (1 + (contrast + tone[1]).clamp(-1.0, 1.0) * .75).clamp(.2, 1.75);
  final s = (1 + (saturation + tone[2]).clamp(-1.0, 1.0)).clamp(0.0, 2.0);
  final w = (warmth + tone[3]).clamp(-1.0, 1.0);
  final inv = 1 - s;
  final r = .213 * inv;
  final g = .715 * inv;
  final blue = .072 * inv;
  final offset = 128 * (1 - c) + b * 85;
  final warmOffset = w * 28;
  return <double>[
    (r + s) * c,
    g * c,
    blue * c,
    0,
    offset + warmOffset,
    r * c,
    (g + s) * c,
    blue * c,
    0,
    offset + warmOffset * .12,
    r * c,
    g * c,
    (blue + s) * c,
    0,
    offset - warmOffset,
    0,
    0,
    0,
    1,
    0,
  ];
}
