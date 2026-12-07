import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'directory.dart';
import 'location_browser_stub.dart'
    if (dart.library.js_interop) 'location_browser.dart'
    as browser;

enum LocationStatus {
  located,
  permissionDenied,
  permissionDeniedForever,
  servicesDisabled,
  timedOut,
  unavailable;

  String? get explanation => switch (this) {
    LocationStatus.located => null,
    LocationStatus.servicesDisabled =>
      'Device location is off. Turn it on in settings, then try again.',
    LocationStatus.permissionDenied => 'Location permission is not granted. Allow location for BloodBridge and try again.',
    LocationStatus.permissionDeniedForever => 'Location permission is blocked. Enable it in the app or browser settings, then try again.',
    LocationStatus.timedOut =>
      'Your device took too long to find a location. Try again.',
    LocationStatus.unavailable =>
      'This device could not provide a location. Try again or search by area.',
  };
}

class LocationResult {
  const LocationResult(this.status, {this.point})
    : assert((status == LocationStatus.located) == (point != null));

  final LocationStatus status;
  final GeoPoint? point;
}

abstract interface class LocationService {
  Future<LocationResult> locate();

  Future<bool> openSettings();

  Future<bool> openLocationSettings();
}

/// Reads a single foreground position when the caller requests it.
class DeviceLocationService implements LocationService {
  const DeviceLocationService();

  static const _fixTimeout = Duration(seconds: 12);

  Future<LocationResult?> locateIfPermitted() async {
    final result = await locateWithoutPrompt();
    return result.point == null ? null : result;
  }

  Future<LocationResult> locateWithoutPrompt() async {
    try {
      if (!kIsWeb && !await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult(LocationStatus.servicesDisabled);
      }
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        return await locate();
      }
      return LocationResult(switch (permission) {
        LocationPermission.denied => LocationStatus.permissionDenied,
        LocationPermission.deniedForever =>
          LocationStatus.permissionDeniedForever,
        _ => LocationStatus.unavailable,
      });
    } on Exception {
      return const LocationResult(LocationStatus.unavailable);
    }
  }

  @override
  Future<LocationResult> locate() async {
    try {
      if (kIsWeb) {
        return LocationResult(
          LocationStatus.located,
          point: await browser.locate(),
        );
      }

      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult(LocationStatus.servicesDisabled);
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      switch (permission) {
        case LocationPermission.denied:
          return const LocationResult(LocationStatus.permissionDenied);
        case LocationPermission.deniedForever:
          return const LocationResult(LocationStatus.permissionDeniedForever);
        case LocationPermission.unableToDetermine:
          return const LocationResult(LocationStatus.unavailable);
        case LocationPermission.whileInUse:
        case LocationPermission.always:
          break;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: _fixTimeout,
        ),
      ).timeout(_fixTimeout);

      return LocationResult(
        LocationStatus.located,
        point: GeoPoint(position.latitude, position.longitude),
      );
    } on LocationServiceDisabledException {
      return const LocationResult(LocationStatus.servicesDisabled);
    } on PermissionDeniedException {
      return const LocationResult(
        kIsWeb
            ? LocationStatus.permissionDeniedForever
            : LocationStatus.permissionDenied,
      );
    } on TimeoutException {
      return const LocationResult(LocationStatus.timedOut);
    } on UnsupportedError {
      return const LocationResult(LocationStatus.unavailable);
    } on Exception {
      return const LocationResult(LocationStatus.unavailable);
    }
  }

  @override
  Future<bool> openSettings() => _openSettings(Geolocator.openAppSettings);

  @override
  Future<bool> openLocationSettings() =>
      _openSettings(Geolocator.openLocationSettings);

  Future<bool> _openSettings(Future<bool> Function() open) async {
    if (kIsWeb) return false;

    try {
      return await open();
    } on UnsupportedError {
      return false;
    } on Exception {
      return false;
    }
  }
}
