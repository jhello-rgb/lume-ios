import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import 'gallery_controller.dart';
import 'gallery_format.dart';
import 'photo_widgets.dart';
import 'smart_collections.dart';

class SmartHomePage extends StatelessWidget {
  const SmartHomePage({
    super.key,
    required this.controller,
    required this.onOpenLibrary,
    required this.onOpenCollections,
    required this.onStartSort,
    required this.onSearch,
    required this.onOpenMap,
  });

  final LumeGalleryController controller;
  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenCollections;
  final VoidCallback onStartSort;
  final VoidCallback onSearch;
  final VoidCallback onOpenMap;

  @override
  Widget build(BuildContext context) {
    final featured = controller.reviveToday;
    final daily = controller.dailyMoments
        .where(
          (moment) =>
              featured == null ||
              galleryDay(moment.date) != galleryDay(featured.date),
        )
        .take(2)
        .toList(growable: false);
    final memories = controller.smartMemories.take(5).toList(growable: false);
    final people = controller.peopleCollections.take(6).toList(growable: false);
    final hasReadyHome =
        featured != null || daily.isNotEmpty || memories.isNotEmpty;
    return RefreshIndicator(
      color: const Color(0xFF11150C),
      backgroundColor: lumeAccent,
      onRefresh: controller.refresh,
      child: CustomScrollView(
        key: const PageStorageKey<String>('lume-smart-home'),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: <Widget>[
          SliverToBoxAdapter(child: _HomeHeader(onSearch: onSearch)),
          SliverToBoxAdapter(
            child: _HomeShortcuts(
              onMap: onOpenMap,
              onSort: onStartSort,
              onAlbums: onOpenCollections,
              onLibrary: onOpenLibrary,
              unreviewed: controller.unreviewedSortPhotos.length,
            ),
          ),
          if (controller.preparingThumbnails && !hasReadyHome)
            SliverToBoxAdapter(
              child: _HomeStatusStrip(
                icon: Icons.downloading_rounded,
                title: 'Photos préparées en arrière-plan',
                subtitle:
                    '${(controller.thumbnailProgress * 100).round()} % · vous pouvez utiliser Lume normalement',
                color: lumeAccent,
                progress: controller.thumbnailProgress,
              ),
            )
          else if (controller.analyzingCollections && !hasReadyHome)
            SliverToBoxAdapter(
              child: _HomeStatusStrip(
                icon: Icons.shield_outlined,
                title: 'Lume découvre vos souvenirs',
                subtitle:
                    '${(controller.collectionAnalysisProgress * 100).round()} % analysé sur cet appareil',
                progress: controller.collectionAnalysisProgress,
              ),
            ),
          if (controller.smartCollectionsUnavailable &&
              !controller.analyzingCollections)
            SliverToBoxAdapter(
              child: _HomeStatusStrip(
                icon: Icons.sync_problem_rounded,
                title: 'Analyse interrompue',
                subtitle: 'Touchez pour reprendre sans modifier vos photos',
                color: const Color(0xFFFFC866),
                onTap: controller.refreshSmartCollections,
              ),
            ),
          if (!controller.smartLocationAccess &&
              !controller.analyzingCollections &&
              !controller.smartCollectionsUnavailable)
            SliverToBoxAdapter(
              child: _HomeStatusStrip(
                icon: Icons.location_off_outlined,
                title: 'Des souvenirs encore plus précis',
                subtitle: 'Touchez pour autoriser les lieux des photos',
                color: const Color(0xFF75E6FF),
                onTap: controller.openSettings,
              ),
            ),
          if (featured != null)
            SliverToBoxAdapter(
              child: _FeaturedMoment(
                moment: featured,
                assets: controller.assetsForIds(
                  featured.highlightAssetIds.isEmpty
                      ? featured.assetIds.take(3)
                      : featured.highlightAssetIds.take(3),
                ),
                onTap: () => _openCollection(
                  context,
                  controller,
                  title: 'À revivre aujourd’hui',
                  subtitle: galleryDayLabel(featured.date),
                  assetIds: featured.assetIds,
                  accent: lumeAccent,
                  icon: Icons.auto_awesome_rounded,
                ),
              ),
            ),
          if (daily.isNotEmpty) ...<Widget>[
            const SliverToBoxAdapter(
              child: _HomeSectionHeader(title: 'Journées phares'),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 160,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: daily.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final moment = daily[index];
                    final coverIds = moment.highlightAssetIds.isEmpty
                        ? moment.assetIds.take(2)
                        : moment.highlightAssetIds.take(2);
                    return _DailyCard(
                      moment: moment,
                      assets: controller.assetsForIds(coverIds),
                      onTap: () => _openCollection(
                        context,
                        controller,
                        title: galleryDayLabel(moment.date),
                        subtitle: galleryCountLabel(moment.assetIds.length),
                        assetIds: moment.assetIds,
                        accent: const Color(0xFFFFC866),
                        icon: Icons.bolt_rounded,
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
          if (memories.isNotEmpty) ...<Widget>[
            const SliverToBoxAdapter(
              child: _HomeSectionHeader(title: 'Souvenirs'),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 180,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: memories.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final memory = memories[index];
                    final coverIds = memory.highlightAssetIds.isEmpty
                        ? memory.assetIds.take(3)
                        : memory.highlightAssetIds.take(3);
                    return _MemoryCard(
                      memory: memory,
                      assets: controller.assetsForIds(coverIds),
                      onTap: () => _openCollection(
                        context,
                        controller,
                        title: memory.title,
                        subtitle: memory.subtitle,
                        assetIds: memory.assetIds,
                        accent: _memoryAccent(memory.kind),
                        icon: _memoryIcon(memory.kind),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: _LibraryGlance(
              total: controller.photos.length,
              favorites: controller.photos
                  .where((photo) => photo.isFavorite)
                  .length,
              videos: controller.photos
                  .where((photo) => photo.type == AssetType.video)
                  .length,
              places: controller.photoMapGroups.length,
              onLibrary: onOpenLibrary,
              onMap: onOpenMap,
            ),
          ),
          if (people.isNotEmpty ||
              controller.hiddenPeopleCollections.isNotEmpty) ...<Widget>[
            SliverToBoxAdapter(
              child: _HomeSectionHeader(
                title: 'Personnes',
                action: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PeopleManagerPage(controller: controller),
                    ),
                  ),
                  child: const Text('Gérer'),
                ),
              ),
            ),
            if (people.isNotEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 112,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: people.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 9),
                    itemBuilder: (context, index) {
                      final person = people[index];
                      final orderedIds = person.coverAssetId == null
                          ? person.assetIds
                          : <String>[
                              person.coverAssetId!,
                              ...person.assetIds.where(
                                (id) => id != person.coverAssetId,
                              ),
                            ];
                      final assets = controller.assetsForIds(orderedIds);
                      return _PersonCard(
                        person: person,
                        assets: assets,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => PersonCollectionDetailPage(
                              controller: controller,
                              personId: person.id,
                            ),
                          ),
                        ),
                        onLongPress: () =>
                            showPersonActions(context, controller, person),
                      );
                    },
                  ),
                ),
              )
            else
              SliverToBoxAdapter(
                child: _HiddenPeopleBanner(
                  count: controller.hiddenPeopleCollections.length,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PeopleManagerPage(controller: controller),
                    ),
                  ),
                ),
              ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 118)),
        ],
      ),
    );
  }

  static Future<void> _openCollection(
    BuildContext context,
    LumeGalleryController controller, {
    required String title,
    required String subtitle,
    required List<String> assetIds,
    required Color accent,
    required IconData icon,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SmartCollectionDetailPage(
        controller: controller,
        title: title,
        subtitle: subtitle,
        assetIds: assetIds,
        accent: accent,
        icon: icon,
      ),
    ),
  );
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Bonjour'
        : (hour < 18 ? 'Bel après-midi' : 'Bonsoir');
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        MediaQuery.paddingOf(context).top + 12,
        12,
        14,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  greeting,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Pour vous',
                  style: TextStyle(
                    fontSize: 29,
                    height: 1,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -.8,
                  ),
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'Rechercher',
            onPressed: () {
              HapticFeedback.selectionClick();
              onSearch();
            },
            style: IconButton.styleFrom(
              backgroundColor: const Color(0xFF1A1C22),
              foregroundColor: Colors.white,
              minimumSize: const Size.square(44),
              side: BorderSide(color: Colors.white.withValues(alpha: .07)),
            ),
            icon: const Icon(Icons.search_rounded, size: 22),
          ),
        ],
      ),
    );
  }
}

