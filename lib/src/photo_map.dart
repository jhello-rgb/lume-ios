import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:photo_manager/photo_manager.dart' hide LatLng;

import 'gallery_controller.dart';
import 'gallery_format.dart';
import 'photo_widgets.dart';
import 'smart_home.dart';

class PhotoMapPage extends StatefulWidget {
  const PhotoMapPage({super.key, required this.controller});

  final LumeGalleryController controller;

  @override
  State<PhotoMapPage> createState() => _PhotoMapPageState();
}

class _PhotoMapPageState extends State<PhotoMapPage> {
  late List<PhotoMapGroup> _groups = widget.controller.photoMapGroups;
  late int _photoCount = widget.controller.photos.length;
  late bool _wasAnalyzing = widget.controller.analyzingCollections;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    final analyzing = widget.controller.analyzingCollections;
    final photoCount = widget.controller.photos.length;
    final analysisJustFinished = _wasAnalyzing && !analyzing;
    _wasAnalyzing = analyzing;
    if (!analysisJustFinished && photoCount == _photoCount) return;
    _photoCount = photoCount;
    final groups = widget.controller.photoMapGroups;
    if (!mounted) return;
    setState(() => _groups = groups);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: lumeBackground,
    body: _groups.isEmpty
        ? _EmptyPhotoMap(controller: widget.controller)
        : _RealPhotoMap(controller: widget.controller, groups: _groups),
  );
}

class _RealPhotoMap extends StatefulWidget {
  const _RealPhotoMap({required this.controller, required this.groups});

  final LumeGalleryController controller;
  final List<PhotoMapGroup> groups;

  @override
  State<_RealPhotoMap> createState() => _RealPhotoMapState();
}

class _RealPhotoMapState extends State<_RealPhotoMap> {
  final MapController _mapController = MapController();
  final NetworkTileProvider _tileProvider = NetworkTileProvider(
    silenceExceptions: true,
  );
  late double _zoom = _initialView(widget.groups).$2;
  Timer? _clusterTimer;

  @override
  void dispose() {
    _clusterTimer?.cancel();
    super.dispose();
  }

  void _queueClusterUpdate(double zoom) {
    if ((_zoom - zoom).abs() < .18) return;
    _clusterTimer?.cancel();
    _clusterTimer = Timer(const Duration(milliseconds: 150), () {
      if (!mounted || (_zoom - zoom).abs() < .18) return;
      setState(() => _zoom = zoom);
    });
  }

