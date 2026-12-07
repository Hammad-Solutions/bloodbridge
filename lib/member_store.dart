import 'package:cloud_firestore/cloud_firestore.dart' as fs;

import 'directory.dart';
import 'blood_requests.dart';
import 'pakistan_places.dart';

enum AccountKind {
  individual('Individual'),
  hospital('Hospital'),
  ngo('NGO');

  const AccountKind(this.label);
  final String label;
}

enum Participation {
  undecided('Choose later'),
  donor('Donor'),
  recipient('Recipient');

  const Participation(this.label);
  final String label;
}

const bloodGroups = {
  'A+': 'A+',
  'A-': 'A−',
  'B+': 'B+',
  'B-': 'B−',
  'AB+': 'AB+',
  'AB-': 'AB−',
  'O+': 'O+',
  'O-': 'O−',
  'unknown': 'Unknown',
};

class MemberProfile {
  const MemberProfile({
    required this.kind,
    required this.name,
    required this.city,
    required this.address,
    required this.bloodGroup,
    required this.role,
    required this.savedIds,
    this.point,
    this.listed = false,
    this.organizationName = '',
    this.phone = '',
    this.photo = '',
    this.showName = true,
    this.showBloodGroup = true,
    this.showPhone = false,
    this.showPhoto = false,
    this.donationCount,
    this.availability = DonorAvailability.unavailable,
    this.availableUntil,
  });

  factory MemberProfile.from(Map<String, dynamic> data) => MemberProfile(
    kind: AccountKind.values.byName(data['kind'] as String),
    name: data['name'] as String,
    city: data['city'] as String,
    address: data['address'] as String,
    bloodGroup: data['bloodGroup'] as String,
    role: Participation.values.byName(data['role'] as String),
    savedIds: (data['savedIds'] as List).whereType<String>().toSet(),
    point: _readPoint(data['point']),
    listed: data['listed'] == true,
    organizationName: data['organizationName'] as String? ?? '',
    phone: data['phone'] as String? ?? '',
    photo: data['photo'] as String? ?? '',
    showName: data['showName'] as bool? ?? true,
    showBloodGroup: data['showBloodGroup'] as bool? ?? true,
    showPhone: data['showPhone'] as bool? ?? data['kind'] != 'individual',
    showPhoto: data['showPhoto'] as bool? ?? false,
    donationCount: data['donationCount'] as int?,
    availability: readAvailability(data['availability']),
    availableUntil: (data['availableUntil'] as fs.Timestamp?)?.toDate(),
  );

  final AccountKind kind;
  final String name, city, address, bloodGroup, organizationName, phone;
  final Participation role;
  final Set<String> savedIds;
  final GeoPoint? point;
  final bool listed;
  final bool showName, showBloodGroup, showPhone, showPhoto;
  final String photo;
  final int? donationCount;
  final DonorAvailability availability;
  final DateTime? availableUntil;

  bool get isPerson => kind == AccountKind.individual;

  Map<String, Object?> privateFields() => {
    'kind': kind.name,
    'name': name,
    'city': city,
    'address': address,
    'bloodGroup': bloodGroup,
    'role': role.name,
    'point': point == null
        ? null
        : fs.GeoPoint(point!.latitude, point!.longitude),
    'listed': listed,
    'organizationName': organizationName,
    'phone': phone,
    'photo': photo,
    'showName': showName,
    'showBloodGroup': showBloodGroup,
    'showPhone': showPhone,
    'showPhoto': showPhoto,
    'donationCount': donationCount,
    'availability': role == Participation.donor
        ? availability.name
        : 'unavailable',
    'availableUntil': role == Participation.donor && availableUntil != null
        ? fs.Timestamp.fromDate(availableUntil!)
        : null,
    'updatedAt': fs.FieldValue.serverTimestamp(),
  };

  Map<String, Object?> directoryFields() {
    final location = point;
    return {
      'name': isPerson
          ? showName
                ? name
                : 'BloodBridge ${role.label.toLowerCase()}'
          : organizationName,
      'city': city,
      'kind': isPerson ? role.name : kind.name,
      'bloodGroup': isPerson && showBloodGroup ? bloodGroup : 'unknown',
      'address': isPerson ? '' : address,
      'phone': showPhone ? phone : '',
      if (showPhoto && photo.isNotEmpty) 'photo': photo,
      if (role == Participation.donor && donationCount != null)
        'donationCount': donationCount,
      if (role == Participation.donor && availableUntil != null) ...{
        'availability': availability.name,
        'availableUntil': fs.Timestamp.fromDate(availableUntil!),
      },
      // Only a roughly kilometre-sized area is published for personal profiles.
      'latitude': location == null
          ? null
          : isPerson
          ? (location.latitude * 100).round()
          : location.latitude,
      'longitude': location == null
          ? null
          : isPerson
          ? (location.longitude * 100).round()
          : location.longitude,
    };
  }
}