class _HomeStatusStrip extends StatelessWidget {
  const _HomeStatusStrip({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.color = const Color(0xFFB8A4FF),
    this.progress,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final double? progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Material(
      color: color.withValues(alpha: .075),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
          child: Row(
            children: <Widget>[
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0x75FFFFFF),
                        fontSize: 9.5,
                      ),
                    ),
                    if (progress != null) ...<Widget>[
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: progress! <= 0 ? null : progress,
                          minHeight: 3,
                          backgroundColor: Colors.white10,
                          color: color,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.white38,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _HomeShortcuts extends StatelessWidget {
  const _HomeShortcuts({
    required this.onMap,
    required this.onSort,
    required this.onAlbums,
    required this.onLibrary,
    required this.unreviewed,
  });

  final VoidCallback onMap;
  final VoidCallback onSort;
  final VoidCallback onAlbums;
  final VoidCallback onLibrary;
  final int unreviewed;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 80,
    child: ListView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: <Widget>[
        _HomeShortcut(
          icon: Icons.map_rounded,
          label: 'Carte',
          color: const Color(0xFF75E6FF),
          onTap: onMap,
        ),
        _HomeShortcut(
          icon: Icons.swipe_rounded,
          label: unreviewed == 0 ? 'Tri terminé' : 'Trier · $unreviewed',
          color: const Color(0xFFFFC866),
          onTap: onSort,
        ),
        _HomeShortcut(
          icon: Icons.photo_album_rounded,
          label: 'Albums',
          color: const Color(0xFFB8A4FF),
          onTap: onAlbums,
        ),
        _HomeShortcut(
          icon: Icons.grid_view_rounded,
          label: 'Toutes',
          color: lumeAccent,
          onTap: onLibrary,
        ),
      ],
    ),
  );
}

class _HomeShortcut extends StatelessWidget {
  const _HomeShortcut({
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Material(
      color: const Color(0xFF171920),
      borderRadius: BorderRadius.circular(17),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13),
          child: Row(
            children: <Widget>[
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11.5,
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

class _LibraryGlance extends StatelessWidget {
  const _LibraryGlance({
    required this.total,
    required this.favorites,
    required this.videos,
    required this.places,
    required this.onLibrary,
    required this.onMap,
  });

  final int total;
  final int favorites;
  final int videos;
  final int places;
  final VoidCallback onLibrary;
  final VoidCallback onMap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 2),
    child: Material(
      color: const Color(0xFF15171D),
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onLibrary,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 15, 10, 14),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Votre photothèque',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 13,
                      runSpacing: 5,
                      children: <Widget>[
                        _GlanceValue(value: '$total', label: 'éléments'),
                        _GlanceValue(value: '$favorites', label: 'favoris'),
                        _GlanceValue(value: '$videos', label: 'vidéos'),
                        GestureDetector(
                          onTap: onMap,
                          child: _GlanceValue(
                            value: '$places',
                            label: 'lieux',
                            color: const Color(0xFF75E6FF),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white38),
            ],
          ),
        ),
      ),
    ),
  );
}

class _GlanceValue extends StatelessWidget {
  const _GlanceValue({
    required this.value,
    required this.label,
    this.color = Colors.white,
  });
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: <InlineSpan>[
        TextSpan(
          text: value,
          style: TextStyle(color: color, fontWeight: FontWeight.w900),
        ),
        TextSpan(
          text: ' $label',
          style: const TextStyle(color: Colors.white54, fontSize: 10.5),
        ),
      ],
    ),
  );
}

