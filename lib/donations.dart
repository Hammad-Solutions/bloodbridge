import 'package:cloud_firestore/cloud_firestore.dart' as fs;

import 'blood_requests.dart';

enum OfferStatus { offered, accepted, declined, withdrawn, confirmed }

class DonationOffer {
  DonationOffer.from(fs.DocumentSnapshot<Map<String, dynamic>> doc)
    : id = doc.id,
      fields = doc.data()!;

  final String id;
  final Map<String, dynamic> fields;

  String get requestId => fields['requestId'] as String;
  String get author => fields['author'] as String;
  String get donor => fields['donor'] as String;
  String get donorName => fields['donorName'] as String;
  String get requesterName => fields['requesterName'] as String;
  String get hospital => fields['hospital'] as String;
  String get bloodGroup => fields['bloodGroup'] as String;
  String get component => fields['component'] as String;
  OfferStatus get status =>
      OfferStatus.values.byName(fields['status'] as String);
  int get units => fields['units'] as int? ?? 0;
  DateTime? get confirmedAt =>
      (fields['confirmedAt'] as fs.Timestamp?)?.toDate();
  bool hasUnread(String uid) {
    final latest = fields['lastMessageId'];
    final read =
        fields[uid == author ? 'authorReadMessage' : 'donorReadMessage'];
    return latest != null &&
        fields['lastMessageSender'] != uid &&
        latest != read;
  }

  DateTime? get createdAt => (fields['createdAt'] as fs.Timestamp?)?.toDate();
}

class DonationMessage {
  DonationMessage.from(fs.QueryDocumentSnapshot<Map<String, dynamic>> doc)
    : id = doc.id,
      sender = doc.data()['sender'] as String,
      text = doc.data()['text'] as String,
      sentAt = (doc.data()['sentAt'] as fs.Timestamp?)?.toDate();

  final String id, sender, text;
  final DateTime? sentAt;
}

class DonationStore {
  const DonationStore(this.database, this.uid);

  final fs.FirebaseFirestore database;
  final String uid;

  fs.CollectionReference<Map<String, dynamic>> get _offers =>
      database.collection('donationOffers');
  fs.DocumentReference<Map<String, dynamic>> _offer(String id) =>
      _offers.doc(id);

  Stream<DonationOffer> watchOffer(String id) =>
      _offer(id).snapshots().where((doc) => doc.exists).map(DonationOffer.from);

  Stream<BloodRequest> watchRequest(String id) => database
      .collection('bloodRequests')
      .doc(id)
      .snapshots()
      .where((doc) => doc.exists)
      .map(BloodRequest.from);

  Future<BloodRequest?> readRequest(String id) async {
    final doc = await database.collection('bloodRequests').doc(id).get();
    return doc.exists ? BloodRequest.from(doc) : null;
  }

  Stream<List<DonationOffer>> watch({
    String? requestId,
    String? donorId,
    bool outgoing = true,
    bool history = false,
  }) {
    fs.Query<Map<String, dynamic>> query = _offers.where(
      outgoing ? 'donor' : 'author',
      isEqualTo: uid,
    );
    if (donorId != null) query = query.where('donor', isEqualTo: donorId);
    if (requestId != null) {
      query = query.where('requestId', isEqualTo: requestId);
    }
    if (history) {
      query = query.where('status', isEqualTo: OfferStatus.confirmed.name);
    }
    return query.limit(100).snapshots().map((snapshot) {
      final offers = snapshot.docs.map(DonationOffer.from).toList();
      offers.sort(
        (a, b) => (b.confirmedAt ?? b.createdAt ?? DateTime(0)).compareTo(
          a.confirmedAt ?? a.createdAt ?? DateTime(0),
        ),
      );
      return offers;
    });
  }

  Future<void> offer(BloodRequest request, String name) async {
    final direct = request.donor.isNotEmpty;
    final batch = database.batch();
    if (direct && request.status == RequestStatus.open) {
      batch.update(request.reference, {'status': RequestStatus.accepted.name});
    }
    batch.set(_offers.doc('${request.reference.id}_$uid'), {
      'requestId': request.reference.id,
      'author': request.author,
      'donor': uid,
      'donorName': name,
      'requesterName': request.requesterName ?? '',
      'hospital': request.hospital,
      'bloodGroup': request.bloodGroup,
      'component': request.component.name,
      'status': (direct ? OfferStatus.accepted : OfferStatus.offered).name,
      'createdAt': fs.FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> setStatus(DonationOffer offer, OfferStatus status) =>
      _offer(offer.id).update({'status': status.name});

  Future<void> confirm(
    DonationOffer offer,
    int units,
  ) => database.runTransaction((transaction) async {
    final request = database.collection('bloodRequests').doc(offer.requestId);
    final ref = _offer(offer.id);
    final data = (await transaction.get(request)).data();
    final currentOffer = (await transaction.get(ref)).data();
    if (data == null || currentOffer?['status'] != OfferStatus.accepted.name) {
      throw StateError('This donation is no longer available to confirm.');
    }
    final needed = data['units'] as int;
    final confirmed = data['confirmedUnits'] as int? ?? 0;
    if (units < 1 || units > needed - confirmed) {
      throw StateError('The confirmed units exceed the remaining amount.');
    }
    transaction.update(ref, {
      'status': OfferStatus.confirmed.name,
      'units': units,
      'confirmedAt': fs.FieldValue.serverTimestamp(),
    });
    transaction.update(request, {
      'status': units + confirmed == needed
          ? RequestStatus.fulfilled.name
          : data['status'],
      'confirmedUnits': units + confirmed,
      'lastConfirmation': offer.id,
    });
  });

  fs.CollectionReference<Map<String, dynamic>> _messages(String offerId) =>
      _offer(offerId).collection('messages');

  Stream<List<DonationMessage>> messages(String offerId) =>
      _messages(offerId)
          .orderBy('sentAt', descending: true)
          .limit(50)
          .snapshots()
          .map((snapshot) => snapshot.docs.map(DonationMessage.from).toList());

  Future<void> send(String offerId, String text) {
    final batch = database.batch();
    final message = _messages(offerId).doc();
    batch.set(message, {
      'sender': uid,
      'text': text.trim(),
      'sentAt': fs.FieldValue.serverTimestamp(),
    });
    batch.update(_offer(offerId), {
      'lastMessageId': message.id,
      'lastMessageSender': uid,
    });
    return batch.commit();
  }

  Future<void> markRead(DonationOffer offer, String messageId) =>
      _offer(offer.id).update({
        uid == offer.author ? 'authorReadMessage' : 'donorReadMessage':
            messageId,
      });

  fs.DocumentReference<Map<String, dynamic>> _block(String peer) => database
      .collection('memberBlocks')
      .doc(uid)
      .collection('members')
      .doc(peer);

  Stream<bool> blocked(String peer) =>
      _block(peer).snapshots().map((doc) => doc.exists);

  Future<void> setBlocked(String peer, bool blocked) => blocked
      ? _block(peer).set({'createdAt': fs.FieldValue.serverTimestamp()})
      : _block(peer).delete();

  Future<void> report({
    required String requestId,
    String offerId = '',
    required String reason,
  }) => database.collection('safetyReports').add({
    'reporter': uid,
    'requestId': requestId,
    'offerId': offerId,
    'reason': reason,
    'createdAt': fs.FieldValue.serverTimestamp(),
  });
}
