import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../account_api.dart';
import '../blood_requests.dart';
import '../directory.dart' as geo;
import '../member_store.dart';
import '../pakistan_places.dart';
import '../ui.dart';
import 'donation_activity.dart';

typedef _AlertSettings = ({
  String group,
  int radius,
  bool emergency,
  bool normal,
  bool paused,
});
typedef _Match = ({BloodRequest request, double km, bool estimated});

class _Preferences {
  const _Preferences(this.store);
  final BloodRequestStore store;

  DocumentReference<Map<String, dynamic>> get _ref =>
      store.database.collection('memberPreferences').doc(store.uid);

  Stream<_AlertSettings> watch() => _ref.snapshots().map((snapshot) {
    final data = snapshot.data();
    return (
      group: data?['alertGroup'] as String? ?? '',
      radius: data?['radius'] as int? ?? 25,
      emergency: data?['emergency'] as bool? ?? true,
      normal: data?['normal'] as bool? ?? false,
      paused: data?['paused'] as bool? ?? false,
    );
  });

  Future<void> save({
    String? group,
    int? radius,
    bool? emergency,
    bool? normal,
    bool? paused,
  }) => _ref.set({
    'alertGroup': ?group,
    'radius': ?radius,
    'emergency': ?emergency,
    'normal': ?normal,
    'paused': ?paused,
  }, SetOptions(merge: true));

  Stream<List<_Match>> nearby(MemberProfile profile, _AlertSettings settings) {
    if (settings.paused ||
        (!settings.emergency && !settings.normal) ||
        settings.group.isEmpty ||
        profile.point == null) {
      return Stream.value(const []);
    }
    return store
        .watchAlertCandidates(settings.group, [
          if (settings.emergency) RequestUrgency.emergency,
          if (settings.normal) RequestUrgency.normal,
        ])
        .asyncMap((requests) async {
          final now = DateTime.now();
          final eligible = requests.where(
            (request) => request.author != store.uid && request.isActiveAt(now),
          );
          PakistanPlaces? places;
          if (eligible.any((request) => request.hospitalPoint == null)) {
            try {
              places = await PakistanPlaces.shared;
            } on Exception {
              // Requests with a hospital pin remain eligible.
            }
          }
          final matches = <_Match>[];
          for (final request in eligible) {
            if (!request.isActiveAt(DateTime.now())) continue;
            final destination =
                request.hospitalPoint ?? places?.findCity(request.city)?.point;
            if (destination == null) continue;
            final km = geo.distanceKilometers(profile.point!, destination);
            if (km <= settings.radius) {
              matches.add((
                request: request,
                km: km,
                estimated: request.hospitalPoint == null,
              ));
            }
          }
          return matches..sort((a, b) => a.km.compareTo(b.km));
        });
  }
}

class NearbyAlertMonitor extends StatefulWidget {
  const NearbyAlertMonitor({
    super.key,
    required this.store,
    required this.profile,
    required this.openRequests,
  });

  final BloodRequestStore store;
  final MemberProfile profile;
  final VoidCallback openRequests;

  @override
  State<NearbyAlertMonitor> createState() => _NearbyAlertMonitorState();
}

class _NearbyAlertMonitorState extends State<NearbyAlertMonitor> {
  StreamSubscription<_AlertSettings>? _settings;
  StreamSubscription<List<_Match>>? _matches;
  int _revision = 0;
  int _matchRevision = 0;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(NearbyAlertMonitor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.profile.point;
    final next = widget.profile.point;
    if (oldWidget.store.uid != widget.store.uid ||
        previous?.latitude != next?.latitude ||
        previous?.longitude != next?.longitude) {
      _subscribe();
    }
  }