GeoPoint? _readPoint(Object? value) {
  if (value is! fs.GeoPoint) return null;
  final point = GeoPoint(value.latitude, value.longitude);
  return point.isValid ? point : null;
}

class MemberStore {
  const MemberStore(this.database, this.uid);

  final fs.FirebaseFirestore database;
  final String uid;

  fs.DocumentReference<Map<String, dynamic>> get _profile =>
      database.collection('privateProfiles').doc(uid);
  fs.DocumentReference<Map<String, dynamic>> get _listing =>
      database.collection('publicDirectory').doc(uid);

  Future<MemberProfile?> readProfile() async {
    final document = await _profile.get(
      const fs.GetOptions(source: fs.Source.server),
    );
    final data = document.data();
    return data == null ? null : MemberProfile.from(data);
  }

  Future<void> saveProfile(
    MemberProfile profile, {
    required bool create,
  }) async {
    final batch = database.batch();
    if (create) {
      batch.set(_profile, {
        ...profile.privateFields(),
        'consentAt': fs.FieldValue.serverTimestamp(),
        'savedIds': <String>[],
      });
    } else {
      batch.update(_profile, profile.privateFields());
    }
    if (profile.listed) {
      batch.set(_listing, profile.directoryFields());
    } else {
      batch.delete(_listing);
    }
    await batch.commit();
  }

  Future<void> setSaved(String id, bool save) => _profile.update({
    'savedIds': save
        ? fs.FieldValue.arrayUnion([id])
        : fs.FieldValue.arrayRemove([id]),
    'updatedAt': fs.FieldValue.serverTimestamp(),
  });

  Future<void> setAvailability(
    DonorAvailability availability,
  ) => database.runTransaction((transaction) async {
    final data = (await transaction.get(_profile)).data();
    if (data == null || data['role'] != 'donor') {
      throw StateError('Choose the donor role before setting availability.');
    }
    final now = DateTime.now();
    final expires = switch (availability) {
      DonorAvailability.today => DateTime(now.year, now.month, now.day + 1),
      DonorAvailability.week => now.add(const Duration(days: 7)),
      DonorAvailability.unavailable => null,
    };
    final fields = {
      'availability': availability.name,
      'availableUntil': expires == null ? null : fs.Timestamp.fromDate(expires),
    };
    transaction.update(_profile, {
      ...fields,
      'updatedAt': fs.FieldValue.serverTimestamp(),
    });
    if (data['listed'] == true) transaction.update(_listing, fields);
  });

  Future<void> clearPrivateData() async {
    await BloodRequestStore(database, uid).deleteAuthored();
    final batch = database.batch();
    batch.delete(_listing);
    batch.delete(database.collection('organizationApplications').doc(uid));
    batch.delete(database.collection('memberPreferences').doc(uid));
    batch.delete(_profile);
    await batch.commit();
  }
}

Future<List<Facility>> loadDirectory(fs.FirebaseFirestore database) async {
  final query = database.collection('publicDirectory').limit(100);
  final results = <Facility>[];
  PakistanPlaces? places;
  var triedPlaceIndex = false;
  fs.DocumentSnapshot<Map<String, dynamic>>? cursor;
  while (true) {
    final page =
        await (cursor == null ? query : query.startAfterDocument(cursor)).get(
          const fs.GetOptions(source: fs.Source.server),
        );
    for (final row in page.docs) {
      final data = row.data();
      final kind = FacilityKind.values
          .where((kind) => kind.name == data['kind'])
          .firstOrNull;
      if (kind == null || data['name'] is! String || data['city'] is! String) {
        continue;
      }
      final lat = data['latitude'];
      final lng = data['longitude'];
      final divisor = kind.isPerson ? 100 : 1;
      final point = lat is num && lng is num
          ? GeoPoint(lat / divisor, lng / divisor)
          : null;
      final verifiedPoint = point?.isValid == true ? point : null;
      final city = data['city'] as String;
      if (verifiedPoint == null && !triedPlaceIndex) {
        triedPlaceIndex = true;
        try {
          places = await PakistanPlaces.shared;
        } on Exception {
          // A listing can still appear in text search without coordinates.
        }
      }
      final cityPoint = verifiedPoint == null
          ? places?.findCity(city)?.point
          : null;
      results.add(
        Facility(
          availability: readAvailability(data['availability']),
          availableUntil: (data['availableUntil'] as fs.Timestamp?)?.toDate(),
          id: row.id,
          kind: kind,
          name: data['name'] as String,
          city: city,
          address: data['address'] as String? ?? '',
          phone: data['phone'] as String? ?? '',
          bloodGroup: data['bloodGroup'] as String? ?? 'unknown',
          point: verifiedPoint ?? cityPoint,
          cityEstimate: cityPoint != null,
          photo: data['photo'] as String? ?? '',
          donationCount: data['donationCount'] as int?,
        ),
      );
    }
    if (page.docs.length < 100) return results;
    cursor = page.docs.last;
  }
}
