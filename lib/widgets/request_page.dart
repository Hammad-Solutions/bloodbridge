import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../account_api.dart';
import '../app_brand.dart';
import '../blood_requests.dart';
import '../directory.dart';
import '../donations.dart';
import '../location_service.dart';
import '../member_store.dart';
import '../pakistan_places.dart';
import '../ui.dart';
import 'directory_map.dart';
import 'donation_activity.dart';
import 'donor_preferences.dart';
import 'request_location.dart';

const _shareSite = String.fromEnvironment(
  'BLOODBRIDGE_SHARE_URL',
  defaultValue: 'https://bloodbridge-pk-7f43.web.app/',
);

String? get sharedBloodRequestId {
  final id = Uri.base.queryParameters['request'];
  return id != null && RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id)
      ? id
      : null;
}

DateTime _pickerDate(DateTime instant) {
  final date = pakistanRequestDate(instant);
  return DateTime(date.year, date.month, date.day);
}

Future<bool?> openBloodRequest(
  BuildContext context,
  BloodRequestStore store,
  MemberProfile profile, {
  Facility? donor,
}) => Navigator.of(context).push<bool>(
  MaterialPageRoute(
    builder: (_) => _RequestForm(store: store, profile: profile, donor: donor),
  ),
);

class RequestsPage extends StatefulWidget {
  const RequestsPage({
    super.key,
    required this.store,
    required this.profile,
    required this.locationService,
    this.sharedRequestId,
    this.sentRequestsSignal = 0,
  });
  final BloodRequestStore store;
  final MemberProfile profile;
  final LocationService locationService;
  final String? sharedRequestId;
  final int sentRequestsSignal;

  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage> {
  RequestView _view = RequestView.board;
  RequestUrgency? _urgency;
  late Stream<List<BloodRequest>> _requests = widget.store.watch(_view);
  late final _donations = DonationStore(
    widget.store.database,
    widget.store.uid,
  );
  late final _offersOut = _donations.watch();
  late final _offersIn = _donations.watch(outgoing: false);
  late final _places = PakistanPlaces.shared.then<PakistanPlaces?>(
    (places) => places,
    onError: (Object error, StackTrace stack) => null,
  );
  final _updating = <String>{};
  final _requesterNames = <String, Future<String?>>{};
  GeoPoint? _currentLocation;
  String? _locationError;
  bool _locating = false;
  Stream<BloodRequest?>? _shared;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    if (widget.sentRequestsSignal > 0) {
      _view = RequestView.sent;
    } else if (widget.sharedRequestId case final id?) {
      _shared = widget.store.watchShared(id);
    }
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_view != RequestView.board || _shared != null) setState(() {});
    });
  }

  @override
  void didUpdateWidget(RequestsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sentRequestsSignal != widget.sentRequestsSignal) {
      _select(RequestView.sent);
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  void _select(RequestView view) => setState(() {
    if (_view != view) _urgency = null;
    _view = view;
    _requests = widget.store.watch(view);
    _shared = null;
  });

  Future<void> _extend(BloodRequest request) async {
    final today = _pickerDate(DateTime.now());
    final current = _pickerDate(request.neededBy);
    final following = DateTime(current.year, current.month, current.day + 1);
    final first = following.isBefore(today) ? today : following;
    final last = DateTime(today.year, today.month, today.day + 30);
    if (first.isAfter(last)) return;
    final date = await showDatePicker(
      context: context,
      helpText: 'Extend deadline · Pakistan time',
      firstDate: first,
      lastDate: last,
      initialDate: first,
    );
    if (!mounted || date == null) return;
    await _update(
      request,
      () => widget.store.extendDeadline(request, pakistanRequestDeadline(date)),
      success: 'Deadline updated.',
    );
  }

  Future<void> _share(BloodRequest request) async {
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(pakistanRequestDate(request.neededBy));
    final link = Uri.parse(_shareSite)
        .replace(queryParameters: {'request': request.reference.id});
    final message = [
      'BloodBridge · ${request.urgency.label} request',
      '${request.bloodGroup} ${request.component.label.toLowerCase()} · ${request.remaining} of ${request.units} units needed',
      '${request.hospital}, ${request.city}',
      'Needed by $date (Pakistan time)',
      link.toString(),
    ].join('\n');
    try {
      if (await launchUrl(
        Uri.https('wa.me', '/', {'text': message}),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } on Exception {
      // Fall back to a copyable message when WhatsApp cannot open.
    }
    if (!mounted) return;
    try {
      await Clipboard.setData(ClipboardData(text: message));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('WhatsApp could not open. Request details copied.'),
        ),
      );
    } on Exception {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Share request'),
          content: SelectableText(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _newRequest() async {
    final posted = await openBloodRequest(
      context,
      widget.store,
      widget.profile,
    );
    if (!mounted || posted != true) return;
    _select(RequestView.sent);
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });
    final result = await widget.locationService.locate();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _currentLocation = result.point;
      _locationError = result.status.explanation;
    });
    if (result.point == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Distances updated for your current location.'),
      ),
    );
  }

  Future<void> _update(
    BloodRequest request,
    Future<void> Function() update, {
    String? success,
  }) async {
    final id = request.reference.id;
    if (_updating.contains(id)) return;
    setState(() => _updating.add(id));
    try {
      await performDonationAction(context, update, success: success);
    } finally {
      if (mounted) setState(() => _updating.remove(id));
    }
  }

  void _openActivity({BloodRequest? request, bool history = false}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DonationActivityPage(
          store: _donations,
          profile: widget.profile,
          locationService: widget.locationService,
          currentLocation: _currentLocation,
          request: request,
          history: history,
        ),
      ),
    );
  }

  Widget _card(
    BloodRequest request,
    PakistanPlaces? places,
    List<DonationOffer> offers, {
    bool shared = false,
  }) {
    final own = request.author == widget.store.uid;
    final status = request.status;
    final now = DateTime.now();
    final expired = request.isOpen && !request.isActiveAt(now);
    final busy = _updating.contains(request.reference.id);
    final localizations = MaterialLocalizations.of(context);
    final profile = widget.profile;
    final matching = offers.where(
      (offer) => offer.requestId == request.reference.id,
    );
    final activeOffers = matching.where(
      (offer) =>
          offer.status == OfferStatus.offered ||
          offer.status == OfferStatus.accepted,
    );
    final ownOffer = !own && matching.isNotEmpty;
    final canOffer =
        profile.role == Participation.donor &&
        !own &&
        !ownOffer &&
        !expired &&
        (status == RequestStatus.open ||
            (request.donor == widget.store.uid &&
                status == RequestStatus.accepted));
    final origin =
        _currentLocation ??
        profile.point ??
        places?.findCity(profile.city)?.point;
    final destination =
        request.hospitalPoint ?? places?.findCity(request.city)?.point;
    final approximate =
        request.hospitalPoint == null ||
        (_currentLocation == null && profile.point == null);
    final distance = origin == null || destination == null
        ? null
        : distanceKilometers(origin, destination);
    return Surface(
      padding: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              Chip(
                label: Text(request.urgency.label),
                backgroundColor: request.urgency == RequestUrgency.emergency
                    ? brandTint
                    : brandWash,
              ),
              Chip(
                label: Text(switch (status) {
                  RequestStatus.closed => 'Closed',
                  RequestStatus.fulfilled => 'Fulfilled',
                  _ when expired => 'Expired',
                  _ when request.confirmedUnits > 0 => 'Donation confirmed',
                  _
                      when status == RequestStatus.accepted ||
                          (own && activeOffers.isNotEmpty) =>
                    'Donor offered',
                  _ => 'Open',
                }),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${bloodGroups[request.bloodGroup] ?? request.bloodGroup} · ${request.component.label} · ${request.units} unit${request.units == 1 ? '' : 's'}',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          Text(
            '${request.confirmedUnits} of ${request.units} units confirmed · ${request.remaining} remaining',
          ),
          if (own && activeOffers.isNotEmpty)
            Text(
              '${activeOffers.length} active donor offer${activeOffers.length == 1 ? '' : 's'}',
            ),
          if (own && request.expiresWithinDay(now))
            const Notice(
              'Deadline within 24 hours. Extend it if you still need blood.',
            ),
          Text('${request.hospital} · ${request.city}'),
          if (distance != null)
            Text(
              '${approximate ? '≈ ' : ''}${distance.toStringAsFixed(1)} km${request.hospitalPoint == null ? ' to city centre' : ''}',
              style: const TextStyle(
                color: brandRed,
                fontWeight: FontWeight.w600,
              ),
            )
          else
            const Text(
              'Distance unavailable',
              style: TextStyle(color: brandMuted),
            ),
          if (own)
            const Text('Requested by you')
          else if (request.requesterName case final name?)
            Text('Requested by ${name.isEmpty ? 'a BloodBridge member' : name}')
          else
            FutureBuilder<String?>(
              future: _requesterNames.putIfAbsent(
                request.author,
                () => widget.store.publicRequesterName(request.author),
              ),
              builder: (context, snapshot) => Text(
                'Requested by ${snapshot.data ?? 'a BloodBridge member'}',
              ),
            ),
          Text(
            'Needed by ${localizations.formatMediumDate(pakistanRequestDate(request.neededBy))} (Pakistan time)',
            style: const TextStyle(color: brandMuted),
          ),
          if (request.createdAt case final createdAt?)
            Text(
              'Posted ${localizations.formatMediumDate(createdAt)}',
              style: const TextStyle(color: brandMuted),
            ),
          ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                RequestLocationActions(
                  request: request,
                  locationService: widget.locationService,
                  current: _currentLocation,
                  saved: profile.point,
                ),
                if (!shared &&
                    !expired &&
                    (status == RequestStatus.open ||
                        status == RequestStatus.accepted) &&
                    request.contact.isNotEmpty)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.call_outlined),
                    label: const Text('Call contact'),
                    onPressed: () async {
                      if (await launchUrl(
                            Uri(scheme: 'tel', path: request.contact),
                          ) ||
                          !mounted) {
                        return;
                      }
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(request.contact)));
                    },
                  ),
                if (request.donor.isEmpty && request.isActiveAt(now))
                  OutlinedButton.icon(
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Share via WhatsApp'),
                    onPressed: () => _share(request),
                  ),
                if (own &&
                    request.isOpen &&
                    _pickerDate(request.neededBy)
                            .difference(_pickerDate(now))
                            .inDays <
                        30)
                  OutlinedButton(
                    onPressed: busy ? null : () => _extend(request),
                    child: const Text('Extend deadline'),
                  ),
                if (own && request.isOpen)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => _update(
                            request,
                            () => widget.store.setStatus(
                              request,
                              RequestStatus.closed,
                            ),
                          ),
                    child: const Text('Close request'),
                  ),
                if (canOffer)
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () => _update(
                            request,
                            () => _donations.offer(
                              request,
                              profile.showName ? profile.name : '',
                            ),
                            success: request.donor.isEmpty
                                ? 'Offer sent.'
                                : 'Request accepted.',
                          ),
                    child: Text(
                      request.donor.isEmpty ? 'I can donate' : 'Accept request',
                    ),
                  ),
                if (own || ownOffer)
                  FilledButton.tonal(
                    onPressed: () => _openActivity(request: request),
                    child: Text(own ? 'Manage offers' : 'View my offer'),
                  ),
                if (!own)
                  IconButton(
                    tooltip: 'Report request',
                    icon: const Icon(Icons.flag_outlined),
                    onPressed: () => reportDonation(
                      context,
                      _donations,
                      requestId: request.reference.id,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const ScreenHeading(
        'Blood requests',
        'Browse open requests, or check what you have sent and received.',
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          FilledButton.icon(
            onPressed: _newRequest,
            icon: const Icon(Icons.add),
            label: const Text('New request'),
          ),
          OutlinedButton.icon(
            onPressed: _locating ? null : _locate,
            icon: const Icon(Icons.my_location),
            label: Text(_locating ? 'Finding location…' : 'Use my location'),
          ),
          if (widget.profile.role == Participation.donor) ...[
            OutlinedButton(
              onPressed: () => _openActivity(),
              child: const Text('My offers'),
            ),
            OutlinedButton(
              onPressed: () => _openActivity(history: true),
              child: const Text('Donation history'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DonorPreferencesPage(
                    store: widget.store,
                    profile: widget.profile,
                  ),
                ),
              ),
              icon: const Icon(Icons.notifications_outlined),
              label: const Text('Availability & alerts'),
            ),
          ],
        ],
      ),
      if (_locationError case final message?) ...[
        const SizedBox(height: 10),
        Notice(message, error: true),
      ],
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final (view, name) in [
            (RequestView.sent, 'Sent'),
            (RequestView.received, 'Received'),
          ])
            ChoiceChip(
              label: Text(name),
              selected: _view == view,
              onSelected: (selected) =>
                  _select(selected ? view : RequestView.board),
            ),
          if (_view != RequestView.board)
            PopupMenuButton<int>(
              tooltip: 'Filter by priority',
              onSelected: (value) => setState(() {
                _urgency = value < 0 ? null : RequestUrgency.values[value];
              }),
              itemBuilder: (_) => [
                CheckedPopupMenuItem<int>(
                  value: -1,
                  checked: _urgency == null,
                  child: const Text('All priorities'),
                ),
                for (final priority in RequestUrgency.values)
                  CheckedPopupMenuItem(
                    value: priority.index,
                    checked: _urgency == priority,
                    child: Text(priority.label),
                  ),
              ],
              child: Chip(
                avatar: const Icon(Icons.tune, size: 18),
                label: Text(_urgency?.label ?? 'Filter'),
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (_shared case final stream?) ...[
        StreamBuilder<BloodRequest?>(
          stream: stream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Notice(
                'This shared request is unavailable.',
                error: true,
              );
            }
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LinearProgressIndicator();
            }
            final request = snapshot.data;
            if (request == null || !request.isActiveAt(DateTime.now())) {
              return const Notice(
                'This shared request has expired or is no longer active.',
              );
            }
            return StreamBuilder<List<DonationOffer>>(
              stream: _offersOut,
              builder: (context, offers) => FutureBuilder<PakistanPlaces?>(
                future: _places,
                builder: (context, places) => _card(
                  request,
                  places.data,
                  offers.data ?? const [],
                  shared: true,
                ),
              ),
            );
          },
        ),
        TextButton(
          onPressed: () => _select(RequestView.board),
          child: const Text('Back to open requests'),
        ),
      ],
      if (_shared == null) ...[
        if (_view == RequestView.sent &&
            widget.profile.kind == AccountKind.hospital) ...[
          Text(
            'Hospital dashboard',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
        ],
        StreamBuilder<List<BloodRequest>>(
          key: ValueKey(_view),
          stream: _requests,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Surface(
                child: Column(
                  children: [
                    Notice(accountMessage(snapshot.error!), error: true),
                    TextButton(
                      onPressed: () => _select(_view),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              );
            }
            if (!snapshot.hasData) {
              return const LinearProgressIndicator(
                semanticsLabel: 'Loading requests',
              );
            }
            final requests = snapshot.data!;
            final items = requests
                .where(
                  (request) =>
                      (_urgency == null || request.urgency == _urgency) &&
                      (_view != RequestView.board ||
                          request.neededBy.isAfter(DateTime.now())),
                )
                .toList();
            if (items.isEmpty &&
                (_view != RequestView.sent || requests.isEmpty)) {
              return const Surface(child: Text('No requests to show.'));
            }
            return StreamBuilder<List<DonationOffer>>(
              stream: _view == RequestView.sent ? _offersIn : _offersOut,
              builder: (context, offers) => FutureBuilder<PakistanPlaces?>(
                future: _places,
                builder: (context, places) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_view == RequestView.sent &&
                        widget.profile.kind == AccountKind.hospital)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Surface(
                          child: Text(
                            '${requests.where((request) => request.isActiveAt(DateTime.now())).length} active · '
                            '${requests.where((request) => request.status == RequestStatus.fulfilled).length} fulfilled',
                          ),
                        ),
                      ),
                    if (items.isEmpty)
                      const Surface(
                        child: Text('No requests match this priority.'),
                      ),
                    for (final request in items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _card(
                          request,
                          places.data,
                          offers.data ?? const [],
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    ],
  );
}

class RequestDeadlineReminder extends StatefulWidget {
  const RequestDeadlineReminder({
    super.key,
    required this.store,
    required this.openRequests,
  });

  final BloodRequestStore store;
  final VoidCallback openRequests;

  @override
  State<RequestDeadlineReminder> createState() =>
      _RequestDeadlineReminderState();
}

class _RequestDeadlineReminderState extends State<RequestDeadlineReminder> {
  final Map<String, DateTime> _announced = {};
  StreamSubscription<List<BloodRequest>>? _subscription;
  List<BloodRequest> _requests = const [];
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _subscription = widget.store
        .watch(RequestView.sent)
        .listen(
          (requests) {
            _requests = requests;
            _remind();
          },
          onError: (Object _) {
            // The Sent view shows the error and retry action.
          },
        );
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => _remind());
  }

  void _remind() {
    if (!mounted) return;
    final now = DateTime.now();
    final due = _requests
        .where(
          (request) =>
              request.expiresWithinDay(now) &&
              _announced[request.reference.id] != request.neededBy,
        )
        .toList();
    if (due.isEmpty) return;
    for (final request in due) {
      _announced[request.reference.id] = request.neededBy;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          due.length == 1
              ? '${due.first.bloodGroup} request for ${due.first.hospital} expires within 24 hours.'
              : '${due.length} blood requests expire within 24 hours.',
        ),
        action: SnackBarAction(
          label: 'Sent requests',
          onPressed: widget.openRequests,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _RequestForm extends StatefulWidget {
  const _RequestForm({required this.store, required this.profile, this.donor});
  final BloodRequestStore store;
  final MemberProfile profile;
  final Facility? donor;

  @override
  State<_RequestForm> createState() => _RequestFormState();
}

class _RequestFormState extends State<_RequestForm> {
  final _form = GlobalKey<FormState>();
  final _units = TextEditingController(text: '1');
  final _hospital = TextEditingController();
  final _contact = TextEditingController();
  late final _city = TextEditingController(text: widget.profile.city);
  late final _requesterName = widget.profile.isPerson
      ? widget.profile.name
      : widget.profile.organizationName;
  late bool _shareName = !widget.profile.isPerson || widget.profile.showName;
  GeoPoint? _hospitalPoint;
  bool _findingHospital = false;
  RequestUrgency _urgency = RequestUrgency.normal;
  BloodComponent _component = BloodComponent.blood;
  String? _group;
  DateTime? _date;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [_units, _hospital, _contact, _city]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = _pickerDate(DateTime.now());
    final lastDay = DateTime(today.year, today.month, today.day + 30);
    final selected = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: lastDay,
      initialDate: _date ?? today,
    );
    if (mounted && selected != null) setState(() => _date = selected);
  }

  Future<void> _pickHospital() async {
    if (_findingHospital) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _findingHospital = true);
    var pin = _hospitalPoint;
    if (pin == null && _city.text.trim().isNotEmpty) {
      try {
        final places = await PakistanPlaces.shared;
        pin = places.locateAddress(_hospital.text, _city.text)?.point;
      } on Exception {
        // A map pin can still be placed without a suggested location.
      }
    }
    if (!mounted) return;
    var confirmed = _hospitalPoint;
    final result = await showDialog<GeoPoint>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Pin the hospital or clinic'),
          content: SizedBox(
            width: 560,
            height: MediaQuery.sizeOf(context).height < 700 ? 200 : 300,
            child: LocationPinMap(
              selected: pin,
              onSelect: (point) => setDialogState(() {
                pin = point;
                confirmed = point;
              }),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: confirmed == null
                  ? null
                  : () => Navigator.pop(context, confirmed),
              child: const Text('Confirm hospital pin'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _findingHospital = false;
      if (result != null) _hospitalPoint = result;
    });
  }

  Future<void> _submit() async {
    if (_busy || _findingHospital || !_form.currentState!.validate()) return;
    final date = _date;
    if (date == null) {
      setState(() => _error = 'Select the date the donation is needed.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.submit(
        BloodRequestDraft(
          urgency: _urgency,
          component: _component,
          bloodGroup: _group!,
          units: int.parse(_units.text.trim()),
          hospital: _hospital.text.trim(),
          city: _city.text.trim(),
          neededBy: pakistanRequestDeadline(date),
          contact: _contact.text.trim().replaceAll(RegExp(r'[^0-9+]'), ''),
          requesterName: _shareName ? _requesterName : '',
          hospitalPoint: _hospitalPoint,
        ),
        donor: widget.donor?.id ?? '',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = accountMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _text(TextEditingController controller, String label, int max) =>
      TextFormField(
        controller: controller,
        enabled: !_busy,
        maxLength: max,
        onChanged: (_) {
          if (_hospitalPoint != null) setState(() => _hospitalPoint = null);
        },
        decoration: InputDecoration(labelText: label, counterText: ''),
        validator: (value) =>
            (value?.trim().length ?? 0) < 2 ? 'Enter $label.' : null,
      );

  @override
  Widget build(BuildContext context) {
    final donor = widget.donor;
    return Scaffold(
      appBar: AppBar(title: const Text('New request')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Surface(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        donor == null
                            ? 'Post to the request board'
                            : 'Send to ${donor.name}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        donor == null
                            ? 'Signed-in members can see this request. Use an official hospital number if you add a contact.'
                            : 'Only you and this donor can see the request. A contact number is shared with this donor.',
                      ),
                      if (_requesterName.isNotEmpty)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Show requester name'),
                          subtitle: Text(
                            _shareName
                                ? _requesterName
                                : 'Shown as a BloodBridge member',
                          ),
                          value: _shareName,
                          onChanged: _busy
                              ? null
                              : (value) => setState(() => _shareName = value),
                        ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<RequestUrgency>(
                        initialValue: _urgency,
                        decoration: const InputDecoration(
                          labelText: 'Priority',
                        ),
                        items: [
                          for (final value in RequestUrgency.values)
                            DropdownMenuItem(
                              value: value,
                              child: Text(value.label),
                            ),
                        ],
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _urgency = value!),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<BloodComponent>(
                        initialValue: _component,
                        decoration: const InputDecoration(
                          labelText: 'Component',
                        ),
                        items: [
                          for (final value in BloodComponent.values)
                            DropdownMenuItem(
                              value: value,
                              child: Text(value.label),
                            ),
                        ],
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _component = value!),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        decoration: const InputDecoration(
                          labelText: 'Blood group',
                        ),
                        items: [
                          for (final group in bloodGroups.entries)
                            if (group.key != 'unknown')
                              DropdownMenuItem(
                                value: group.key,
                                child: Text(group.value),
                              ),
                        ],
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _group = value),
                        validator: (value) =>
                            value == null ? 'Choose a blood group.' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _units,
                        enabled: !_busy,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Units needed',
                        ),
                        validator: (value) {
                          final units = int.tryParse(value?.trim() ?? '');
                          return units == null || units < 1 || units > 100
                              ? 'Enter 1 to 100 units.'
                              : null;
                        },
                      ),
                      const SizedBox(height: 12),
                      _text(_hospital, 'Hospital or clinic', 120),
                      const SizedBox(height: 12),
                      _text(_city, 'City', 80),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _busy || _findingHospital
                            ? null
                            : _pickHospital,
                        icon: Icon(
                          _hospitalPoint == null
                              ? Icons.place_outlined
                              : Icons.check,
                        ),
                        label: Text(
                          _findingHospital
                              ? 'Opening map…'
                              : _hospitalPoint == null
                              ? 'Pin hospital on map'
                              : 'Hospital pinned · Change',
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickDate,
                        icon: const Icon(Icons.event_outlined),
                        label: Text(
                          _date == null
                              ? 'Select needed-by date'
                              : 'Needed by ${MaterialLocalizations.of(context).formatMediumDate(_date!)}',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _contact,
                        enabled: !_busy,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: donor == null
                              ? 'Hospital phone (optional)'
                              : 'Callback number (optional)',
                        ),
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          return text.isEmpty ||
                                  RegExp(r'^[+]?[0-9]{10,15}$').hasMatch(
                                    text.replaceAll(RegExp(r'[ ()-]'), ''),
                                  )
                              ? null
                              : 'Enter a valid phone number.';
                        },
                      ),
                      if (_error case final error?) ...[
                        const SizedBox(height: 10),
                        Notice(error, error: true),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy || _findingHospital ? null : _submit,
                        child: Text(
                          _busy
                              ? 'Saving…'
                              : donor == null
                              ? 'Post request'
                              : 'Send request',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
