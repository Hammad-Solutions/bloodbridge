import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'directory.dart';
import 'location_service.dart';

class MapDestination {
  const MapDestination({required this.label, this.point});

  final String label;
  final GeoPoint? point;

  String get _destination =>
      point?.isValid == true ? _coordinates(point!) : label;

  Uri get mapUri => Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': _destination,
  });

  Uri drivingUri({GeoPoint? origin}) =>
      Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': _destination,
        if (origin?.isValid == true) 'origin': _coordinates(origin!),
        'travelmode': 'driving',
      });

  static String _coordinates(GeoPoint point) =>
      '${point.latitude},${point.longitude}';
}

Future<({GeoPoint? point, LocationStatus? issue})> directionsOrigin({
  LocationService? locationService,
  GeoPoint? current,
  GeoPoint? saved,
}) async {
  if (locationService is DeviceLocationService) {
    final result = await locationService.locateWithoutPrompt().timeout(
      const Duration(seconds: 4),
      onTimeout: () => const LocationResult(LocationStatus.timedOut),
    );
    if (result.point?.isValid == true) {
      return (point: result.point, issue: null);
    }
    return (point: saved?.isValid == true ? saved : null, issue: result.status);
  }
  return (point: current?.isValid == true ? current : saved, issue: null);
}

Future<void> openMapUrl(
  BuildContext context,
  Uri url, {
  bool sameTab = false,
}) async {
  try {
    if (await launchUrl(
      url,
      mode: LaunchMode.externalApplication,
      webOnlyWindowName: sameTab ? '_self' : null,
    )) {
      return;
    }
  } catch (_) {
    // Some clients have no browser available.
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(const SnackBar(content: Text('Could not open Google Maps.')));
}

class DirectionsButton extends StatefulWidget {
  const DirectionsButton({
    super.key,
    required this.destination,
    this.locationService,
    this.current,
    this.saved,
  });

  final MapDestination destination;
  final LocationService? locationService;
  final GeoPoint? current, saved;

  @override
  State<DirectionsButton> createState() => _DirectionsButtonState();
}

class _DirectionsButtonState extends State<DirectionsButton> {
  bool _opening = false;

  Future<void> _open() async {
    setState(() => _opening = true);
    try {
      final start = await directionsOrigin(
        locationService: widget.locationService,
        current: widget.current,
        saved: widget.saved,
      );
      if (!mounted) return;
      if (start.issue?.explanation case final why?) {
        final fallback = start.point == null
            ? 'Choose a starting point in Google Maps.'
            : 'Using your saved starting point.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$why $fallback')));
      }
      await openMapUrl(
        context,
        widget.destination.drivingUri(origin: start.point),
        sameTab: true,
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: _opening ? null : _open,
    icon: const Icon(Icons.directions_outlined),
    label: Text(_opening ? 'Opening route…' : 'Directions'),
  );
}
