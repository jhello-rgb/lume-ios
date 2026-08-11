import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import 'gallery_controller.dart';
import 'gallery_format.dart';
import 'photo_widgets.dart';

typedef PhotoSortGalleryPicker =
    Future<CustomGallery?> Function(BuildContext context);

enum _SortChoice { keep, delete }

class _SortHistoryEntry {
  const _SortHistoryEntry(this.asset, this.choice);

  final AssetEntity asset;
  final _SortChoice choice;
}

class PhotoSortPage extends StatefulWidget {
  const PhotoSortPage({
    super.key,
    required this.controller,
    required this.pickGallery,
  });

  final LumeGalleryController controller;
  final PhotoSortGalleryPicker pickGallery;

  @override
  State<PhotoSortPage> createState() => _PhotoSortPageState();
}

class _PhotoSortPageState extends State<PhotoSortPage> {
  late final List<AssetEntity> _remaining = List<AssetEntity>.of(
    widget.controller.unreviewedSortPhotos,
  );
  final Set<String> _pendingDeleteIds = <String>{};
  final List<_SortHistoryEntry> _history = <_SortHistoryEntry>[];
  late final int _initialCount = _remaining.length;
  int _keptCount = 0;
  bool _busy = false;

  AssetEntity? get _current => _remaining.firstOrNull;
  int get _reviewedCount => _initialCount - _remaining.length;

  void _decide(_SortChoice choice) {
    final asset = _current;
    if (asset == null || _busy) return;
    choice == _SortChoice.delete
        ? HapticFeedback.mediumImpact()
        : HapticFeedback.selectionClick();
    setState(() {
      _remaining.removeAt(0);
      _history.add(_SortHistoryEntry(asset, choice));
      if (choice == _SortChoice.delete) {
        _pendingDeleteIds.add(asset.id);
      } else {
        _keptCount += 1;
      }
    });
    if (choice == _SortChoice.keep) {
      unawaited(widget.controller.markPhotosSortReviewed(<String>[asset.id]));
    }
  }

  void _undo() {
    if (_history.isEmpty || _busy) return;
    final last = _history.removeLast();
    HapticFeedback.lightImpact();
    setState(() {
      _remaining.insert(0, last.asset);
      if (last.choice == _SortChoice.delete) {
        _pendingDeleteIds.remove(last.asset.id);
      } else {
        _keptCount -= 1;
      }
    });
    if (last.choice == _SortChoice.keep) {
      unawaited(widget.controller.unmarkPhotoSortReviewed(last.asset.id));
    }
  }

