import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../account_api.dart';
import '../blood_requests.dart';
import '../directory.dart';
import '../donations.dart';
import '../location_service.dart';
import '../member_store.dart';
import '../ui.dart';
import 'request_location.dart';

Future<void> reportDonation(
  BuildContext context,
  DonationStore store, {
  required String requestId,
  String offerId = '',
}) async {
  final reason = await showDialog<String>(
    context: context,
    builder: (dialog) => SimpleDialog(
      title: const Text('Why are you reporting this?'),
      children: [
        for (final reason in [
          'Spam',
          'Harassment',
          'Misleading information',
          'Other',
        ])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, reason),
            child: Text(reason),
          ),
      ],
    ),
  );
  if (reason == null || !context.mounted) return;
  await performDonationAction(
    context,
    () => store.report(requestId: requestId, offerId: offerId, reason: reason),
    success: 'Report submitted.',
  );
}

Future<void> performDonationAction(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  try {
    await action();
    if (success != null && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(success)));
    }
  } catch (error) {
    if (!context.mounted) return;
    final message = error is StateError ? error.message : accountMessage(error);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class MessagesPage extends StatefulWidget {
  const MessagesPage({
    super.key,
    required this.store,
    required this.locationService,
    this.savedLocation,
  });

  final DonationStore store;
  final LocationService locationService;
  final GeoPoint? savedLocation;

  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  late final _sent = widget.store.watch();
  late final _received = widget.store.watch(outgoing: false);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Messages')),
    body: StreamBuilder<List<DonationOffer>>(
      stream: _sent,
      builder: (context, sent) => StreamBuilder<List<DonationOffer>>(
        stream: _received,
        builder: (context, received) {
          final error = sent.error ?? received.error;
          if (error != null) return Center(child: Text(accountMessage(error)));
          if (!sent.hasData || !received.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final threads =
              [...sent.data!, ...received.data!]
                  .where(
                    (offer) =>
                        offer.status == OfferStatus.accepted ||
                        offer.status == OfferStatus.confirmed,
                  )
                  .toList()
                ..sort((a, b) {
                  final unread = (b.hasUnread(widget.store.uid) ? 1 : 0)
                      .compareTo(a.hasUnread(widget.store.uid) ? 1 : 0);
                  return unread != 0
                      ? unread
                      : (b.createdAt ?? DateTime(0)).compareTo(
                          a.createdAt ?? DateTime(0),
                        );
                });
          if (threads.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Conversations appear here after a donation offer is accepted.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: threads.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final offer = threads[index];
              final isRequester = offer.author == widget.store.uid;
              final name = isRequester ? offer.donorName : offer.requesterName;
              final peer = name.isNotEmpty
                  ? name
                  : isRequester
                  ? 'BloodBridge donor'
                  : 'BloodBridge requester';
              final unread = offer.hasUnread(widget.store.uid);
              return Surface(
                padding: 0,
                child: ListTile(
                  leading: Icon(
                    unread
                        ? Icons.mark_chat_unread_outlined
                        : Icons.chat_bubble_outline,
                  ),
                  title: Text(peer),
                  subtitle: Text(
                    '${offer.hospital} · ${offer.bloodGroup}${unread ? ' · New message' : ''}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _ChatPage(
                        store: widget.store,
                        offer: offer,
                        locationService: widget.locationService,
                        savedLocation: widget.savedLocation,
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}

class DonationActivityPage extends StatefulWidget {
  const DonationActivityPage({
    super.key,
    required this.store,
    required this.profile,
    required this.locationService,
    this.currentLocation,
    this.request,
    this.history = false,
    this.donorId,
  });

  final DonationStore store;
  final MemberProfile profile;
  final LocationService locationService;
  final GeoPoint? currentLocation;
  final BloodRequest? request;
  final bool history;
  final String? donorId;

  @override
  State<DonationActivityPage> createState() => _DonationActivityPageState();
}

class _DonationActivityPageState extends State<DonationActivityPage> {
  late final request = widget.request;
  late final ownRequest = request?.author == widget.store.uid;
  late final _offers = widget.store.watch(
    requestId: request?.reference.id,
    outgoing: !ownRequest && widget.donorId == null,
    history: widget.history,
    donorId: widget.donorId,
  );
  final _busy = <String>{};
  final _locations = <String, Future<BloodRequest?>>{};
  late BloodRequest? _current = request;
  StreamSubscription<BloodRequest>? _updates;

  Widget _location(BloodRequest data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('${data.hospital} · ${data.city}'),
      const SizedBox(height: 6),
      RequestLocationActions(
        request: data,
        locationService: widget.locationService,
        current: widget.currentLocation,
        saved: widget.profile.point,
      ),
    ],
  );

  @override
  void initState() {
    super.initState();
    if (ownRequest && request != null) {
      _updates = widget.store.watchRequest(request!.reference.id).listen((
        latest,
      ) {
        if (mounted) setState(() => _current = latest);
      }, onError: (Object _) {});
    }
  }

  @override
  void dispose() {
    _updates?.cancel();
    super.dispose();
  }

  Future<void> _action(DonationOffer offer, Future<void> Function() run) async {
    if (_busy.contains(offer.id)) return;
    setState(() => _busy.add(offer.id));
    try {
      await performDonationAction(context, run);
    } finally {
      if (mounted) setState(() => _busy.remove(offer.id));
    }
  }

  Future<void> _confirm(DonationOffer offer) async {
    final confirmed = await showDialog<int>(
      context: context,
      builder: (context) => _ConfirmUnits(maximum: _current!.remaining),
    );
    if (mounted && confirmed != null) {
      await _action(offer, () => widget.store.confirm(offer, confirmed));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.history
            ? 'Donation history'
            : widget.donorId != null
            ? 'Donor chats'
            : ownRequest
            ? 'Donor offers'
            : 'My offers',
      ),
    ),
    body: StreamBuilder<List<DonationOffer>>(
      stream: _offers,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(accountMessage(snapshot.error!)));
        }
        final data = snapshot.data;
        final offers = widget.donorId == null
            ? data
            : data
                  ?.where(
                    (offer) =>
                        offer.status == OfferStatus.accepted ||
                        offer.status == OfferStatus.confirmed,
                  )
                  .toList();
        if (offers == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (offers.isEmpty) {
          return Center(
            child: Text(
              widget.history
                  ? 'No confirmed donations yet.'
                  : widget.donorId != null
                  ? 'Chat opens after a donation offer is accepted.'
                  : 'No offers yet.',
            ),
          );
        }
        final date = MaterialLocalizations.of(context);
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: offers.length + (ownRequest ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            if (index == 0 && ownRequest) {
              final awaiting = offers
                  .where((offer) => offer.status == OfferStatus.offered)
                  .length;
              return Text(
                '${offers.length} offers · $awaiting awaiting review · ${_current!.remaining} units remaining',
              );
            }
            final offer = offers[index - (ownRequest ? 1 : 0)];
            final status = offer.status;
            final peer = ownRequest ? offer.donorName : offer.requesterName;
            final busy = _busy.contains(offer.id);
            return Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ownRequest
                        ? (peer.isEmpty ? 'BloodBridge donor' : peer)
                        : offer.hospital,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    '${bloodGroups[offer.bloodGroup]} · ${offer.component == 'blood' ? 'Blood' : 'Platelets'}',
                  ),
                  if (!ownRequest && peer.isNotEmpty)
                    Text('Requested by $peer'),
                  Text(switch (status) {
                    OfferStatus.offered => 'Awaiting review',
                    OfferStatus.accepted => 'Accepted',
                    OfferStatus.declined => 'Declined',
                    OfferStatus.withdrawn => 'Withdrawn',
                    OfferStatus.confirmed => '${offer.units} units confirmed',
                  }),
                  if (offer.confirmedAt case final confirmed?)
                    Text(date.formatMediumDate(confirmed)),
                  if (_current case final data?)
                    _location(data)
                  else if (status == OfferStatus.accepted ||
                      status == OfferStatus.confirmed)
                    FutureBuilder<BloodRequest?>(
                      future: _locations.putIfAbsent(
                        offer.requestId,
                        () => widget.store.readRequest(offer.requestId),
                      ),
                      builder: (context, snapshot) => snapshot.hasData
                          ? _location(snapshot.data!)
                          : const SizedBox.shrink(),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (ownRequest && status == OfferStatus.offered) ...[
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () => _action(
                                  offer,
                                  () => widget.store.setStatus(
                                    offer,
                                    OfferStatus.accepted,
                                  ),
                                ),
                          child: const Text('Accept offer'),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => _action(
                                  offer,
                                  () => widget.store.setStatus(
                                    offer,
                                    OfferStatus.declined,
                                  ),
                                ),
                          child: const Text('Decline'),
                        ),
                      ],
                      if (!ownRequest && status == OfferStatus.offered)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => _action(
                                  offer,
                                  () => widget.store.setStatus(
                                    offer,
                                    OfferStatus.withdrawn,
                                  ),
                                ),
                          child: const Text('Withdraw offer'),
                        ),
                      if (status == OfferStatus.accepted ||
                          status == OfferStatus.confirmed)
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => _ChatPage(
                                store: widget.store,
                                offer: offer,
                                locationService: widget.locationService,
                                currentLocation: widget.currentLocation,
                                savedLocation: widget.profile.point,
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.chat_bubble_outline),
                          label: Text(
                            offer.hasUnread(widget.store.uid)
                                ? 'Chat · New message'
                                : 'Chat',
                          ),
                        ),
                      if (ownRequest &&
                          status == OfferStatus.accepted &&
                          _current!.remaining > 0 &&
                          _current!.isOpen)
                        FilledButton(
                          onPressed: busy ? null : () => _confirm(offer),
                          child: const Text('Confirm donation'),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    ),
  );
}

class _ConfirmUnits extends StatefulWidget {
  const _ConfirmUnits({required this.maximum});
  final int maximum;

  @override
  State<_ConfirmUnits> createState() => _ConfirmUnitsState();
}

class _ConfirmUnitsState extends State<_ConfirmUnits> {
  final _form = GlobalKey<FormState>();
  final _units = TextEditingController(text: '1');

  @override
  void dispose() {
    _units.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Confirm units received'),
    content: Form(
      key: _form,
      child: TextFormField(
        controller: _units,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Units received (1–${widget.maximum})',
        ),
        validator: (value) {
          final units = int.tryParse(value?.trim() ?? '');
          return units == null || units < 1 || units > widget.maximum
              ? 'Enter the number of units received.'
              : null;
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState?.validate() == true) {
            Navigator.pop(context, int.parse(_units.text.trim()));
          }
        },
        child: const Text('Confirm donation'),
      ),
    ],
  );
}

class _ChatPage extends StatefulWidget {
  const _ChatPage({
    required this.store,
    required this.offer,
    required this.locationService,
    this.currentLocation,
    this.savedLocation,
  });
  final DonationStore store;
  final DonationOffer offer;
  final LocationService locationService;
  final GeoPoint? currentLocation, savedLocation;

  @override
  State<_ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<_ChatPage> {
  final _text = TextEditingController();
  bool _sending = false;
  late final _messages = widget.store.messages(widget.offer.id);
  late final _peer = widget.offer.author == widget.store.uid
      ? widget.offer.donor
      : widget.offer.author;
  late final _blocked = widget.store.blocked(_peer);
  StreamSubscription<BloodRequest>? _requestUpdates;
  StreamSubscription<DonationOffer>? _offerUpdates;
  BloodRequest? _request;
  late DonationOffer _offer = widget.offer;
  String? _marked;

  @override
  void initState() {
    super.initState();
    _requestUpdates = widget.store
        .watchRequest(widget.offer.requestId)
        .listen(
          (request) {
            if (mounted) setState(() => _request = request);
          },
          onError: (Object _) {
            if (mounted) setState(() => _request = null);
          },
        );
    _offerUpdates = widget.store.watchOffer(widget.offer.id).listen((offer) {
      if (mounted) setState(() => _offer = offer);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _requestUpdates?.cancel();
    _offerUpdates?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _markLatest(List<DonationMessage> messages) {
    final message = messages.first;
    if (message.sentAt == null ||
        message.sender == widget.store.uid ||
        message.id == _marked ||
        !_offer.hasUnread(widget.store.uid)) {
      return;
    }
    _marked = message.id;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      try {
        await widget.store.markRead(_offer, message.id);
      } catch (_) {
        if (_marked == message.id) _marked = null;
      }
    });
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.store.send(widget.offer.id, text);
      if (mounted && _text.text.trim() == text) _text.clear();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not send. The request may be closed or messaging blocked.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    stream: _blocked,
    builder: (context, blocking) {
      final blocked = blocking.data == true;
      final offer = _offer;
      final request = _request;
      final writable =
          request != null &&
          request.neededBy.isAfter(DateTime.now()) &&
          (request.status == RequestStatus.open ||
              request.status == RequestStatus.accepted) &&
          offer.status == OfferStatus.accepted;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Request chat'),
          actions: [
            PopupMenuButton<String>(
              tooltip: 'Chat options',
              onSelected: (value) async {
                if (value == 'report') {
                  await reportDonation(
                    context,
                    widget.store,
                    requestId: offer.requestId,
                    offerId: offer.id,
                  );
                } else {
                  await performDonationAction(
                    context,
                    () => widget.store.setBlocked(_peer, !blocked),
                  );
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'block',
                  child: Text(blocked ? 'Unblock member' : 'Block member'),
                ),
                const PopupMenuItem(
                  value: 'report',
                  child: Text('Report conversation'),
                ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              ListTile(
                title: Text(
                  request == null
                      ? offer.hospital
                      : '${offer.hospital} · ${request.city}',
                ),
                subtitle: Text(
                  [
                    bloodGroups[offer.bloodGroup] ?? offer.bloodGroup,
                    offer.component == 'blood' ? 'Blood' : 'Platelets',
                    if (request != null)
                      'Needed by ${MaterialLocalizations.of(context).formatMediumDate(request.neededBy)}',
                  ].join(' · '),
                ),
              ),
              if (request != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: RequestLocationActions(
                    request: request,
                    locationService: widget.locationService,
                    current: widget.currentLocation,
                    saved: widget.savedLocation,
                  ),
                ),
              Expanded(
                child: StreamBuilder<List<DonationMessage>>(
                  stream: _messages,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(
                        child: Text('This conversation is unavailable.'),
                      );
                    }
                    final messages = snapshot.data;
                    if (messages == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (messages.isEmpty) {
                      return const Center(
                        child: Text('Start by arranging the hospital visit.'),
                      );
                    }
                    _markLatest(messages);
                    return ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(12),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final message = messages[index];
                        final own = message.sender == widget.store.uid;
                        return Align(
                          alignment: own
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.sizeOf(context).width * .76,
                            ),
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: own
                                  ? Theme.of(context)
                                        .colorScheme
                                        .primaryContainer
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Text(message.text),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              if (blocked || !writable)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    blocked
                        ? 'You blocked this member.'
                        : offer.status == OfferStatus.confirmed
                        ? 'This donation is complete.'
                        : 'Messaging is unavailable for this request.',
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _text,
                          maxLength: 2000,
                          maxLines: 3,
                          minLines: 1,
                          decoration: const InputDecoration(
                            hintText: 'Write a message',
                            counterText: '',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Send message',
                        onPressed: _sending ? null : _send,
                        icon: const Icon(Icons.send_outlined),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
