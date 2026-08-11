import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import 'gallery_controller.dart';
import 'gallery_format.dart';
import 'photo_sorter.dart';
import 'photo_map.dart';
import 'photo_widgets.dart';
import 'smart_collections.dart';
import 'smart_home.dart';
import 'sharing/shared_album_pages.dart';
import 'sharing/shared_albums_controller.dart';

class LumeApp extends StatefulWidget {
  const LumeApp({super.key, required this.sharedAlbums});

  final SharedAlbumsController sharedAlbums;

  @override
  State<LumeApp> createState() => _LumeAppState();
}

class _LumeAppState extends State<LumeApp> {
  late final LumeGalleryController _controller;

  @override
  void initState() {
    super.initState();
    _controller = LumeGalleryController()..initialize();
    unawaited(widget.sharedAlbums.initialize());
  }

  @override
  void dispose() {
    _controller.dispose();
    widget.sharedAlbums.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Lume',
    debugShowCheckedModeBanner: false,
    themeMode: ThemeMode.dark,
    darkTheme: ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: lumeBackground,
      colorScheme: const ColorScheme.dark(
        primary: lumeAccent,
        onPrimary: Color(0xFF12150D),
        secondary: Color(0xFFB8A4FF),
        surface: lumeSurface,
        onSurface: Color(0xFFF7F7FA),
        onSurfaceVariant: Color(0xFFA6A8B2),
        outline: Color(0xFF32343D),
      ),
      splashFactory: InkSparkle.splashFactory,
      textTheme: const TextTheme(
        displaySmall: TextStyle(
          fontSize: 40,
          height: .98,
          fontWeight: FontWeight.w900,
          letterSpacing: -1.8,
        ),
        headlineMedium: TextStyle(
          fontSize: 28,
          height: 1.05,
          fontWeight: FontWeight.w900,
          letterSpacing: -1.1,
        ),
        titleLarge: TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w800,
          letterSpacing: -.6,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          letterSpacing: -.25,
        ),
        bodyLarge: TextStyle(fontSize: 16, height: 1.45),
        bodyMedium: TextStyle(fontSize: 14, height: 1.42),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
    ),
    home: GalleryShell(
      controller: _controller,
      sharedAlbums: widget.sharedAlbums,
    ),
  );
}

class GalleryShell extends StatefulWidget {
  const GalleryShell({
    super.key,
    required this.controller,
    required this.sharedAlbums,
  });

  final LumeGalleryController controller;
  final SharedAlbumsController sharedAlbums;

  @override
  State<GalleryShell> createState() => _GalleryShellState();
}

class _GalleryShellState extends State<GalleryShell>
    with WidgetsBindingObserver {
  int _tab = 0;
  DateTime? _backgroundedAt;
  String? _promptedSharedInvite;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.sharedAlbums.addListener(_handleSharedInvitation);
  }

  void _handleSharedInvitation() {
    if (!mounted || !widget.controller.unlocked) return;
    final token = widget.sharedAlbums.pendingInviteToken;
    if (token == null || token == _promptedSharedInvite) return;
    _promptedSharedInvite = token;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.sharedAlbums.pendingInviteToken != token) return;
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => SharedAlbumsPage(
            controller: widget.sharedAlbums,
            galleryController: widget.controller,
          ),
        ),
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final leftAt = _backgroundedAt;
      _backgroundedAt = null;
      if (leftAt != null &&
          DateTime.now().difference(leftAt) > const Duration(seconds: 20)) {
        widget.controller.lock();
      }
      widget.controller.setAppActive(true);
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      widget.controller.setAppActive(false);
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgroundedAt ??= DateTime.now();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.sharedAlbums.removeListener(_handleSharedInvitation);
    super.dispose();
  }

  Future<void> _shareSelection() async {
    try {
      await widget.controller.shareSelection();
      widget.controller.clearSelection();
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de partager ces photos.')),
      );
    }
  }

  Future<void> _addSelectionToGallery() async {
    final gallery = await _pickCustomGallery(context, widget.controller);
    if (gallery == null || !mounted) return;
    final count = widget.controller.selectedCount;
    await widget.controller.addSelectionToCustomGallery(gallery.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count == 1
              ? 'Photo ajoutée à ${gallery.name}'
              : '$count photos ajoutées à ${gallery.name}',
        ),
      ),
    );
  }

  Future<void> _organizeSelection() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1C1E25),
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 0, 8, 14),
                child: Text(
                  'Ranger les photos',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900),
                ),
              ),
              _OrganizeTile(
                icon: Icons.auto_awesome_mosaic_rounded,
                color: lumeAccent,
                title: 'Dans une mini-galerie',
                subtitle: 'Sans modifier les albums de l’appareil',
                onTap: () => Navigator.of(sheetContext).pop('gallery'),
              ),
              const SizedBox(height: 8),
              _OrganizeTile(
                icon: Icons.drive_file_move_rounded,
                color: const Color(0xFFB8A4FF),
                title: Platform.isIOS
                    ? 'Dans un album Apple Photos'
                    : 'Dans un dossier Android',
                subtitle: Platform.isIOS
                    ? 'Ajoute les photos à un véritable album iPhone'
                    : 'Déplace réellement les fichiers sur le téléphone',
                onTap: () => Navigator.of(sheetContext).pop('folder'),
              ),
              const SizedBox(height: 8),
              _OrganizeTile(
                icon: Icons.cloud_upload_outlined,
                color: const Color(0xFF5CE6B8),
                title: 'Dans un album partagé',
                subtitle: 'Envoie une copie privée en qualité originale',
                onTap: () => Navigator.of(sheetContext).pop('shared'),
              ),
              const SizedBox(height: 8),
              _OrganizeTile(
                icon: Icons.lock_rounded,
                color: const Color(0xFFFFBD66),
                title: 'Dans la galerie privée',
                subtitle:
                    'Copie interne puis retire les originaux de la galerie',
                onTap: () => Navigator.of(sheetContext).pop('private'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'gallery') {
      await _addSelectionToGallery();
      return;
    }
    if (action == 'folder') {
      final target = await _pickDeviceFolder(context, widget.controller);
      if (target == null || !mounted) return;
      try {
        final moved = await widget.controller.moveSelectionToDeviceFolder(
          target,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              moved
                  ? (Platform.isIOS
                        ? 'Photos ajoutées à l’album Apple Photos'
                        : 'Photos déplacées dans le dossier Android')
                  : 'Déplacement annulé',
            ),
          ),
        );
      } on PlatformException {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                Platform.isIOS
                    ? 'Apple Photos n’a pas autorisé cette modification.'
                    : 'Android n’a pas autorisé ce déplacement.',
              ),
            ),
          );
        }
      }
      return;
    }

    if (action == 'shared') {
      final album = await showSharedAlbumPicker(
        context,
        controller: widget.sharedAlbums,
        galleryController: widget.controller,
      );
      if (album == null || !mounted) return;
      final assets = widget.controller.assetsForIds(
        widget.controller.selectedPhotoIds,
      );
      try {
        final result = await widget.sharedAlbums.uploadAssets(album.id, assets);
        if (!mounted) return;
        if (result.uploaded > 0) widget.controller.clearSelection();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.failed.isEmpty
                  ? '${result.uploaded} médias ajoutés à ${album.title}'
                  : '${result.uploaded} ajoutés · ${result.failed.length} ignorés',
            ),
          ),
        );
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('L’envoi n’a pas pu démarrer. Vérifie ta connexion.'),
          ),
        );
      }
      return;
    }

    if (!widget.controller.hasPrivatePin) {
      final created = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (setupContext) => _PinGateScreen(
            controller: widget.controller,
            privateMode: true,
            onUnlocked: () => Navigator.of(setupContext).pop(true),
          ),
        ),
      );
      if (created != true || !mounted) return;
      widget.controller.lockPrivate();
    }

    final count = widget.controller.selectedCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        icon: const Icon(
          Icons.lock_rounded,
          color: Color(0xFFFFBD66),
          size: 34,
        ),
        title: Text(
          count == 1
              ? 'Rendre cette photo privée ?'
              : 'Rendre $count photos privées ?',
        ),
        content: Text(
          Platform.isIOS
              ? 'Lume place une copie dans son stockage privé, puis Apple retire les originaux de Photos après votre confirmation.'
              : 'Lume place une copie dans son stockage privé, puis Android retire les originaux de la galerie publique après votre confirmation.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            icon: const Icon(Icons.lock_rounded),
            label: const Text('Masquer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final imported = await widget.controller.importSelectionToPrivate();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            imported == 0
                ? 'Déplacement privé annulé'
                : (imported == 1
                      ? 'Photo placée dans l’espace privé'
                      : '$imported photos placées dans l’espace privé'),
          ),
        ),
      );
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Impossible de créer les copies privées.'),
          ),
        );
      }
    }
  }

  Future<void> _changeSelectionDate() =>
      _showSelectionDateEditor(context, widget.controller);

  Future<void> _deleteSelection() async {
    final count = widget.controller.selectedCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: Text(
          count == 1 ? 'Supprimer cette photo ?' : 'Supprimer $count photos ?',
        ),
        content: Text(
          Platform.isIOS
              ? 'Apple demandera une dernière confirmation avant de les supprimer de Photos.'
              : 'Android demandera une dernière confirmation avant de les supprimer du téléphone.',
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
    if (confirmed != true) return;
    try {
      final deleted = await widget.controller.deleteSelection();
      if (!mounted || deleted == 0) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            deleted == 1 ? 'Photo supprimée' : '$deleted photos supprimées',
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
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final controller = widget.controller;
      if (controller.starting) {
        return _LumeLoadingScreen(
          progress: controller.preparingThumbnails
              ? controller.thumbnailProgress
              : null,
          photoCount: controller.totalPhotos,
        );
      }
      if (!controller.unlocked) {
        return _PinGateScreen(
          key: ValueKey<String>('main-pin-${controller.mainLockEpoch}'),
          controller: controller,
        );
      }
      if (!controller.hasAccess) {
        return _AccessScreen(controller: controller);
      }
      _handleSharedInvitation();
      return PopScope<void>(
        canPop: !controller.selectionMode,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && controller.selectionMode) controller.clearSelection();
        },
        child: Scaffold(
          extendBody: true,
          body: _LumeBackdrop(
            child: IndexedStack(
              index: _tab,
              children: <Widget>[
                SmartHomePage(
                  controller: controller,
                  onOpenLibrary: () => setState(() => _tab = 1),
                  onOpenCollections: () => setState(() => _tab = 2),
                  onStartSort: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PhotoSortPage(
                        controller: controller,
                        pickGallery: (sortContext) =>
                            _pickCustomGallery(sortContext, controller),
                      ),
                    ),
                  ),
                  onSearch: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PhotoSearchPage(controller: controller),
                    ),
                  ),
                  onOpenMap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PhotoMapPage(controller: controller),
                    ),
                  ),
                ),
                TimelinePage(controller: controller),
                FoldersPage(
                  controller: controller,
                  sharedAlbums: widget.sharedAlbums,
                ),
              ],
            ),
          ),
          bottomNavigationBar: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: controller.selectionMode
                ? _SelectionDock(
                    key: const ValueKey<String>('selection-dock'),
                    count: controller.selectedCount,
                    onAdd: _organizeSelection,
                    onDate: _changeSelectionDate,
                    onShare: _shareSelection,
                    onDelete: _deleteSelection,
                  )
                : _LumeDock(
                    key: const ValueKey<String>('navigation-dock'),
                    currentIndex: _tab,
                    onSelected: (index) {
                      if (index == _tab) return;
                      HapticFeedback.selectionClick();
                      setState(() => _tab = index);
                    },
                  ),
          ),
        ),
      );
    },
  );
}

class _LumeBackdrop extends StatelessWidget {
  const _LumeBackdrop({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[Color(0xFF0C0D13), lumeBackground, Color(0xFF090B0E)],
      ),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned(
          width: 330,
          height: 330,
          right: -190,
          top: -160,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: <Color>[
                    const Color(0xFF795DFF).withValues(alpha: .16),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

class _LumeDock extends StatelessWidget {
  const _LumeDock({
    super.key,
    required this.currentIndex,
    required this.onSelected,
  });

  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => SafeArea(
    minimum: const EdgeInsets.fromLTRB(14, 0, 14, 9),
    child: Container(
      height: 62,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: const Color(0xF2171920),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: .08)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 20,
            offset: Offset(0, 9),
          ),
        ],
      ),
      child: Row(
        children: <Widget>[
          _DockItem(
            icon: Icons.auto_awesome_outlined,
            activeIcon: Icons.auto_awesome_rounded,
            label: 'Accueil',
            selected: currentIndex == 0,
            onTap: () => onSelected(0),
          ),
          const SizedBox(width: 4),
          _DockItem(
            icon: Icons.photo_library_outlined,
            activeIcon: Icons.photo_library_rounded,
            label: 'Photos',
            selected: currentIndex == 1,
            onTap: () => onSelected(1),
          ),
          const SizedBox(width: 4),
          _DockItem(
            icon: Icons.folder_outlined,
            activeIcon: Icons.folder_rounded,
            label: 'Albums',
            selected: currentIndex == 2,
            onTap: () => onSelected(2),
          ),
        ],
      ),
    ),
  );
}