class _HiddenPeopleBanner extends StatelessWidget {
  const _HiddenPeopleBanner({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Material(
      color: lumeSurface,
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        onTap: onTap,
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: const EdgeInsets.symmetric(horizontal: 11),
        leading: const Icon(
          Icons.visibility_off_rounded,
          color: Color(0xFFB8A4FF),
          size: 20,
        ),
        title: Text(
          '$count personne${count > 1 ? 's' : ''} masquée${count > 1 ? 's' : ''}',
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, size: 19),
      ),
    ),
  );
}

class _FeaturedMoment extends StatelessWidget {
  const _FeaturedMoment({
    required this.moment,
    required this.assets,
    required this.onTap,
  });

  final DailyMoment moment;
  final List<AssetEntity> assets;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 222,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              _CoverMosaic(assets: assets),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Color(0x10000000),
                      Color(0x15000000),
                      Color(0xE8000000),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 17,
                right: 17,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: lumeAccent,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        'À REVIVRE AUJOURD’HUI',
                        style: TextStyle(
                          color: Color(0xFF11150C),
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: .8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      galleryDayLabel(moment.date),
                      style: const TextStyle(
                        fontSize: 22,
                        height: 1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -.55,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${galleryCountLabel(moment.assetIds.length)} · une belle journée à redécouvrir',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _HomeSectionHeader extends StatelessWidget {
  const _HomeSectionHeader({required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(17, 21, 11, 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: -.35,
            ),
          ),
        ),
        ?action,
      ],
    ),
  );
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({
    required this.memory,
    required this.assets,
    required this.onTap,
  });

  final SmartMemory memory;
  final List<AssetEntity> assets;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 228,
    child: Material(
      color: const Color(0xFF171920),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _CoverMosaic(assets: assets),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Colors.transparent,
                    Color(0x20000000),
                    Color(0xF0000000),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 13,
              right: 13,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    _memoryIcon(memory.kind),
                    size: 17,
                    color: _memoryAccent(memory.kind),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    memory.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.05,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    memory.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 9.5,
                    ),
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

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.person,
    required this.assets,
    required this.onTap,
    required this.onLongPress,
  });

  final PeopleCollection person;
  final List<AssetEntity> assets;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 82,
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        children: <Widget>[
          Container(
            width: 72,
            height: 72,
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[lumeAccent, Color(0xFFB8A4FF)],
              ),
              shape: BoxShape.circle,
            ),
            child: ClipOval(
              child: assets.isEmpty
                  ? const ColoredBox(color: lumeSurface)
                  : _FacePhotoThumbnail(
                      asset: assets.first,
                      faceBox: person.coverBox,
                    ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            person.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 1),
          Text(
            '${person.assetIds.length} photos',
            style: const TextStyle(color: Colors.white38, fontSize: 8.5),
          ),
        ],
      ),
    ),
  );
}