  void _subscribe() {
    final revision = ++_revision;
    _settings?.cancel();
    _matches?.cancel();
    final prefs = _Preferences(widget.store);
    _settings = prefs.watch().distinct().listen((settings) {
      if (revision != _revision) return;
      final matchRevision = ++_matchRevision;
      _matches?.cancel();
      var initial = true;
      final seen = <String>{};
      _matches = prefs.nearby(widget.profile, settings).listen((matches) {
        if (!mounted ||
            revision != _revision ||
            matchRevision != _matchRevision) {
          return;
        }
        final fresh = matches
            .where((match) => seen.add(match.request.reference.id))
            .toList();
        if (!initial && fresh.isNotEmpty) {
          final match = fresh.first;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                fresh.length == 1
                    ? '${match.request.urgency.label} ${match.request.bloodGroup} request · ${match.estimated ? '≈ ' : ''}${match.km.toStringAsFixed(1)} km'
                    : '${fresh.length} new blood requests near you',
              ),
              action: SnackBarAction(
                label: 'Requests',
                onPressed: widget.openRequests,
              ),
            ),
          );
        }
        initial = false;
      }, onError: (Object _) {});
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _revision++;
    _settings?.cancel();
    _matches?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class DonorPreferencesPage extends StatefulWidget {
  const DonorPreferencesPage({
    super.key,
    required this.store,
    required this.profile,
  });
  final BloodRequestStore store;
  final MemberProfile profile;

  @override
  State<DonorPreferencesPage> createState() => _DonorPreferencesPageState();
}

class _DonorPreferencesPageState extends State<DonorPreferencesPage> {
  late final _prefs = _Preferences(widget.store);
  late final _settings = _prefs.watch();
  late final _member = MemberStore(widget.store.database, widget.store.uid);
  late geo.DonorAvailability _availability =
      widget.profile.availableUntil?.isAfter(DateTime.now()) == true
      ? widget.profile.availability
      : geo.DonorAvailability.unavailable;
  Stream<List<_Match>>? _matches;
  _AlertSettings? _active;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshAvailability());
  }

  Future<void> _refreshAvailability() async {
    try {
      final profile = await _member.readProfile();
      if (!mounted || _saving || profile == null) return;
      setState(
        () => _availability =
            profile.availableUntil?.isAfter(DateTime.now()) == true
            ? profile.availability
            : geo.DonorAvailability.unavailable,
      );
    } on FirebaseException {
      // Keep the most recent profile already loaded by the app.
    }
  }

  Future<void> _save(Future<void> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await performDonationAction(context, action);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Availability & alerts')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<geo.DonorAvailability>(
          key: ValueKey(_availability),
          initialValue: _availability,
          decoration: const InputDecoration(labelText: 'Donor availability'),
          items: [
            for (final value in geo.DonorAvailability.values)
              DropdownMenuItem(value: value, child: Text(value.label)),
          ],
          onChanged: _saving
              ? null
              : (value) {
                  if (value == null) return;
                  _save(() async {
                    await _member.setAvailability(value);
                    if (mounted) setState(() => _availability = value);
                  });
                },
        ),
        const SizedBox(height: 18),
        Text(
          'Nearby request alerts',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        const Text(
          'Alerts use your saved location and appear while BloodBridge is open.',
        ),
        const SizedBox(height: 12),
        StreamBuilder<_AlertSettings>(
          stream: _settings,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Notice(accountMessage(snapshot.error!), error: true);
            }
            final settings = snapshot.data;
            if (settings == null) return const LinearProgressIndicator();
            if (_active != settings) {
              _active = settings;
              _matches = _prefs.nearby(widget.profile, settings);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey(settings.group),
                  initialValue: settings.group,
                  decoration: const InputDecoration(
                    labelText: 'Alert blood group',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Alerts off'),
                    ),
                    for (final entry in bloodGroups.entries)
                      if (entry.key != 'unknown')
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                  ],
                  onChanged: _saving
                      ? null
                      : (group) {
                          if (group != null) {
                            _save(() => _prefs.save(group: group));
                          }
                        },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: ValueKey(settings.radius),
                  initialValue: settings.radius,
                  decoration: const InputDecoration(labelText: 'Alert radius'),
                  items: [
                    for (final radius in [10, 25, 50, 100])
                      DropdownMenuItem(
                        value: radius,
                        child: Text('$radius km'),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (radius) {
                          if (radius != null) {
                            _save(() => _prefs.save(radius: radius));
                          }
                        },
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pause alerts'),
                  subtitle: const Text(
                    'Keep your group and distance preferences.',
                  ),
                  value: settings.paused,
                  onChanged: _saving
                      ? null
                      : (value) => _save(() => _prefs.save(paused: value)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Emergency requests'),
                  value: settings.emergency,
                  onChanged: _saving
                      ? null
                      : (value) => _save(() => _prefs.save(emergency: value)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Normal requests'),
                  value: settings.normal,
                  onChanged: _saving
                      ? null
                      : (value) => _save(() => _prefs.save(normal: value)),
                ),
                if (!settings.paused &&
                    (settings.emergency || settings.normal) &&
                    settings.group.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  StreamBuilder<List<_Match>>(
                    stream: _matches,
                    builder: (context, nearby) {
                      if (nearby.hasError) {
                        return Notice(
                          accountMessage(nearby.error!),
                          error: true,
                        );
                      }
                      final matches = nearby.data;
                      if (matches == null) {
                        return const LinearProgressIndicator();
                      }
                      if (matches.isEmpty) {
                        return const Text('No matching requests nearby.');
                      }
                      return Column(
                        children: [
                          for (final match in matches)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                '${match.request.bloodGroup} · ${match.request.hospital}',
                              ),
                              subtitle: Text(
                                '${match.request.urgency.label} · ${match.request.city} · ${match.estimated ? '≈ ' : ''}${match.km.toStringAsFixed(1)} km',
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            );
          },
        ),
      ],
    ),
  );
}
