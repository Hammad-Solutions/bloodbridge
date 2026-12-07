import 'dart:math' as math;

class GeoPoint {
  const GeoPoint(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  bool get isValid =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude.abs() <= 90 &&
      longitude.abs() <= 180;
}

enum FacilityKind {
  hospital('Hospital'),
  ngo('NGO'),
  donor('Donor'),
  recipient('Recipient');

  const FacilityKind(this.label);
  final String label;
  bool get isPerson => this == donor || this == recipient;
}

enum DonorAvailability {
  today('Available today'),
  week('Available this week'),
  unavailable('Temporarily unavailable');

  const DonorAvailability(this.label);
  final String label;
}

DonorAvailability readAvailability(Object? value) =>
    DonorAvailability.values.where((item) => item.name == value).firstOrNull ??
    DonorAvailability.unavailable;

class Facility {
  const Facility({
    required this.id,
    required this.name,
    required this.kind,
    required this.point,
    required this.city,
    required this.address,
    required this.phone,
    this.bloodGroup = 'unknown',
    this.cityEstimate = false,
    this.photo = '',
    this.donationCount,
    this.availability = DonorAvailability.unavailable,
    this.availableUntil,
  });

  final String id;
  final String name;
  final FacilityKind kind;
  final GeoPoint? point;
  final String city;
  final String address;
  final String phone;
  final String bloodGroup;
  final bool cityEstimate;
  final String photo;
  final int? donationCount;
  final DonorAvailability availability;
  final DateTime? availableUntil;
  DonorAvailability get currentAvailability =>
      availableUntil?.isAfter(DateTime.now()) == true
      ? availability
      : DonorAvailability.unavailable;
}

class FacilityDistance {
  const FacilityDistance(this.facility, this.kilometers);

  final Facility facility;
  final double? kilometers;
}

double distanceKilometers(GeoPoint a, GeoPoint b) {
  const radians = math.pi / 180;
  const earthRadius = 6371.0088;
  final latitudeDelta = (b.latitude - a.latitude) * radians / 2;
  final longitudeDelta = (b.longitude - a.longitude) * radians / 2;
  final sinLat = math.sin(latitudeDelta);
  final sinLon = math.sin(longitudeDelta);
  final haversine =
      sinLat * sinLat +
      math.cos(a.latitude * radians) *
          math.cos(b.latitude * radians) *
          sinLon *
          sinLon;
  return 2 * earthRadius * math.asin(math.sqrt(haversine.clamp(0, 1)));
}

List<FacilityDistance> findFacilities(
  Iterable<Facility> facilities, {
  GeoPoint? origin,
  FacilityKind? kind,
  String query = '',
  double? radius,
  String? bloodGroup,
  String? excludeId,
  bool availableOnly = false,
}) {
  final terms = normalizeSearch(query).split(' ');
  final matches = <FacilityDistance>[];
  for (final facility in facilities) {
    if (facility.id == excludeId) continue;
    if (kind != null && facility.kind != kind) continue;
    if (bloodGroup != null && facility.bloodGroup != bloodGroup) continue;
    if (availableOnly &&
        (facility.kind != FacilityKind.donor ||
            facility.currentAvailability == DonorAvailability.unavailable)) {
      continue;
    }
    final text = normalizeSearch(
      [
        facility.name,
        facility.city,
        facility.address,
        facility.kind.label,
        facility.bloodGroup,
      ].join(' '),
    );
    if (!terms.every(text.contains)) continue;
    final point = facility.point;
    final km = origin == null || point == null
        ? null
        : distanceKilometers(origin, point);
    if (radius != null && (km == null || km > radius)) continue;
    matches.add(FacilityDistance(facility, km));
  }
  matches.sort((a, b) {
    final byDistance = (a.kilometers ?? double.infinity).compareTo(
      b.kilometers ?? double.infinity,
    );
    return byDistance != 0
        ? byDistance
        : a.facility.name.toLowerCase().compareTo(
            b.facility.name.toLowerCase(),
          );
  });
  return matches;
}

String normalizeSearch(String text) => text
    .toLowerCase()
    .replaceAll('−', '-')
    .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}+-]+', unicode: true), ' ')
    .replaceAll(RegExp(r'-(?=\S)'), ' ')
    .trim();