class _DailyCard extends StatelessWidget {
  const _DailyCard({
    required this.moment,
    required this.assets,
    required this.onTap,
  });

  final DailyMoment moment;
  final List<AssetEntity> assets;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 174,
    child: Material(
      color: const Color(0xFF171920),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _CoverMosaic(assets: assets.take(2).toList()),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[Colors.transparent, Color(0xE9000000)],
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 11,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(
                    Icons.bolt_rounded,
                    color: Color(0xFFFFC866),
                    size: 18,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    galleryDayLabel(moment.date),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.05,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    galleryCountLabel(moment.assetIds.length),
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 9.5,
                    ),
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

class _CoverMosaic extends StatelessWidget {
  const _CoverMosaic({required this.assets, this.thumbnailSize = 720});

  final List<AssetEntity> assets;
  final int thumbnailSize;

  Widget _photo(AssetEntity asset) => PhotoThumbnail(
    asset: asset,
    heroEnabled: false,
    thumbnailSize: thumbnailSize,
    quality: thumbnailSize >= 1200 ? 94 : 90,
  );

  @override
  Widget build(BuildContext context) {
    if (assets.isEmpty) {
      return const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFF29243C), Color(0xFF121820)],
          ),
        ),
        child: Center(
          child: Icon(
            Icons.auto_awesome_rounded,
            color: Colors.white24,
            size: 42,
          ),
        ),
      );
    }
    if (assets.length == 1) {
      return _photo(assets.first);
    }
    if (assets.length == 2) {
      return Row(
        children: <Widget>[
          Expanded(child: _photo(assets[0])),
          const SizedBox(width: 2),
          Expanded(child: _photo(assets[1])),
        ],
      );
    }
    return Row(
      children: <Widget>[
        Expanded(flex: 3, child: _photo(assets[0])),
        const SizedBox(width: 2),
        Expanded(
          flex: 2,
          child: Column(
            children: <Widget>[
              Expanded(child: _photo(assets[1])),
              const SizedBox(height: 2),
              Expanded(child: _photo(assets[2])),
            ],
          ),
        ),
      ],
    );
  }
}

Color _memoryAccent(SmartMemoryKind kind) => switch (kind) {
  SmartMemoryKind.place => const Color(0xFF75E6FF),
  SmartMemoryKind.weekend => const Color(0xFFFFC866),
  SmartMemoryKind.trip => lumeAccent,
  SmartMemoryKind.nostalgia => const Color(0xFFB8A4FF),
};

IconData _memoryIcon(SmartMemoryKind kind) => switch (kind) {
  SmartMemoryKind.place => Icons.location_on_rounded,
  SmartMemoryKind.weekend => Icons.favorite_rounded,
  SmartMemoryKind.trip => Icons.luggage_rounded,
  SmartMemoryKind.nostalgia => Icons.history_rounded,
};

class SmartCollectionDetailPage extends StatelessWidget {
  const SmartCollectionDetailPage({
    super.key,
    required this.controller,
    required this.title,
    required this.subtitle,
    required this.assetIds,
    required this.accent,
    required this.icon,
  });

  final LumeGalleryController controller;
  final String title;
  final String subtitle;
  final List<String> assetIds;
  final Color accent;
  final IconData icon;

