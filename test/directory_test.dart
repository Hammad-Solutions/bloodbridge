import 'dart:async';

import 'package:bloodline/directory.dart';
import 'package:bloodline/location_service.dart';
import 'package:bloodline/pakistan_places.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

const _fixtureOrigin = GeoPoint(24.875, 67.045);
const _facilities = [
  Facility(
    id: 'test-h',
    name: 'Hospital fixture',
    kind: FacilityKind.hospital,
    point: GeoPoint(24.88, 67.045),
    city: 'Karachi',
    address: 'Test address',
    phone: '',
  ),
  Facility(
    id: 'test-n',
    name: 'NGO fixture',
    kind: FacilityKind.ngo,
    point: GeoPoint(25.4, 68.3),
    city: 'Hyderabad',
    address: 'Test address',
    phone: '',
  ),
  Facility(
    id: 'test-u',
    name: 'Address only',
    kind: FacilityKind.hospital,
    point: null,
    city: 'Lahore',
    address: 'Test address',
    phone: '',
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'finds the correct Kamra locality near Attock from a typed address',
    () async {
      final index = await PakistanPlaces.shared;
      final attock = index.findCity('Attock')!;
      expect(attock.name, 'Attock City');
      final nearby = index.nearby(attock.point);
      expect(nearby.first.name, 'Attock City');
      expect(
        nearby.every(
          (place) => distanceKilometers(attock.point, place.point) <= 8,
        ),
        isTrue,
      );
      final place = index.locateAddress('House 12, Kamra, Attock', 'Attock')!;
      expect(place.name, 'Kamra');
      expect(place.region, 'Attock District');
      expect(
        distanceKilometers(attock.point, place.point),
        inInclusiveRange(8, 13),
      );
      expect(index.search('Kamra').first.region, 'Attock District');
      expect(index.locateAddress('Unknown street', 'Attock'), same(attock));
    },
  );

  group('Directory', () {
    test('availability filter excludes expired donor availability', () {
      Facility donor(String id, DateTime until) => Facility(
        id: id,
        name: id,
        kind: FacilityKind.donor,
        point: _fixtureOrigin,
        city: 'Karachi',
        address: '',
        phone: '',
        availability: DonorAvailability.today,
        availableUntil: until,
      );
      final now = DateTime.now();
      final matches = findFacilities([
        ..._facilities,
        donor('active', now.add(const Duration(hours: 1))),
        donor('expired', now.subtract(const Duration(hours: 1))),
      ], availableOnly: true);
      expect(matches.map((result) => result.facility.id), ['active']);
    });

    test('excludes only the signed-in owner by account ID', () {
      const listings = [
        Facility(
          id: 'owner',
          name: 'Hamza',
          kind: FacilityKind.donor,
          point: null,
          city: 'Attock',
          address: '',
          phone: '',
        ),
        Facility(
          id: 'other',
          name: 'Hamza',
          kind: FacilityKind.donor,
          point: null,
          city: 'Attock',
          address: '',
          phone: '',
        ),
      ];
      expect(findFacilities(listings, query: 'Hamza'), hasLength(2));
      final visible = findFacilities(
        listings,
        excludeId: 'owner',
        query: 'Hamza',
      );
      expect(visible.single.facility.id, 'other');
    });

    test('uses great-circle distance across the date line', () {
      expect(distanceKilometers(_fixtureOrigin, _fixtureOrigin), 0);
      expect(
        distanceKilometers(const GeoPoint(0, 179), const GeoPoint(0, -179)),
        closeTo(222.390, 0.001),
      );
    });

    test('sorts by distance and puts records without coordinates last', () {
      expect(
        findFacilities(
          _facilities,
          origin: _fixtureOrigin,
        ).map((item) => item.facility.id),
        ['test-h', 'test-n', 'test-u'],
      );
    });

    test(
      'applies the radius without including positions it cannot measure',
      () {
        final matches = findFacilities(
          _facilities,
          origin: _fixtureOrigin,
          radius: 5,
        );
        expect(matches.single.facility.id, 'test-h');
      },
    );

    test('combines city and name search with the organization type', () {
      expect(
        findFacilities(
          _facilities,
          query: '  HYDERABAD fixture ',
          kind: FacilityKind.ngo,
        ).single.facility.id,
        'test-n',
      );
      expect(
        findFacilities(
          _facilities,
          query: 'Hyderabad',
          kind: FacilityKind.hospital,
        ),
        isEmpty,
      );
    });

    test(
      'uses the current search location with role and blood group filters',
      () {
        const donors = [
          Facility(
            id: 'karachi',
            name: 'Donor A',
            kind: FacilityKind.donor,
            point: GeoPoint(24.9, 67.1),
            city: 'Karachi',
            address: '',
            phone: '',
            bloodGroup: 'O+',
          ),
          Facility(
            id: 'lahore',
            name: 'Donor B',
            kind: FacilityKind.donor,
            point: GeoPoint(31.52, 74.36),
            city: 'Lahore',
            address: '',
            phone: '',
            bloodGroup: 'O+',
          ),
          Facility(
            id: 'other-group',
            name: 'Donor C',
            kind: FacilityKind.donor,
            point: GeoPoint(24.875, 67.045),
            city: 'Karachi',
            address: '',
            phone: '',
            bloodGroup: 'A+',
          ),
        ];
        final karachi = findFacilities(
          donors,
          origin: _fixtureOrigin,
          kind: FacilityKind.donor,
          bloodGroup: 'O+',
          radius: 15,
        );
        final lahore = findFacilities(
          donors,
          origin: const GeoPoint(31.50, 74.35),
          kind: FacilityKind.donor,
          bloodGroup: 'O+',
          radius: 15,
        );
        expect(karachi.single.facility.id, 'karachi');
        expect(lahore.single.facility.id, 'lahore');
        expect(lahore.single.kilometers, closeTo(2.4, 0.1));
      },
    );

    test('alphabetizes results while location is off', () {
      final matches = findFacilities(_facilities);
      expect(matches.map((item) => item.facility.id), [
        'test-u',
        'test-h',
        'test-n',
      ]);
      expect(matches.map((item) => item.kilometers), everyElement(isNull));
    });
  });

  group('Device location', () {
    const service = DeviceLocationService();
    late GeolocatorPlatform previousPlatform;
    late _TestGeolocator platform;

    setUp(() {
      previousPlatform = GeolocatorPlatform.instance;
      platform = _TestGeolocator();
      GeolocatorPlatform.instance = platform;
    });

    tearDown(() {
      GeolocatorPlatform.instance = previousPlatform;
    });

    test('requests permission before reading one position', () async {
      final result = await service.locate();

      expect(result.status, LocationStatus.located);
      expect(result.point?.latitude, _fixtureOrigin.latitude);
      expect(result.point?.longitude, _fixtureOrigin.longitude);
      expect(platform.calls, ['services', 'check', 'request', 'position']);
    });

    test('leaves position unread when the user declines', () async {
      platform.requestedPermission = LocationPermission.denied;

      final result = await service.locate();

      expect(result.status, LocationStatus.permissionDenied);
      expect(result.point, isNull);
      expect(platform.calls, ['services', 'check', 'request']);
    });

    test('recognizes blocked permission and does not prompt again', () async {
      platform.permission = LocationPermission.deniedForever;

      final result = await service.locate();

      expect(result.status, LocationStatus.permissionDeniedForever);
      expect(platform.calls, ['services', 'check']);
    });

    test('reports disabled services before requesting permission', () async {
      platform.servicesEnabled = false;

      final result = await service.locate();

      expect(result.status, LocationStatus.servicesDisabled);
      expect(platform.calls, ['services']);
    });

    test('reports a timed out position without returning an origin', () async {
      platform.permission = LocationPermission.whileInUse;
      platform.positionError = TimeoutException('Fixture timeout');

      final result = await service.locate();

      expect(result.status, LocationStatus.timedOut);
      expect(result.point, isNull);
      expect(platform.calls, ['services', 'check', 'position']);
    });
  });
}

class _TestGeolocator extends GeolocatorPlatform {
  bool servicesEnabled = true;
  LocationPermission permission = LocationPermission.denied;
  LocationPermission requestedPermission = LocationPermission.whileInUse;
  Exception? positionError;
  final calls = <String>[];

  @override
  Future<bool> isLocationServiceEnabled() async {
    calls.add('services');
    return servicesEnabled;
  }

  @override
  Future<LocationPermission> checkPermission() async {
    calls.add('check');
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    calls.add('request');
    return requestedPermission;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    calls.add('position');
    final error = positionError;
    if (error != null) throw error;

    return Position(
      latitude: _fixtureOrigin.latitude,
      longitude: _fixtureOrigin.longitude,
      timestamp: DateTime.utc(2026),
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}
