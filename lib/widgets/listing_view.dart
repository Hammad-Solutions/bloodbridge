import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_brand.dart';
import '../directory.dart';
import '../location_service.dart';
import '../map_directions.dart';
import '../member_store.dart';
import '../profile_photo.dart';
import 'directory_map.dart';
import '../ui.dart';

class DirectoryListingCard extends StatelessWidget {
  const DirectoryListingCard({
    super.key,
    required this.entry,
    required this.onOpen,
    required this.isSaved,
    this.onBookmark,
    this.bookmarkEnabled = true,
    this.onRequest,
  });

  final FacilityDistance entry;
  final VoidCallback onOpen;
  final bool isSaved;
  final VoidCallback? onBookmark;
  final bool bookmarkEnabled;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) {
    final listing = entry.facility;
    final group = _bloodGroup(listing);
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: Colors.white,
      elevation: 2,
      surfaceTintColor: Colors.transparent,
      shadowColor: brandDeepRed.withValues(alpha: .19),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: brandBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: onOpen,
              excludeFromSemantics: true,
              borderRadius: BorderRadius.circular(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ListingAvatar(
                    listing,
                    size: 70,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          listing.name,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: brandInk,
                              ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${listing.kind.label} · ${listing.city}',
                          style: const TextStyle(color: brandMuted),
                        ),
                        if (listing.kind == FacilityKind.donor &&
                            listing.currentAvailability !=
                                DonorAvailability.unavailable)
                          Text(
                            listing.currentAvailability.label,
                            style: const TextStyle(color: brandRed),
                          ),
                        if (entry.kilometers case final distance?)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              _distanceLabel(distance, listing.cityEstimate),
                              style: const TextStyle(
                                color: brandRed,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (group != null) ...[
                    const SizedBox(width: 8),
                    Semantics(
                      label: 'Blood group $group',
                      excludeSemantics: true,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: brandTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          group,
                          style: const TextStyle(
                            color: brandRed,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: brandRed,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                    ),
                    onPressed: onOpen,
                    child: const Text(
                      'View details',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                if (listing.kind == FacilityKind.donor) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Tooltip(
                      message: onRequest == null
                          ? 'Sign in to request'
                          : 'Request from this donor',
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          disabledBackgroundColor: brandWash,
                          disabledForegroundColor: brandMuted,
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                        ),
                        onPressed: onRequest,
                        child: const Text(
                          'Request now',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ],
                if (listing.phone.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Call ${listing.name}',
                    color: brandRed,
                    onPressed: () => _callListing(context, listing.phone),
                    icon: const Icon(Icons.call_outlined, size: 20),
                  ),
                ],
                if (onBookmark != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: isSaved ? 'Remove saved listing' : 'Save listing',
                    onPressed: bookmarkEnabled ? onBookmark : null,
                    icon: Icon(
                      isSaved ? Icons.bookmark : Icons.bookmark_border,
                      size: 21,
                    ),
                    color: brandRed,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class DirectoryListingDetails extends StatelessWidget {
  const DirectoryListingDetails({
    super.key,
    required this.entry,
    this.onRequest,
    this.onChat,
    this.locationService,
    this.currentLocation,
    this.savedLocation,
  });

  final FacilityDistance entry;
  final VoidCallback? onRequest;
  final VoidCallback? onChat;
  final LocationService? locationService;
  final GeoPoint? currentLocation, savedLocation;

  @override
  Widget build(BuildContext context) {
    final listing = entry.facility;
    final point = listing.point;
    final destination = MapDestination(
      point: listing.cityEstimate && !listing.kind.isPerson ? null : point,
      label: listing.kind.isPerson
          ? '${listing.city}, Pakistan'
          : [
              listing.name,
              listing.address,
              listing.city,
              'Pakistan',
            ].where((part) => part.isNotEmpty).join(', '),
    );
    final group = _bloodGroup(listing);
    final theme = Theme.of(context);
    final info = Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _DetailRow(Icons.location_city_outlined, 'Listed city', listing.city),
          if (listing.kind.isPerson) ...[
            const Divider(height: 22, color: brandBorder),
            _DetailRow(
              Icons.bloodtype_outlined,
              'Blood group',
              group ?? 'Unavailable',
              description: group == null ? null : 'Self-reported',
            ),
          ] else if (listing.address.isNotEmpty) ...[
            const Divider(height: 22, color: brandBorder),
            _DetailRow(Icons.place_outlined, 'Office address', listing.address),
          ],
          if (listing.kind == FacilityKind.donor &&
              listing.donationCount != null) ...[
            const Divider(height: 22, color: brandBorder),
            _DetailRow(
              Icons.volunteer_activism_outlined,
              'Times donated',
              listing.donationCount.toString(),
              description: 'Self-reported',
            ),
          ],
          if (!listing.kind.isPerson) ...[
            const SizedBox(height: 12),
            const Text(
              'Organization details are self-reported.',
              style: TextStyle(color: brandMuted),
            ),
          ],
          if (entry.kilometers case final distance?) ...[
            const Divider(height: 22, color: brandBorder),
            _DetailRow(
              Icons.near_me_outlined,
              'Distance',
              _distanceLabel(distance, listing.cityEstimate),
              description: listing.cityEstimate
                  ? 'Straight-line estimate to the city centre'
                  : 'Straight-line estimate',
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: DirectionsButton(
              destination: destination,
              locationService: locationService,
              current: currentLocation,
              saved: savedLocation,
            ),
          ),
          if (listing.phone.isNotEmpty) ...[
            const Divider(height: 22, color: brandBorder),
            _DetailRow(Icons.call_outlined, 'Public phone', listing.phone),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _callListing(context, listing.phone),
              icon: const Icon(Icons.call_outlined),
              label: const Text('Call now'),
            ),
          ],
          if (listing.kind.isPerson) ...[
            const Divider(height: 22, color: brandBorder),
            Text(
              onRequest == null ? 'Sign in to request' : 'Contact options',
              style: const TextStyle(color: brandMuted),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  onPressed: onChat,
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text('Chat'),
                ),
                if (listing.kind == FacilityKind.donor)
                  OutlinedButton.icon(
                    onPressed: onRequest,
                    icon: const Icon(Icons.volunteer_activism_outlined),
                    label: const Text('Request now'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
    final map = point == null
        ? null
        : Surface(
            padding: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 3, 4, 10),
                  child: Text(
                    listing.cityEstimate
                        ? 'City centre'
                        : listing.kind.isPerson
                        ? 'Approximate area'
                        : 'Office pin',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    height: 280,
                    child: LocationPinMap(
                      selected: point,
                      detailZoom: listing.cityEstimate ? 13.5 : 15,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => openMapUrl(context, destination.mapUri),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Open in Google Maps'),
                ),
              ],
            ),
          );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          listing.kind.isPerson ? 'Profile details' : 'Organization details',
        ),
        backgroundColor: Colors.white,
        foregroundColor: brandInk,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: map == null ? 560 : 960),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [brandDeepRed, brandRed],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        _ListingAvatar(listing, size: 64),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  listing.name,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                      ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                listing.kind.label,
                                style: const TextStyle(color: brandTint),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (map == null)
                    info
                  else
                    LayoutBuilder(
                      builder: (context, constraints) =>
                          constraints.maxWidth >= 720
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 4, child: info),
                                const SizedBox(width: 16),
                                Expanded(flex: 5, child: map),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [info, const SizedBox(height: 14), map],
                            ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _callListing(BuildContext context, String phone) async {
  final uri = Uri(
    scheme: 'tel',
    path: phone.replaceAll(RegExp(r'[^0-9+]'), ''),
  );
  if (await launchUrl(uri) || !context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('Call $phone from your phone.')));
}

class _ListingAvatar extends StatelessWidget {
  const _ListingAvatar(this.listing, {this.size = 52, this.borderRadius});

  final Facility listing;
  final double size;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) => ProfileAvatar(
    name: listing.name,
    photo: listing.photo,
    size: size,
    borderRadius: borderRadius,
    icon: switch (listing.kind) {
      FacilityKind.hospital => Icons.local_hospital_outlined,
      FacilityKind.ngo => Icons.volunteer_activism_outlined,
      _ => null,
    },
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.icon, this.label, this.value, {this.description});

  final IconData icon;
  final String label;
  final String value;
  final String? description;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 3, right: 12),
        child: Icon(icon, color: brandRed),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: brandMuted)),
            const SizedBox(height: 3),
            SelectableText(
              value,
              style: const TextStyle(
                color: brandInk,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (description case final note?)
              Text(
                note,
                style: const TextStyle(color: brandMuted, fontSize: 12),
              ),
          ],
        ),
      ),
    ],
  );
}

String? _bloodGroup(Facility listing) =>
    listing.kind.isPerson && listing.bloodGroup != 'unknown'
    ? bloodGroups[listing.bloodGroup]
    : null;

String _distanceLabel(double distance, bool cityEstimate) {
  final prefix = cityEstimate ? '≈ ' : '';
  return '$prefix${distance.toStringAsFixed(1)} km';
}
