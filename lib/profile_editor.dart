import 'package:material_ui/material_ui.dart';

import 'account_api.dart';
import 'directory.dart';
import 'location_service.dart';
import 'member_store.dart';
import 'pakistan_places.dart';
import 'profile_photo.dart';
import 'ui.dart';
import 'widgets/directory_map.dart';

class ProfileEditor extends StatefulWidget {
  const ProfileEditor({
    super.key,
    required this.store,
    required this.locationService,
    required this.onSaved,
    this.profile,
  });
  final MemberStore store;
  final LocationService locationService;
  final VoidCallback onSaved;
  final MemberProfile? profile;

  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile?.name);
  late final _city = TextEditingController(text: widget.profile?.city);
  late final _address = TextEditingController(text: widget.profile?.address);
  late final _organization = TextEditingController(
    text: widget.profile?.organizationName,
  );
  late final _phone = TextEditingController(text: widget.profile?.phone);
  late final _donations = TextEditingController(
    text: widget.profile?.donationCount?.toString(),
  );
  late AccountKind _kind = widget.profile?.kind ?? AccountKind.individual;
  late String _blood = widget.profile?.bloodGroup ?? 'unknown';
  late Participation _role = widget.profile?.role ?? Participation.undecided;
  late GeoPoint? _pin = widget.profile?.point;
  late bool _listed = widget.profile?.listed ?? false;
  late bool _showName = widget.profile?.showName ?? true;
  late bool _showGroup = widget.profile?.showBloodGroup ?? true;
  late bool _showPhone = widget.profile?.showPhone ?? false;
  late bool _showPhoto = widget.profile?.showPhoto ?? false;
  late String _photo = widget.profile?.photo ?? '';
  bool _pickingPhoto = false;
  bool _busy = false;
  bool _findingPin = false;
  String? _error;
  String? _photoError;
  bool _confirmingExit = false;

  bool get _newProfile => widget.profile == null;
  bool get _individual => _kind == AccountKind.individual;

  bool get _hasEdits {
    final original = widget.profile;
    if (original == null) return false;
    return _name.text != original.name ||
        _phone.text != original.phone ||
        _city.text != original.city ||
        _address.text != original.address ||
        _organization.text != original.organizationName ||
        _donations.text != (original.donationCount?.toString() ?? '') ||
        _pin?.latitude != original.point?.latitude ||
        _pin?.longitude != original.point?.longitude ||
        _blood != original.bloodGroup ||
        _role != original.role ||
        _listed != original.listed ||
        _photo != original.photo ||
        _showName != original.showName ||
        _showGroup != original.showBloodGroup ||
        _showPhone != original.showPhone ||
        _showPhoto != original.showPhoto;
  }

  Future<void> _confirmExit() async {
    if (_confirmingExit || _busy) return;
    _confirmingExit = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Discard profile edits?'),
        content: const Text('Your changes on this page have yet to be saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Discard edits'),
          ),
        ],
      ),
    );
    _confirmingExit = false;
    if (mounted && discard == true) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _city,
      _address,
      _organization,
      _phone,
      _donations,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _choosePhoto() async {
    setState(() {
      _pickingPhoto = true;
      _photoError = null;
    });
    try {
      final thumbnail = await pickProfilePhoto();
      if (!mounted || thumbnail == null) return;
      setState(() {
        _photo = thumbnail;
        _photoError = null;
      });
    } on Exception {
      if (mounted) {
        setState(() => _photoError = 'Choose a supported image under 8 MB.');
      }
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  Future<void> _pickPin() async {
    if (_findingPin) return;
    var initial = _pin;
    String? suggestedPlace;
    if (initial == null &&
        (_address.text.trim().isNotEmpty || _city.text.trim().isNotEmpty)) {
      setState(() => _findingPin = true);
      try {
        final places = await PakistanPlaces.shared;
        final suggestion = places.locateAddress(_address.text, _city.text);
        initial = suggestion?.point;
        suggestedPlace = suggestion?.label;
      } on Exception {
        // The map and device location still work if the place index is unavailable.
      } finally {
        if (mounted) setState(() => _findingPin = false);
      }
    }
    if (!mounted) return;
    final result =
        await showDialog<({GeoPoint point, String address, String city})>(
          context: context,
          builder: (_) => _PinDialog(
            initial: initial,
            address: _address.text.trim(),
            city: _city.text.trim(),
            suggestedPlace: suggestedPlace,
            locationService: widget.locationService,
          ),
        );
    if (result != null && mounted) {
      setState(() {
        _pin = result.point;
        _address.text = result.address;
        _city.text = result.city;
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    if (_busy || _findingPin || _pickingPhoto) return;
    final invalid = _form.currentState?.validateGranularly();
    if (invalid == null) return;
    if (invalid.isNotEmpty) {
      await Scrollable.ensureVisible(
        invalid.first.context,
        alignment: .15,
        duration: const Duration(milliseconds: 200),
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (_pin == null) {
      await _pickPin();
      if (!mounted || _pin == null) return;
    }
    final profile = MemberProfile(
      availability:
          widget.profile?.availability ?? DonorAvailability.unavailable,
      availableUntil: widget.profile?.availableUntil,
      kind: _kind,
      name: _name.text.trim(),
      city: _city.text.trim(),
      address: _address.text.trim(),
      bloodGroup: _individual ? _blood : 'unknown',
      role: _individual ? _role : Participation.undecided,
      point: _pin,
      listed: _listed,
      organizationName: _individual ? '' : _organization.text.trim(),
      phone: _phone.text.trim().replaceAll(RegExp(r'[^0-9+]'), ''),
      photo: _photo,
      showName: _showName,
      showBloodGroup: _showGroup,
      showPhone: _showPhone,
      showPhoto: _showPhoto,
      donationCount: _individual && _role == Participation.donor
          ? int.tryParse(_donations.text.trim())
          : null,
      savedIds: widget.profile?.savedIds ?? const {},
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.saveProfile(profile, create: _newProfile);
      if (mounted) widget.onSaved();
    } catch (error) {
      if (mounted) setState(() => _error = accountMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    int min,
    int max, {
    bool phone = false,
    ValueChanged<String>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      enabled: !_busy,
      controller: controller,
      onChanged: onChanged,
      maxLength: max,
      keyboardType: phone ? TextInputType.phone : TextInputType.text,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(labelText: label, counterText: ''),
      validator: (value) {
        final cleaned = value?.trim() ?? '';
        if (cleaned.length < min || cleaned.length > max) {
          return cleaned.isEmpty
              ? 'This field is required.'
              : 'Enter at least $min characters.';
        }
        if (phone &&
            cleaned.isNotEmpty &&
            (!RegExp(r'^[+]?[0-9 ()-]+$').hasMatch(cleaned) ||
                !RegExp(r'^[+]?[0-9]{10,15}$')
                    .hasMatch(cleaned.replaceAll(RegExp(r'[^0-9+]'), '')))) {
          return 'Enter a valid phone number, such as 03001234567.';
        }
        return null;
      },
    ),
  );

  void _addressChanged(String _) {
    if (_pin != null) setState(() => _pin = null);
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: _newProfile || (!_hasEdits && !_busy),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_newProfile) _confirmExit();
    },
    child: Form(
      key: _form,
      onChanged: () => setState(() {}),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenHeading(
            _newProfile ? 'Complete your profile' : 'Edit profile and listing',
            'Add your details and map pin, then choose what to share in the directory.',
          ),
          if (_newProfile) ...[
            const SizedBox(height: 15),
            Wrap(
              spacing: 8,
              children: [
                for (final kind in AccountKind.values)
                  ChoiceChip(
                    label: Text(kind.label),
                    selected: _kind == kind,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() {
                            if (_kind == kind) return;
                            _kind = kind;
                            _listed = false;
                            _pin = null;
                            _address.clear();
                          }),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionTitle(context, 'Profile details'),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ProfileAvatar(
                      name: _name.text,
                      photo: _photo,
                      size: 54,
                      icon: _photo.isEmpty ? Icons.person_outline : null,
                    ),
                    TextButton.icon(
                      onPressed: _busy || _pickingPhoto ? null : _choosePhoto,
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: Text(
                        _photo.isEmpty
                            ? 'Add photo (optional)'
                            : 'Change photo',
                      ),
                    ),
                    if (_photo.isNotEmpty)
                      TextButton(
                        onPressed: _busy || _pickingPhoto
                            ? null
                            : () => setState(() {
                                _photo = '';
                                _showPhoto = false;
                              }),
                        child: const Text('Remove'),
                      ),
                  ],
                ),
                if (_photoError case final error?) Notice(error, error: true),
                const SizedBox(height: 12),
                _field(
                  _name,
                  _individual ? 'Full name' : 'Representative’s name (private)',
                  2,
                  100,
                ),
                _field(_phone, 'Phone number', 10, 25, phone: true),
                if (!_individual)
                  _field(_organization, 'Organization name', 2, 140),
                if (_individual) ...[
                  DropdownButtonFormField<Participation>(
                    initialValue: _role,
                    decoration: const InputDecoration(labelText: 'Your role'),
                    items: Participation.values
                        .map(
                          (role) => DropdownMenuItem(
                            value: role,
                            child: Text(role.label),
                          ),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _role = value!),
                    validator: (value) =>
                        _listed && value == Participation.undecided
                        ? 'Choose Donor or Recipient to publish your listing.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _blood == 'unknown' ? null : _blood,
                    decoration: const InputDecoration(
                      labelText: 'Blood group (self-reported)',
                    ),
                    items: bloodGroups.entries
                        .where((entry) => entry.key != 'unknown')
                        .map(
                          (entry) => DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (value) =>
                              setState(() => _blood = value ?? 'unknown'),
                    validator: (value) => value == null || value == 'unknown'
                        ? 'Choose your blood group.'
                        : null,
                  ),
                  if (_role == Participation.donor) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _donations,
                      enabled: !_busy,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Times donated (optional)',
                      ),
                      validator: (value) =>
                          value == null ||
                              value.trim().isEmpty ||
                              RegExp(r'^[0-9]{1,4}$').hasMatch(value.trim())
                          ? null
                          : 'Enter a number from 0 to 9999.',
                    ),
                  ],
                ],
                const Divider(height: 32),
                _sectionTitle(context, 'Location'),
                _field(_city, 'City', 2, 80, onChanged: _addressChanged),
                _field(
                  _address,
                  _individual
                      ? 'Area or street address (private)'
                      : 'Office address (optional)',
                  0,
                  240,
                  onChanged: _addressChanged,
                ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _pin == null
                        ? 'Confirm a map pin to save your profile.'
                        : 'Map pin confirmed',
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _busy || _findingPin ? null : _pickPin,
                    icon: Icon(
                      _pin == null
                          ? Icons.add_location_alt_outlined
                          : Icons.edit_location_alt_outlined,
                    ),
                    label: Text(
                      _findingPin
                          ? 'Finding address…'
                          : _pin == null
                          ? 'Choose address on map'
                          : 'Edit address on map',
                    ),
                  ),
                ),
                const Divider(height: 32),
                _sectionTitle(context, 'Directory visibility'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    _individual
                        ? 'Show my profile in the public directory'
                        : 'Publish this organization listing',
                  ),
                  subtitle: Text(
                    _individual
                        ? 'A public listing shows your city, role, approximate map area and reported donations. Your email and exact address stay private.'
                        : 'I represent this organization. Anyone can see its name, contact details and office pin. Listings are self-reported.',
                  ),
                  value: _listed,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _listed = value ?? false),
                ),
                if (_listed) ...[
                  if (_individual) ...[
                    _visibility(
                      'Show my name',
                      _showName,
                      (value) => _showName = value,
                    ),
                    _visibility(
                      'Show my blood group',
                      _showGroup,
                      (value) => _showGroup = value,
                    ),
                  ],
                  _visibility(
                    'Show my phone number',
                    _showPhone,
                    (value) => _showPhone = value,
                  ),
                  if (_photo.isNotEmpty)
                    _visibility(
                      'Show my profile photo',
                      _showPhoto,
                      (value) => _showPhoto = value,
                    ),
                ],
                if (_error case final error?) ...[
                  const SizedBox(height: 12),
                  Notice(error, error: true),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _busy || _findingPin || _pickingPhoto
                      ? null
                      : _save,
                  child: Text(_busy ? 'Saving…' : 'Save profile'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
    ),
  );

  Widget _visibility(String title, bool value, ValueChanged<bool> update) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        value: value,
        onChanged: _busy ? null : (value) => setState(() => update(value)),
      );
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({
    required this.initial,
    required this.address,
    required this.city,
    required this.locationService,
    this.suggestedPlace,
  });
  final GeoPoint? initial;
  final String address, city;
  final String? suggestedPlace;
  final LocationService locationService;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  late GeoPoint? _selected = widget.initial;
  late final _address = TextEditingController(text: widget.address);
  late final _city = TextEditingController(text: widget.city);
  final _form = GlobalKey<FormState>();
  bool _locating = false;
  bool _resolving = false;
  String? _error;
  String? _addressHint;
  int _mapRevision = 0;
  int _selection = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initial case final point?) {
      if (widget.address.isEmpty || widget.city.isEmpty) {
        _resolve(point, keepEntered: true);
      }
    }
  }

  @override
  void dispose() {
    _address.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _resolve(GeoPoint point, {bool keepEntered = false}) async {
    final selection = ++_selection;
    setState(() {
      _selected = point;
      _resolving = true;
      _error = null;
      _addressHint = null;
    });
    PakistanPlace? place;
    try {
      place = (await PakistanPlaces.shared).nearby(point).firstOrNull;
    } on Exception {
      // Manual address entry still works with the selected map pin.
    }
    if (!mounted || selection != _selection) return;
    setState(() {
      final coordinates =
          '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
      if (!keepEntered || _address.text.isEmpty) {
        _address.text = place?.label ?? coordinates;
      }
      if (!keepEntered || _city.text.isEmpty) {
        _city.text = place?.name ?? '';
      }
      _addressHint = place == null
          ? 'No nearby address found. Enter the city and edit the coordinates label if needed.'
          : 'Nearest mapped locality. You can add the street or building before confirming. Place data © GeoNames.';
      _resolving = false;
    });
  }

  void _confirm() {
    final point = _selected;
    if (point == null || _form.currentState?.validate() != true) return;
    Navigator.pop(context, (
      point: point,
      address: _address.text.trim(),
      city: _city.text.trim(),
    ));
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _error = null;
    });
    final result = await widget.locationService.locate();
    if (!mounted) return;
    setState(() => _locating = false);
    if (result.point case final point?) {
      _mapRevision++;
      await _resolve(point);
    } else {
      setState(
        () => _error =
            '${result.status.explanation} You can also place the pin on the map.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Choose a location'),
    content: SizedBox(
      width: 620,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.suggestedPlace == null
                  ? 'Tap your location on the map or use your current device location.'
                  : 'Suggested area: ${widget.suggestedPlace}. Move the pin to the correct spot before confirming.',
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: MediaQuery.sizeOf(context).height < 700 ? 200 : 300,
              child: LocationPinMap(
                key: ValueKey(_mapRevision),
                selected: _selected,
                onSelect: (point) {
                  if (!_locating) _resolve(point);
                },
              ),
            ),
            if (_error case final error?) Notice(error, error: true),
            TextButton.icon(
              onPressed: _locating ? null : _locate,
              icon: const Icon(Icons.my_location),
              label: Text(
                _locating ? 'Finding location…' : 'Use device location',
              ),
            ),
            if (_selected != null)
              Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_resolving)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Finding selected address',
                      ),
                    TextFormField(
                      controller: _address,
                      enabled: !_resolving && !_locating,
                      maxLength: 240,
                      decoration: const InputDecoration(
                        labelText: 'Selected address',
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Enter an address or use the pin coordinates.'
                          : null,
                    ),
                    TextFormField(
                      controller: _city,
                      enabled: !_resolving && !_locating,
                      maxLength: 80,
                      decoration: const InputDecoration(
                        labelText: 'City or locality',
                      ),
                      validator: (value) => (value?.trim().length ?? 0) < 2
                          ? 'Enter the city or locality for this pin.'
                          : null,
                    ),
                    if (_addressHint case final hint?) Text(hint),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _selected == null || _locating || _resolving
            ? null
            : _confirm,
        child: const Text('Use this address'),
      ),
    ],
  );
}
