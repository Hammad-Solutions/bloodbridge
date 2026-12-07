import 'package:material_ui/material_ui.dart';

import '../app_brand.dart';
import '../blood_banks.dart';
import '../directory.dart';
import '../location_service.dart';
import '../map_directions.dart';
import '../pakistan_places.dart';
import '../ui.dart';

class BloodBanksPage extends StatefulWidget {
  const BloodBanksPage({
    super.key,
    required this.locationService,
    this.profilePoint,
    this.profileCity,
  });

  final LocationService locationService;
  final GeoPoint? profilePoint;
  final String? profileCity;

  @override
  State<BloodBanksPage> createState() => _BloodBanksPageState();
}

class _BloodBanksPageState extends State<BloodBanksPage> {
  static const _pageSize = 10;
  final _scroll = ScrollController();
  final _search = TextEditingController();
  List<BloodBank>? _banks;
  List<BloodBankResult> _results = const [];
  GeoPoint? _cityPoint;
  GeoPoint? _livePoint;
  PakistanPlace? _area;
  BloodBankRegion? _region;
  String _query = '';
  int? _radius;
  int _visible = _pageSize;
  bool _loading = true;
  bool _locating = false;
  bool _queuedPage = false;
  String? _locationError;

  int get _shown => _visible.clamp(0, _results.length);
  GeoPoint? get _origin =>
      _area?.point ?? _livePoint ?? widget.profilePoint ?? _cityPoint;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void didUpdateWidget(BloodBanksPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profileCity != widget.profileCity ||
        oldWidget.profilePoint != widget.profilePoint) {
      _cityPoint = null;
      _rank();
      _loadProfileCity();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final banks = await loadBloodBanks();
      if (!mounted) return;
      setState(() {
        _banks = banks;
        _loading = false;
        _rank();
      });
      await _loadProfileCity();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadProfileCity() async {
    final city = widget.profileCity;
    if (widget.profilePoint != null || city == null || city.isEmpty) return;
    try {
      final places = await PakistanPlaces.shared;
      if (!mounted ||
          widget.profilePoint != null ||
          widget.profileCity != city) {
        return;
      }
      setState(() {
        _cityPoint = places.findCity(city)?.point;
        if (_livePoint == null) _rank();
      });
    } catch (_) {
      // Distance sorting remains available through Near me.
    }
  }

  void _rank() {
    final ranked = rankBloodBanks(
      filterBloodBanks(_banks ?? const [], region: _region, query: _query),
      _origin,
      originEstimated:
          _area != null || (_livePoint == null && widget.profilePoint == null),
    );
    final radius = _radius;
    _results = radius == null || _origin == null
        ? ranked
        : ranked
              .where(
                (result) =>
                    result.kilometers != null && result.kilometers! <= radius,
              )
              .toList();
    _visible = _pageSize;
  }

  void _nextPage() {
    if (_shown < _results.length) setState(() => _visible += _pageSize);
  }

  void _onScroll() {
    if (!_scroll.hasClients ||
        _shown >= _results.length ||
        _queuedPage ||
        _scroll.position.pixels <= 0 ||
        _scroll.position.extentAfter > 220) {
      return;
    }
    _queuedPage = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queuedPage = false;
      if (!mounted ||
          !_scroll.hasClients ||
          _scroll.position.extentAfter > 220) {
        return;
      }
      _nextPage();
    });
  }

  Future<void> _locate() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locationError = null;
    });
    final result = await widget.locationService.locate();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (result.point case final point?) {
        _area = null;
        _livePoint = point;
        _rank();
      } else {
        _livePoint = null;
        _rank();
        final fallback = _area != null
            ? 'Showing results around the selected area.'
            : _origin != null
            ? 'Using your saved starting point for the list.'
            : 'You can still search by city or choose an area.';
        _locationError = '${result.status.explanation} $fallback';
      }
    });
    if (result.point != null && _scroll.hasClients) _scroll.jumpTo(0);
  }

  void _resetLocation() {
    setState(() {
      _livePoint = null;
      _area = null;
      _rank();
      _locationError = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _filter(VoidCallback change) {
    setState(() {
      change();
      _rank();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _clearFilters() => _filter(() {
    _search.clear();
    _query = '';
    _region = null;
    _radius = null;
  });

  Future<void> _chooseArea() async {
    final selected = await showDialog<PakistanPlace>(
      context: context,
      builder: (_) => const _BloodBankAreaPicker(),
    );
    if (!mounted || selected == null) return;
    _filter(() {
      _area = selected;
      _locationError = null;
    });
  }

  Widget _header() {
    final hasOrigin = _origin != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenHeading('Blood Banks', 'Find blood banks across Pakistan.'),
        const SizedBox(height: 12),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _search,
                onChanged: (query) => _filter(() => _query = query),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Search blood bank, city or area',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<BloodBankRegion>(
                key: ValueKey(_region),
                isExpanded: true,
                initialValue: _region,
                hint: const Text('All provinces and territories'),
                decoration: const InputDecoration(
                  labelText: 'Province or territory',
                ),
                items: [
                  const DropdownMenuItem(
                    child: Text('All provinces and territories'),
                  ),
                  for (final region in BloodBankRegion.values)
                    DropdownMenuItem(value: region, child: Text(region.label)),
                ],
                onChanged: (region) => _filter(() => _region = region),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: _locating ? null : _locate,
                    icon: const Icon(Icons.my_location),
                    label: Text(_locating ? 'Finding location…' : 'Near me'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _locating ? null : _chooseArea,
                    icon: const Icon(Icons.place_outlined),
                    label: const Text('Search around an area'),
                  ),
                  if (_livePoint != null || _area != null)
                    TextButton(
                      onPressed: _locating ? null : _resetLocation,
                      child: Text(
                        widget.profilePoint != null || _cityPoint != null
                            ? 'Use saved location'
                            : 'Clear location',
                      ),
                    ),
                ],
              ),
              if (hasOrigin) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  key: ValueKey(_radius),
                  initialValue: _radius,
                  hint: const Text('Any distance'),
                  decoration: const InputDecoration(
                    labelText: 'Distance filter',
                  ),
                  items: [
                    const DropdownMenuItem(child: Text('Any distance')),
                    for (final km in [10, 25, 50, 100])
                      DropdownMenuItem(value: km, child: Text('Within $km km')),
                  ],
                  onChanged: (radius) => _filter(() => _radius = radius),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                hasOrigin
                    ? _area == null
                          ? 'Nearest first · Straight-line distance'
                          : 'Nearest to ${_area!.label} · Straight-line distance'
                    : 'Use Near me or select an area to sort by distance.',
                style: const TextStyle(color: brandMuted),
              ),
              if (_query.isNotEmpty || _region != null || _radius != null)
                TextButton(
                  onPressed: _clearFilters,
                  child: const Text('Clear filters'),
                ),
              if (_locationError case final message?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Notice(message, error: true),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_banks != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _results.isEmpty
                  ? 'No blood banks match these filters.'
                  : '$_shown of ${_results.length} blood banks',
            ),
          ),
      ],
    );
  }

  Widget _card(BloodBankResult result) {
    final bank = result.bank;
    final kilometers = result.kilometers;
    final distance = kilometers == null
        ? null
        : '${result.estimated ? '≈ ' : ''}${kilometers.toStringAsFixed(1)} km';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: brandTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.bloodtype_outlined, color: brandRed),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        bank.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        bank.address,
                        style: const TextStyle(color: brandMuted),
                      ),
                      Text(
                        bank.region.label,
                        style: const TextStyle(color: brandMuted),
                      ),
                      if (distance != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          bank.campus == null
                              ? '$distance to locality centre'
                              : distance,
                          style: const TextStyle(
                            color: brandRed,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ] else if (bank.point == null)
                        const Text(
                          'Distance unavailable',
                          style: TextStyle(color: brandMuted),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => openMapUrl(context, bank.destination.mapUri),
                  icon: const Icon(Icons.place_outlined),
                  label: Text(bank.campus == null ? 'Find on map' : 'Map pin'),
                ),
                DirectionsButton(
                  destination: bank.destination,
                  locationService: widget.locationService,
                  current: _livePoint,
                  saved: widget.profilePoint,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _footer() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_shown < _results.length)
        OutlinedButton(
          onPressed: _nextPage,
          child: Text(
            'Load next ${(_results.length - _shown).clamp(0, _pageSize)}',
          ),
        ),
      const SizedBox(height: 8),
      const Text(
        'Published directory entries. Contact the blood bank to confirm service and availability.',
        style: TextStyle(color: brandMuted),
      ),
      Wrap(
        children: [
          TextButton(
            onPressed: () =>
                openMapUrl(context, Uri.parse(punjabBloodBanksSource)),
            child: const Text('PBTA register · Feb 2020'),
          ),
          TextButton(
            onPressed: () =>
                openMapUrl(context, Uri.parse(punjabBloodBanksDirectory)),
            child: const Text('PBTA directory'),
          ),
          TextButton(
            onPressed: () =>
                openMapUrl(context, Uri.parse('https://sbta.gos.pk/')),
            child: const Text('Sindh directory'),
          ),
          TextButton(
            onPressed: () => openMapUrl(
              context,
              Uri.parse('https://ihra.gov.pk/registered-hces-list/'),
            ),
            child: const Text('Islamabad registry'),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final gutter =
          16.0 + ((constraints.maxWidth - 800) / 2).clamp(0.0, double.infinity);
      return CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 10),
            sliver: SliverToBoxAdapter(child: _header()),
          ),
          if (_loading || _banks == null)
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              sliver: SliverToBoxAdapter(
                child: _loading
                    ? const LinearProgressIndicator(
                        semanticsLabel: 'Loading blood banks',
                      )
                    : Surface(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Notice(
                              'Could not load the blood bank directory.',
                              error: true,
                            ),
                            TextButton(
                              onPressed: () {
                                setState(() => _loading = true);
                                _load();
                              },
                              child: const Text('Try again'),
                            ),
                          ],
                        ),
                      ),
              ),
            )
          else ...[
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              sliver: SliverList.builder(
                itemCount: _shown,
                itemBuilder: (context, index) => _card(_results[index]),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 22),
              sliver: SliverToBoxAdapter(child: _footer()),
            ),
          ],
        ],
      );
    },
  );
}

class _BloodBankAreaPicker extends StatefulWidget {
  const _BloodBankAreaPicker();

  @override
  State<_BloodBankAreaPicker> createState() => _BloodBankAreaPickerState();
}

class _BloodBankAreaPickerState extends State<_BloodBankAreaPicker> {
  late final _places = PakistanPlaces.shared;
  String _query = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Search around an area'),
    scrollable: true,
    content: SizedBox(
      width: 430,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            autofocus: true,
            decoration: const InputDecoration(labelText: 'City or locality'),
            onChanged: (value) => setState(() => _query = value.trim()),
          ),
          if (_query.length >= 2)
            FutureBuilder<PakistanPlaces>(
              future: _places,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text('Area search is unavailable.');
                }
                final places = snapshot.data;
                if (places == null) return const LinearProgressIndicator();
                final results = places.search(_query, limit: 6);
                if (results.isEmpty) return const Text('No matching areas.');
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final place in results)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(place.name),
                        subtitle: place.region.isEmpty
                            ? null
                            : Text(place.region),
                        onTap: () => Navigator.pop(context, place),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}