class _SelectionDock extends StatelessWidget {
  const _SelectionDock({
    super.key,
    required this.count,
    required this.onShare,
    required this.onDelete,
    this.onAdd,
    this.onDate,
  });

  final int count;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final VoidCallback? onAdd;
  final VoidCallback? onDate;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$count photos sélectionnées',
    child: SafeArea(
      minimum: const EdgeInsets.fromLTRB(28, 0, 28, 12),
      child: Container(
        height: 72,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: const Color(0xF51B1D24),
          borderRadius: BorderRadius.circular(25),
          border: Border.all(color: Colors.white.withValues(alpha: .09)),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0xA0000000),
              blurRadius: 35,
              offset: Offset(0, 15),
            ),
          ],
        ),
        child: Row(
          children: <Widget>[
            if (onAdd != null)
              Expanded(
                child: _SelectionAction(
                  icon: Icons.add_to_photos_outlined,
                  label: 'Ajouter',
                  onTap: onAdd!,
                ),
              ),
            if (onDate != null)
              Expanded(
                child: _SelectionAction(
                  icon: Icons.calendar_month_outlined,
                  label: 'Date',
                  onTap: onDate!,
                ),
              ),
            Expanded(
              child: _SelectionAction(
                icon: Icons.share_rounded,
                label: 'Partager',
                onTap: onShare,
              ),
            ),
            Expanded(
              child: _SelectionAction(
                icon: Icons.delete_outline_rounded,
                label: 'Supprimer',
                color: const Color(0xFFFF8793),
                onTap: onDelete,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SelectionAction extends StatelessWidget {
  const _SelectionAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = Colors.white,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon, color: color, size: 23),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    ),
  );
}

class _OrganizeTile extends StatelessWidget {
  const _OrganizeTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: .045),
    borderRadius: BorderRadius.circular(19),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      onTap: onTap,
      minTileHeight: 76,
      leading: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .13),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Icon(icon, color: color),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle, style: const TextStyle(color: Colors.white54)),
      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white38),
    ),
  );
}

Future<String?> _pickDeviceFolder(
  BuildContext context,
  LumeGalleryController controller,
) async {
  final action = await showModalBottomSheet<Object>(
    context: context,
    backgroundColor: const Color(0xFF1C1E25),
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * .72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(22, 0, 22, 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      Platform.isIOS
                          ? 'Choisir un album Apple Photos'
                          : 'Choisir un dossier Android',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const CircleAvatar(
                backgroundColor: lumeAccent,
                foregroundColor: Color(0xFF11150C),
                child: Icon(Icons.create_new_folder_rounded),
              ),
              title: const Text(
                'Créer un nouveau dossier',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(
                Platform.isIOS ? 'Dans Apple Photos' : 'Dans Images › Lume',
              ),
              onTap: () => Navigator.of(sheetContext).pop('new'),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: controller.albums.length,
                itemBuilder: (_, index) {
                  final snapshot = controller.albums[index];
                  return ListTile(
                    leading: const Icon(
                      Icons.folder_rounded,
                      color: Color(0xFFB8A4FF),
                    ),
                    title: Text(friendlyAlbumName(snapshot.album.name)),
                    subtitle: Text(galleryCountLabel(snapshot.count)),
                    onTap: () => Navigator.of(sheetContext).pop(snapshot.album),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || action == null) return null;
  if (action is AssetPathEntity) return action.relativePathAsync;

  final name = await _showGalleryNameDialog(
    context,
    title: Platform.isIOS
        ? 'Nouvel album Apple Photos'
        : 'Nouveau dossier Android',
    actionLabel: Platform.isIOS ? 'Créer et ajouter' : 'Créer et déplacer',
    initialValue: '',
  );
  if (name == null || name.trim().isEmpty) return null;
  return controller.suggestedDevicePath(name);
}

class _PinGateScreen extends StatefulWidget {
  const _PinGateScreen({
    super.key,
    required this.controller,
    this.privateMode = false,
    this.onUnlocked,
  });

  final LumeGalleryController controller;
  final bool privateMode;
  final VoidCallback? onUnlocked;

  @override
  State<_PinGateScreen> createState() => _PinGateScreenState();
}

class _PinGateScreenState extends State<_PinGateScreen> {
  String _digits = '';
  String? _firstPin;
  String? _message;
  bool _busy = false;
  int _attemptGeneration = 0;

  bool get _creating => widget.privateMode
      ? !widget.controller.hasPrivatePin
      : !widget.controller.hasPin;

  void _digit(String value) {
    if (_busy || _digits.length >= 4) return;
    HapticFeedback.selectionClick();
    var shouldSubmit = false;
    setState(() {
      _digits += value;
      _message = null;
      shouldSubmit = _digits.length == 4;
      if (shouldSubmit) _busy = true;
    });
    if (shouldSubmit) {
      final generation = ++_attemptGeneration;
      unawaited(_submit(generation));
    }
  }

  void _erase() {
    if (_busy || _digits.isEmpty) return;
    setState(() {
      _digits = _digits.substring(0, _digits.length - 1);
      _message = null;
    });
  }

  Future<void> _submit(int generation) async {
    final value = _digits;
    final privateMode = widget.privateMode;
    final creating = _creating;
    await Future<void>.delayed(const Duration(milliseconds: 130));
    if (!mounted ||
        generation != _attemptGeneration ||
        widget.privateMode != privateMode) {
      return;
    }
    try {
      if (creating) {
        if (_firstPin == null) {
          setState(() {
            _firstPin = value;
            _digits = '';
            _busy = false;
          });
          return;
        }
        if (_firstPin != value) {
          HapticFeedback.heavyImpact();
          setState(() {
            _firstPin = null;
            _digits = '';
            _busy = false;
            _message = 'Les deux codes ne correspondent pas. Recommence.';
          });
          return;
        }
        if (privateMode) {
          final saved = await widget.controller
              .setPrivatePin(value)
              .timeout(const Duration(seconds: 6));
          if (!mounted || generation != _attemptGeneration) return;
          if (saved) {
            widget.onUnlocked?.call();
          } else {
            HapticFeedback.heavyImpact();
            setState(() {
              _busy = false;
              _firstPin = null;
              _digits = '';
              _message = 'Choisis un code différent de celui de l’application.';
            });
          }
        } else {
          await widget.controller
              .setPin(value)
              .timeout(const Duration(seconds: 6));
          if (!mounted || generation != _attemptGeneration) return;
          widget.onUnlocked?.call();
        }
        return;
      }
      final unlocked = privateMode
          ? widget.controller.unlockPrivateWithPin(value)
          : widget.controller.unlockWithPin(value);
      if (unlocked) {
        widget.onUnlocked?.call();
      } else {
        HapticFeedback.heavyImpact();
        setState(() {
          _busy = false;
          _digits = '';
          _message = 'Code incorrect';
        });
      }
    } catch (_) {
      if (!mounted || generation != _attemptGeneration) return;
      HapticFeedback.heavyImpact();
      setState(() {
        _busy = false;
        _digits = '';
        _message = 'Réessaie dans un instant';
      });
    }
  }

  @override
  void didUpdateWidget(covariant _PinGateScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.privateMode != widget.privateMode ||
        oldWidget.controller != widget.controller) {
      _attemptGeneration += 1;
      _digits = '';
      _firstPin = null;
      _message = null;
      _busy = false;
    }
  }

  @override
  void dispose() {
    _attemptGeneration += 1;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.privateMode ? const Color(0xFFFFBD66) : lumeAccent;
    final title = _creating
        ? (_firstPin == null
              ? (widget.privateMode ? 'Crée le code privé' : 'Crée ton code')
              : 'Confirme ton code')
        : (widget.privateMode ? 'Galerie privée' : 'Bonjour');
    final subtitle = _creating
        ? (_firstPin == null
              ? (widget.privateMode
                    ? 'Un deuxième code, différent de celui de Lume'
                    : '4 chiffres pour protéger l’ouverture de Lume')
              : 'Saisis exactement les mêmes 4 chiffres')
        : (widget.privateMode
              ? 'Entre le deuxième code pour ouvrir le coffre'
              : 'Entre ton code pour ouvrir Lume');
    return Scaffold(
      backgroundColor: lumeBackground,
      body: _LumeBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(34, 28, 34, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: <Widget>[
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[
                            accent,
                            widget.privateMode
                                ? const Color(0xFFFFD99A)
                                : const Color(0xFF8BFFBB),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(25),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: accent.withValues(alpha: .22),
                            blurRadius: 35,
                          ),
                        ],
                      ),
                      child: Icon(
                        widget.privateMode
                            ? Icons.enhanced_encryption_rounded
                            : Icons.lock_rounded,
                        color: const Color(0xFF12150D),
                        size: 34,
                      ),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.1,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 14.5,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 30),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List<Widget>.generate(4, (index) {
                        final filled = index < _digits.length;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          margin: const EdgeInsets.symmetric(horizontal: 8),
                          width: filled ? 18 : 13,
                          height: filled ? 18 : 13,
                          decoration: BoxDecoration(
                            color: filled ? accent : Colors.transparent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: filled ? accent : Colors.white38,
                              width: 1.5,
                            ),
                          ),
                        );
                      }),
                    ),
                    SizedBox(
                      height: 44,
                      child: Center(
                        child: _busy
                            ? SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: accent,
                                ),
                              )
                            : Text(
                                _message ?? '',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFFFF8793),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                    SizedBox(
                      width: 300,
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 16,
                              mainAxisSpacing: 13,
                            ),
                        itemCount: 12,
                        itemBuilder: (_, index) {
                          if (index == 9) return const SizedBox.shrink();
                          if (index == 11) {
                            return IconButton(
                              onPressed: _erase,
                              icon: const Icon(Icons.backspace_outlined),
                            );
                          }
                          final digit = index == 10 ? '0' : '${index + 1}';
                          return Material(
                            color: Colors.white.withValues(alpha: .055),
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => _digit(digit),
                              child: Center(
                                child: Text(
                                  digit,
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_creating) ...<Widget>[
                      const SizedBox(height: 22),
                      const Text(
                        'Important : garde ce code. Il ne peut pas être récupéré sans effacer les données protégées.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white30,
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: selected ? lumeAccent.withValues(alpha: .13) : Colors.transparent,
      borderRadius: BorderRadius.circular(17),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 190),
          style: TextStyle(
            color: selected ? lumeAccent : Colors.white54,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                selected ? activeIcon : icon,
                color: selected ? lumeAccent : Colors.white54,
                size: 20,
              ),
              const SizedBox(width: 6),
              Text(label),
            ],
          ),
        ),
      ),
    ),
  );
}

enum _LibraryFilter {
  all,
  favorites,
  screenshots,
  videos,
  portraits,
  screenRecordings,
  recent,
}

enum _TimelineSort { newest, oldest }

class TimelinePage extends StatefulWidget {
  const TimelinePage({super.key, required this.controller});