  Future<void> _toggleFavorite() async {
    final asset = _current;
    if (asset == null || _busy) return;
    setState(() => _busy = true);
    try {
      final updated = await widget.controller.setPhotoFavorite(
        asset,
        favorite: !asset.isFavorite,
      );
      if (!mounted || _current?.id != asset.id) return;
      setState(() => _remaining[0] = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated.isFavorite ? 'Ajoutée aux favoris' : 'Retirée des favoris',
          ),
          duration: const Duration(milliseconds: 900),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de modifier les favoris.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addToGallery() async {
    final asset = _current;
    if (asset == null || _busy) return;
    final gallery = await widget.pickGallery(context);
    if (gallery == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.controller.addPhotosToCustomGallery(gallery.id, <String>[
        asset.id,
      ]);
      if (!mounted) return;
      HapticFeedback.selectionClick();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ajoutée à ${gallery.name}'),
          duration: const Duration(milliseconds: 1100),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmDelete() async {
    final count = _pendingDeleteIds.length;
    if (count == 0) return true;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: const Color(0xFF202229),
            icon: const Icon(
              Icons.delete_sweep_rounded,
              color: Color(0xFFFF8D99),
              size: 36,
            ),
            title: Text(
              count == 1
                  ? 'Supprimer cette photo ?'
                  : 'Supprimer ces $count photos ?',
            ),
            content: Text(
              Platform.isIOS
                  ? 'Elles seront supprimées de Photos après une dernière confirmation Apple.'
                  : 'Elles seront supprimées du téléphone après une dernière confirmation Android.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Continuer le tri'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF7282),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.delete_rounded),
                label: Text(count == 1 ? 'Supprimer' : 'Supprimer $count'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _finish() async {
    if (_busy) return;
    if (_pendingDeleteIds.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    if (!await _confirmDelete() || !mounted) return;
    await _deletePending();
  }

  Future<void> _deletePending() async {
    if (_busy || _pendingDeleteIds.isEmpty) return;
    setState(() => _busy = true);
    try {
      final count = await widget.controller.deletePhotoIds(_pendingDeleteIds);
      if (!mounted) return;
      if (count == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('La suppression a été annulée ou refusée.'),
          ),
        );
        return;
      }
      if (count == _pendingDeleteIds.length) {
        await widget.controller.markPhotosSortReviewed(_pendingDeleteIds);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count == 1 ? 'Photo supprimée' : '$count photos supprimées',
          ),
        ),
      );
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('La suppression a été annulée ou refusée.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleBack() async {
    if (_busy) return;
    if (_pendingDeleteIds.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: const Text('Terminer le tri ?'),
        content: Text(
          '${_pendingDeleteIds.length} photo${_pendingDeleteIds.length > 1 ? 's' : ''} '
          '${_pendingDeleteIds.length > 1 ? 'attendent' : 'attend'} dans la corbeille.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('continue'),
            child: const Text('Continuer'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('discard'),
            child: const Text('Quitter sans supprimer'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('delete'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF7282),
              foregroundColor: Colors.black,
            ),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (!mounted || action == null || action == 'continue') return;
    if (action == 'discard') {
      Navigator.of(context).pop();
      return;
    }
    await _deletePending();
  }

  @override
  Widget build(BuildContext context) {
    final asset = _current;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_handleBack());
      },
      child: Scaffold(
        backgroundColor: lumeBackground,
        appBar: AppBar(
          backgroundColor: lumeBackground,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            tooltip: 'Fermer',
            onPressed: _busy ? null : _handleBack,
            icon: const Icon(Icons.close_rounded),
          ),
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Tri rapide', style: TextStyle(fontWeight: FontWeight.w900)),
              Text(
                'Décidez photo par photo',
                style: TextStyle(color: Colors.white38, fontSize: 10.5),
              ),
            ],
          ),
          actions: <Widget>[
            if (_history.isNotEmpty)
              IconButton(
                tooltip: 'Annuler le dernier choix',
                onPressed: _busy ? null : _undo,
                icon: const Icon(Icons.undo_rounded),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton(
                onPressed: _busy ? null : _finish,
                child: const Text('Terminer'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: <Widget>[
              _SortProgress(
                reviewed: _reviewedCount,
                total: _initialCount,
                pendingDelete: _pendingDeleteIds.length,
              ),
              Expanded(
                child: asset == null
                    ? _SortComplete(
                        kept: _keptCount,
                        pendingDelete: _pendingDeleteIds.length,
                        onFinish: _busy ? null : _finish,
                      )
                    : _buildDeck(asset),
              ),
              if (asset != null)
                _SortActions(
                  asset: asset,
                  busy: _busy,
                  onKeep: () => _decide(_SortChoice.keep),
                  onDelete: () => _decide(_SortChoice.delete),
                  onFavorite: _toggleFavorite,
                  onGallery: _addToGallery,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeck(AssetEntity asset) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 8, 14, 5),
    child: Stack(
      fit: StackFit.expand,
      alignment: Alignment.center,
      children: <Widget>[
        if (_remaining.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 14, 15, 0),
            child: Transform.scale(
              scale: .965,
              alignment: Alignment.bottomCenter,
              child: _SortPhotoCard(
                key: ValueKey<String>('next-${_remaining[1].id}'),
                asset: _remaining[1],
                date: widget.controller.photoDate(_remaining[1]),
                previewOnly: true,
              ),
            ),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Dismissible(
            key: ValueKey<String>('sort-${asset.id}'),
            direction: DismissDirection.horizontal,
            resizeDuration: null,
            confirmDismiss: (_) async => !_busy,
            onDismissed: (direction) => _decide(
              direction == DismissDirection.startToEnd
                  ? _SortChoice.delete
                  : _SortChoice.keep,
            ),
            background: const _SwipeBackground(
              alignment: Alignment.centerLeft,
              color: Color(0xFFFF6274),
              icon: Icons.delete_rounded,
              label: 'SUPPRIMER',
            ),
            secondaryBackground: const _SwipeBackground(
              alignment: Alignment.centerRight,
              color: lumeAccent,
              icon: Icons.check_rounded,
              label: 'GARDER',
            ),
            child: _SortPhotoCard(
              asset: asset,
              date: widget.controller.photoDate(asset),
            ),
          ),
        ),
        if (_busy)
          const DecoratedBox(
            decoration: BoxDecoration(color: Color(0x66000000)),
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: lumeAccent,
              ),
            ),
          ),
      ],
    ),
  );
}

class _SortProgress extends StatelessWidget {
  const _SortProgress({
    required this.reviewed,
    required this.total,
    required this.pendingDelete,
  });

  final int reviewed;
  final int total;
  final int pendingDelete;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 5, 18, 4),
    child: Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              total == 0 ? 'Aucune photo' : '$reviewed sur $total',
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Spacer(),
            if (pendingDelete > 0)
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.delete_sweep_outlined,
                    color: Color(0xFFFF8D99),
                    size: 16,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '$pendingDelete en attente',
                    style: const TextStyle(
                      color: Color(0xFFFFA2AC),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : reviewed / total,
            minHeight: 4,
            backgroundColor: Colors.white10,
            color: lumeAccent,
          ),
        ),
        const SizedBox(height: 10),
        const Row(
          children: <Widget>[
            Icon(Icons.west_rounded, color: lumeAccent, size: 17),
            SizedBox(width: 5),
            Text(
              'Garder',
              style: TextStyle(
                color: lumeAccent,
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
            Spacer(),
            Text(
              'Supprimer',
              style: TextStyle(
                color: Color(0xFFFF8D99),
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
            SizedBox(width: 5),
            Icon(Icons.east_rounded, color: Color(0xFFFF8D99), size: 17),
          ],
        ),
      ],
    ),
  );
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({
    required this.alignment,
    required this.color,
    required this.icon,
    required this.label,
  });

  final Alignment alignment;
  final Color color;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: color,
    child: Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, color: const Color(0xFF11150C), size: 38),
            const SizedBox(height: 7),
            Text(
              label,
              style: const TextStyle(
                color: Color(0xFF11150C),
                fontSize: 11,
                fontWeight: FontWeight.w900,
                letterSpacing: .7,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SortPhotoCard extends StatelessWidget {
  const _SortPhotoCard({
    super.key,
    required this.asset,
    required this.date,
    this.previewOnly = false,
  });

  final AssetEntity asset;
  final DateTime date;
  final bool previewOnly;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: const Color(0xFF171920),
      borderRadius: BorderRadius.circular(28),
      border: Border.all(color: Colors.white.withValues(alpha: .09)),
      boxShadow: const <BoxShadow>[
        BoxShadow(
          color: Color(0xA0000000),
          blurRadius: 34,
          offset: Offset(0, 18),
        ),
      ],
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: <Widget>[
        Expanded(child: _SortPhotoImage(asset: asset)),
        if (!previewOnly)
          Padding(
            padding: const EdgeInsets.fromLTRB(17, 13, 15, 14),
            child: Row(
              children: <Widget>[
                Container(
                  width: 35,
                  height: 35,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .06),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.calendar_today_rounded,
                    color: Colors.white54,
                    size: 16,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        galleryLongDate(date),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if ((asset.title ?? '').isNotEmpty)
                        Text(
                          asset.title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 10.5,
                          ),
                        ),
                    ],
                  ),
                ),
                if (asset.isFavorite)
                  const Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: Icon(
                      Icons.star_rounded,
                      color: lumeAccent,
                      size: 22,
                    ),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _SortPhotoImage extends StatefulWidget {
  const _SortPhotoImage({required this.asset});

  final AssetEntity asset;

  @override
  State<_SortPhotoImage> createState() => _SortPhotoImageState();
}

class _SortPhotoImageState extends State<_SortPhotoImage> {
  late Future<File?> _file = widget.asset.file;
  late Future<Uint8List?> _videoThumbnail = LumeThumbnailCache.load(
    widget.asset,
    size: 920,
    quality: 90,
  );

  @override
  void didUpdateWidget(covariant _SortPhotoImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _file = widget.asset.file;
      _videoThumbnail = LumeThumbnailCache.load(
        widget.asset,
        size: 920,
        quality: 90,
      );
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: widget.asset.type == AssetType.video
        ? FutureBuilder<Uint8List?>(
            future: _videoThumbnail,
            builder: (context, snapshot) {
              if (snapshot.hasData && snapshot.data != null) {
                return Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    Image.memory(snapshot.data!, fit: BoxFit.contain),
                    const Center(
                      child: CircleAvatar(
                        radius: 31,
                        backgroundColor: Color(0xB8000000),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 39,
                        ),
                      ),
                    ),
                  ],
                );
              }
              return const Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: lumeAccent,
                ),
              );
            },
          )
        : FutureBuilder<File?>(
            future: _file,
            builder: (context, snapshot) {
              if (snapshot.hasData && snapshot.data != null) {
                return Image.file(
                  snapshot.data!,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, error, stack) =>
                      const _SortImagePlaceholder(),
                );
              }
              if (snapshot.hasError) return const _SortImagePlaceholder();
              return const Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: lumeAccent,
                ),
              );
            },
          ),
  );
}

