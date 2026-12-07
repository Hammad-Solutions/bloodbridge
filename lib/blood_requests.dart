import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;

import 'directory.dart';
import 'map_directions.dart';

enum RequestUrgency {
  emergency('Emergency'),
  normal('Normal');

  const RequestUrgency(this.label);
  final String label;
}

enum BloodComponent {
  blood('Blood'),
  platelets('Platelets');

  const BloodComponent(this.label);
  final String label;
}

enum RequestStatus { open, accepted, closed, fulfilled }

enum RequestView { board, sent, received }

DateTime pakistanRequestDate(DateTime instant) =>
    instant.toUtc().add(const Duration(hours: 5));

DateTime pakistanRequestDeadline(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day, 18, 59, 59);

class BloodRequestDraft {
  const BloodRequestDraft({
    required this.urgency,
    required this.component,
    required this.bloodGroup,
    required this.units,
    required this.hospital,
    required this.city,
    required this.neededBy,
    required this.contact,
    required this.requesterName,
    this.hospitalPoint,
  });

  final RequestUrgency urgency;
  final BloodComponent component;
  final String bloodGroup, hospital, city, contact;
  final int units;
  final DateTime neededBy;
  final String requesterName;
  final GeoPoint? hospitalPoint;
}

class BloodRequest {
  BloodRequest.from(fs.DocumentSnapshot<Map<String, dynamic>> doc)
    : reference = doc.reference,
      fields = doc.data()!;

  final fs.DocumentReference<Map<String, dynamic>> reference;
  final Map<String, dynamic> fields;
  RequestUrgency get urgency =>
      RequestUrgency.values.byName(fields['urgency'] as String);
  BloodComponent get component =>
      BloodComponent.values.byName(fields['component'] as String);
  RequestStatus get status =>
      RequestStatus.values.byName(fields['status'] as String);
  DateTime get neededBy => (fields['neededBy'] as fs.Timestamp).toDate();
  DateTime? get createdAt => (fields['createdAt'] as fs.Timestamp?)?.toDate();
  String? get requesterName => fields['requesterName'] as String?;
  GeoPoint? get hospitalPoint {
    final stored = fields['hospitalPoint'];
    return stored is fs.GeoPoint
        ? GeoPoint(stored.latitude, stored.longitude)
        : null;
  }

  String get bloodGroup => fields['bloodGroup'] as String;
  String get hospital => fields['hospital'] as String;
  MapDestination get destination =>
      MapDestination(point: hospitalPoint, label: '$hospital, $city, Pakistan');
  String get city => fields['city'] as String;
  String get contact => fields['contact'] as String;
  String get author => fields['author'] as String;
  String get donor => fields['donor'] as String;
  int get units => fields['units'] as int;
  int get confirmedUnits => fields['confirmedUnits'] as int? ?? 0;
  int get remaining => units - confirmedUnits;
  bool get isOpen =>
      status == RequestStatus.open || status == RequestStatus.accepted;
  bool isActiveAt(DateTime now) => isOpen && neededBy.isAfter(now);
  bool expiresWithinDay(DateTime now) =>
      isActiveAt(now) && neededBy.difference(now) <= const Duration(days: 1);
}

class BloodRequestStore {
  const BloodRequestStore(this.database, this.uid);
  final fs.FirebaseFirestore database;
  final String uid;

  fs.CollectionReference<Map<String, dynamic>> get _requests =>
      database.collection('bloodRequests');

  Stream<List<BloodRequest>> watch(RequestView view) {
    if (view == RequestView.board) return _watchBoard();
    final query = _requests.where(
      view == RequestView.sent ? 'author' : 'donor',
      isEqualTo: uid,
    );
    return query
        .limit(100)
        .snapshots()
        .map((snapshot) => _sort(snapshot.docs.map(BloodRequest.from)));
  }

  List<BloodRequest> _sort(Iterable<BloodRequest> requests) =>
      requests.toList()..sort((a, b) {
        final priority = a.urgency.index.compareTo(b.urgency.index);
        return priority == 0 ? a.neededBy.compareTo(b.neededBy) : priority;
      });