  Future<void> _saveAsGallery(BuildContext context) async {
    final gallery = await controller.createCustomGallery(
      title,
      assetIds: assetIds,
    );
    if (!context.mounted) return;
    HapticFeedback.mediumImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${gallery.name} ajoutée à vos mini-galeries')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assets = controller.assetsForIds(assetIds);
    return Scaffold(
      backgroundColor: lumeBackground,
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            pinned: true,
            expandedHeight: 330,
            backgroundColor: lumeBackground,
            surfaceTintColor: Colors.transparent,
            actions: <Widget>[
              IconButton(
                tooltip: 'Enregistrer comme mini-galerie',
                onPressed: () => _saveAsGallery(context),
                icon: const Icon(Icons.add_to_photos_rounded),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  _CoverMosaic(
                    assets: assets.take(3).toList(),
                    thumbnailSize: 1600,
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Color(0x30000000),
                          Colors.transparent,
                          Color(0xF5090A0E),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: 23,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(icon, color: accent, size: 27),
                        const SizedBox(height: 9),
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 30,
                            height: 1,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          subtitle,
                          style: const TextStyle(color: Colors.white60),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(5, 8, 5, 40),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
              ),
              itemCount: assets.length,
              itemBuilder: (context, index) => PhotoThumbnail(
                asset: assets[index],
                borderRadius: 8,
                onTap: () => openPhotoViewer(
                  context,
                  photos: assets,
                  initialIndex: index,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> showPersonActions(
  BuildContext context,
  LumeGalleryController controller,
  PeopleCollection person,
) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: const Color(0xFF171920),
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: const Text('Nommer ou renommer'),
              subtitle: const Text('Exemple : Camille, Mamie, Papa…'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.merge_rounded),
              title: const Text('Fusionner avec une personne'),
              subtitle: const Text('Réunit deux groupes reconnus séparément'),
              onTap: () => Navigator.pop(context, 'merge'),
            ),
            if (person.sourceClusterIds.length > 1)
              ListTile(
                leading: const Icon(Icons.call_split_rounded),
                title: const Text('Annuler les fusions'),
                onTap: () => Navigator.pop(context, 'unmerge'),
              ),
            ListTile(
              leading: Icon(
                person.hidden
                    ? Icons.visibility_rounded
                    : Icons.visibility_off_rounded,
              ),
              title: Text(
                person.hidden
                    ? 'Afficher dans Pour vous'
                    : 'Masquer de Pour vous',
              ),
              onTap: () => Navigator.pop(context, 'hide'),
            ),
            const Divider(height: 18),
            ListTile(
              iconColor: const Color(0xFFFF6B7A),
              textColor: const Color(0xFFFF6B7A),
              leading: const Icon(Icons.person_remove_rounded),
              title: const Text('Supprimer cette personne'),
              subtitle: const Text(
                'La retirer durablement des résultats de visages',
              ),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || action == null) return false;
  switch (action) {
    case 'rename':
      await _showRenamePersonDialog(context, controller, person);
    case 'merge':
      await _showMergePersonSheet(context, controller, person);
    case 'unmerge':
      await controller.unmergePeopleGroup(person.id);
    case 'hide':
      await controller.setPersonHidden(person.id, !person.hidden);
      if (!context.mounted) return false;
      final verb = person.hidden ? 'affichée' : 'masquée';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${person.title} est $verb.')));
    case 'delete':
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF202229),
          icon: const Icon(
            Icons.person_remove_rounded,
            color: Color(0xFFFF6B7A),
            size: 34,
          ),
          title: Text('Supprimer « ${person.title} » ?'),
          content: const Text(
            'Cette personne disparaîtra des résultats de visages et ne sera '
            'plus proposée par Lume. Les photos resteront intactes dans '
            'votre photothèque.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF6B7A),
                foregroundColor: const Color(0xFF171014),
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Supprimer'),
            ),
          ],
        ),
      );
      if (confirmed != true) return false;
      await controller.deletePerson(person.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Personne supprimée des résultats. Vos photos sont conservées.',
            ),
          ),
        );
      }
      return true;
  }
  return false;
}

Future<void> _showRenamePersonDialog(
  BuildContext context,
  LumeGalleryController controller,
  PeopleCollection person,
) async {
  final field = TextEditingController(text: person.isNamed ? person.title : '');
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Qui est-ce ?'),
      content: TextField(
        controller: field,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        maxLength: 40,
        decoration: const InputDecoration(
          hintText: 'Prénom ou surnom',
          prefixIcon: Icon(Icons.face_rounded),
        ),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: <Widget>[
        if (person.isNamed)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('RETIRER LE NOM'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ANNULER'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, field.text),
          child: const Text('ENREGISTRER'),
        ),
      ],
    ),
  );
  field.dispose();
  if (name == null) return;
  await controller.renamePerson(person.id, name);
}