  final LumeGalleryController controller;

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  late final ScrollController _scrollController;
  int _columns = 3;
  _LibraryFilter _filter = _LibraryFilter.all;
  _TimelineSort _sort = _TimelineSort.newest;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController()..addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 900) {
      widget.controller.loadMore();
    }
  }

  void _setFilter(_LibraryFilter filter) {
    if (filter == _filter) return;
    HapticFeedback.selectionClick();
    setState(() => _filter = filter);
    if (filter != _LibraryFilter.all) {
      unawaited(widget.controller.loadAll());
    }
  }

  bool _matchesFilter(AssetEntity photo) {
    switch (_filter) {
      case _LibraryFilter.all:
        return true;
      case _LibraryFilter.favorites:
        return photo.isFavorite;
      case _LibraryFilter.screenshots:
        final source = '${photo.title ?? ''} ${photo.relativePath ?? ''}'
            .toLowerCase();
        return photo.type == AssetType.image &&
            (source.contains('screenshot') ||
                source.contains('capture d’écran') ||
                source.contains('capture d\'écran'));
      case _LibraryFilter.videos:
        return photo.type == AssetType.video;
      case _LibraryFilter.portraits:
        final source = '${photo.title ?? ''} ${photo.relativePath ?? ''}'
            .toLowerCase();
        return photo.type == AssetType.image &&
            (photo.height > photo.width * 1.18 || source.contains('portrait'));
      case _LibraryFilter.screenRecordings:
        final source = '${photo.title ?? ''} ${photo.relativePath ?? ''}'
            .toLowerCase();
        return photo.type == AssetType.video &&
            (source.contains('screenrecord') ||
                source.contains('screen_record') ||
                source.contains('screen recording') ||
                source.contains('enregistrement d’écran') ||
                source.contains('enregistrement d\'écran'));
      case _LibraryFilter.recent:
        return DateTime.now()
                .difference(widget.controller.photoDate(photo))
                .inDays <=
            30;
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groups = <DateTime, List<AssetEntity>>{};
    final visiblePhotos =
        widget.controller.photos.where(_matchesFilter).toList()..sort((a, b) {
          final result = widget.controller
              .photoDate(a)
              .compareTo(widget.controller.photoDate(b));
          return _sort == _TimelineSort.oldest ? result : -result;
        });
    for (final photo in visiblePhotos) {
      groups
          .putIfAbsent(
            galleryDay(widget.controller.photoDate(photo)),
            () => <AssetEntity>[],
          )
          .add(photo);
    }
    final selectionMode = widget.controller.selectionMode;
    final gap = _columns >= 5 ? 2.0 : 4.0;
    final radius = _columns >= 5 ? 4.0 : (_columns == 4 ? 7.0 : 9.0);

    return Stack(
      children: <Widget>[
        RefreshIndicator(
          color: const Color(0xFF11150C),
          backgroundColor: lumeAccent,
          displacement: 84,
          onRefresh: widget.controller.refresh,
          child: CustomScrollView(
            key: const PageStorageKey<String>('lume-timeline'),
            controller: _scrollController,
            scrollCacheExtent: const ScrollCacheExtent.pixels(900),
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: _PageHeader(
                  eyebrow: 'LUME',
                  title: 'Photos',
                  subtitle: _filter == _LibraryFilter.all
                      ? galleryCountLabel(widget.controller.totalPhotos)
                      : galleryCountLabel(visiblePhotos.length),
                  trailing: _TimelineActions(
                    controller: widget.controller,
                    columns: _columns,
                    sort: _sort,
                    onColumnsChanged: (columns) =>
                        setState(() => _columns = columns),
                    onSortChanged: (sort) => setState(() => _sort = sort),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _LibraryFilterBar(
                  controller: widget.controller,
                  selected: _filter,
                  onSelected: _setFilter,
                ),
              ),
              if (widget.controller.hasLimitedAccess)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
                  sliver: SliverToBoxAdapter(
                    child: _LimitedAccessBanner(controller: widget.controller),
                  ),
                ),
              if (widget.controller.error != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                  sliver: SliverToBoxAdapter(
                    child: _InlineError(onRetry: widget.controller.refresh),
                  ),
                ),
              if (groups.isEmpty && !widget.controller.loadingLibrary)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _filter == _LibraryFilter.all
                      ? const _EmptyLibrary()
                      : _FilteredEmpty(filter: _filter),
                )
              else
                for (final entry in groups.entries) ...<Widget>[
                  SliverToBoxAdapter(
                    child: _DayHeader(
                      day: entry.key,
                      count: entry.value.length,
                      selectedCount: entry.value
                          .where(widget.controller.isSelected)
                          .length,
                      selectionMode: selectionMode,
                      onSelect: () =>
                          widget.controller.toggleGroupSelection(entry.value),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(gap, 0, gap, 18),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: _columns,
                        crossAxisSpacing: gap,
                        mainAxisSpacing: gap,
                      ),
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final asset = entry.value[index];
                        final globalIndex = widget.controller.photos.indexOf(
                          asset,
                        );
                        return PhotoThumbnail(
                          key: ValueKey<String>(asset.id),
                          asset: asset,
                          borderRadius: radius,
                          selectionMode: selectionMode,
                          selected: widget.controller.isSelected(asset),
                          onLongPress: () {
                            HapticFeedback.mediumImpact();
                            widget.controller.selectPhoto(asset);
                          },
                          onTap: () {
                            if (selectionMode) {
                              widget.controller.togglePhotoSelection(asset);
                              return;
                            }
                            openPhotoViewer(
                              context,
                              photos: List<AssetEntity>.of(
                                widget.controller.photos,
                              ),
                              initialIndex: globalIndex,
                            );
                          },
                        );
                      }, childCount: entry.value.length),
                    ),
                  ),
                ],
              if (widget.controller.loadingMore)
                const SliverToBoxAdapter(
                  child: SizedBox(
                    height: 132,
                    child: Center(
                      child: SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: lumeAccent,
                        ),
                      ),
                    ),
                  ),
                )
              else
                const SliverToBoxAdapter(child: SizedBox(height: 132)),
            ],
          ),
        ),
        if (selectionMode)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 12,
            right: 12,
            child: _SelectionTopBar(
              controller: widget.controller,
              scope: widget.controller.photos,
            ),
          ),
      ],
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.day,
    required this.count,
    required this.selectedCount,
    required this.selectionMode,
    required this.onSelect,
  });

  final DateTime day;
  final int count;
  final int selectedCount;
  final bool selectionMode;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 54,
    child: Row(
      children: <Widget>[
        const SizedBox(width: 17),
        Expanded(
          child: Text(
            galleryDayLabel(day),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Text(
          galleryCountLabel(count),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Colors.white30,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (selectionMode) ...<Widget>[
          const SizedBox(width: 10),
          Material(
            color: selectedCount == count
                ? lumeAccent
                : Colors.white.withValues(alpha: .06),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onSelect,
              child: SizedBox.square(
                dimension: 34,
                child: Icon(
                  selectedCount == count
                      ? Icons.check_rounded
                      : Icons.add_rounded,
                  color: selectedCount == count
                      ? const Color(0xFF11150C)
                      : Colors.white70,
                  size: 20,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(width: 12),
      ],
    ),
  );
}

class _SelectionTopBar extends StatelessWidget {
  const _SelectionTopBar({required this.controller, required this.scope});

  final LumeGalleryController controller;
  final List<AssetEntity> scope;

  @override
  Widget build(BuildContext context) {
    final allLoadedSelected =
        scope.isNotEmpty && scope.every(controller.isSelected);
    return Material(
      color: const Color(0xF51B1D24),
      borderRadius: BorderRadius.circular(22),
      elevation: 16,
      shadowColor: Colors.black,
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 60,
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: 'Annuler la sélection',
              onPressed: controller.clearSelection,
              icon: const Icon(Icons.close_rounded),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Text(
                controller.selectedCount == 1
                    ? '1 photo sélectionnée'
                    : '${controller.selectedCount} photos sélectionnées',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => controller.toggleGroupSelection(scope),
              icon: Icon(
                allLoadedSelected
                    ? Icons.deselect_rounded
                    : Icons.select_all_rounded,
                size: 19,
              ),
              label: Text(allLoadedSelected ? 'Aucun' : 'Tout'),
            ),
            const SizedBox(width: 5),
          ],
        ),
      ),
    );
  }
}

class _TimelineActions extends StatelessWidget {
  const _TimelineActions({
    required this.controller,
    required this.columns,
    required this.sort,
    required this.onColumnsChanged,
    required this.onSortChanged,
  });

  final LumeGalleryController controller;
  final int columns;
  final _TimelineSort sort;
  final ValueChanged<int> onColumnsChanged;
  final ValueChanged<_TimelineSort> onSortChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PhotoSearchPage(controller: controller),
            ),
          ),
          child: const _RoundAction(icon: Icons.search_rounded),
        ),
      ),
      const SizedBox(width: 8),
      _TimelineSortButton(sort: sort, onChanged: onSortChanged),
      const SizedBox(width: 8),
      _GridDensityButton(columns: columns, onChanged: onColumnsChanged),
    ],
  );
}

class _LibraryFilterBar extends StatelessWidget {
  const _LibraryFilterBar({
    required this.controller,
    required this.selected,
    required this.onSelected,
  });

  final LumeGalleryController controller;
  final _LibraryFilter selected;
  final ValueChanged<_LibraryFilter> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
    child: Row(
      children: <Widget>[
        _FilterPill(
          label: 'Tri rapide',
          icon: Icons.swipe_rounded,
          selected: false,
          accent: const Color(0xFFB8A4FF),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PhotoSortPage(
                controller: controller,
                pickGallery: (sortContext) =>
                    _pickCustomGallery(sortContext, controller),
              ),
            ),
          ),
        ),
        _FilterPill(
          label: 'Toutes',
          icon: Icons.photo_library_outlined,
          selected: selected == _LibraryFilter.all,
          onTap: () => onSelected(_LibraryFilter.all),
        ),
        _FilterPill(
          label: 'Favoris',
          icon: Icons.star_outline_rounded,
          selected: selected == _LibraryFilter.favorites,
          onTap: () => onSelected(_LibraryFilter.favorites),
        ),
        _FilterPill(
          label: 'Captures',
          icon: Icons.screenshot_rounded,
          selected: selected == _LibraryFilter.screenshots,
          onTap: () => onSelected(_LibraryFilter.screenshots),
        ),
        _FilterPill(
          label: 'Vidéos',
          icon: Icons.videocam_outlined,
          selected: selected == _LibraryFilter.videos,
          onTap: () => onSelected(_LibraryFilter.videos),
        ),
        _FilterPill(
          label: 'Portraits',
          icon: Icons.portrait_rounded,
          selected: selected == _LibraryFilter.portraits,
          onTap: () => onSelected(_LibraryFilter.portraits),
        ),
        _FilterPill(
          label: 'Écran enregistré',
          icon: Icons.screen_share_outlined,
          selected: selected == _LibraryFilter.screenRecordings,
          onTap: () => onSelected(_LibraryFilter.screenRecordings),
        ),
        _FilterPill(
          label: '30 derniers jours',
          icon: Icons.schedule_rounded,
          selected: selected == _LibraryFilter.recent,
          onTap: () => onSelected(_LibraryFilter.recent),
        ),
      ],
    ),
  );
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.accent,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Material(
      color: selected ? lumeAccent : const Color(0xFF171920),
      borderRadius: BorderRadius.circular(99),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 17,
                color: selected
                    ? const Color(0xFF11150C)
                    : accent ?? Colors.white54,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: selected ? const Color(0xFF11150C) : Colors.white70,
                  fontSize: 12.5,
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

class _FilteredEmpty extends StatelessWidget {
  const _FilteredEmpty({required this.filter});

  final _LibraryFilter filter;

  @override
  Widget build(BuildContext context) {
    final (icon, title, message) = switch (filter) {
      _LibraryFilter.favorites => (
        Icons.star_outline_rounded,
        'Aucun favori',
        'Ajoutez une étoile à vos meilleures photos pour les retrouver ici.',
      ),
      _LibraryFilter.screenshots => (
        Icons.screenshot_rounded,
        'Aucune capture d’écran',
        'Les captures détectées sur ce téléphone apparaîtront ici.',
      ),
      _LibraryFilter.videos => (
        Icons.videocam_outlined,
        'Aucune vidéo',
        'Les vidéos du téléphone apparaîtront ici.',
      ),
      _LibraryFilter.portraits => (
        Icons.portrait_rounded,
        'Aucun portrait',
        'Les photos verticales et les portraits apparaîtront ici.',
      ),
      _LibraryFilter.screenRecordings => (
        Icons.screen_share_outlined,
        'Aucun écran enregistré',
        'Les enregistrements d’écran détectés apparaîtront ici.',
      ),
      _LibraryFilter.recent => (
        Icons.schedule_rounded,
        'Aucune photo récente',
        'Aucune photo n’a été prise durant les 30 derniers jours.',
      ),
      _LibraryFilter.all => (
        Icons.photo_library_outlined,
        'Aucune photo',
        'Les photos du téléphone apparaîtront ici.',
      ),
    };
    return _EmptyState(icon: icon, title: title, message: message);
  }
}

class PhotoSearchPage extends StatefulWidget {
  const PhotoSearchPage({super.key, required this.controller});

  final LumeGalleryController controller;

  @override
  State<PhotoSearchPage> createState() => _PhotoSearchPageState();
}

class _PhotoSearchPageState extends State<PhotoSearchPage> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _queryController.addListener(_refresh);
    unawaited(widget.controller.loadAll());
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _focusNode.requestFocus(),
    );
  }

  void _refresh() => setState(() {});

  List<PeopleCollection> _peopleResults() {
    final query = _queryController.text.trim().toLowerCase();
    final people = widget.controller.peopleCollections;
    if (query.isEmpty) return people.take(12).toList(growable: false);
    return people
        .where((person) => person.title.toLowerCase().contains(query))
        .toList(growable: false);
  }

  List<AssetEntity> _results(List<PeopleCollection> matchingPeople) {
    return widget.controller.searchPhotos(_queryController.text);
  }

  void _useSuggestion(String value) {
    _queryController
      ..text = value
      ..selection = TextSelection.collapsed(offset: value.length);
    _focusNode.unfocus();
  }

  @override
  void dispose() {
    _queryController
      ..removeListener(_refresh)
      ..dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final matchingPeople = _peopleResults();
      final results = _results(matchingPeople);
      final hasQuery = _queryController.text.trim().isNotEmpty;
      return Scaffold(
        backgroundColor: lumeBackground,
        appBar: AppBar(
          backgroundColor: lumeBackground,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            tooltip: 'Retour',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          titleSpacing: 2,
          title: TextField(
            controller: _queryController,
            focusNode: _focusNode,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Personne, lieu, date, type…',
              hintStyle: const TextStyle(color: Colors.white38),
              border: InputBorder.none,
              filled: false,
              contentPadding: EdgeInsets.zero,
              suffixIcon: hasQuery
                  ? IconButton(
                      tooltip: 'Effacer',
                      onPressed: _queryController.clear,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    )
                  : null,
            ),
          ),
          bottom: widget.controller.loadingAll
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(2),
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    color: lumeAccent,
                  ),
                )
              : null,
        ),
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: <Widget>[
            if (!hasQuery)
              SliverToBoxAdapter(
                child: _SearchSuggestions(
                  places: widget.controller.knownPlaceNames
                      .take(5)
                      .toList(growable: false),
                  onSelect: _useSuggestion,
                  onMap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          PhotoMapPage(controller: widget.controller),
                    ),
                  ),
                ),
              ),
            if (matchingPeople.isNotEmpty) ...<Widget>[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 17, 16, 10),
                  child: Text(
                    'Personnes',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 108,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: matchingPeople.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 11),
                    itemBuilder: (context, index) {
                      final person = matchingPeople[index];
                      return _SearchPersonCard(
                        controller: widget.controller,
                        person: person,
                        onTap: () {
                          _focusNode.unfocus();
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PersonCollectionDetailPage(
                                controller: widget.controller,
                                personId: person.id,
                              ),
                            ),
                          );
                        },
                        onLongPress: () => showPersonActions(
                          context,
                          widget.controller,
                          person,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  matchingPeople.isEmpty ? 18 : 12,
                  16,
                  14,
                ),
                child: Text(
                  hasQuery
                      ? (results.isEmpty
                            ? 'Aucune photo correspondante'
                            : galleryCountLabel(results.length))
                      : 'Photos récentes',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            if (results.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Aucune correspondance',
                  message:
                      'Essayez une personne nommée, un dossier, un mois ou une année.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(5, 0, 5, 28),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final photo = results[index];
                    return PhotoThumbnail(
                      asset: photo,
                      borderRadius: 8,
                      onTap: () => openPhotoViewer(
                        context,
                        photos: results,
                        initialIndex: index,
                      ),
                    );
                  }, childCount: results.length),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _SearchSuggestions extends StatelessWidget {
  const _SearchSuggestions({
    required this.places,
    required this.onSelect,
    required this.onMap,
  });

  final List<String> places;
  final ValueChanged<String> onSelect;
  final VoidCallback onMap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          'Explorer',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: <Widget>[
            _SearchSuggestionChip(
              icon: Icons.favorite_rounded,
              label: 'Favoris',
              color: const Color(0xFFFF7895),
              onTap: () => onSelect('Favoris'),
            ),
            _SearchSuggestionChip(
              icon: Icons.videocam_rounded,
              label: 'Vidéos',
              color: const Color(0xFF75E6FF),
              onTap: () => onSelect('Vidéos'),
            ),
            _SearchSuggestionChip(
              icon: Icons.screenshot_rounded,
              label: 'Captures',
              color: const Color(0xFFFFC866),
              onTap: () => onSelect('Captures'),
            ),
            _SearchSuggestionChip(
              icon: Icons.portrait_rounded,
              label: 'Portraits',
              color: const Color(0xFFB8A4FF),
              onTap: () => onSelect('Portraits'),
            ),
            _SearchSuggestionChip(
              icon: Icons.map_rounded,
              label: 'Carte',
              color: lumeAccent,
              onTap: onMap,
            ),
            for (final place in places)
              _SearchSuggestionChip(
                icon: Icons.location_on_rounded,
                label: place,
                color: const Color(0xFF75E6FF),
                onTap: () => onSelect(place),
              ),
          ],
        ),
      ],
    ),
  );
}

