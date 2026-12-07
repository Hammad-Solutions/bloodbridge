import 'dart:async';
import 'dart:js_interop';

import 'package:geolocator/geolocator.dart';
import 'package:web/web.dart' as web;

import 'directory.dart';

Future<GeoPoint> locate() {
  if (!web.window.isSecureContext) {
    throw UnsupportedError('Browser geolocation requires HTTPS or localhost.');
  }

  final result = Completer<GeoPoint>();
  // The browser starts this timeout after resolving the permission prompt.
  web.window.navigator.geolocation.getCurrentPosition(
    ((web.GeolocationPosition position) {
      result.complete(
        GeoPoint(position.coords.latitude, position.coords.longitude),
      );
    }).toJS,
    ((web.GeolocationPositionError error) {
      result.completeError(switch (error.code) {
        web.GeolocationPositionError.PERMISSION_DENIED =>
          PermissionDeniedException(error.message),
        web.GeolocationPositionError.TIMEOUT => TimeoutException(error.message),
        _ => PositionUpdateException(error.message),
      });
    }).toJS,
    web.PositionOptions(
      enableHighAccuracy: true,
      timeout: const Duration(seconds: 30).inMilliseconds,
      maximumAge: 0,
    ),
  );
  return result.future;
}
