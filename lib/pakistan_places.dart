import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';

import 'directory.dart';

class PakistanPlace {
  const PakistanPlace(this.name, this.region, this.point);

  final String name;
  final String region;
  final GeoPoint point;

  String get label => region.isEmpty ? name : '$name, $region';
}

// GeoNames CC BY 4.0. Public place names are indexed on-device.
class PakistanPlaces {
  PakistanPlaces.fromTsv(String data) {
    for (final line in data.split('\n')) {
      if (line.isEmpty) continue;
      final columns = line.split('\t');
      final place = PakistanPlace(
        columns[0],
        columns[1],
        GeoPoint(double.parse(columns[2]), double.parse(columns[3])),
      );
      if (columns.length > 5 && columns[5] == 'P') {
        final cell = _cell(place.point);
        _placesByCell.putIfAbsent(cell, () => []).add(place);
      }
      for (final name in {columns[0], ...columns[4].split('|')}) {
        final key = normalizeSearch(name);
        if (key.isEmpty) continue;
        final matches = _names.putIfAbsent(key, () => []);
        if (!matches.contains(place)) matches.add(place);
      }
    }
  }

  static final Future<PakistanPlaces> shared = rootBundle
      .load('assets/places/pakistan.tsv.gz')
      .then(
        (data) => PakistanPlaces.fromTsv(
          utf8.decode(
            GZipDecoder().decodeBytes(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            ),
          ),
        ),
      );

  final _names = <String, List<PakistanPlace>>{};
  final _placesByCell = <(int, int), List<PakistanPlace>>{};

  static (int, int) _cell(GeoPoint point) =>
      ((point.latitude * 10).floor(), (point.longitude * 10).floor());

  List<PakistanPlace> nearby(GeoPoint center) {
    if (!center.isValid) return const [];
    final (lat, lng) = _cell(center);
    final candidates = <(PakistanPlace, double)>[];
    for (var i = lat - 1; i <= lat + 1; i++) {
      for (var j = lng - 1; j <= lng + 1; j++) {
        for (final place in _placesByCell[(i, j)] ?? const <PakistanPlace>[]) {
          final distance = distanceKilometers(center, place.point);
          if (distance <= 8) candidates.add((place, distance));
        }
      }
    }
    candidates.sort((a, b) => a.$2.compareTo(b.$2));
    final names = <String>{};
    return [
      for (final (place, _) in candidates)
        if (names.add(normalizeSearch(place.name))) place,
    ].take(3).toList();
  }

  PakistanPlace? findCity(String city) => _names[normalizeSearch(city)]?.first;

  List<PakistanPlace> search(String input, {int limit = 8}) {
    final parts = input
        .split(',')
        .map(normalizeSearch)
        .where((part) => part.isNotEmpty);
    if (parts.isEmpty) return const [];
    final query = parts.first;
    if (query.length < 2) return const [];
    final region = parts.skip(1).join(' ');
    final matches = <PakistanPlace>{};
    void addMatches(List<PakistanPlace> places) {
      for (final place in places) {
        if (region.isEmpty || normalizeSearch(place.region).contains(region)) {
          matches.add(place);
        }
        if (matches.length >= limit) break;
      }
    }

    addMatches(_names[query] ?? const []);
    for (final MapEntry(key: name, value: places) in _names.entries) {
      if (matches.length >= limit) break;
      if (name.startsWith(query)) {
        addMatches(places);
      }
    }
    return matches.take(limit).toList();
  }

  PakistanPlace? locateAddress(String address, String city) {
    final cityPlace = findCity(city);
    final normalizedAddress = normalizeSearch(address);
    final words = normalizedAddress.split(' ');
    // Try longer place names first, skipping matches outside the named city.
    for (var width = words.length.clamp(1, 7); width >= 1; width--) {
      for (var start = 0; start + width <= words.length; start++) {
        final name = words.sublist(start, start + width).join(' ');
        if (name.length < 3) continue;
        final matches = _names[name];
        if (matches == null) continue;
        if (cityPlace == null) {
          if (width >= 2 || name == normalizedAddress) {
            return matches.first;
          }
          continue;
        }
        PakistanPlace? closest;
        var nearest = 40.0;
        for (final match in matches) {
          final distance = distanceKilometers(cityPlace.point, match.point);
          if (distance < nearest) {
            closest = match;
            nearest = distance;
          }
        }
        if (closest != null && closest != cityPlace) return closest;
      }
    }
    return cityPlace;
  }
}