class _SearchSuggestionChip extends StatelessWidget {
  const _SearchSuggestionChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: Icon(icon, size: 17, color: color),
    label: Text(label),
    onPressed: onTap,
    backgroundColor: const Color(0xFF171920),
    side: BorderSide(color: Colors.white.withValues(alpha: .07)),
    labelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
  );
}

class _SearchPersonCard extends StatelessWidget {
  const _SearchPersonCard({
    required this.controller,
    required this.person,
    required this.onTap,
    required this.onLongPress,
  });

  final LumeGalleryController controller;
  final PeopleCollection person;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final cover = controller.assetsForIds(<String>[
      ?person.coverAssetId,
      ...person.assetIds,
    ]).firstOrNull;
    return SizedBox(
      width: 76,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Column(
              children: <Widget>[
                Container(
                  width: 68,
                  height: 68,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: person.isNamed
                          ? lumeAccent.withValues(alpha: .78)
                          : Colors.white12,
                      width: 2,
                    ),
                  ),
                  child: ClipOval(
                    child: cover == null
                        ? const ColoredBox(
                            color: lumeSurface,
                            child: Icon(Icons.face_rounded),
                          )
                        : PhotoThumbnail(asset: cover, heroEnabled: false),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  person.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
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
}

class _GridDensityButton extends StatelessWidget {
  const _GridDensityButton({required this.columns, required this.onChanged});

  final int columns;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
    tooltip: 'Taille des photos',
    color: const Color(0xFF20222A),
    elevation: 14,
    initialValue: columns,
    onSelected: onChanged,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    itemBuilder: (context) => <PopupMenuEntry<int>>[
      _densityEntry(2, 'Très grandes', Icons.crop_square_rounded),
      _densityEntry(3, 'Classique', Icons.grid_view_rounded),
      _densityEntry(4, 'Compacte', Icons.grid_on_rounded),
      _densityEntry(5, 'Très compacte', Icons.apps_rounded),
      _densityEntry(6, 'Maximum de photos', Icons.view_comfy_alt_rounded),
    ],
    child: _RoundAction(
      icon: columns >= 5 ? Icons.apps_rounded : Icons.grid_view_rounded,
    ),
  );

  PopupMenuEntry<int> _densityEntry(int value, String label, IconData icon) =>
      PopupMenuItem<int>(
        value: value,
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 20,
              color: value == columns ? lumeAccent : Colors.white60,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontWeight: value == columns
                      ? FontWeight.w800
                      : FontWeight.w500,
                ),
              ),
            ),
            if (value == columns)
              const Icon(Icons.check_rounded, size: 19, color: lumeAccent),
          ],
        ),
      );
}

class _TimelineSortButton extends StatelessWidget {
  const _TimelineSortButton({required this.sort, required this.onChanged});

  final _TimelineSort sort;
  final ValueChanged<_TimelineSort> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_TimelineSort>(
    tooltip: 'Ordre des médias',
    color: const Color(0xFF20222A),
    initialValue: sort,
    onSelected: onChanged,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    itemBuilder: (context) => <PopupMenuEntry<_TimelineSort>>[
      _entry(_TimelineSort.newest, 'Plus récents d’abord', Icons.south_rounded),
      _entry(_TimelineSort.oldest, 'Plus anciens d’abord', Icons.north_rounded),
    ],
    child: _RoundAction(
      icon: sort == _TimelineSort.newest
          ? Icons.swap_vert_rounded
          : Icons.history_rounded,
    ),
  );

  PopupMenuEntry<_TimelineSort> _entry(
    _TimelineSort value,
    String label,
    IconData icon,
  ) => PopupMenuItem<_TimelineSort>(
    value: value,
    child: Row(
      children: <Widget>[
        Icon(icon, color: value == sort ? lumeAccent : Colors.white60),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
        if (value == sort)
          const Icon(Icons.check_rounded, color: lumeAccent, size: 19),
      ],
    ),
  );
}

Future<String?> _showGalleryNameDialog(
  BuildContext context, {
  required String title,
  required String actionLabel,
  String initialValue = '',
}) async {
  final textController = TextEditingController(text: initialValue);
  textController.selection = TextSelection.collapsed(
    offset: textController.text.length,
  );
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: const Color(0xFF202229),
      title: Text(title),
      content: TextField(
        controller: textController,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        maxLength: 50,
        decoration: const InputDecoration(
          labelText: 'Nom de la galerie',
          hintText: 'Vacances, famille, projets…',
        ),
        onSubmitted: (value) {
          if (value.trim().isNotEmpty) {
            Navigator.of(dialogContext).pop(value.trim());
          }
        },
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () {
            final value = textController.text.trim();
            if (value.isNotEmpty) Navigator.of(dialogContext).pop(value);
          },
          child: Text(actionLabel),
        ),
      ],
    ),
  );
  textController.dispose();
  return result;
}

Future<CustomGallery?> _createCustomGallery(
  BuildContext context,
  LumeGalleryController controller,
) async {
  final name = await _showGalleryNameDialog(
    context,
    title: 'Nouvelle mini-galerie',
    actionLabel: 'Créer',
  );
  if (name == null) return null;
  return controller.createCustomGallery(name);
}

Future<CustomGallery?> _pickCustomGallery(
  BuildContext context,
  LumeGalleryController controller,
) async {
  if (controller.customGalleries.isEmpty) {
    return _createCustomGallery(context, controller);
  }
  const createValue = '__create_gallery__';
  final selectedId = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    backgroundColor: const Color(0xFF191B22),
    showDragHandle: true,
    builder: (sheetContext) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheetContext).height * .72,
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: <Widget>[
          Text(
            'Ajouter à une galerie',
            style: Theme.of(sheetContext).textTheme.titleLarge,
          ),
          const SizedBox(height: 14),
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            leading: const CircleAvatar(
              backgroundColor: lumeAccent,
              foregroundColor: Color(0xFF11150C),
              child: Icon(Icons.add_rounded),
            ),
            title: const Text('Nouvelle mini-galerie'),
            subtitle: const Text(
              'Créer un nouvel album sans déplacer les fichiers',
            ),
            onTap: () => Navigator.of(sheetContext).pop(createValue),
          ),
          const Divider(height: 22),
          for (final gallery in controller.customGalleries)
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF292C35),
                child: Icon(Icons.photo_album_outlined, color: Colors.white70),
              ),
              title: Text(gallery.name),
              subtitle: Text(galleryCountLabel(gallery.assetIds.length)),
              onTap: () => Navigator.of(sheetContext).pop(gallery.id),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted || selectedId == null) return null;
  if (selectedId == createValue) {
    return _createCustomGallery(context, controller);
  }
  return controller.customGalleryById(selectedId);
}

Future<void> _showSelectionDateEditor(
  BuildContext context,
  LumeGalleryController controller,
) async {
  final anchor = controller.selectedAnchorDate ?? DateTime.now();
  final action = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    backgroundColor: const Color(0xFF191B22),
    showDragHandle: true,
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Modifier la date',
            style: Theme.of(sheetContext).textTheme.titleLarge,
          ),
          const SizedBox(height: 7),
          Text(
            '${controller.selectedCount} photos · l’ordre et les heures seront conservés',
            style: const TextStyle(color: Color(0x73FFFFFF)),
          ),
          const SizedBox(height: 18),
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
            ),
            tileColor: Colors.white.withValues(alpha: .045),
            leading: const Icon(
              Icons.calendar_month_rounded,
              color: lumeAccent,
            ),
            title: const Text('Changer uniquement l’année'),
            subtitle: Text(
              'Conserver le jour et l’heure · année actuelle : ${anchor.year}',
            ),
            onTap: () => Navigator.of(sheetContext).pop('year'),
          ),
          const SizedBox(height: 9),
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
            ),
            tileColor: Colors.white.withValues(alpha: .045),
            leading: const Icon(Icons.event_rounded, color: Color(0xFFB8A4FF)),
            title: const Text('Déplacer vers une nouvelle date'),
            subtitle: const Text(
              'Idéal pour déplacer toute une journée de photos',
            ),
            onTap: () => Navigator.of(sheetContext).pop('date'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || action == null) return;

  try {
    int changed = 0;
    if (action == 'year') {
      final year = await showDialog<int>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF202229),
          title: const Text('Choisir l’année'),
          content: SizedBox(
            width: 320,
            height: 330,
            child: YearPicker(
              firstDate: DateTime(1900),
              lastDate: DateTime(DateTime.now().year + 10),
              selectedDate: anchor,
              onChanged: (date) => Navigator.of(dialogContext).pop(date.year),
            ),
          ),
        ),
      );
      if (year == null || !context.mounted) return;
      changed = await controller.changeSelectionYear(year);
    } else {
      final date = await showDatePicker(
        context: context,
        initialDate: anchor,
        firstDate: DateTime(1900),
        lastDate: DateTime(DateTime.now().year + 10, 12, 31),
        helpText: 'NOUVELLE DATE DE LA PREMIÈRE PHOTO',
        cancelText: 'ANNULER',
        confirmText: 'DÉPLACER',
      );
      if (date == null || !context.mounted) return;
      changed = await controller.moveSelectionToDate(date);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          changed == 0
              ? 'Aucune date n’a été modifiée'
              : (changed == 1 ? 'Date modifiée' : '$changed dates modifiées'),
        ),
      ),
    );
  } on PlatformException {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          Platform.isIOS
              ? 'Apple Photos n’a pas autorisé la modification des dates.'
              : 'Android n’a pas autorisé la modification des dates.',
        ),
      ),
    );
  }
}

class FoldersPage extends StatelessWidget {
  const FoldersPage({
    super.key,
    required this.controller,
    required this.sharedAlbums,
  });

  final LumeGalleryController controller;
  final SharedAlbumsController sharedAlbums;

