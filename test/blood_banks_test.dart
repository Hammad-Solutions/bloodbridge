import 'package:bloodline/blood_banks.dart';
import 'package:bloodline/directory.dart';
import 'package:bloodline/location_service.dart';
import 'package:bloodline/map_directions.dart';
import 'package:bloodline/widgets/blood_banks_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _CurrentLocation implements LocationService {
  LocationResult result = const LocationResult(
    LocationStatus.located,
    point: GeoPoint(33.627368235233, 73.0719495480927),
  );

  @override
  Future<LocationResult> locate() async => result;

  @override
  Future<bool> openSettings() async => false;

  @override
  Future<bool> openLocationSettings() async => false;
}

void main() {
  test('orders banks by distance and labels locality estimates', () {
    const pin = GeoPoint(31.48, 74.30);
    const banks = [
      BloodBank(name: 'No pin', address: 'Lahore', locality: 'Lahore'),
      BloodBank(
        name: 'Nearby locality',
        address: 'Lahore',
        locality: 'Lahore',
        localityPoint: GeoPoint(31.49, 74.30),
      ),
      BloodBank(
        name: 'Campus',
        address: 'Lahore',
        locality: 'Lahore',
        campus: pin,
      ),
    ];
    final ranked = rankBloodBanks(banks, pin);
    expect(ranked.map((item) => item.bank.name), [
      'Campus',
      'Nearby locality',
      'No pin',
    ]);
    expect(ranked[0].kilometers, 0);
    expect(ranked[0].estimated, isFalse);
    expect(ranked[1].estimated, isTrue);
    expect(ranked[2].kilometers, isNull);
    expect(
      ranked[1].bank.destination.mapUri.queryParameters['query'],
      contains('Nearby locality'),
    );
    expect(
      ranked[0].bank.destination.drivingUri().queryParameters['destination'],
      '31.48,74.3',
    );
  });

  test(
    'driving directions include the selected pin and prefer a current origin',
    () async {
      const saved = GeoPoint(33.72, 73.04);
      const current = GeoPoint(33.6, 73.1);
      const destination = MapDestination(
        label: 'A Hospital',
        point: GeoPoint(33.5, 73.2),
      );
      final origin = await directionsOrigin(current: current, saved: saved);
      final route = destination.drivingUri(origin: origin.point);
      expect(route.queryParameters, {
        'api': '1',
        'destination': '33.5,73.2',
        'origin': '33.6,73.1',
        'travelmode': 'driving',
      });
      expect((await directionsOrigin(saved: saved)).point, same(saved));
      expect(
        destination.drivingUri().queryParameters.containsKey('origin'),
        isFalse,
      );
    },
  );

  testWidgets(
    'uses saved location, reveals 10 more on scroll, and reranks on Near me',
    (tester) async {
      tester.view.physicalSize = const Size(390, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final entries = await tester.runAsync(loadBloodBanks);
      expect(entries, hasLength(greaterThan(93)));
      final total = entries!.length;
      final service = _CurrentLocation();
      expect(
        entries.map((bank) => bank.region).toSet(),
        BloodBankRegion.values.toSet(),
      );
      expect(
        filterBloodBanks(
          entries,
          region: BloodBankRegion.islamabad,
          query: 'PIMS',
        ).map((bank) => bank.name),
        ['PIMS Blood Bank'],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BloodBanksPage(
              locationService: service,
              profilePoint: const GeoPoint(31.484267, 74.296861),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await loadBloodBanks();
      });
      await tester.pumpAndSettle();
      expect(find.text('10 of $total blood banks'), findsOneWidget);
      expect(find.text('Jinnah Hospital Blood Bank'), findsOneWidget);
      final scroll = find.byType(CustomScrollView);
      final pageTwo = find.text(
        '20 of $total blood banks',
        skipOffstage: false,
      );
      for (var swipe = 0; swipe < 24 && pageTwo.evaluate().isEmpty; swipe++) {
        await tester.drag(scroll, const Offset(0, -250));
        await tester.pumpAndSettle();
      }
      expect(pageTwo, findsOneWidget);
      final view = tester.widget<CustomScrollView>(scroll);
      view.controller!.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Near me'));
      await tester.pumpAndSettle();
      expect(find.text('10 of $total blood banks'), findsOneWidget);
      expect(find.text('Benazir Bhutto Hospital Blood Bank'), findsOneWidget);
      expect(find.text('Use saved location'), findsOneWidget);
      service.result = const LocationResult(LocationStatus.servicesDisabled);
      await tester.tap(find.text('Near me'));
      await tester.pumpAndSettle();
      expect(find.text('Jinnah Hospital Blood Bank'), findsOneWidget);
      expect(find.textContaining('Device location is off.'), findsOneWidget);
      expect(find.textContaining('Using your saved'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