Future<void> _showMergePersonSheet(
  BuildContext context,
  LumeGalleryController controller,
  PeopleCollection source,
) async {
  final candidates = <PeopleCollection>[
    ...controller.peopleCollections,
    ...controller.hiddenPeopleCollections,
  ].where((person) => person.id != source.id).toList();
  if (candidates.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Aucun autre groupe à fusionner pour le moment.'),
      ),
    );
    return;
  }
  final targetId = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: const Color(0xFF171920),
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SizedBox(
        height: math.min(MediaQuery.sizeOf(context).height * .7, 560),
        child: Column(
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Fusionner avec…',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: candidates.length,
                itemBuilder: (context, index) {
                  final candidate = candidates[index];
                  final cover = controller.assetsForIds(<String>[
                    ?candidate.coverAssetId,
                  ]).firstOrNull;
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: lumeSurface,
                      child: cover == null
                          ? const Icon(Icons.face_rounded)
                          : ClipOval(
                              child: _FacePhotoThumbnail(
                                asset: cover,
                                faceBox: candidate.coverBox,
                              ),
                            ),
                    ),
                    title: Text(candidate.title),
                    subtitle: Text('${candidate.assetIds.length} photos'),
                    onTap: () => Navigator.pop(context, candidate.id),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || targetId == null) return;
  final target = controller.personById(targetId);
  if (target == null) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Fusionner ces groupes ?'),
      content: Text(
        '${source.title} et ${target.title} seront réunis. Vous pourrez annuler la fusion plus tard.',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('ANNULER'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('FUSIONNER'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  await controller.mergePeople(sourceId: source.id, targetId: targetId);
}

class PeopleManagerPage extends StatelessWidget {
  const PeopleManagerPage({super.key, required this.controller});

  final LumeGalleryController controller;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final visible = controller.peopleCollections;
      final hidden = controller.hiddenPeopleCollections;
      return Scaffold(
        backgroundColor: lumeBackground,
        appBar: AppBar(
          backgroundColor: lumeBackground,
          title: const Text(
            'Personnes',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: <Widget>[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              sliver: SliverToBoxAdapter(
                child: _PeoplePrivacyCard(controller: controller),
              ),
            ),
            if (visible.isNotEmpty) ...<Widget>[
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: _PeopleManagerHeading(
                    title: 'Personnes reconnues',
                    subtitle:
                        'Touchez pour voir les photos · appui long pour gérer',
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: _PeopleManagerGrid(
                  controller: controller,
                  people: visible,
                ),
              ),
            ],
            if (hidden.isNotEmpty) ...<Widget>[
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: _PeopleManagerHeading(
                    title: 'Masquées',
                    subtitle:
                        'Absentes de l’accueil mais toujours disponibles ici',
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: _PeopleManagerGrid(
                  controller: controller,
                  people: hidden,
                ),
              ),
            ],
            if (visible.isEmpty && hidden.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 56, horizontal: 22),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Icon(
                        Icons.face_retouching_off_rounded,
                        size: 52,
                        color: Colors.white24,
                      ),
                      SizedBox(height: 14),
                      Text(
                        'Aucune personne proposée pour le moment',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 7),
                      Text(
                        'Lume attend plusieurs photos cohérentes avant de proposer un groupe.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54),
                      ),
                    ],
                  ),
                ),
              ),
            if (visible.isNotEmpty || hidden.isNotEmpty)
              const SliverToBoxAdapter(child: SizedBox(height: 42)),
          ],
        ),
      );
    },
  );
}

class _PeoplePrivacyCard extends StatelessWidget {
  const _PeoplePrivacyCard({required this.controller});

  final LumeGalleryController controller;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: <Color>[Color(0xFF211F2B), Color(0xFF171920)],
      ),
      borderRadius: BorderRadius.circular(19),
      border: Border.all(color: const Color(0xFFB8A4FF).withValues(alpha: .18)),
    ),
    child: Row(
      children: <Widget>[
        const CircleAvatar(
          radius: 20,
          backgroundColor: Color(0xFF302A42),
          foregroundColor: Color(0xFFB8A4FF),
          child: Icon(Icons.shield_rounded, size: 20),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Analyse privée sur ce téléphone',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
              ),
              const SizedBox(height: 2),
              Text(
                controller.analyzingCollections
                    ? '${(controller.collectionAnalysisProgress * 100).round()} % analysé'
                    : 'Aucun visage ne quitte votre appareil',
                style: const TextStyle(color: Colors.white54, fontSize: 10.5),
              ),
              if (controller.analyzingCollections) ...<Widget>[
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: controller.collectionAnalysisProgress <= 0
                      ? null
                      : controller.collectionAnalysisProgress,
                  minHeight: 3,
                  color: const Color(0xFFB8A4FF),
                  backgroundColor: Colors.white10,
                ),
              ],
            ],
          ),
        ),
        if (controller.analyzingCollections)
          const Padding(
            padding: EdgeInsets.all(11),
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFFB8A4FF),
              ),
            ),
          )
        else
          IconButton(
            tooltip: 'Relancer l’analyse',
            onPressed: controller.reanalyzePeople,
            icon: const Icon(Icons.refresh_rounded, size: 21),
          ),
      ],
    ),
  );
}

