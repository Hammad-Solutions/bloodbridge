import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_brand.dart';
import '../directory.dart';
import '../pakistan_places.dart';

const _pakistan = LatLng(30.3753, 69.3451);
const _deviceColor = Color(0xff235d88);
const _ngoColor = Color(0xff26675a);
const _tileUrl = String.fromEnvironment(
  'BLOODLINE_MAP_TILES',
  defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
);
const _useVectorBasemap = !bool.hasEnvironment('BLOODLINE_MAP_TILES');
const _libertyStyle = 'https://tiles.openfreemap.org/styles/liberty';
const _areaZoom = 13.5;
const _streetZoomLimit = 18.0;

LatLng _latLng(GeoPoint point) => LatLng(point.latitude, point.longitude);

class _Basemap extends StatefulWidget {
  const _Basemap();

  @override
  State<_Basemap> createState() => _BasemapState();
}

class _BasemapState extends State<_Basemap> {
  late final _loadingStyle = _loadStyle().timeout(
    const Duration(seconds: 8),
    onTimeout: () => null,
  );
  vt.Style? _style;

  Future<vt.Style?> _loadStyle() async {
    try {
      final style = await const vt.StyleReader(uri: _libertyStyle).read();
      if (!mounted) {
        style.dispose();
        return null;
      }
      return _style = style;
    } on Exception {
      return null;
    }
  }

  @override
  void dispose() {
    _style?.dispose();
    super.dispose();
  }

