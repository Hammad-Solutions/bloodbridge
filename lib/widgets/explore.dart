import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseFirestore;
import 'package:material_ui/material_ui.dart';

import '../account_api.dart';
import '../app_brand.dart';
import '../directory.dart';
import '../location_service.dart';
import '../member_store.dart';
import '../pakistan_places.dart';
import '../ui.dart';
import 'directory_filters.dart';
import 'directory_map.dart';
import 'listing_view.dart';

class DirectoryPage extends StatefulWidget {
  const DirectoryPage({
    super.key,
    required this.database,
    required this.locationService,
    required this.savedIds,
    this.viewerId,
    this.profilePoint,
    this.profileCity,
    this.onSave,
    this.onRequest,
    this.onChat,
    this.onBack,
    this.savedOnly = false,
    this.autoLocate = false,
  });

  final FirebaseFirestore database;
  final LocationService locationService;
  final Set<String> savedIds;
  final String? viewerId;
  final GeoPoint? profilePoint;
  final String? profileCity;
  final Future<void> Function(String id, bool save)? onSave;
  final ValueChanged<Facility>? onRequest;
  final ValueChanged<Facility>? onChat;
  final VoidCallback? onBack;
  final bool savedOnly;
  final bool autoLocate;

  @override
  State<DirectoryPage> createState() => _DirectoryPageState();
}

class _DirectoryPageState extends State<DirectoryPage> {
  late Future<List<Facility>> _list = _readListings();
  final _query = TextEditingController();
  final _saving = <String>{};
  DirectoryFilters _filtersApplied = emptyDirectoryFilters;
  GeoPoint? _deviceOrigin;
  GeoPoint? _profileCityPoint;
  bool _hideProfileOrigin = false;
  bool _locationRequested = false;
  GeoPoint? get _profileOrigin =>
      _hideProfileOrigin ? null : widget.profilePoint ?? _profileCityPoint;
  GeoPoint? get _origin =>
      _filtersApplied.area?.point ?? _deviceOrigin ?? _profileOrigin;
  String? get _originLabel =>
      _filtersApplied.area?.label ??
      (_deviceOrigin != null ? 'your current location' : null);
  bool get _hasFilters => _filtersApplied != emptyDirectoryFilters;
  bool get _canReset => _hasFilters || _query.text.trim().isNotEmpty;
  bool _locating = false;
  bool _mapVisible = false;
  String? _locationError;

  @override
  void initState() {
    super.initState();
    _loadProfileCity();
    if (widget.autoLocate) _loadPermittedLocation();
  }