class _PeopleManagerHeading extends StatelessWidget {
  const _PeopleManagerHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(1, 22, 1, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(color: Colors.white38, fontSize: 10.5),
        ),
      ],
    ),
  );
}

class _PeopleManagerGrid extends StatelessWidget {
  const _PeopleManagerGrid({required this.controller, required this.people});

  final LumeGalleryController controller;
  final List<PeopleCollection> people;

  @override
  Widget build(BuildContext context) => SliverGrid(
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      crossAxisSpacing: 9,
      mainAxisSpacing: 14,
      childAspectRatio: .72,
    ),
    delegate: SliverChildBuilderDelegate((context, index) {
      final person = people[index];
      return _ManagerPersonTile(
        controller: controller,
        person: person,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PersonCollectionDetailPage(
              controller: controller,
              personId: person.id,
            ),
          ),
        ),
        onMore: () => showPersonActions(context, controller, person),
      );
    }, childCount: people.length),
  );
}

class _ManagerPersonTile extends StatelessWidget {
  const _ManagerPersonTile({
    required this.controller,
    required this.person,
    required this.onTap,
    required this.onMore,
  });

  final LumeGalleryController controller;
  final PeopleCollection person;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final cover = controller.assetsForIds(<String>[
      ?person.coverAssetId,
      ...person.assetIds,
    ]).firstOrNull;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(19),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onMore,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 3),
          child: Column(
            children: <Widget>[
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: cover != null
                          ? _FacePhotoThumbnail(
                              asset: cover,
                              faceBox: person.coverBox,
                            )
                          : const ColoredBox(color: lumeSurface),
                    ),
                    Positioned(
                      top: 5,
                      right: 5,
                      child: Material(
                        color: const Color(0xA6181920),
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: onMore,
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: Icon(Icons.more_horiz_rounded, size: 17),
                          ),
                        ),
                      ),
                    ),
                    if (person.isNamed)
                      const Positioned(
                        left: 7,
                        bottom: 7,
                        child: Icon(
                          Icons.verified_rounded,
                          color: lumeAccent,
                          size: 17,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              Text(
                person.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                '${person.assetIds.length} photos',
                style: const TextStyle(color: Colors.white38, fontSize: 9.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PersonCollectionDetailPage extends StatefulWidget {
  const PersonCollectionDetailPage({
    super.key,
    required this.controller,
    required this.personId,
  });

  final LumeGalleryController controller;
  final String personId;

  @override
  State<PersonCollectionDetailPage> createState() =>
      _PersonCollectionDetailPageState();
}

class _PersonCollectionDetailPageState
    extends State<PersonCollectionDetailPage> {
  final Set<String> _selectedIds = <String>{};

  Future<void> _showActions(PeopleCollection person) async {
    final deleted = await showPersonActions(context, widget.controller, person);
    if (!mounted) return;
    if (deleted || widget.controller.personById(widget.personId) == null) {
      Navigator.of(context).pop();
    }
  }

  void _toggle(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selectedIds.add(id)) _selectedIds.remove(id);
    });
  }

  Future<void> _removeSelected(PeopleCollection person) async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ce n’est pas cette personne ?'),
        content: Text(
          '${_selectedIds.length} photo${_selectedIds.length > 1 ? 's' : ''} peut être retirée ou former une nouvelle personne. Les photos resteront dans votre photothèque.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ANNULER'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'separate'),
            child: const Text('SÉPARER'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'remove'),
            child: const Text('RETIRER DU GROUPE'),
          ),
        ],
      ),
    );
    if (action == null) return;
    if (action == 'separate') {
      final newId = await widget.controller.separatePhotosAsPerson(
        person.id,
        _selectedIds,
      );
      if (mounted && newId != null) {
        final newPerson = widget.controller.personById(newId);
        if (newPerson != null) {
          await _showRenamePersonDialog(context, widget.controller, newPerson);
        }
      }
    } else {
      await widget.controller.excludePhotosFromPerson(person.id, _selectedIds);
    }
    if (!mounted) return;
    setState(_selectedIds.clear);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final person = widget.controller.personById(widget.personId);
      if (person == null) {
        return Scaffold(
          backgroundColor: lumeBackground,
          appBar: AppBar(backgroundColor: lumeBackground),
          body: const Center(
            child: Padding(
              padding: EdgeInsets.all(30),
              child: Text(
                'Ce groupe a été fusionné avec une autre personne.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        );
      }
      final assets = widget.controller.assetsForIds(person.assetIds);
      _selectedIds.removeWhere((id) => !person.assetIds.contains(id));
      return Scaffold(
        backgroundColor: lumeBackground,
        body: CustomScrollView(
          slivers: <Widget>[
            SliverAppBar(
              pinned: true,
              expandedHeight: 310,
              backgroundColor: lumeBackground,
              surfaceTintColor: Colors.transparent,
              actions: <Widget>[
                IconButton(
                  onPressed: () => _showActions(person),
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    _CoverMosaic(assets: assets.take(3).toList()),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[
                            Color(0x30000000),
                            Colors.transparent,
                            Color(0xF5090A0E),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 20,
                      right: 20,
                      bottom: 22,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Icon(
                            Icons.face_rounded,
                            color: Color(0xFFB8A4FF),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            person.title,
                            style: const TextStyle(
                              fontSize: 30,
                              height: 1,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -1,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${assets.length} photos · appui long pour corriger',
                            style: const TextStyle(color: Colors.white60),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(5, 8, 5, 110),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
                itemCount: assets.length,
                itemBuilder: (context, index) {
                  final asset = assets[index];
                  final selected = _selectedIds.contains(asset.id);
                  return Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      PhotoThumbnail(
                        asset: asset,
                        borderRadius: 8,
                        onTap: () {
                          if (_selectedIds.isNotEmpty) {
                            _toggle(asset.id);
                          } else {
                            openPhotoViewer(
                              context,
                              photos: assets,
                              initialIndex: index,
                            );
                          }
                        },
                        onLongPress: () => _toggle(asset.id),
                      ),
                      if (selected)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFB8A4FF,
                                ).withValues(alpha: .34),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFB8A4FF),
                                  width: 3,
                                ),
                              ),
                              child: const Align(
                                alignment: Alignment.topRight,
                                child: Padding(
                                  padding: EdgeInsets.all(6),
                                  child: Icon(Icons.check_circle_rounded),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
        bottomNavigationBar: _selectedIds.isEmpty
            ? null
            : SafeArea(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF202129),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(color: Colors.black54, blurRadius: 24),
                    ],
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '${_selectedIds.length} sélectionnée${_selectedIds.length > 1 ? 's' : ''}',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _removeSelected(person),
                        icon: const Icon(Icons.person_remove_rounded),
                        label: const Text('PAS CETTE PERSONNE'),
                      ),
                    ],
                  ),
                ),
              ),
      );
    },
  );
}

class _FacePhotoThumbnail extends StatefulWidget {
  const _FacePhotoThumbnail({required this.asset, required this.faceBox});

  final AssetEntity asset;
  final List<double> faceBox;

  @override
  State<_FacePhotoThumbnail> createState() => _FacePhotoThumbnailState();
}

class _FacePhotoThumbnailState extends State<_FacePhotoThumbnail> {
  late Future<Uint8List?> _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _FacePhotoThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) _load();
  }

  void _load() {
    final width = math.max(widget.asset.width, 1);
    final height = math.max(widget.asset.height, 1);
    const longest = 620;
    final requested = width >= height
        ? ThumbnailSize(
            longest,
            math.max((longest * height / width).round(), 120),
          )
        : ThumbnailSize(
            math.max((longest * width / height).round(), 120),
            longest,
          );
    _bytes = widget.asset.thumbnailDataWithSize(requested, quality: 88);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return const ColoredBox(color: lumeSurface);
        return LayoutBuilder(
          builder: (context, constraints) => Image.memory(
            bytes,
            fit: BoxFit.cover,
            alignment: _faceAlignment(
              Size(constraints.maxWidth, constraints.maxHeight),
            ),
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
          ),
        );
      },
    );
  }

  Alignment _faceAlignment(Size destination) {
    final box = widget.faceBox;
    if (box.length != 4 ||
        !destination.width.isFinite ||
        !destination.height.isFinite ||
        destination.isEmpty) {
      return Alignment.center;
    }
    final sourceWidth = math.max(widget.asset.width.toDouble(), 1);
    final sourceHeight = math.max(widget.asset.height.toDouble(), 1);
    final scale = math.max(
      destination.width / sourceWidth,
      destination.height / sourceHeight,
    );
    final renderedWidth = sourceWidth * scale;
    final renderedHeight = sourceHeight * scale;
    final overflowX = renderedWidth - destination.width;
    final overflowY = renderedHeight - destination.height;
    final faceX = (box[0] + box[2] / 2).clamp(0.0, 1.0);
    final faceY = (box[1] + box[3] / 2).clamp(0.0, 1.0);
    final cropLeft = (faceX * renderedWidth - destination.width / 2).clamp(
      0.0,
      math.max(overflowX, 0),
    );
    final cropTop = (faceY * renderedHeight - destination.height / 2).clamp(
      0.0,
      math.max(overflowY, 0),
    );
    return Alignment(
      overflowX <= .01 ? 0 : (cropLeft / overflowX * 2 - 1),
      overflowY <= .01 ? 0 : (cropTop / overflowY * 2 - 1),
    );
  }
}