class _SortImagePlaceholder extends StatelessWidget {
  const _SortImagePlaceholder();

  @override
  Widget build(BuildContext context) => const Center(
    child: Icon(Icons.broken_image_outlined, color: Colors.white38, size: 42),
  );
}

class _SortActions extends StatelessWidget {
  const _SortActions({
    required this.asset,
    required this.busy,
    required this.onKeep,
    required this.onDelete,
    required this.onFavorite,
    required this.onGallery,
  });

  final AssetEntity asset;
  final bool busy;
  final VoidCallback onKeep;
  final VoidCallback onDelete;
  final VoidCallback onFavorite;
  final VoidCallback onGallery;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 9, 14, 12),
    decoration: BoxDecoration(
      color: const Color(0xFF111319),
      border: Border(
        top: BorderSide(color: Colors.white.withValues(alpha: .06)),
      ),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: <Widget>[
        _SortMainAction(
          icon: Icons.west_rounded,
          label: 'Garder',
          color: lumeAccent,
          onTap: busy ? null : onKeep,
        ),
        _SortToolAction(
          icon: Icons.auto_awesome_mosaic_rounded,
          label: 'Galerie',
          color: const Color(0xFFB8A4FF),
          onTap: busy ? null : onGallery,
        ),
        _SortToolAction(
          icon: asset.isFavorite
              ? Icons.star_rounded
              : Icons.star_outline_rounded,
          label: asset.isFavorite ? 'Favori' : 'Favoris',
          color: asset.isFavorite ? lumeAccent : const Color(0xFFFFD66B),
          onTap: busy ? null : onFavorite,
        ),
        _SortMainAction(
          icon: Icons.east_rounded,
          label: 'Supprimer',
          color: const Color(0xFFFF7282),
          onTap: busy ? null : onDelete,
        ),
      ],
    ),
  );
}

