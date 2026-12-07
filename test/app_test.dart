import 'package:bloodline/account_api.dart';
import 'package:bloodline/ui.dart';
import 'package:bloodline/directory.dart';
import 'package:bloodline/member_store.dart';
import 'package:bloodline/widgets/listing_view.dart';
import 'package:bloodline/widgets/directory_filters.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('BloodBridge branding fits the compact header', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox(width: 160, child: BrandMark())),
      ),
    );
    expect(find.text('BloodBridge'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('keeps unknown and incorrect credentials indistinguishable', () {
    final unknown = accountMessage(
      FirebaseAuthException(code: 'user-not-found'),
    );
    final invalid = accountMessage(
      FirebaseAuthException(code: 'wrong-password'),
    );
    expect(unknown, invalid);
  });

  testWidgets('opens a donor card as a readable profile on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 580);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const entry = FacilityDistance(
      Facility(
        id: 'donor',
        name: 'Ayesha Khan',
        kind: FacilityKind.donor,
        point: null,
        city: 'Rawalpindi',
        address: 'Private test address',
        phone: '',
        bloodGroup: 'O+',
      ),
      2.5,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: DirectoryListingCard(
              entry: entry,
              isSaved: false,
              onOpen: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DirectoryListingDetails(entry: entry),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('O+'), findsOneWidget);
    expect(find.text('Donor · Rawalpindi'), findsOneWidget);
    await tester.tap(find.text('View details'));
    await tester.pumpAndSettle();

    expect(find.text('Profile details'), findsOneWidget);
    expect(find.text('Ayesha Khan'), findsOneWidget);
    expect(find.text('2.5 km'), findsOneWidget);
    expect(find.text('Private test address'), findsNothing);
    expect(find.text('Public phone'), findsNothing);
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Chat'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Request now'),
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('View details'), findsOneWidget);
  });

  testWidgets('filter confirmation stays reachable above the keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 580);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    DirectoryFilters? applied;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                applied = await showModalBottomSheet<DirectoryFilters>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const DirectoryFilterSheet(
                    initial: emptyDirectoryFilters,
                    hasLocationOrigin: false,
                  ),
                );
              },
              child: const Text('Filters'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 255);
    await tester.pumpAndSettle();

    final apply = find.widgetWithText(FilledButton, 'Apply filters');
    expect(tester.getRect(apply).bottom, lessThanOrEqualTo(325));
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(applied, emptyDirectoryFilters);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a directory card shows a compact approximate distance', (
    tester,
  ) async {
    const entry = FacilityDistance(
      Facility(
        id: 'listing',
        name: 'Donor Fixture',
        kind: FacilityKind.donor,
        point: null,
        city: 'Kamra',
        address: '',
        phone: '',
        cityEstimate: true,
      ),
      10.3,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DirectoryListingCard(
            entry: entry,
            isSaved: false,
            onOpen: () {},
          ),
        ),
      ),
    );
    expect(find.text('≈ 10.3 km'), findsOneWidget);
  });

  test('personal listings share an approximate location and city', () {
    const profile = MemberProfile(
      kind: AccountKind.individual,
      name: 'Donor Fixture',
      city: 'Karachi',
      address: 'Private street address',
      bloodGroup: 'O+',
      role: Participation.donor,
      savedIds: {},
      point: GeoPoint(24.9111, 67.0937),
      listed: true,
      phone: '03001234567',
      photo: 'private-photo',
    );
    expect(profile.directoryFields(), {
      'name': 'Donor Fixture',
      'city': 'Karachi',
      'kind': 'donor',
      'bloodGroup': 'O+',
      'address': '',
      'phone': '',
      'latitude': 2491,
      'longitude': 6709,
    });
  });

  test(
    'a donor can publish a count while hiding identity and contact fields',
    () {
      const profile = MemberProfile(
        kind: AccountKind.individual,
        name: 'Private name',
        city: 'Karachi',
        address: 'Private address',
        bloodGroup: 'A-',
        role: Participation.donor,
        savedIds: {},
        phone: '03001234567',
        photo: 'private-photo',
        showName: false,
        showBloodGroup: false,
        donationCount: 4,
      );
      final fields = profile.directoryFields();
      expect(fields['name'], 'BloodBridge donor');
      expect(fields['bloodGroup'], 'unknown');
      expect(fields['phone'], '');
      expect(fields.containsKey('photo'), isFalse);
      expect(fields['donationCount'], 4);
    },
  );
}