  Future<void> _createAndOpen(BuildContext context) async {
    final gallery = await _createCustomGallery(context, controller);
    if (gallery == null || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CustomGalleryDetailPage(
          galleryId: gallery.id,
          controller: controller,
        ),
      ),
    );
  }

  Future<void> _rename(BuildContext context, CustomGallery gallery) async {
    final name = await _showGalleryNameDialog(
      context,
      title: 'Renommer la galerie',
      actionLabel: 'Renommer',
      initialValue: gallery.name,
    );
    if (name != null) await controller.renameCustomGallery(gallery.id, name);
  }

  Future<void> _customize(BuildContext context, CustomGallery gallery) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CustomGalleryEditorPage(
          galleryId: gallery.id,
          controller: controller,
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, CustomGallery gallery) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: Text('Supprimer « ${gallery.name} » ?'),
        content: const Text(
          'La mini-galerie sera supprimée, mais toutes les photos resteront sur le téléphone.',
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
            child: const Text('Supprimer la galerie'),
          ),
        ],
      ),
    );
    if (confirmed == true) await controller.deleteCustomGallery(gallery.id);
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: const Color(0xFF11150C),
    backgroundColor: lumeAccent,
    displacement: 84,
    onRefresh: controller.refresh,
    child: CustomScrollView(
      key: const PageStorageKey<String>('lume-folders'),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: _PageHeader(
            eyebrow: 'LUME',
            title: 'Bibliothèque',
            subtitle: controller.albums.length == 1
                ? '1 dossier sur cet appareil'
                : '${controller.albums.length} dossiers sur cet appareil',
            trailing: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _createAndOpen(context),
                child: const _RoundAction(icon: Icons.add_rounded),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
          sliver: SliverToBoxAdapter(
            child: _PrivateGalleryCard(
              count: controller.privatePhotos.length,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PrivateGalleryPage(controller: controller),
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
          sliver: SliverToBoxAdapter(
            child: SharedAlbumsEntryCard(
              controller: sharedAlbums,
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => SharedAlbumsPage(
                    controller: sharedAlbums,
                    galleryController: controller,
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _LibrarySectionTitle(
            title: 'Mes mini-galeries',
            subtitle: controller.customGalleries.isEmpty
                ? 'Créez des albums sans déplacer les fichiers'
                : '${controller.customGalleries.length} galeries personnalisées',
          ),
        ),
        if (controller.customGalleries.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
            sliver: SliverToBoxAdapter(
              child: _CreateGalleryCard(onTap: () => _createAndOpen(context)),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 14,
                childAspectRatio: .82,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final gallery = controller.customGalleries[index];
                return _CustomGalleryCard(
                  key: ValueKey<String>(
                    'custom-${gallery.id}-${gallery.updatedAt}',
                  ),
                  gallery: gallery,
                  controller: controller,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CustomGalleryDetailPage(
                        galleryId: gallery.id,
                        controller: controller,
                      ),
                    ),
                  ),
                  onRename: () => _rename(context, gallery),
                  onCustomize: () => _customize(context, gallery),
                  onDelete: () => _delete(context, gallery),
                );
              }, childCount: controller.customGalleries.length),
            ),
          ),
        SliverToBoxAdapter(
          child: _LibrarySectionTitle(
            title: 'Sur cet appareil',
            subtitle: Platform.isIOS
                ? 'Albums créés dans Apple Photos et vos applications'
                : 'Dossiers physiques créés par Android et vos applications',
          ),
        ),
        if (controller.error != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
            sliver: SliverToBoxAdapter(
              child: _InlineError(onRetry: controller.refresh),
            ),
          ),
        if (controller.albums.isEmpty && !controller.loadingLibrary)
          const SliverToBoxAdapter(
            child: SizedBox(height: 280, child: _EmptyFolders()),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 128),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 14,
                childAspectRatio: .78,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final snapshot = controller.albums[index];
                return _AlbumCard(
                  snapshot: snapshot,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AlbumDetailPage(
                        snapshot: snapshot,
                        controller: controller,
                      ),
                    ),
                  ),
                );
              }, childCount: controller.albums.length),
            ),
          ),
      ],
    ),
  );
}

class _LibrarySectionTitle extends StatelessWidget {
  const _LibrarySectionTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(color: Colors.white38, fontSize: 12.5),
        ),
      ],
    ),
  );
}

class _PrivateGalleryCard extends StatelessWidget {
  const _PrivateGalleryCard({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(25),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Ink(
        height: 126,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              Color(0xFF342817),
              Color(0xFF1B1925),
              Color(0xFF171920),
            ],
          ),
          border: Border.all(color: const Color(0x44FFBD66)),
        ),
        child: Stack(
          children: <Widget>[
            Positioned(
              right: -22,
              top: -34,
              child: Icon(
                Icons.lock_rounded,
                size: 155,
                color: Colors.white.withValues(alpha: .035),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFBD66).withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(19),
                    ),
                    child: const Icon(
                      Icons.lock_rounded,
                      color: Color(0xFFFFBD66),
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 17),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Galerie privée',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          count == 0
                              ? 'Un espace protégé par ton code'
                              : galleryCountLabel(count),
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    color: Color(0xFFFFBD66),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CreateGalleryCard extends StatelessWidget {
  const _CreateGalleryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: lumeAccent.withValues(alpha: .08),
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        height: 118,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          border: Border.all(color: lumeAccent.withValues(alpha: .25)),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                color: lumeAccent,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.add_to_photos_rounded,
                color: Color(0xFF11150C),
              ),
            ),
            const SizedBox(width: 16),
            const Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Créer une mini-galerie',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Regroupez librement vos photos sans modifier les albums de l’appareil.',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_rounded, color: lumeAccent),
          ],
        ),
      ),
    ),
  );
}

enum _CustomGalleryMenuAction { customize, rename, delete }

class _CustomGalleryCard extends StatefulWidget {
  const _CustomGalleryCard({
    super.key,
    required this.gallery,
    required this.controller,
    required this.onTap,
    required this.onRename,
    required this.onCustomize,
    required this.onDelete,
  });

  final CustomGallery gallery;
  final LumeGalleryController controller;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onCustomize;
  final VoidCallback onDelete;

  @override
  State<_CustomGalleryCard> createState() => _CustomGalleryCardState();
}

