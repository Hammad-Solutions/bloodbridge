import 'package:material_ui/material_ui.dart';

import '../blood_requests.dart';
import '../directory.dart';
import '../location_service.dart';
import '../map_directions.dart';

class RequestLocationActions extends StatelessWidget {
  const RequestLocationActions({
    super.key,
    required this.request,
    required this.locationService,
    this.current,
    this.saved,
  });

  final BloodRequest request;
  final LocationService locationService;
  final GeoPoint? current, saved;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 6,
    children: [
      OutlinedButton.icon(
        onPressed: () => openMapUrl(context, request.destination.mapUri),
        icon: const Icon(Icons.place_outlined),
        label: const Text('View location'),
      ),
      DirectionsButton(
        destination: request.destination,
        locationService: locationService,
        current: current,
        saved: saved,
      ),
    ],
  );
}