  @override
  Widget build(BuildContext context) {
    final view = _initialView(widget.groups);
    final clusters = _clusterGroups(widget.groups, _zoom);
    final assetsById = <String, AssetEntity>{
      for (final photo in widget.controller.photos) photo.id: photo,
    };
    final photoCount = widget.groups.fold<int>(
      0,
      (sum, group) => sum + group.assetIds.length,
    );
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: view.$1,
            initialZoom: view.$2,
            minZoom: 2,
            maxZoom: 18,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onPositionChanged: (camera, _) => _queueClusterUpdate(camera.zoom),
          ),
          children: <Widget>[
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'fr.lume.gallery.lume_gallery',
              maxNativeZoom: 19,
              tileProvider: _tileProvider,
              keepBuffer: 4,
              panBuffer: 1,
              tileUpdateTransformer: TileUpdateTransformers.throttle(
                const Duration(milliseconds: 85),
              ),
            ),
            MarkerLayer(
              markers: clusters
                  .map((cluster) {
                    return Marker(
                      point: ll.LatLng(cluster.latitude, cluster.longitude),
                      width: cluster.label == null ? 66 : 112,
                      height: cluster.label == null ? 66 : 88,
                      alignment: Alignment.center,
                      child: _MapPhotoMarker(
                        cover: cluster.assetIds
                            .map((id) => assetsById[id])
                            .whereType<AssetEntity>()
                            .firstOrNull,
                        count: cluster.assetIds.length,
                        label: cluster.label,
                        onTap: () => _openCluster(cluster),
                      ),
                    );
                  })
                  .toList(growable: false),
            ),
            const RichAttributionWidget(
              showFlutterMapAttribution: false,
              attributions: <SourceAttribution>[
                TextSourceAttribution('OpenStreetMap contributors'),
              ],
            ),
          ],
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _MapCircleButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Retour',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: _floatingDecoration,
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.map_rounded,
                          color: Color(0xFF75E6FF),
                          size: 21,
                        ),
                        const SizedBox(width: 9),
                        const Expanded(
                          child: Text(
                            'Votre carte',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                        Text(
                          '$photoCount photos',
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _MapCircleButton(
                  icon: Icons.center_focus_strong_rounded,
                  tooltip: 'Voir tous les lieux',
                  onTap: () {
                    final reset = _initialView(widget.groups);
                    _mapController.move(reset.$1, reset.$2);
                  },
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: MediaQuery.paddingOf(context).bottom + 18,
          child: IgnorePointer(
            child: Center(
              child: DecoratedBox(
                decoration: _floatingDecoration,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Text(
                    '${widget.groups.length} lieux · pincez pour zoomer',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _openCluster(_MapCluster cluster) {
    if (cluster.groupCount > 1 && _zoom < 14) {
      _mapController.move(
        ll.LatLng(cluster.latitude, cluster.longitude),
        math.min(18, _zoom + 2.2),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SmartCollectionDetailPage(
          controller: widget.controller,
          title: cluster.label ?? 'Photos de cette zone',
          subtitle: galleryCountLabel(cluster.assetIds.length),
          assetIds: cluster.assetIds,
          accent: const Color(0xFF75E6FF),
          icon: Icons.location_on_rounded,
        ),
      ),
    );
  }
}

class _MapCluster {
  const _MapCluster({
    required this.latitude,
    required this.longitude,
    required this.assetIds,
    required this.groupCount,
    this.label,
  });

  final double latitude;
  final double longitude;
  final List<String> assetIds;
  final int groupCount;
  final String? label;
}

List<_MapCluster> _clusterGroups(List<PhotoMapGroup> groups, double zoom) {
  final buckets = <String, List<PhotoMapGroup>>{};
  final worldSize = 256 * math.pow(2, zoom);
  final cellSize = zoom < 7 ? 94.0 : 82.0;
  for (final group in groups) {
    final latitude = group.latitude.clamp(-85.0511, 85.0511);
    final sinLatitude = math.sin(latitude * math.pi / 180);
    final x = (group.longitude + 180) / 360 * worldSize;
    final y =
        (.5 - math.log((1 + sinLatitude) / (1 - sinLatitude)) / (4 * math.pi)) *
        worldSize;
    final key = '${(x / cellSize).floor()}:${(y / cellSize).floor()}';
    buckets.putIfAbsent(key, () => <PhotoMapGroup>[]).add(group);
  }
  return buckets.values
      .map((items) {
        final weight = items.fold<int>(
          0,
          (sum, item) => sum + item.assetIds.length,
        );
        final latitude =
            items.fold<double>(
              0,
              (sum, item) => sum + item.latitude * item.assetIds.length,
            ) /
            weight;
        final longitude =
            items.fold<double>(
              0,
              (sum, item) => sum + item.longitude * item.assetIds.length,
            ) /
            weight;
        final names = items
            .map((item) => item.placeName)
            .whereType<String>()
            .toSet();
        return _MapCluster(
          latitude: latitude,
          longitude: longitude,
          assetIds: items.expand((item) => item.assetIds).toSet().toList(),
          groupCount: items.length,
          label: items.length == 1 && zoom >= 7 ? names.firstOrNull : null,
        );
      })
      .toList(growable: false);
}

(ll.LatLng, double) _initialView(List<PhotoMapGroup> groups) {
  final latitude =
      groups.fold<double>(0, (sum, group) => sum + group.latitude) /
      groups.length;
  final longitude =
      groups.fold<double>(0, (sum, group) => sum + group.longitude) /
      groups.length;
  final latitudeSpan = groups.fold<double>(
    0,
    (span, group) => math.max(span, (group.latitude - latitude).abs()),
  );
  final longitudeSpan = groups.fold<double>(
    0,
    (span, group) => math.max(span, (group.longitude - longitude).abs()),
  );
  final span = math.max(latitudeSpan, longitudeSpan);
  final zoom = span < .02
      ? 13.0
      : span < .08
      ? 11.0
      : span < .35
      ? 9.0
      : span < 1.2
      ? 7.0
      : span < 4
      ? 5.5
      : span < 12
      ? 4.0
      : 2.5;
  return (ll.LatLng(latitude, longitude), zoom);
}

class _MapPhotoMarker extends StatelessWidget {
  const _MapPhotoMarker({
    required this.cover,
    required this.count,
    required this.label,
    required this.onTap,
  });

  final AssetEntity? cover;
  final int count;
  final String? label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Container(
              width: 54,
              height: 54,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: lumeAccent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 13,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: ClipOval(
                child: cover == null
                    ? const ColoredBox(
                        color: lumeSurface,
                        child: Icon(Icons.photo_rounded, color: Colors.white54),
                      )
                    : PhotoThumbnail(
                        asset: cover!,
                        borderRadius: 30,
                        heroEnabled: false,
                        thumbnailSize: 220,
                      ),
              ),
            ),
            Positioned(
              right: -7,
              bottom: -3,
              child: Container(
                constraints: const BoxConstraints(minWidth: 25),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF111318),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text(
                  '$count',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (label != null) ...<Widget>[
          const SizedBox(height: 5),
          Container(
            constraints: const BoxConstraints(maxWidth: 108),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xEE111318),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: Colors.white24),
            ),
            child: Text(
              label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ],
    ),
  );
}

class _EmptyPhotoMap extends StatelessWidget {
  const _EmptyPhotoMap({required this.controller});

  final LumeGalleryController controller;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: <Widget>[
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            tooltip: 'Retour',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(34),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(
                    Icons.map_outlined,
                    color: Color(0xFF75E6FF),
                    size: 54,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    controller.analyzingCollections
                        ? 'Lume place vos photos sur la carte…'
                        : 'Aucune photo localisée',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    controller.analyzingCollections
                        ? '${(controller.collectionAnalysisProgress * 100).round()} % analysé sur votre téléphone'
                        : 'Les photos prises avec une position GPS apparaîtront ici. Vérifiez l’accès complet aux photos dans les réglages de l’appareil.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white54, height: 1.35),
                  ),
                  if (!controller.analyzingCollections) ...<Widget>[
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: controller.openSettings,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Ouvrir les réglages'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

final BoxDecoration _floatingDecoration = BoxDecoration(
  color: const Color(0xED111318),
  borderRadius: BorderRadius.circular(18),
  border: Border.all(color: Colors.white12),
  boxShadow: const <BoxShadow>[
    BoxShadow(color: Colors.black38, blurRadius: 18, offset: Offset(0, 6)),
  ],
);

class _MapCircleButton extends StatelessWidget {
  const _MapCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: const Color(0xED111318),
      shape: const CircleBorder(),
      elevation: 5,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox.square(dimension: 48, child: Icon(icon)),
      ),
    ),
  );
}