class _CustomGalleryCardState extends State<_CustomGalleryCard> {
  late Future<List<AssetEntity>> _covers;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _loadCovers();
  }

  @override
  void didUpdateWidget(covariant _CustomGalleryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gallery.updatedAt != widget.gallery.updatedAt) _loadCovers();
  }

  void _loadCovers() {
    _covers = widget.controller.resolveCustomGalleryPhotos(
      widget.gallery,
      limit: 4,
    );
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTapDown: (_) => setState(() => _pressed = true),
    onTapCancel: () => setState(() => _pressed = false),
    onTapUp: (_) {
      setState(() => _pressed = false);
      HapticFeedback.selectionClick();
      widget.onTap();
    },
    child: AnimatedScale(
      duration: const Duration(milliseconds: 150),
      scale: _pressed ? .97 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF171920),
          borderRadius: BorderRadius.circular(23),
          border: Border.all(color: lumeAccent.withValues(alpha: .16)),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(5),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: FutureBuilder<List<AssetEntity>>(
                  future: _covers,
                  builder: (context, snapshot) => _CustomGalleryCover(
                    gallery: widget.gallery,
                    covers: snapshot.data ?? const <AssetEntity>[],
                    loading:
                        snapshot.connectionState == ConnectionState.waiting,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: Material(
                color: const Color(0xB3000000),
                shape: const CircleBorder(),
                child: PopupMenuButton<_CustomGalleryMenuAction>(
                  tooltip: 'Options de la galerie',
                  color: const Color(0xFF24262E),
                  icon: const Icon(Icons.more_horiz_rounded, size: 20),
                  onSelected: (action) {
                    if (action == _CustomGalleryMenuAction.customize) {
                      widget.onCustomize();
                    } else if (action == _CustomGalleryMenuAction.rename) {
                      widget.onRename();
                    } else {
                      widget.onDelete();
                    }
                  },
                  itemBuilder: (_) =>
                      const <PopupMenuEntry<_CustomGalleryMenuAction>>[
                        PopupMenuItem(
                          value: _CustomGalleryMenuAction.customize,
                          child: ListTile(
                            dense: true,
                            leading: Icon(Icons.palette_outlined),
                            title: Text('Personnaliser'),
                          ),
                        ),
                        PopupMenuItem(
                          value: _CustomGalleryMenuAction.rename,
                          child: ListTile(
                            dense: true,
                            leading: Icon(Icons.edit_outlined),
                            title: Text('Renommer'),
                          ),
                        ),
                        PopupMenuItem(
                          value: _CustomGalleryMenuAction.delete,
                          child: ListTile(
                            dense: true,
                            leading: Icon(
                              Icons.delete_outline_rounded,
                              color: Color(0xFFFF8793),
                            ),
                            title: Text('Supprimer'),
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

class _CustomGalleryCover extends StatelessWidget {
  const _CustomGalleryCover({
    required this.gallery,
    required this.covers,
    required this.loading,
  });

  final CustomGallery gallery;
  final List<AssetEntity> covers;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final accent = Color(gallery.accentValue);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (covers.isNotEmpty)
          PhotoThumbnail(
            asset: covers.first,
            heroEnabled: false,
            borderRadius: 0,
          )
        else
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  accent.withValues(alpha: .36),
                  const Color(0xFF191B23),
                ],
              ),
            ),
            child: Center(
              child: loading
                  ? const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white70,
                    )
                  : Icon(
                      Icons.auto_awesome_mosaic_rounded,
                      color: accent,
                      size: 45,
                    ),
            ),
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Colors.transparent,
                Color(0x22000000),
                Color(0xF0000000),
              ],
              stops: <double>[.25, .52, 1],
            ),
          ),
        ),
        Positioned(
          left: 15,
          right: 15,
          bottom: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (gallery.eventDate != null)
                Text(
                  galleryLongDate(
                    gallery.eventDate!,
                  ).split(' · ').first.toUpperCase(),
                  maxLines: 1,
                  style: TextStyle(
                    color: accent,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .8,
                  ),
                ),
              if (gallery.eventDate != null) const SizedBox(height: 5),
              Text(
                gallery.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  height: 1.02,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -.6,
                  shadows: <Shadow>[
                    Shadow(color: Colors.black, blurRadius: 12),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                galleryCountLabel(gallery.assetIds.length),
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AlbumCard extends StatefulWidget {
  const _AlbumCard({required this.snapshot, required this.onTap});

  final AlbumSnapshot snapshot;
  final VoidCallback onTap;

  @override
  State<_AlbumCard> createState() => _AlbumCardState();
}

class _AlbumCardState extends State<_AlbumCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) {
        setState(() => _pressed = false);
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      child: AnimatedScale(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        scale: _pressed ? .97 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF14161C),
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: Colors.white.withValues(alpha: .065)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: _AlbumMosaic(covers: snapshot.covers),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 9, 14, 15),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            friendlyAlbumName(snapshot.album.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            galleryCountLabel(snapshot.count),
                            style: const TextStyle(
                              color: Colors.white38,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.arrow_outward_rounded,
                      color: Colors.white30,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlbumMosaic extends StatelessWidget {
  const _AlbumMosaic({required this.covers});

  final List<AssetEntity> covers;

  @override
  Widget build(BuildContext context) {
    if (covers.isEmpty) {
      return const ColoredBox(
        color: Color(0xFF1B1D25),
        child: Center(
          child: Icon(
            Icons.folder_open_rounded,
            color: Colors.white24,
            size: 42,
          ),
        ),
      );
    }
    if (covers.length == 1) {
      return PhotoThumbnail(
        asset: covers.first,
        heroEnabled: false,
        borderRadius: 0,
      );
    }
    return GridView.builder(
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 3,
        mainAxisSpacing: 3,
      ),
      itemCount: math.min(4, covers.length),
      itemBuilder: (_, index) => PhotoThumbnail(
        asset: covers[index],
        heroEnabled: false,
        borderRadius: 0,
      ),
    );
  }
}

class _CustomGalleryHeroHeader extends StatelessWidget {
  const _CustomGalleryHeroHeader({required this.gallery, this.cover});

  final CustomGallery gallery;
  final AssetEntity? cover;

  @override
  Widget build(BuildContext context) {
    final accent = Color(gallery.accentValue);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (cover != null)
          PhotoThumbnail(
            asset: cover!,
            heroEnabled: false,
            borderRadius: 0,
            quality: 92,
          )
        else
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[accent.withValues(alpha: .42), lumeBackground],
              ),
            ),
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0x33000000),
                Color(0x22000000),
                Color(0xFA0E0F14),
              ],
              stops: <double>[0, .4, 1],
            ),
          ),
        ),
        Positioned(
          left: 20,
          right: 20,
          bottom: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (gallery.eventDate != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    galleryLongDate(
                      gallery.eventDate!,
                    ).split(' · ').first.toUpperCase(),
                    style: const TextStyle(
                      color: Color(0xFF10120D),
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .7,
                    ),
                  ),
                ),
              if (gallery.eventDate != null) const SizedBox(height: 12),
              Text(
                gallery.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 38,
                  height: .98,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.5,
                  shadows: <Shadow>[
                    Shadow(color: Colors.black54, blurRadius: 18),
                  ],
                ),
              ),
              if (gallery.description.isNotEmpty) ...<Widget>[
                const SizedBox(height: 11),
                Text(
                  gallery.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13.5,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class CustomGalleryDetailPage extends StatefulWidget {
  const CustomGalleryDetailPage({
    super.key,
    required this.galleryId,
    required this.controller,
  });

  final String galleryId;
  final LumeGalleryController controller;

  @override
  State<CustomGalleryDetailPage> createState() =>
      _CustomGalleryDetailPageState();
}

class _CustomGalleryDetailPageState extends State<CustomGalleryDetailPage> {
  List<AssetEntity> _photos = <AssetEntity>[];
  bool _loading = true;

  CustomGallery? get _gallery =>
      widget.controller.customGalleryById(widget.galleryId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final gallery = _gallery;
    if (gallery == null) return;
    if (mounted) setState(() => _loading = true);
    final photos = await widget.controller.resolveCustomGalleryPhotos(gallery);
    if (!mounted) return;
    setState(() {
      _photos = photos;
      _loading = false;
    });
  }

  Future<void> _addPhotos() async {
    final gallery = _gallery;
    if (gallery == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CustomGalleryPhotoPicker(
          galleryId: gallery.id,
          controller: widget.controller,
        ),
      ),
    );
    if (changed == true) await _load();
  }

  Future<void> _rename() async {
    final gallery = _gallery;
    if (gallery == null) return;
    final name = await _showGalleryNameDialog(
      context,
      title: 'Renommer la galerie',
      actionLabel: 'Renommer',
      initialValue: gallery.name,
    );
    if (name != null) {
      await widget.controller.renameCustomGallery(gallery.id, name);
    }
  }

  Future<void> _customize() async {
    final gallery = _gallery;
    if (gallery == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CustomGalleryEditorPage(
          galleryId: gallery.id,
          controller: widget.controller,
        ),
      ),
    );
    await _load();
  }

  Future<void> _deleteGallery() async {
    final gallery = _gallery;
    if (gallery == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: Text('Supprimer « ${gallery.name} » ?'),
        content: const Text(
          'Les photos originales resteront intactes dans la galerie du téléphone.',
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
    await widget.controller.deleteCustomGallery(gallery.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _shareSelection() async {
    try {
      await widget.controller.shareSelection();
      widget.controller.clearSelection();
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible de partager ces photos.')),
        );
      }
    }
  }

  Future<void> _removeSelection() async {
    final gallery = _gallery;
    if (gallery == null) return;
    final count = widget.controller.selectedCount;
    await widget.controller.removePhotosFromCustomGallery(
      gallery.id,
      widget.controller.selectedPhotoIds,
    );
    widget.controller.clearSelection();
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count == 1 ? 'Photo retirée de la galerie' : '$count photos retirées',
        ),
      ),
    );
  }

  Future<void> _changeDate() async {
    await _showSelectionDateEditor(context, widget.controller);
    await _load();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final gallery = _gallery;
      if (gallery == null) return const SizedBox.shrink();
      final selectionMode = widget.controller.selectionMode;
      return PopScope<void>(
        canPop: !selectionMode,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && selectionMode) widget.controller.clearSelection();
        },
        child: Scaffold(
          backgroundColor: lumeBackground,
          bottomNavigationBar: selectionMode
              ? _CustomGallerySelectionDock(
                  count: widget.controller.selectedCount,
                  onShare: _shareSelection,
                  onDate: _changeDate,
                  onRemove: _removeSelection,
                )
              : null,
          body: Stack(
            children: <Widget>[
              CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: <Widget>[
                  SliverAppBar(
                    pinned: true,
                    expandedHeight: 340,
                    backgroundColor: lumeBackground,
                    surfaceTintColor: Colors.transparent,
                    leading: IconButton(
                      tooltip: 'Retour',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    actions: <Widget>[
                      IconButton(
                        tooltip: 'Ajouter des photos',
                        onPressed: _addPhotos,
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                      ),
                      PopupMenuButton<_CustomGalleryMenuAction>(
                        tooltip: 'Options',
                        color: const Color(0xFF24262E),
                        onSelected: (action) {
                          if (action == _CustomGalleryMenuAction.customize) {
                            _customize();
                          } else if (action ==
                              _CustomGalleryMenuAction.rename) {
                            _rename();
                          } else {
                            _deleteGallery();
                          }
                        },
                        itemBuilder: (_) =>
                            const <PopupMenuEntry<_CustomGalleryMenuAction>>[
                              PopupMenuItem(
                                value: _CustomGalleryMenuAction.customize,
                                child: Text('Personnaliser'),
                              ),
                              PopupMenuItem(
                                value: _CustomGalleryMenuAction.rename,
                                child: Text('Renommer'),
                              ),
                              PopupMenuItem(
                                value: _CustomGalleryMenuAction.delete,
                                child: Text('Supprimer la galerie'),
                              ),
                            ],
                      ),
                    ],
                    flexibleSpace: FlexibleSpaceBar(
                      collapseMode: CollapseMode.parallax,
                      background: _CustomGalleryHeroHeader(
                        gallery: gallery,
                        cover: _photos.firstOrNull,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                      child: Row(
                        children: <Widget>[
                          Text(
                            galleryCountLabel(_photos.length),
                            style: const TextStyle(
                              color: Color(0x73FFFFFF),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (gallery.eventDate != null) ...<Widget>[
                            const SizedBox(width: 10),
                            Text(
                              '· ${galleryLongDate(gallery.eventDate!).split(' · ').first}',
                              style: const TextStyle(
                                color: Color(0x73FFFFFF),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          const Spacer(),
                          TextButton.icon(
                            onPressed: _addPhotos,
                            icon: const Icon(Icons.add_rounded, size: 19),
                            label: const Text('Ajouter'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_loading)
                    const SliverFillRemaining(
                      child: Center(
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: lumeAccent,
                        ),
                      ),
                    )
                  else if (_photos.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _EmptyCustomGallery(onAdd: _addPhotos),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(5, 0, 5, 28),
                      sliver: SliverGrid(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 4,
                              mainAxisSpacing: 4,
                            ),
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final photo = _photos[index];
                          return PhotoThumbnail(
                            asset: photo,
                            borderRadius: 8,
                            selectionMode: selectionMode,
                            selected: widget.controller.isSelected(photo),
                            onLongPress: () {
                              HapticFeedback.mediumImpact();
                              widget.controller.selectPhoto(photo);
                            },
                            onTap: () {
                              if (selectionMode) {
                                widget.controller.togglePhotoSelection(photo);
                                return;
                              }
                              openPhotoViewer(
                                context,
                                photos: List<AssetEntity>.of(_photos),
                                initialIndex: index,
                              ).then((_) => _load());
                            },
                          );
                        }, childCount: _photos.length),
                      ),
                    ),
                ],
              ),
              if (selectionMode)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 8,
                  left: 12,
                  right: 12,
                  child: _SelectionTopBar(
                    controller: widget.controller,
                    scope: _photos,
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _EmptyCustomGallery extends StatelessWidget {
  const _EmptyCustomGallery({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 20, 32, 50),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        const Icon(Icons.photo_album_outlined, color: Colors.white30, size: 72),
        const SizedBox(height: 20),
        Text(
          'Cette galerie est vide',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Ajoutez des photos existantes. Elles resteront aussi dans leurs dossiers originaux.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0x73FFFFFF), height: 1.45),
        ),
        const SizedBox(height: 22),
        FilledButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: const Text('Ajouter des photos'),
        ),
      ],
    ),
  );
}

class _CustomGallerySelectionDock extends StatelessWidget {
  const _CustomGallerySelectionDock({
    required this.count,
    required this.onShare,
    required this.onDate,
    required this.onRemove,
  });

  final int count;
  final VoidCallback onShare;
  final VoidCallback onDate;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$count photos sélectionnées',
    child: SafeArea(
      minimum: const EdgeInsets.fromLTRB(28, 0, 28, 12),
      child: Container(
        height: 72,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: const Color(0xF51B1D24),
          borderRadius: BorderRadius.circular(25),
          border: Border.all(color: Colors.white.withValues(alpha: .09)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: _SelectionAction(
                icon: Icons.share_rounded,
                label: 'Partager',
                onTap: onShare,
              ),
            ),
            Expanded(
              child: _SelectionAction(
                icon: Icons.calendar_month_outlined,
                label: 'Date',
                onTap: onDate,
              ),
            ),
            Expanded(
              child: _SelectionAction(
                icon: Icons.remove_circle_outline_rounded,
                label: 'Retirer',
                color: const Color(0xFFFFC36B),
                onTap: onRemove,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class CustomGalleryEditorPage extends StatefulWidget {
  const CustomGalleryEditorPage({
    super.key,
    required this.galleryId,
    required this.controller,
  });

  final String galleryId;
  final LumeGalleryController controller;

  @override
  State<CustomGalleryEditorPage> createState() =>
      _CustomGalleryEditorPageState();
}

class _CustomGalleryEditorPageState extends State<CustomGalleryEditorPage> {
  static const List<int> _accents = <int>[
    0xFFB8FF5A,
    0xFFB8A4FF,
    0xFFFFBD66,
    0xFFFF7E9B,
    0xFF61D9FF,
    0xFF7FFFD4,
  ];

  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  List<AssetEntity> _photos = <AssetEntity>[];
  DateTime? _eventDate;
  String? _coverAssetId;
  late int _accentValue;
  bool _saving = false;

  CustomGallery? get _gallery =>
      widget.controller.customGalleryById(widget.galleryId);

  @override
  void initState() {
    super.initState();
    final gallery = _gallery!;
    _nameController = TextEditingController(text: gallery.name)
      ..addListener(_refresh);
    _descriptionController = TextEditingController(text: gallery.description)
      ..addListener(_refresh);
    _eventDate = gallery.eventDate;
    _coverAssetId = gallery.coverAssetId;
    _accentValue = gallery.accentValue;
    unawaited(_load());
  }

  void _refresh() => setState(() {});

  Future<void> _load() async {
    final gallery = _gallery;
    if (gallery == null) return;
    final photos = await widget.controller.resolveCustomGalleryPhotos(gallery);
    if (mounted) setState(() => _photos = photos);
  }

  Future<void> _chooseCover() async {
    if (_photos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ajoute d’abord des photos à cette mini-galerie.'),
        ),
      );
      return;
    }
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF171920),
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .72,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 10, 12),
                child: Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        'Image de couverture',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          Navigator.of(sheetContext).pop('__automatic__'),
                      child: const Text('Automatique'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                  ),
                  itemCount: _photos.length,
                  itemBuilder: (_, index) {
                    final photo = _photos[index];
                    return PhotoThumbnail(
                      asset: photo,
                      heroEnabled: false,
                      borderRadius: 9,
                      selectionMode: true,
                      selected: photo.id == _coverAssetId,
                      onTap: () => Navigator.of(sheetContext).pop(photo.id),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    setState(
      () => _coverAssetId = selected == '__automatic__' ? null : selected,
    );
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _eventDate ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(DateTime.now().year + 20, 12, 31),
      helpText: 'DATE DE LA MINI-GALERIE',
      cancelText: 'ANNULER',
      confirmText: 'CHOISIR',
    );
    if (selected != null && mounted) setState(() => _eventDate = selected);
  }

  Future<void> _save() async {
    if (_saving || _nameController.text.trim().isEmpty) return;
    setState(() => _saving = true);
    await widget.controller.customizeCustomGallery(
      widget.galleryId,
      name: _nameController.text,
      description: _descriptionController.text,
      eventDate: _eventDate,
      coverAssetId: _coverAssetId,
      accentValue: _accentValue,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _nameController
      ..removeListener(_refresh)
      ..dispose();
    _descriptionController
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gallery = _gallery;
    if (gallery == null) return const SizedBox.shrink();
    final preview = CustomGallery(
      id: gallery.id,
      name: _nameController.text.trim().isEmpty
          ? 'Sans titre'
          : _nameController.text.trim(),
      assetIds: gallery.assetIds,
      createdAt: gallery.createdAt,
      updatedAt: gallery.updatedAt,
      coverAssetId: _coverAssetId,
      description: _descriptionController.text,
      eventDate: _eventDate,
      accentValue: _accentValue,
    );
    final cover = _photos.cast<AssetEntity?>().firstWhere(
      (photo) => photo?.id == _coverAssetId,
      orElse: () => _photos.firstOrNull,
    );
    return Scaffold(
      backgroundColor: lumeBackground,
      appBar: AppBar(
        backgroundColor: lumeBackground,
        title: const Text('Personnaliser'),
        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Enregistrer'),
          ),
        ],
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
        children: <Widget>[
          AspectRatio(
            aspectRatio: 1.38,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(27),
              child: _CustomGalleryCover(
                gallery: preview,
                covers: cover == null
                    ? const <AssetEntity>[]
                    : <AssetEntity>[cover],
                loading: false,
              ),
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _chooseCover,
            icon: const Icon(Icons.image_outlined),
            label: Text(
              _coverAssetId == null
                  ? 'Choisir une couverture'
                  : 'Changer la couverture',
            ),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _nameController,
            maxLength: 50,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Titre',
              prefixIcon: Icon(Icons.title_rounded),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _descriptionController,
            maxLength: 180,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Petite bio',
              hintText: 'Un week-end, une histoire, des personnes…',
              prefixIcon: Icon(Icons.notes_rounded),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 4,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
              side: const BorderSide(color: Color(0xFF32343D)),
            ),
            leading: const Icon(Icons.event_rounded, color: Color(0xFFB8A4FF)),
            title: Text(
              _eventDate == null
                  ? 'Ajouter une date'
                  : galleryLongDate(_eventDate!).split(' · ').first,
            ),
            subtitle: const Text('La date du souvenir ou de l’événement'),
            trailing: _eventDate == null
                ? const Icon(Icons.chevron_right_rounded)
                : IconButton(
                    onPressed: () => setState(() => _eventDate = null),
                    icon: const Icon(Icons.close_rounded),
                  ),
            onTap: _chooseDate,
          ),
          const SizedBox(height: 24),
          const Text(
            'Couleur du style',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 13,
            runSpacing: 13,
            children: _accents.map((value) {
              final selected = value == _accentValue;
              return GestureDetector(
                onTap: () => setState(() => _accentValue = value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 170),
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Color(value),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? Colors.white : Colors.transparent,
                      width: 3,
                    ),
                    boxShadow: selected
                        ? <BoxShadow>[
                            BoxShadow(
                              color: Color(value).withValues(alpha: .35),
                              blurRadius: 18,
                            ),
                          ]
                        : null,
                  ),
                  child: selected
                      ? const Icon(Icons.check_rounded, color: Colors.black)
                      : null,
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class CustomGalleryPhotoPicker extends StatefulWidget {
  const CustomGalleryPhotoPicker({
    super.key,
    required this.galleryId,
    required this.controller,
  });

  final String galleryId;
  final LumeGalleryController controller;

  @override
  State<CustomGalleryPhotoPicker> createState() =>
      _CustomGalleryPhotoPickerState();
}

class _CustomGalleryPhotoPickerState extends State<CustomGalleryPhotoPicker> {
  final Set<String> _selectedIds = <String>{};
  final TextEditingController _searchController = TextEditingController();

  CustomGallery? get _gallery =>
      widget.controller.customGalleryById(widget.galleryId);

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_refresh);
    unawaited(widget.controller.loadAll());
  }

  void _refresh() => setState(() {});

  Future<void> _save() async {
    if (_selectedIds.isEmpty) return;
    await widget.controller.addPhotosToCustomGallery(
      widget.galleryId,
      _selectedIds,
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final existingIds = _gallery?.assetIds.toSet() ?? <String>{};
      final query = _searchController.text.trim().toLowerCase();
      final photos = widget.controller.photos.where((photo) {
        if (query.isEmpty) return true;
        return '${photo.title ?? ''} ${photo.relativePath ?? ''} ${galleryLongDate(widget.controller.photoDate(photo))}'
            .toLowerCase()
            .contains(query);
      }).toList();
      return Scaffold(
        backgroundColor: lumeBackground,
        appBar: AppBar(
          backgroundColor: lumeBackground,
          surfaceTintColor: Colors.transparent,
          title: Text(
            _selectedIds.isEmpty
                ? 'Ajouter des photos'
                : '${_selectedIds.length} choisies',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: _selectedIds.isEmpty ? null : _save,
              child: const Text('Ajouter'),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(64),
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: TextField(
                    controller: _searchController,
                    decoration: const InputDecoration(
                      hintText: 'Rechercher dans la photothèque',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                if (widget.controller.loadingAll)
                  const LinearProgressIndicator(
                    minHeight: 2,
                    color: lumeAccent,
                  ),
              ],
            ),
          ),
        ),
        body: GridView.builder(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 28),
          physics: const BouncingScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            crossAxisSpacing: 3,
            mainAxisSpacing: 3,
          ),
          itemCount: photos.length,
          itemBuilder: (context, index) {
            final photo = photos[index];
            final alreadyAdded = existingIds.contains(photo.id);
            final selected = _selectedIds.contains(photo.id);
            return PhotoThumbnail(
              asset: photo,
              borderRadius: 6,
              heroEnabled: false,
              selectionMode: true,
              selected: alreadyAdded || selected,
              onTap: alreadyAdded
                  ? null
                  : () => setState(() {
                      if (!_selectedIds.remove(photo.id)) {
                        _selectedIds.add(photo.id);
                      }
                    }),
            );
          },
        ),
      );
    },
  );
}

class PrivateGalleryPage extends StatefulWidget {
  const PrivateGalleryPage({super.key, required this.controller});

  final LumeGalleryController controller;

  @override
  State<PrivateGalleryPage> createState() => _PrivateGalleryPageState();
}

class _PrivateGalleryPageState extends State<PrivateGalleryPage> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.setSecureWindow(true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.controller.lockPrivate();
    });
    unawaited(widget.controller.setSecureWindow(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      if (!widget.controller.unlocked) {
        return _PinGateScreen(
          key: ValueKey<String>(
            'private-main-pin-${widget.controller.mainLockEpoch}',
          ),
          controller: widget.controller,
        );
      }
      if (!widget.controller.privateUnlocked) {
        return _PinGateScreen(
          key: ValueKey<String>(
            'private-pin-${widget.controller.privateLockEpoch}',
          ),
          controller: widget.controller,
          privateMode: true,
        );
      }
      final photos = widget.controller.privatePhotos;
      return Scaffold(
        backgroundColor: lumeBackground,
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: <Widget>[
            SliverAppBar.large(
              backgroundColor: lumeBackground,
              surfaceTintColor: Colors.transparent,
              leading: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              flexibleSpace: const FlexibleSpaceBar(
                titlePadding: EdgeInsets.fromLTRB(20, 0, 20, 22),
                title: Text(
                  'Galerie privée',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    letterSpacing: -.8,
                  ),
                ),
                background: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(.75, -.7),
                      radius: 1.15,
                      colors: <Color>[Color(0x443F2B15), lumeBackground],
                    ),
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
              sliver: SliverToBoxAdapter(
                child: Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFBD66).withValues(alpha: .07),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0x33FFBD66)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Icon(
                        Icons.shield_outlined,
                        color: Color(0xFFFFBD66),
                        size: 22,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          photos.isEmpty
                              ? 'Sélectionne des photos dans la galerie, puis Ranger › Galerie privée.'
                              : Platform.isIOS
                              ? '${galleryCountLabel(photos.length)} · L’aperçu est masqué dans le multitâche. Restaure une photo pour la remettre dans Apple Photos.'
                              : '${galleryCountLabel(photos.length)} · Les captures d’écran sont bloquées ici. Restaure une photo pour la remettre dans Android.',
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (photos.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(40, 0, 40, 100),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.lock_outline_rounded,
                          color: Colors.white24,
                          size: 66,
                        ),
                        SizedBox(height: 17),
                        Text(
                          'Ton espace privé est vide',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Les photos privées sont conservées dans Lume et ne s’affichent plus dans les autres galeries.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white38, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 28),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final photo = photos[index];
                    return GestureDetector(
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => PrivatePhotoViewer(
                            photo: photo,
                            controller: widget.controller,
                          ),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Image.file(
                          File(photo.path),
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.medium,
                          errorBuilder: (_, error, stack) => const ColoredBox(
                            color: lumeSurface,
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white30,
                            ),
                          ),
                        ),
                      ),
                    );
                  }, childCount: photos.length),
                ),
              ),
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 32),
              sliver: SliverToBoxAdapter(
                child: Text(
                  'Les données privées sont liées à Lume. Désinstaller l’application ou effacer ses données les supprimera définitivement.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white24,
                    fontSize: 11.5,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class PrivatePhotoViewer extends StatefulWidget {
  const PrivatePhotoViewer({
    super.key,
    required this.photo,
    required this.controller,
  });

  final PrivatePhoto photo;
  final LumeGalleryController controller;

  @override
  State<PrivatePhotoViewer> createState() => _PrivatePhotoViewerState();
}

class _PrivatePhotoViewerState extends State<PrivatePhotoViewer> {
  bool _busy = false;

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final restored = await widget.controller.restorePrivatePhoto(
        widget.photo,
      );
      if (restored && mounted) Navigator.of(context).pop();
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Impossible de restaurer cette photo.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: const Text('Supprimer définitivement ?'),
        content: const Text('Cette photo privée ne pourra pas être récupérée.'),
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
    setState(() => _busy = true);
    await widget.controller.deletePrivatePhoto(widget.photo);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      title: Text(
        widget.photo.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
    body: Column(
      children: <Widget>[
        Expanded(
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Center(
              child: Image.file(
                File(widget.photo.path),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _busy ? null : _restore,
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Restaurer'),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filledTonal(
                onPressed: _busy ? null : _delete,
                color: const Color(0xFFFF8793),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

enum _DeviceAlbumAction { rename, delete }

class AlbumDetailPage extends StatefulWidget {
  const AlbumDetailPage({
    super.key,
    required this.snapshot,
    required this.controller,
  });

  final AlbumSnapshot snapshot;
  final LumeGalleryController controller;

  @override
  State<AlbumDetailPage> createState() => _AlbumDetailPageState();
}

class _AlbumDetailPageState extends State<AlbumDetailPage> {
  static const int _pageSize = 150;
  final List<AssetEntity> _photos = <AssetEntity>[];
  late final ScrollController _scrollController;
  int _page = 0;
  bool _loading = true;
  bool _hasMore = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController()..addListener(_onScroll);
    _load(reset: true);
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 700) _load();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading && !reset || !_hasMore && !reset) return;
    if (reset) {
      _page = 0;
      _hasMore = true;
      _photos.clear();
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final next = reset
          ? await widget.controller.loadDeviceAlbum(widget.snapshot.album)
          : await widget.snapshot.album.getAssetListPaged(
              page: _page,
              size: _pageSize,
              type: RequestType.common,
            );
      if (!mounted) return;
      setState(() {
        final known = _photos.map((photo) => photo.id).toSet();
        _photos.addAll(next.where((photo) => known.add(photo.id)));
        _hasMore =
            !reset && _photos.length < widget.snapshot.count && next.isNotEmpty;
        if (_hasMore) _page += 1;
      });
    } catch (exception) {
      if (mounted) setState(() => _error = exception);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _shareSelection() async {
    try {
      await widget.controller.shareSelection();
      widget.controller.clearSelection();
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de partager ces photos.')),
      );
    }
  }

  Future<void> _addSelectionToGallery() async {
    final gallery = await _pickCustomGallery(context, widget.controller);
    if (gallery == null || !mounted) return;
    await widget.controller.addSelectionToCustomGallery(gallery.id);
  }

  Future<void> _changeSelectionDate() =>
      _showSelectionDateEditor(context, widget.controller);

  Future<void> _deleteSelection() async {
    final count = widget.controller.selectedCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        title: Text(
          count == 1 ? 'Supprimer cette photo ?' : 'Supprimer $count photos ?',
        ),
        content: Text(
          Platform.isIOS
              ? 'Apple demandera une dernière confirmation avant la suppression.'
              : 'Android demandera une dernière confirmation avant la suppression.',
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
    if (confirmed != true) return;
    try {
      final deleted = await widget.controller.deleteSelection();
      if (!mounted || deleted == 0) return;
      await _load(reset: true);
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La suppression a été annulée.')),
      );
    }
  }

  Future<void> _renameAlbum() async {
    final name = await _showGalleryNameDialog(
      context,
      title: Platform.isIOS
          ? 'Renommer l’album Apple Photos'
          : 'Renommer le dossier Android',
      actionLabel: 'Renommer',
      initialValue: friendlyAlbumName(widget.snapshot.album.name),
    );
    if (name == null || !mounted) return;
    try {
      final moved = await widget.controller.renameDeviceAlbum(
        widget.snapshot.album,
        name,
      );
      if (!mounted) return;
      if (moved) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Dossier renommé en « $name »')));
      }
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              Platform.isIOS
                  ? 'Apple Photos n’a pas autorisé le changement d’album.'
                  : 'Android n’a pas autorisé le changement de dossier.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _deleteAlbum() async {
    final count = widget.snapshot.count;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF202229),
        icon: const Icon(
          Icons.warning_amber_rounded,
          color: Color(0xFFFF8793),
          size: 36,
        ),
        title: Text(
          Platform.isIOS
              ? 'Supprimer cet album de $count photos ?'
              : 'Supprimer ce dossier et ses $count photos ?',
        ),
        content: Text(
          Platform.isIOS
              ? 'Seul l’album sera supprimé. Les photos resteront dans votre photothèque Apple Photos.'
              : 'Il s’agit d’un vrai dossier Android. Toutes ses photos seront supprimées du téléphone après la confirmation Android.',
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
            child: Text(
              Platform.isIOS ? 'Supprimer l’album' : 'Tout supprimer',
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final deleted = await widget.controller.deleteDeviceAlbum(
        widget.snapshot.album,
      );
      if (!mounted) return;
      if (deleted > 0) Navigator.of(context).pop();
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('La suppression du dossier a été annulée.'),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final selectionMode = widget.controller.selectionMode;
      return PopScope<void>(
        canPop: !selectionMode,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && selectionMode) widget.controller.clearSelection();
        },
        child: Scaffold(
          backgroundColor: lumeBackground,
          bottomNavigationBar: selectionMode
              ? _SelectionDock(
                  count: widget.controller.selectedCount,
                  onAdd: _addSelectionToGallery,
                  onDate: _changeSelectionDate,
                  onShare: _shareSelection,
                  onDelete: _deleteSelection,
                )
              : null,
          body: Stack(
            children: <Widget>[
              RefreshIndicator(
                color: const Color(0xFF11150C),
                backgroundColor: lumeAccent,
                onRefresh: () => _load(reset: true),
                child: CustomScrollView(
                  controller: _scrollController,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(700),
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: <Widget>[
                    SliverAppBar.large(
                      backgroundColor: lumeBackground,
                      surfaceTintColor: Colors.transparent,
                      leading: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Material(
                          color: Colors.white.withValues(alpha: .07),
                          shape: const CircleBorder(),
                          child: IconButton(
                            tooltip: 'Retour',
                            icon: const Icon(Icons.arrow_back_rounded),
                            onPressed: () {
                              if (selectionMode) {
                                widget.controller.clearSelection();
                              } else {
                                Navigator.of(context).pop();
                              }
                            },
                          ),
                        ),
                      ),
                      title: Text(
                        friendlyAlbumName(widget.snapshot.album.name),
                      ),
                      actions: <Widget>[
                        PopupMenuButton<_DeviceAlbumAction>(
                          tooltip: Platform.isIOS
                              ? 'Gérer l’album Apple Photos'
                              : 'Gérer le dossier Android',
                          color: const Color(0xFF24262E),
                          onSelected: (action) {
                            if (action == _DeviceAlbumAction.rename) {
                              _renameAlbum();
                            } else {
                              _deleteAlbum();
                            }
                          },
                          itemBuilder: (_) =>
                              const <PopupMenuEntry<_DeviceAlbumAction>>[
                                PopupMenuItem(
                                  value: _DeviceAlbumAction.rename,
                                  child: ListTile(
                                    dense: true,
                                    leading: Icon(
                                      Icons.drive_file_rename_outline_rounded,
                                    ),
                                    title: Text('Renommer le dossier'),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _DeviceAlbumAction.delete,
                                  child: ListTile(
                                    dense: true,
                                    leading: Icon(
                                      Icons.delete_forever_outlined,
                                      color: Color(0xFFFF8793),
                                    ),
                                    title: Text('Supprimer avec les photos'),
                                  ),
                                ),
                              ],
                        ),
                      ],
                      flexibleSpace: FlexibleSpaceBar(
                        titlePadding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
                        title: Text(
                          friendlyAlbumName(widget.snapshot.album.name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            letterSpacing: -.7,
                          ),
                        ),
                        background: const _AlbumHeaderGlow(),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
                        child: Text(
                          galleryCountLabel(widget.snapshot.count),
                          style: const TextStyle(
                            color: Color(0x73FFFFFF),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (_error != null)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                        sliver: SliverToBoxAdapter(
                          child: _InlineError(onRetry: _load),
                        ),
                      ),
                    if (_photos.isEmpty && !_loading)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: _EmptyFolders(),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(7, 0, 7, 26),
                        sliver: SliverGrid(
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 4,
                                mainAxisSpacing: 4,
                              ),
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final asset = _photos[index];
                            return PhotoThumbnail(
                              key: ValueKey<String>(asset.id),
                              asset: asset,
                              borderRadius: 9,
                              selectionMode: selectionMode,
                              selected: widget.controller.isSelected(asset),
                              onLongPress: () {
                                HapticFeedback.mediumImpact();
                                widget.controller.selectPhoto(asset);
                              },
                              onTap: () {
                                if (selectionMode) {
                                  widget.controller.togglePhotoSelection(asset);
                                  return;
                                }
                                openPhotoViewer(
                                  context,
                                  photos: List<AssetEntity>.of(_photos),
                                  initialIndex: index,
                                );
                              },
                            );
                          }, childCount: _photos.length),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 80,
                        child: _loading
                            ? const Center(
                                child: SizedBox.square(
                                  dimension: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: lumeAccent,
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              if (selectionMode)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 8,
                  left: 12,
                  right: 12,
                  child: _SelectionTopBar(
                    controller: widget.controller,
                    scope: _photos,
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _AlbumHeaderGlow extends StatelessWidget {
  const _AlbumHeaderGlow();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(.75, -.8),
        radius: 1.2,
        colors: <Color>[
          const Color(0xFF7E63FF).withValues(alpha: .2),
          lumeBackground,
        ],
      ),
    ),
  );
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: lumeAccent,
                        shape: BoxShape.circle,
                        boxShadow: <BoxShadow>[
                          BoxShadow(color: Color(0x80C8FF64), blurRadius: 12),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      eyebrow,
                      style: const TextStyle(
                        color: lumeAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.7,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                Text(title, style: Theme.of(context).textTheme.displaySmall),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0x73FFFFFF),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 12),
            Padding(padding: const EdgeInsets.only(bottom: 2), child: trailing),
          ],
        ],
      ),
    ),
  );
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(
      color: const Color(0xFF181A21),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white.withValues(alpha: .08)),
    ),
    child: Icon(icon, color: Colors.white70, size: 22),
  );
}

class _LimitedAccessBanner extends StatelessWidget {
  const _LimitedAccessBanner({required this.controller});

  final LumeGalleryController controller;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 13, 10, 13),
    decoration: BoxDecoration(
      color: const Color(0xFFB8A4FF).withValues(alpha: .1),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFB8A4FF).withValues(alpha: .18)),
    ),
    child: Row(
      children: <Widget>[
        const Icon(
          Icons.visibility_outlined,
          color: Color(0xFFB8A4FF),
          size: 21,
        ),
        const SizedBox(width: 11),
        const Expanded(
          child: Text(
            'Lume ne voit qu’une partie de vos photos.',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ),
        TextButton(
          onPressed: controller.extendLimitedSelection,
          child: const Text('Gérer'),
        ),
      ],
    ),
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(15, 12, 8, 12),
    decoration: BoxDecoration(
      color: const Color(0xFFFF6B7A).withValues(alpha: .09),
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: const Color(0xFFFF6B7A).withValues(alpha: .18)),
    ),
    child: Row(
      children: <Widget>[
        const Icon(
          Icons.error_outline_rounded,
          color: Color(0xFFFF8793),
          size: 21,
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'La photothèque n’a pas pu être actualisée.',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('Réessayer')),
      ],
    ),
  );
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) => const _EmptyState(
    icon: Icons.photo_camera_back_outlined,
    title: 'Aucune photo pour l’instant',
    message:
        'Les prochaines images enregistrées sur ce téléphone apparaîtront ici.',
  );
}

class _EmptyFolders extends StatelessWidget {
  const _EmptyFolders();

  @override
  Widget build(BuildContext context) => const _EmptyState(
    icon: Icons.folder_open_rounded,
    title: 'Aucun dossier',
    message:
        'Les dossiers contenant des photos apparaîtront automatiquement ici.',
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(34, 20, 34, 120),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .045),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: .07)),
          ),
          child: Icon(icon, color: Colors.white38, size: 38),
        ),
        const SizedBox(height: 23),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 9),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0x73FFFFFF), height: 1.45),
        ),
      ],
    ),
  );
}