class _SortMainAction extends StatelessWidget {
  const _SortMainAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _SortActionBase(
    label: label,
    child: Material(
      color: onTap == null ? Colors.white10 : color,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(
          dimension: 55,
          child: Icon(
            icon,
            color: onTap == null ? Colors.white24 : const Color(0xFF11150C),
            size: 25,
          ),
        ),
      ),
    ),
  );
}

class _SortToolAction extends StatelessWidget {
  const _SortToolAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _SortActionBase(
    label: label,
    child: Material(
      color: color.withValues(alpha: .12),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(
          dimension: 45,
          child: Icon(
            icon,
            color: onTap == null ? Colors.white24 : color,
            size: 21,
          ),
        ),
      ),
    ),
  );
}

class _SortActionBase extends StatelessWidget {
  const _SortActionBase({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      child,
      const SizedBox(height: 5),
      Text(
        label,
        style: const TextStyle(
          color: Colors.white54,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class _SortComplete extends StatelessWidget {
  const _SortComplete({
    required this.kept,
    required this.pendingDelete,
    required this.onFinish,
  });

  final int kept;
  final int pendingDelete;
  final VoidCallback? onFinish;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 84,
            height: 84,
            decoration: const BoxDecoration(
              color: lumeAccent,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.done_all_rounded,
              color: Color(0xFF11150C),
              size: 42,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Tri terminé',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 9),
          Text(
            '$kept gardée${kept > 1 ? 's' : ''} · '
            '$pendingDelete à supprimer',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white54),
          ),
          const SizedBox(height: 26),
          FilledButton.icon(
            onPressed: onFinish,
            style: FilledButton.styleFrom(
              backgroundColor: pendingDelete > 0
                  ? const Color(0xFFFF7282)
                  : lumeAccent,
              foregroundColor: const Color(0xFF11150C),
              minimumSize: const Size(210, 52),
            ),
            icon: Icon(
              pendingDelete > 0
                  ? Icons.delete_sweep_rounded
                  : Icons.check_rounded,
            ),
            label: Text(pendingDelete > 0 ? 'Valider la corbeille' : 'Fermer'),
          ),
        ],
      ),
    ),
  );
}
