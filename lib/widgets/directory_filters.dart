import 'package:material_ui/material_ui.dart';

import '../directory.dart';
import '../member_store.dart';
import '../pakistan_places.dart';
import '../ui.dart';

typedef DirectoryFilters = ({
  FacilityKind? kind,
  String? group,
  double? radius,
  PakistanPlace? area,
  bool availableOnly,
});

const DirectoryFilters emptyDirectoryFilters = (
  kind: null,
  group: null,
  radius: null,
  area: null,
  availableOnly: false,
);

class DirectoryFilterSheet extends StatefulWidget {
  const DirectoryFilterSheet({
    super.key,
    required this.initial,
    required this.hasLocationOrigin,
  });

  final DirectoryFilters initial;
  final bool hasLocationOrigin;

  @override
  State<DirectoryFilterSheet> createState() => _DirectoryFilterSheetState();
}

class _DirectoryFilterSheetState extends State<DirectoryFilterSheet> {
  late FacilityKind? _kind = widget.initial.kind;
  late String? _group = widget.initial.group;
  late double? _radius = widget.initial.radius;
  late PakistanPlace? _area = widget.initial.area;
  late bool _availableOnly = widget.initial.availableOnly;
  final _placeQuery = TextEditingController();

  @override
  void dispose() {
    _placeQuery.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Filter listings',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Close filters',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<FacilityKind>(
                  isExpanded: true,
                  initialValue: _kind,
                  decoration: const InputDecoration(labelText: 'Listing type'),
                  items: const [
                    DropdownMenuItem(child: Text('All listing types')),
                    DropdownMenuItem(
                      value: FacilityKind.donor,
                      child: Text('Donor'),
                    ),
                    DropdownMenuItem(
                      value: FacilityKind.recipient,
                      child: Text('Recipient'),
                    ),
                    DropdownMenuItem(
                      value: FacilityKind.hospital,
                      child: Text('Hospital'),
                    ),
                    DropdownMenuItem(
                      value: FacilityKind.ngo,
                      child: Text('NGO'),
                    ),
                  ],
                  onChanged: (value) => setState(() {
                    _kind = value;
                    if (value != null && value != FacilityKind.donor) {
                      _availableOnly = false;
                    }
                  }),
                ),
                if (_kind == null || _kind == FacilityKind.donor)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Available donors only'),
                    value: _availableOnly,
                    onChanged: (value) =>
                        setState(() => _availableOnly = value ?? false),
                  ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _group,
                  decoration: const InputDecoration(labelText: 'Blood group'),
                  items: [
                    const DropdownMenuItem(child: Text('Any blood group')),
                    for (final group in bloodGroups.entries)
                      if (group.key != 'unknown')
                        DropdownMenuItem(
                          value: group.key,
                          child: Text(group.value),
                        ),
                  ],
                  onChanged: (value) => setState(() => _group = value),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _placeQuery,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.place_outlined),
                    labelText: 'Search near a city or area',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                if (_area case final area?)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(area.label),
                    trailing: IconButton(
                      tooltip: 'Remove selected area',
                      onPressed: () => setState(() {
                        _area = null;
                        if (!widget.hasLocationOrigin) _radius = null;
                      }),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                if (_placeQuery.text.trim().length >= 2)
                  FutureBuilder<PakistanPlaces>(
                    future: PakistanPlaces.shared,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Notice(
                          'Area search is unavailable.',
                          error: true,
                        );
                      }
                      if (!snapshot.hasData) {
                        return const LinearProgressIndicator();
                      }
                      final matches = snapshot.data!.search(
                        _placeQuery.text,
                        limit: 5,
                      );
                      if (matches.isEmpty) {
                        return const Text(
                          'No matching place. Try a nearby town or a different spelling.',
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final match in matches)
                            ListTile(
                              dense: true,
                              title: Text(match.name),
                              subtitle: match.region.isEmpty
                                  ? null
                                  : Text(match.region),
                              onTap: () => setState(() {
                                _area = match;
                                _placeQuery.clear();
                              }),
                            ),
                          const Text(
                            'Place data © GeoNames',
                            textAlign: TextAlign.right,
                          ),
                        ],
                      );
                    },
                  ),
                if (_area != null || widget.hasLocationOrigin) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<double>(
                    key: ValueKey(_area),
                    isExpanded: true,
                    initialValue: _radius,
                    decoration: const InputDecoration(labelText: 'Distance'),
                    items: const [
                      DropdownMenuItem(child: Text('Any distance')),
                      DropdownMenuItem(value: 5, child: Text('Within 5 km')),
                      DropdownMenuItem(value: 15, child: Text('Within 15 km')),
                      DropdownMenuItem(value: 50, child: Text('Within 50 km')),
                      DropdownMenuItem(
                        value: 100,
                        child: Text('Within 100 km'),
                      ),
                    ],
                    onChanged: (value) => setState(() => _radius = value),
                  ),
                ],
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SafeArea(
            top: false,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, emptyDirectoryFilters),
                  child: const Text('Clear filters'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop<DirectoryFilters>(context, (
                    kind: _kind,
                    group: _group,
                    availableOnly: _availableOnly,
                    radius: _radius,
                    area: _area,
                  )),
                  child: const Text('Apply filters'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