class _AccessScreen extends StatelessWidget {
  const _AccessScreen({required this.controller});

  final LumeGalleryController controller;

  @override
  Widget build(BuildContext context) {
    final denied =
        controller.permission == PermissionState.denied ||
        controller.permission == PermissionState.restricted;
    return Scaffold(
      body: _LumeBackdrop(
        child: SafeArea(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight:
                    MediaQuery.sizeOf(context).height -
                    MediaQuery.paddingOf(context).vertical -
                    50,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const _LumeWordmark(),
                  const SizedBox(height: 34),
                  const Center(child: _PermissionArtwork()),
                  const SizedBox(height: 36),
                  Text(
                    denied
                        ? 'Ouvrez votre galerie à Lume.'
                        : 'Vos souvenirs,\nsimplement sublimes.',
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    denied
                        ? 'L’accès aux photos est désactivé. Vous pouvez le rétablir dans les réglages ${Platform.isIOS ? 'de l’iPhone' : 'Android'}.'
                        : 'Autorisez l’accès pour afficher vos photos par date et retrouver tous vos dossiers.',
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 15.5,
                      height: 1.5,
                    ),
                  ),
                  if (controller.error != null) ...<Widget>[
                    const SizedBox(height: 18),
                    _InlineError(onRetry: controller.initialize),
                  ],
                  const SizedBox(height: 27),
                  SizedBox(
                    width: double.infinity,
                    height: 58,
                    child: FilledButton.icon(
                      onPressed: denied
                          ? controller.openSettings
                          : controller.requestAccess,
                      icon: Icon(
                        denied
                            ? Icons.settings_rounded
                            : Icons.photo_library_rounded,
                      ),
                      label: Text(
                        denied ? 'Ouvrir les réglages' : 'Afficher mes photos',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: lumeAccent,
                        foregroundColor: const Color(0xFF11150C),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(19),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 15),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        Icons.lock_outline_rounded,
                        color: Colors.white30,
                        size: 15,
                      ),
                      SizedBox(width: 7),
                      Text(
                        'Lecture locale · aucune photo envoyée',
                        style: TextStyle(color: Colors.white30, fontSize: 11.5),
                      ),
                    ],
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

class _LumeWordmark extends StatelessWidget {
  const _LumeWordmark();

  @override
  Widget build(BuildContext context) => const Row(
    children: <Widget>[
      DecoratedBox(
        decoration: BoxDecoration(color: lumeAccent, shape: BoxShape.circle),
        child: SizedBox.square(dimension: 11),
      ),
      SizedBox(width: 9),
      Text(
        'LUME',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w900,
          letterSpacing: 2.2,
        ),
      ),
    ],
  );
}

class _PermissionArtwork extends StatelessWidget {
  const _PermissionArtwork();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 270,
    height: 230,
    child: Stack(
      alignment: Alignment.center,
      children: <Widget>[
        Container(
          width: 200,
          height: 200,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: <Color>[
                lumeAccent.withValues(alpha: .18),
                Colors.transparent,
              ],
            ),
          ),
        ),
        const Positioned(
          left: 18,
          top: 42,
          child: TransformCard(
            angle: -.16,
            colors: <Color>[Color(0xFF6757E8), Color(0xFF252148)],
          ),
        ),
        const Positioned(
          right: 15,
          top: 32,
          child: TransformCard(
            angle: .14,
            colors: <Color>[Color(0xFFFF7C6E), Color(0xFF542D3F)],
          ),
        ),
        const Positioned(
          top: 12,
          child: TransformCard(
            angle: 0,
            colors: <Color>[Color(0xFFC8FF64), Color(0xFF3C4B28)],
            foreground: Color(0xFF12150C),
          ),
        ),
      ],
    ),
  );
}

