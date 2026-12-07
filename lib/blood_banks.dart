import 'dart:convert';

import 'package:flutter/services.dart';

import 'directory.dart';
import 'map_directions.dart';

enum BloodBankRegion {
  punjab('Punjab'),
  sindh('Sindh'),
  khyberPakhtunkhwa('Khyber Pakhtunkhwa'),
  balochistan('Balochistan'),
  islamabad('Islamabad Capital Territory'),
  azadKashmir('Azad Jammu and Kashmir'),
  gilgitBaltistan('Gilgit-Baltistan');

  const BloodBankRegion(this.label);
  final String label;
}

class BloodBank {
  const BloodBank({
    required this.name,
    required this.address,
    required this.locality,
    this.region = BloodBankRegion.punjab,
    this.campus,
    this.localityPoint,
  });

  final String name, address, locality;
  final BloodBankRegion region;
  final GeoPoint? campus, localityPoint;

  GeoPoint? get point => campus ?? localityPoint;
  MapDestination get destination => MapDestination(
    label: '$name, $address, ${region.label}, Pakistan',
    point: campus,
  );
}

Iterable<BloodBank> filterBloodBanks(
  Iterable<BloodBank> banks, {
  BloodBankRegion? region,
  String query = '',
}) {
  final terms = normalizeSearch(query).split(' ');
  return banks.where((bank) {
    if (region != null && bank.region != region) return false;
    final searchable = normalizeSearch(
      '${bank.name} ${bank.address} ${bank.locality} ${bank.region.label}',
    );
    return terms.every(searchable.contains);
  });
}

class BloodBankResult {
  const BloodBankResult(this.bank, this.kilometers, {required this.estimated});

  final BloodBank bank;
  final double? kilometers;
  final bool estimated;
}

List<BloodBankResult> rankBloodBanks(
  Iterable<BloodBank> banks,
  GeoPoint? origin, {
  bool originEstimated = false,
}) {
  final results = [
    for (final bank in banks)
      BloodBankResult(
        bank,
        origin != null && bank.point != null
            ? distanceKilometers(origin, bank.point!)
            : null,
        estimated: originEstimated || bank.campus == null,
      ),
  ];
  return results..sort((a, b) {
    final distance = (a.kilometers ?? double.infinity).compareTo(
      b.kilometers ?? double.infinity,
    );
    if (distance != 0) return distance;
    if (a.estimated != b.estimated) return a.estimated ? 1 : -1;
    return a.bank.name.toLowerCase().compareTo(b.bank.name.toLowerCase());
  });
}

const punjabBloodBanksSource =
    'https://pbta.punjab.gov.pk/system/files/LIST_OF_LICENSED_BLOOD_BANKS_29-02-2020.PDF';
const punjabBloodBanksDirectory = 'https://pbta.gop.pk/blood-bank-directory/';

Future<List<BloodBank>> loadBloodBanks() async {
  final bundles = await Future.wait([
    rootBundle.loadString('assets/blood_banks/punjab.json'),
    rootBundle.loadString('assets/blood_banks/pakistan.json'),
  ]);
  return [
    ..._decodeBanks(bundles[0], BloodBankRegion.punjab),
    ..._decodeBanks(bundles[1], null),
  ];
}

List<BloodBank> _decodeBanks(String json, BloodBankRegion? region) {
  final data = jsonDecode(json) as Map<String, dynamic>;
  final localities = (data['localities'] as Map<String, dynamic>).map((
    city,
    pair,
  ) {
    final coordinates = pair as List<dynamic>;
    return MapEntry(city, _point(coordinates[0] as num, coordinates[1] as num));
  });
  return [
    for (final row in (data['banks'] as List<dynamic>).cast<List<dynamic>>())
      BloodBank(
        name: row[0] as String,
        address: row[1] as String,
        locality: row[2] as String,
        region: region ?? BloodBankRegion.values.byName(row[3] as String),
        campus: row.length == (region == null ? 6 : 5)
            ? _point(row[row.length - 2] as num, row.last as num)
            : null,
        localityPoint: localities[row[2] as String],
      ),
  ];
}

GeoPoint _point(num latitude, num longitude) =>
    GeoPoint(latitude.toDouble(), longitude.toDouble());