  Widget _rasterMap() {
    if (_tileUrl.isEmpty) return const SizedBox.shrink();
    return Stack(
      fit: StackFit.expand,
      children: [
        TileLayer(
          urlTemplate: _tileUrl,
          userAgentPackageName: 'org.bloodline.bloodline',
          maxNativeZoom: 19,
          panBuffer: 0,
        ),
        SimpleAttributionLayer.singleLink(
          text: '© OpenStreetMap contributors',
          onTap: () =>
              launchUrl(Uri.https('www.openstreetmap.org', '/copyright')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_useVectorBasemap) return _rasterMap();
    return FutureBuilder<vt.Style?>(
      future: _loadingStyle,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return ColoredBox(
            color: brandCanvas,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Semantics(
                  liveRegion: true,
                  child: const Text(
                    'Loading map…',
                    style: TextStyle(color: brandMuted),
                  ),
                ),
              ),
            ),
          );
        }
        final style = snapshot.data;
        if (style == null) return _rasterMap();
        return Stack(
          fit: StackFit.expand,
          children: [
            vt.VectorTileLayer(
              theme: style.theme,
              tileProviders: style.providers,
              rasterSources: style.rasterSources,
              sprites: style.sprites,
              glyphs: style.glyphs,
              tileOffset: vt.TileOffset.none,
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: Material(
                color: Colors.white.withValues(alpha: .92),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final (label, url) in const [
                      ('OpenFreeMap', 'https://openfreemap.org/'),
                      ('© OpenMapTiles', 'https://openmaptiles.org/'),
                      (
                        '© OpenStreetMap',
                        'https://www.openstreetmap.org/copyright',
                      ),
                    ])
                      InkWell(
                        onTap: () => launchUrl(Uri.parse(url)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 4,
                          ),
                          child: Text(
                            label,
                            style: const TextStyle(
                              fontSize: 10,
                              color: brandInk,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

const _interaction = InteractionOptions(
  flags:
      InteractiveFlag.all &
      ~InteractiveFlag.rotate &
      ~InteractiveFlag.scrollWheelZoom,
);

class DirectoryMap extends StatefulWidget {
  const DirectoryMap({
    super.key,
    required this.facilities,
    required this.origin,
    this.originLabel,
    required this.onSelect,
  });

  final List<FacilityDistance> facilities;
  final GeoPoint? origin;
  final String? originLabel;
  final ValueChanged<FacilityDistance> onSelect;

  @override
  State<DirectoryMap> createState() => _DirectoryMapState();
}

class _DirectoryMapState extends State<DirectoryMap> {
  final _controller = MapController();
  GeoPoint? _selected;

  List<LatLng> get _points {
    final origin = widget.origin;
    return [
      if (origin != null) _latLng(origin),
      for (final entry in widget.facilities)
        if (entry.facility.point case final point?)
          if (origin == null || (entry.kilometers ?? double.infinity) <= 100)
            _latLng(point),
    ];
  }

  CameraFit _fit(List<LatLng> points) => CameraFit.coordinates(
    coordinates: points,
    padding: const EdgeInsets.all(42),
    maxZoom: 13,
  );

  @override
  void didUpdateWidget(covariant DirectoryMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.facilities.any((entry) => entry.facility.point == _selected)) {
      _selected = null;
    }
    if (oldWidget.origin?.latitude == widget.origin?.latitude &&
        oldWidget.origin?.longitude == widget.origin?.longitude &&
        listEquals(
          _markerPoints(oldWidget.facilities),
          _markerPoints(widget.facilities),
        )) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _recenter();
    });
  }

  List<LatLng> _markerPoints(List<FacilityDistance> entries) => [
    for (final entry in entries)
      if (entry.facility.point case final point?) _latLng(point),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _recenter() {
    final origin = widget.origin;
    final points = _points;
    if (points.toSet().length > 1) {
      _controller.fitCamera(_fit(points));
    } else if (points.isNotEmpty) {
      _controller.move(points.first, origin == null ? 13 : 12);
    } else {
      _controller.move(_pakistan, 5);
    }
  }

  void _zoom(double amount) {
    final camera = _controller.camera;
    _controller.move(camera.center, camera.zoom + amount);
  }

  @override
  Widget build(BuildContext context) {
    final points = _points;
    final origin = widget.origin;
    final selected = _selected;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: origin != null
                  ? _latLng(origin)
                  : points.firstOrNull ?? _pakistan,
              initialZoom: origin != null
                  ? 12
                  : points.isEmpty
                  ? 5
                  : 13,
              initialCameraFit: points.toSet().length > 1 ? _fit(points) : null,
              minZoom: 3,
              maxZoom: _streetZoomLimit,
              interactionOptions: _interaction,
            ),
            children: [
              const _Basemap(),
              if (origin != null && selected != null)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: [_latLng(origin), _latLng(selected)],
                      strokeWidth: 3,
                      color: brandRed,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  for (final entry in widget.facilities)
                    if (entry.facility.point case final point?)
                      Marker(
                        point: _latLng(point),
                        width: 43,
                        height: 43,
                        child: IconButton.filled(
                          tooltip: entry.facility.name,
                          style: IconButton.styleFrom(
                            backgroundColor: switch (entry.facility.kind) {
                              FacilityKind.hospital ||
                              FacilityKind.donor => brandRed,
                              FacilityKind.recipient => _deviceColor,
                              FacilityKind.ngo => _ngoColor,
                            },
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () {
                            setState(() => _selected = point);
                            widget.onSelect(entry);
                          },
                          icon: Icon(switch (entry.facility.kind) {
                            FacilityKind.hospital => Icons.local_hospital,
                            FacilityKind.donor => Icons.bloodtype,
                            FacilityKind.recipient => Icons.person_outline,
                            FacilityKind.ngo => Icons.volunteer_activism,
                          }),
                        ),
                      ),
                  if (origin != null)
                    Marker(
                      point: _latLng(origin),
                      width: 28,
                      height: 28,
                      child: IgnorePointer(
                        child: Icon(
                          Icons.my_location,
                          color: _deviceColor,
                          size: 25,
                          semanticLabel: widget.originLabel ?? 'Search location',
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          if (origin != null && widget.originLabel != null)
            Positioned(
              top: 10,
              left: 10,
              right: 64,
              child: Align(
                alignment: Alignment.topLeft,
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(9),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.my_location,
                          color: _deviceColor,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Distance from ${widget.originLabel}',
                            style: const TextStyle(
                              color: brandInk,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 10,
            right: 10,
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              child: Column(
                children: [
                  IconButton(
                    tooltip: 'Zoom in',
                    onPressed: () => _zoom(1),
                    icon: const Icon(Icons.add),
                  ),
                  IconButton(
                    tooltip: 'Zoom out',
                    onPressed: () => _zoom(-1),
                    icon: const Icon(Icons.remove),
                  ),
                  IconButton(
                    tooltip: 'Center map',
                    onPressed: _recenter,
                    icon: const Icon(Icons.center_focus_strong),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class LocationPinMap extends StatefulWidget {
  const LocationPinMap({
    super.key,
    this.selected,
    this.onSelect,
    this.detailZoom = 14,
  });
  final GeoPoint? selected;
  final ValueChanged<GeoPoint>? onSelect;
  final double detailZoom;

  @override
  State<LocationPinMap> createState() => _LocationPinMapState();
}

class _LocationPinMapState extends State<LocationPinMap> {
  final _controller = MapController();
  late GeoPoint? _areaCenter = widget.selected;
  late final _placeIndex = PakistanPlaces.shared;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _zoom(double change) {
    final camera = _controller.camera;
    _controller.move(camera.center, camera.zoom + change);
  }

  void _showArea() {
    final center = widget.selected;
    _controller.move(
      center == null ? _controller.camera.center : _latLng(center),
      _areaZoom,
    );
    if (center != null) setState(() => _areaCenter = center);
  }

  void _updateArea(MapEvent event) {
    if (event is! MapEventMoveEnd) return;
    final center = event.camera.center;
    setState(() => _areaCenter = GeoPoint(center.latitude, center.longitude));
  }

  @override
  Widget build(BuildContext context) {
    final point = widget.selected;
    final map = FlutterMap(
      mapController: _controller,
      options: MapOptions(
        initialCenter: point == null ? _pakistan : _latLng(point),
        initialZoom: point == null ? 6 : widget.detailZoom,
        minZoom: 4,
        maxZoom: _streetZoomLimit,
        onMapEvent: _updateArea,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onTap: (_, point) =>
            widget.onSelect?.call(GeoPoint(point.latitude, point.longitude)),
      ),
      children: [
        const _Basemap(),
        if (point != null)
          MarkerLayer(
            markers: [
              Marker(
                point: _latLng(point),
                width: 38,
                height: 38,
                child: const Icon(
                  Icons.location_pin,
                  color: brandRed,
                  size: 35,
                ),
              ),
            ],
          ),
      ],
    );
    final areaCenter = _areaCenter;
    return Stack(
      fit: StackFit.expand,
      children: [
        map,
        Positioned(
          top: 8,
          left: 8,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: brandInk,
            ),
            onPressed: _showArea,
            icon: const Icon(Icons.map_outlined),
            label: const Text('Area view'),
          ),
        ),
        if (areaCenter != null)
          Positioned(
            bottom: 27,
            left: 8,
            right: 8,
            child: FutureBuilder<PakistanPlaces>(
              future: _placeIndex,
              builder: (context, snapshot) {
                final places = snapshot.data?.nearby(areaCenter);
                if (places == null || places.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Align(
                  alignment: Alignment.centerLeft,
                  child: Material(
                    color: Colors.white.withValues(alpha: .94),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 5,
                        horizontal: 8,
                      ),
                      child: Tooltip(
                        message: 'Nearby place names from GeoNames',
                        child: Text(
                          'Nearby: ${places.map((place) => place.name).join(' · ')}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: brandInk, fontSize: 11),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        Positioned(
          top: 8,
          right: 8,
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            child: Column(
              children: [
                IconButton(
                  tooltip: 'Zoom in',
                  onPressed: () => _zoom(1),
                  icon: const Icon(Icons.add),
                ),
                IconButton(
                  tooltip: 'Zoom out',
                  onPressed: () => _zoom(-1),
                  icon: const Icon(Icons.remove),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