class TransformCard extends StatelessWidget {
  const TransformCard({
    super.key,
    required this.angle,
    required this.colors,
    this.foreground = Colors.white,
  });

  final double angle;
  final List<Color> colors;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: angle,
    child: Container(
      width: 130,
      height: 180,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: Colors.white.withValues(alpha: .12)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x88000000),
            blurRadius: 26,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 15,
            right: 15,
            bottom: 17,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 49,
                  height: 6,
                  color: foreground.withValues(alpha: .86),
                ),
                const SizedBox(height: 6),
                Container(
                  width: 76,
                  height: 4,
                  color: foreground.withValues(alpha: .35),
                ),
              ],
            ),
          ),
          Positioned(
            right: 14,
            top: 14,
            child: Icon(
              Icons.auto_awesome_rounded,
              color: foreground.withValues(alpha: .8),
              size: 18,
            ),
          ),
        ],
      ),
    ),
  );
}

class _LumeLoadingScreen extends StatefulWidget {
  const _LumeLoadingScreen({this.progress, this.photoCount = 0});

  final double? progress;
  final int photoCount;

  @override
  State<_LumeLoadingScreen> createState() => _LumeLoadingScreenState();
}

class _LumeLoadingScreenState extends State<_LumeLoadingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: _LumeBackdrop(
      child: Center(
        child: AnimatedBuilder(
          animation: _animation,
          builder: (context, child) {
            final scale = .96 + math.sin(_animation.value * math.pi * 2) * .045;
            return Transform.scale(scale: scale, child: child);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 74,
                height: 74,
                decoration: BoxDecoration(
                  color: lumeAccent,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x55C8FF64),
                      blurRadius: 32,
                      offset: Offset(0, 14),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.flare_rounded,
                  color: Color(0xFF12150D),
                  size: 38,
                ),
              ),
              const SizedBox(height: 23),
              const Text(
                'LUME',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 3.2,
                ),
              ),
              if (widget.progress != null) ...<Widget>[
                const SizedBox(height: 28),
                SizedBox(
                  width: 220,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LinearProgressIndicator(
                      value: widget.progress,
                      minHeight: 7,
                      color: lumeAccent,
                      backgroundColor: Colors.white12,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Préparation des photos · ${(widget.progress! * 100).round()} %',
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  galleryCountLabel(widget.photoCount),
                  style: const TextStyle(color: Colors.white24, fontSize: 11.5),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