  Stream<List<BloodRequest>> watchAlertCandidates(
    String group,
    List<RequestUrgency> priorities,
  ) => _watchBoard(group: group, priorities: priorities);

  Stream<List<BloodRequest>> _watchBoard({
    String? group,
    List<RequestUrgency> priorities = const [],
  }) => Stream.multi((output) {
    StreamSubscription<fs.QuerySnapshot<Map<String, dynamic>>>? subscription;
    Timer? expiry;

    void subscribe() {
      final cutoff = DateTime.now();
      var query = _requests
          .where('donor', isEqualTo: '')
          .where('status', isEqualTo: 'open');
      if (group != null) {
        query = query
            .where('bloodGroup', isEqualTo: group)
            .where(
              'urgency',
              whereIn: priorities.map((priority) => priority.name).toList(),
            );
      }
      subscription = query
          .where('neededBy', isGreaterThan: fs.Timestamp.fromDate(cutoff))
          .orderBy('neededBy')
          .limit(100)
          .snapshots()
          .listen((snapshot) {
            expiry?.cancel();
            final requests = snapshot.docs.map(BloodRequest.from).toList();
            final now = DateTime.now();
            output.add(
              _sort(requests.where((request) => request.isActiveAt(now))),
            );
            if (requests.isEmpty) return;
            expiry = Timer(requests.first.neededBy.difference(now), () {
              unawaited(subscription?.cancel());
              subscribe();
            });
          }, onError: output.addError);
    }

    output.onCancel = () {
      expiry?.cancel();
      return subscription?.cancel();
    };
    subscribe();
  });

  Future<void> submit(BloodRequestDraft draft, {String donor = ''}) async {
    await _requests.add({
      'author': uid,
      'donor': donor,
      'status': RequestStatus.open.name,
      'urgency': draft.urgency.name,
      'component': draft.component.name,
      'bloodGroup': draft.bloodGroup,
      'units': draft.units,
      'hospital': draft.hospital,
      'city': draft.city,
      'neededBy': fs.Timestamp.fromDate(draft.neededBy),
      'contact': draft.contact,
      'requesterName': draft.requesterName,
      if (draft.hospitalPoint case final point?)
        'hospitalPoint': fs.GeoPoint(point.latitude, point.longitude),
      'createdAt': fs.FieldValue.serverTimestamp(),
    });
  }

  Future<String?> publicRequesterName(String author) async {
    try {
      final listing = await database
          .collection('publicDirectory')
          .doc(author)
          .get();
      return listing.data()?['name'] as String?;
    } on fs.FirebaseException {
      return null;
    }
  }

  Future<void> setStatus(BloodRequest request, RequestStatus status) =>
      request.reference.update({'status': status.name});

  Stream<BloodRequest?> watchShared(String id) =>
      _requests.doc(id).snapshots().map((doc) {
        if (!doc.exists) return null;
        final request = BloodRequest.from(doc);
        return request.donor.isEmpty ? request : null;
      });

  Future<void> extendDeadline(BloodRequest request, DateTime deadline) =>
      database.runTransaction((transaction) async {
        final doc = await transaction.get(request.reference);
        if (!doc.exists) {
          throw StateError('This request is no longer available.');
        }
        final current = BloodRequest.from(doc);
        if (current.author != uid ||
            !current.isOpen ||
            !deadline.isAfter(current.neededBy) ||
            !deadline.isAfter(DateTime.now())) {
          throw StateError('Choose a later deadline for an open request.');
        }
        transaction.update(request.reference, {
          'neededBy': fs.Timestamp.fromDate(deadline),
        });
      });

  Future<void> deleteAuthored() async {
    final query = _requests.where('author', isEqualTo: uid).limit(100);
    while (true) {
      final page = await query.get(
        const fs.GetOptions(source: fs.Source.server),
      );
      if (page.docs.isEmpty) return;
      final batch = database.batch();
      for (final doc in page.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      if (page.docs.length < 100) return;
    }
  }
}