  @override
  void didUpdateWidget(covariant DirectoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profileCity != widget.profileCity ||
        oldWidget.profilePoint != widget.profilePoint) {
      _profileCityPoint = null;
      _loadProfileCity();
    }
  }

  Future<void> _loadProfileCity() async {
    final city = widget.profileCity;
    if (widget.profilePoint != null || city == null || city.isEmpty) return;
    try {
      final point = (await PakistanPlaces.shared).findCity(city)?.point;
      if (mounted &&
          city == widget.profileCity &&
          widget.profilePoint == null) {
        setState(() => _profileCityPoint = point);
      }
    } on Exception {
      // Manual area and device location remain available.
    }
  }

  Future<void> _loadPermittedLocation() async {
    final service = widget.locationService;
    if (service is! DeviceLocationService) return;
    final result = await service.locateIfPermitted();
    if (!mounted || _locationRequested) return;
    if (result?.point case final point?) {
      setState(() => _deviceOrigin = point);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<List<Facility>> _readListings() =>
      loadDirectory(widget.database).timeout(const Duration(seconds: 18));

  void _reload() => setState(() => _list = _readListings());

  void _resetSearch() {
    _query.clear();
    setState(() {
      _filtersApplied = emptyDirectoryFilters;
      _locationError = null;
    });
  }

  void _clearLocation() {
    setState(() {
      if (_filtersApplied.area == null) {
        _locationRequested = true;
        if (_deviceOrigin == null) _hideProfileOrigin = true;
        _deviceOrigin = null;
      }
      _filtersApplied = (
        kind: _filtersApplied.kind,
        availableOnly: _filtersApplied.availableOnly,
        group: _filtersApplied.group,
        radius: null,
        area: null,
      );
      _locationError = null;
    });
  }

  Future<void> _locate() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locationRequested = true;
      _locationError = null;
    });
    final result = await widget.locationService.locate();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (result.point case final point?) {
        _deviceOrigin = point;
        _filtersApplied = (
          kind: _filtersApplied.kind,
          availableOnly: _filtersApplied.availableOnly,
          group: _filtersApplied.group,
          radius: _filtersApplied.area == null ? _filtersApplied.radius : null,
          area: null,
        );
      } else {
        _deviceOrigin = null;
        if (_filtersApplied.area == null && _profileOrigin == null) {
          _filtersApplied = (
            kind: _filtersApplied.kind,
            availableOnly: _filtersApplied.availableOnly,
            group: _filtersApplied.group,
            radius: null,
            area: null,
          );
        }
        _locationError = result.status.explanation;
      }
    });
  }

  Future<void> _save(Facility facility) async {
    final save = widget.onSave;
    if (save == null || _saving.contains(facility.id)) return;
    setState(() => _saving.add(facility.id));
    try {
      await save(facility.id, !widget.savedIds.contains(facility.id));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(accountMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _saving.remove(facility.id));
    }
  }

  void _details(FacilityDistance entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DirectoryListingDetails(
          entry: entry,
          locationService: widget.locationService,
          currentLocation: _deviceOrigin,
          savedLocation: widget.profilePoint,
          onChat:
              widget.onChat == null || entry.facility.kind != FacilityKind.donor
              ? null
              : () => widget.onChat!(entry.facility),
          onRequest: widget.onRequest == null
              ? null
              : () => widget.onRequest!(entry.facility),
        ),
      ),
    );
  }

  Future<void> _showFilters() async {
    final selection = await showModalBottomSheet<DirectoryFilters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 530),
      builder: (_) => DirectoryFilterSheet(
        initial: _filtersApplied,
        hasLocationOrigin: _deviceOrigin != null || _profileOrigin != null,
      ),
    );
    if (mounted && selection != null) {
      setState(() {
        _filtersApplied = selection;
        _locationError = null;
      });
    }
  }

  Widget _filters() {
    final areaLabel = _filtersApplied.area?.label;
    final activeLabels = [
      if (_filtersApplied.availableOnly) 'Available donors',
      if (_filtersApplied.kind case final kind?) kind.label,
      if (_filtersApplied.group case final group?) bloodGroups[group] ?? group,
      ?areaLabel,
      if (_filtersApplied.radius case final radius?)
        'Within ${radius.toStringAsFixed(0)} km',
    ];
    return Surface(
      padding: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              labelText: 'Name, city or address',
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () => setState(_query.clear),
                      icon: const Icon(Icons.close),
                    ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: _showFilters,
                icon: const Icon(Icons.tune),
                label: const Text('Filters'),
              ),
              OutlinedButton.icon(
                onPressed: _locating ? null : _locate,
                icon: const Icon(Icons.my_location),
                label: Text(_locating ? 'Finding location…' : 'Near me'),
              ),
            ],
          ),
          if (_origin != null) ...[
            if (_originLabel case final label?) ...[
              const SizedBox(height: 8),
              Text(
                'Distances from $label',
                style: const TextStyle(color: brandMuted),
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _locating ? null : _clearLocation,
                child: Text(
                  areaLabel != null
                      ? 'Clear area'
                      : _deviceOrigin != null && _profileOrigin != null
                      ? 'Use profile location'
                      : 'Clear location',
                ),
              ),
            ),
          ],
          if (_origin == null && _locationError == null && !widget.savedOnly)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Use Near me or select an area in Filters to see distances.',
                style: TextStyle(color: brandMuted),
              ),
            ),
          if (activeLabels.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final label in activeLabels) Chip(label: Text(label)),
                TextButton(
                  onPressed: _resetSearch,
                  child: const Text('Reset search'),
                ),
              ],
            ),
          ],
          if (_locationError case final message?) ...[
            const SizedBox(height: 10),
            Notice(message, error: true),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _showFilters,
                child: const Text('Choose an area'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _results(List<Facility> facilities) {
    final available = widget.savedOnly
        ? facilities.where((facility) => widget.savedIds.contains(facility.id))
        : facilities;
    final matches = findFacilities(
      available,
      origin: _origin,
      kind: _filtersApplied.kind,
      query: _query.text,
      radius: _filtersApplied.radius,
      bloodGroup: _filtersApplied.group,
      excludeId: widget.viewerId,
      availableOnly: _filtersApplied.availableOnly,
    );
    final isEmptySaved =
        widget.savedOnly && !widget.savedIds.any((id) => id != widget.viewerId);
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '${matches.length} ${matches.length == 1 ? 'listing' : 'listings'}${_origin == null ? '' : ' · nearest first'}',
                  style: const TextStyle(
                    color: brandMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Refresh directory',
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (matches.isEmpty)
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isEmptySaved ? 'No saved listings yet' : 'No listings found',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  isEmptySaved
                      ? 'Use the bookmark button on a directory card to save it here.'
                      : _canReset
                      ? 'Try a different name or city, or reset your filters.'
                      : widget.savedOnly
                      ? 'Your saved listings are currently unavailable in the directory.'
                      : 'Public listings will appear here when people and organizations publish their profiles.',
                ),
                if (_canReset && !isEmptySaved)
                  TextButton(
                    onPressed: _resetSearch,
                    child: const Text('Reset search and filters'),
                  ),
              ],
            ),
          ),
        for (final result in matches)
          DirectoryListingCard(
            entry: result,
            onRequest: widget.onRequest == null
                ? null
                : () => widget.onRequest!(result.facility),
            onOpen: () => _details(result),
            isSaved: widget.savedIds.contains(result.facility.id),
            onBookmark: widget.onSave == null
                ? null
                : () => _save(result.facility),
            bookmarkEnabled: !_saving.contains(result.facility.id),
          ),
        if (_origin != null && matches.isNotEmpty)
          const Text(
            'Straight-line distances. Individual pins show approximate areas.',
            style: TextStyle(color: brandMuted),
          ),
      ],
    );
    if (widget.savedOnly || (matches.isEmpty && _origin == null)) return list;
    final map = SizedBox(
      height: 350,
      child: DirectoryMap(
        facilities: matches,
        origin: _origin,
        originLabel: _originLabel,
        onSelect: _details,
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 800) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: list),
              const SizedBox(width: 20),
              Expanded(flex: 6, child: map),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => setState(() => _mapVisible = !_mapVisible),
                icon: const Icon(Icons.map_outlined),
                label: Text(_mapVisible ? 'Hide map' : 'Show map'),
              ),
            ),
            if (_mapVisible) ...[map, const SizedBox(height: 14)],
            list,
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.savedOnly) ...[
        if (widget.onBack case final back?)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: back,
              icon: const Icon(Icons.arrow_back),
              label: const Text('Back to profile'),
            ),
          ),
        const ScreenHeading(
          'Saved listings',
          'Return to the directory listings you have saved.',
        ),
        const SizedBox(height: 16),
        _filters(),
      ] else
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              colors: [brandDeepRed, brandRed],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 5, 4, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Find donors and recipients',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 7),
                    const Text(
                      'Search blood donation listings across Pakistan.',
                      style: TextStyle(color: brandTint),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      if (!widget.savedOnly) ...[const SizedBox(height: 12), _filters()],
      const SizedBox(height: 15),
      FutureBuilder<List<Facility>>(
        future: _list,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Notice(
                    snapshot.error is TimeoutException
                        ? 'The directory is taking too long to load. Check your connection and try again.'
                        : accountMessage(snapshot.error!),
                    error: true,
                  ),
                  TextButton(
                    onPressed: _reload,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            );
          }
          if (!snapshot.hasData) {
            return const LinearProgressIndicator(
              semanticsLabel: 'Loading listings',
            );
          }
          return _results(snapshot.data!);
        },
      ),
    ],
  );
}
