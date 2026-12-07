import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'account_api.dart';
import 'account_page.dart';
import 'app_brand.dart';
import 'blood_requests.dart';
import 'directory.dart';
import 'donations.dart';
import 'location_service.dart';
import 'member_store.dart';
import 'profile_editor.dart';
import 'profile_page.dart';
import 'ui.dart';
import 'widgets/explore.dart';
import 'widgets/blood_banks_page.dart';
import 'widgets/request_page.dart';
import 'widgets/donor_preferences.dart';
import 'widgets/donation_activity.dart';

bool get _opensBloodBanks => Uri.base.queryParameters['tab'] == 'blood-banks';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BloodlineApp());
}

class BloodlineApp extends StatelessWidget {
  const BloodlineApp({
    super.key,
    this.locationService = const DeviceLocationService(),
  });

  final LocationService locationService;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.fromSeed(
      seedColor: brandRed,
      primary: brandRed,
      primaryContainer: brandTint,
      onPrimaryContainer: brandDeepRed,
      secondaryContainer: brandTint,
      onSecondaryContainer: brandDeepRed,
      surface: brandCanvas,
      onSurface: brandInk,
      onSurfaceVariant: brandMuted,
      outlineVariant: brandBorder,
    );
    final base = ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: brandCanvas,
      fontFamily: 'Manrope',
      useMaterial3: true,
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: brandBorder),
    );
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: base.textTheme.copyWith(
          headlineMedium: const TextStyle(
            color: brandInk,
            fontWeight: FontWeight.w800,
            fontSize: 30,
            height: 1.12,
            letterSpacing: -.9,
          ),
          titleLarge: const TextStyle(
            color: brandInk,
            fontWeight: FontWeight.w800,
            fontSize: 22,
            letterSpacing: -.35,
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xfffffbfa),
          border: fieldBorder,
          enabledBorder: fieldBorder,
          focusedBorder: fieldBorder.copyWith(
            borderSide: const BorderSide(color: brandRed, width: 1.6),
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: brandTint,
          height: 66,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      home: _ConnectionPage(locationService: locationService),
    );
  }
}

class _ConnectionPage extends StatefulWidget {
  const _ConnectionPage({required this.locationService});
  final LocationService locationService;

  @override
  State<_ConnectionPage> createState() => _ConnectionPageState();
}

class _ConnectionPageState extends State<_ConnectionPage> {
  late Future<AppServices> _connection = AppServices.open();

  @override
  Widget build(BuildContext context) => FutureBuilder<AppServices>(
    future: _connection,
    builder: (context, connection) {
      if (connection.hasError) {
        return Scaffold(
          body: SafeArea(
            child: _Failure(
              message: accountMessage(connection.error!),
              retry: () => setState(() => _connection = AppServices.open()),
            ),
          ),
        );
      }
      final services = connection.data;
      if (services == null) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return _AuthGate(
        services: services,
        locationService: widget.locationService,
      );
    },
  );
}

class _AuthGate extends StatefulWidget {
  const _AuthGate({required this.services, required this.locationService});
  final AppServices services;
  final LocationService locationService;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  late final Stream<User?> _users = widget.services.auth.idTokenChanges();
  int _publicTab = _opensBloodBanks ? 1 : 0;

  void _openAccount(BuildContext context, AccountMode mode) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => AccountPage(
          services: widget.services,
          initialMode: mode,
          onSignedIn: () => Navigator.of(routeContext).pop(),
        ),
      ),
    );
  }

  Widget _publicHome(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 12,
      title: BrandMark(compact: MediaQuery.sizeOf(context).width < 380),
      backgroundColor: Colors.white,
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          onPressed: () => _openAccount(context, AccountMode.login),
          child: const Text('Sign in'),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilledButton(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: () => _openAccount(context, AccountMode.register),
            child: const Text('Register'),
          ),
        ),
      ],
    ),
    bottomNavigationBar: sharedBloodRequestId != null
        ? null
        : NavigationBar(
            selectedIndex: _publicTab,
            onDestinationSelected: (index) =>
                setState(() => _publicTab = index),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                label: 'Directory',
              ),
              NavigationDestination(
                icon: Icon(Icons.bloodtype_outlined),
                label: 'Blood Banks',
              ),
            ],
          ),
    body: sharedBloodRequestId != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Surface(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Sign in to view this shared blood request.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => _openAccount(context, AccountMode.login),
                      child: const Text('Sign in to view request'),
                    ),
                  ],
                ),
              ),
            ),
          )
        : _publicTab == 1
        ? SafeArea(
            child: BloodBanksPage(locationService: widget.locationService),
          )
        : SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 30),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1130),
                  child: DirectoryPage(
                    database: widget.services.database,
                    locationService: widget.locationService,
                    savedIds: const {},
                  ),
                ),
              ),
            ),
          ),
  );

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: _users,
    builder: (context, snapshot) => ValueListenableBuilder<bool>(
      valueListenable: widget.services.registering,
      builder: (context, registering, _) {
        final user = widget.services.auth.currentUser;
        if (registering ||
            (snapshot.connectionState != ConnectionState.waiting &&
                user == null)) {
          return _publicHome(context);
        }
        if (user == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return _MemberHome(
          key: ValueKey(user.uid),
          user: user,
          services: widget.services,
          locationService: widget.locationService,
        );
      },
    ),
  );
}

enum _Section {
  directory('Directory', Icons.explore_outlined),
  bloodBanks('Blood Banks', Icons.bloodtype_outlined),
  requests('Requests', Icons.volunteer_activism_outlined),
  saved('Saved', Icons.bookmark_border),
  profile('Profile', Icons.person_outline);

  const _Section(this.label, this.icon);
  final String label;
  final IconData icon;

  static const navigation = [directory, bloodBanks, requests, profile];
}

class _MemberHome extends StatefulWidget {
  const _MemberHome({
    super.key,
    required this.user,
    required this.services,
    required this.locationService,
  });
  final User user;
  final AppServices services;
  final LocationService locationService;

  @override
  State<_MemberHome> createState() => _MemberHomeState();
}

class _MemberHomeState extends State<_MemberHome> {
  late final _store = MemberStore(widget.services.database, widget.user.uid);
  late final _requestStore = BloodRequestStore(
    widget.services.database,
    widget.user.uid,
  );
  late Future<MemberProfile?> _profile = _readProfile();
  _Section _section = sharedBloodRequestId != null
      ? _Section.requests
      : _opensBloodBanks
      ? _Section.bloodBanks
      : _Section.directory;
  late final _visited = {_section};
  int _sentRequestsSignal = 0;
  _Section get _navigationSection =>
      _section == _Section.saved ? _Section.profile : _section;

  void _selectSection(_Section section) {
    if (section == _section) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _section = section;
      _visited.add(section);
    });
  }

  void _openSentRequests() {
    _selectSection(_Section.requests);
    setState(() => _sentRequestsSignal++);
  }

  Future<MemberProfile?> _readProfile() =>
      _store.readProfile().timeout(const Duration(seconds: 20));

  Future<void> _reload() async {
    final pending = _readProfile();
    setState(() => _profile = pending);
    try {
      await pending;
    } catch (_) {
      // The profile gate renders the error and retry action.
    }
  }

  Future<void> _signOut() async {
    try {
      await widget.services.auth.signOut();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(accountMessage(error))));
      }
    }
  }

  Future<void> _saveOrganization(String id, bool save) async {
    await _store.setSaved(id, save);
    if (mounted) await _reload();
  }

  Future<void> _requestDonor(Facility donor, MemberProfile profile) async {
    final posted = await openBloodRequest(
      context,
      _requestStore,
      profile,
      donor: donor,
    );
    if (mounted && posted == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Request sent. Check Requests → Sent.')),
      );
    }
  }

  void _openDonorChats(Facility donor, MemberProfile profile) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DonationActivityPage(
          store: DonationStore(widget.services.database, widget.user.uid),
          profile: profile,
          donorId: donor.id,
          locationService: widget.locationService,
        ),
      ),
    );
  }

  Widget _header({
    required bool showNav,
    required MemberProfile? profile,
    required bool canDelete,
    required bool wide,
  }) => Material(
    color: Colors.white,
    child: Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: brandBorder)),
      ),
      padding: EdgeInsets.symmetric(horizontal: wide ? 28 : 14, vertical: 8),
      child: Row(
        children: [
          const Expanded(
            child: Align(alignment: Alignment.centerLeft, child: BrandMark()),
          ),
          if (showNav && wide)
            for (final item in _Section.navigation)
              Semantics(
                selected: _navigationSection == item,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: _navigationSection == item
                        ? brandRed
                        : brandMuted,
                    backgroundColor: _navigationSection == item
                        ? brandTint
                        : null,
                  ),
                  onPressed: () => _selectSection(item),
                  icon: Icon(item.icon),
                  label: Text(item.label),
                ),
              ),
          if (wide) const Spacer(),
          if (canDelete)
            PopupMenuButton<bool>(
              tooltip: 'Account options',
              onSelected: (delete) {
                if (delete) {
                  showAccountRemoval(context, widget.user, _store);
                } else {
                  _signOut();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: false, child: Text('Sign out')),
                PopupMenuItem(value: true, child: Text('Delete account')),
              ],
            )
          else
            IconButton(
              tooltip: 'Sign out',
              onPressed: _signOut,
              icon: const Icon(Icons.logout, color: brandRed),
            ),
          if (showNav && profile != null)
            IconButton(
              tooltip: 'Messages',
              icon: const Icon(Icons.chat_bubble_outline, color: brandRed),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MessagesPage(
                    store: DonationStore(
                      widget.services.database,
                      widget.user.uid,
                    ),
                    locationService: widget.locationService,
                    savedLocation: profile.point,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _scroll(Widget child, {Object? storageKey, double maxWidth = 1130}) =>
      SingleChildScrollView(
        key: PageStorageKey(storageKey ?? 'onboarding'),
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 30),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    return FutureBuilder<MemberProfile?>(
      future: _profile,
      builder: (context, snapshot) {
        final profile = snapshot.data;
        final waiting =
            snapshot.connectionState == ConnectionState.waiting &&
            profile == null;
        final showNav = profile != null && !snapshot.hasError;
        final Widget content;
        if (snapshot.hasError) {
          content = _Failure(
            message: accountMessage(snapshot.error!),
            retry: _reload,
          );
        } else if (waiting) {
          content = const Center(child: CircularProgressIndicator());
        } else if (profile == null) {
          content = _scroll(
            ProfileEditor(
              store: _store,
              locationService: widget.locationService,
              onSaved: _reload,
            ),
            maxWidth: 600,
          );
        } else {
          content = IndexedStack(
            index: _section.index,
            sizing: StackFit.expand,
            children: [
              for (final section in _Section.values)
                if (_visited.contains(section))
                  ExcludeFocus(
                    key: ValueKey(section),
                    excluding: section != _section,
                    child: section == _Section.bloodBanks
                        ? BloodBanksPage(
                            locationService: widget.locationService,
                            profilePoint: profile.point,
                            profileCity: profile.city,
                          )
                        : _scroll(
                            switch (section) {
                              _Section.directory ||
                              _Section.saved => DirectoryPage(
                                database: widget.services.database,
                                locationService: widget.locationService,
                                savedIds: profile.savedIds,
                                viewerId: widget.user.uid,
                                profilePoint: profile.point,
                                profileCity: profile.city,
                                onSave: _saveOrganization,
                                onRequest: (donor) =>
                                    _requestDonor(donor, profile),
                                onChat: (donor) =>
                                    _openDonorChats(donor, profile),
                                savedOnly: section == _Section.saved,
                                onBack: section == _Section.saved
                                    ? () => _selectSection(_Section.profile)
                                    : null,
                                autoLocate: true,
                              ),
                              _Section.requests => RequestsPage(
                                store: _requestStore,
                                profile: profile,
                                locationService: widget.locationService,
                                sharedRequestId: sharedBloodRequestId,
                                sentRequestsSignal: _sentRequestsSignal,
                              ),
                              _Section.profile => ProfilePage(
                                store: _store,
                                profile: profile,
                                user: widget.user,
                                locationService: widget.locationService,
                                onChanged: _reload,
                                onOpenSaved: () =>
                                    _selectSection(_Section.saved),
                              ),
                              _Section.bloodBanks => const SizedBox.shrink(),
                            },
                            storageKey: section,
                            maxWidth: section == _Section.profile ? 760 : 1130,
                          ),
                  )
                else
                  const SizedBox.shrink(),
            ],
          );
        }
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _header(
                  showNav: showNav,
                  profile: profile,
                  canDelete: profile == null && !waiting && !snapshot.hasError,
                  wide: wide,
                ),
                if (profile?.role == Participation.donor)
                  NearbyAlertMonitor(
                    store: _requestStore,
                    profile: profile!,
                    openRequests: () => _selectSection(_Section.requests),
                  ),
                if (profile != null)
                  RequestDeadlineReminder(
                    store: _requestStore,
                    openRequests: _openSentRequests,
                  ),
                Expanded(child: content),
              ],
            ),
          ),
          bottomNavigationBar: showNav && !wide
              ? NavigationBar(
                  selectedIndex: _Section.navigation.indexOf(
                    _navigationSection,
                  ),
                  onDestinationSelected: (index) =>
                      _selectSection(_Section.navigation[index]),
                  destinations: [
                    for (final item in _Section.navigation)
                      NavigationDestination(
                        icon: Icon(item.icon),
                        label: item.label,
                      ),
                  ],
                )
              : null,
        );
      },
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.message, required this.retry});
  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Surface(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const BrandMark(),
              const SizedBox(height: 14),
              Notice(message, error: true),
              TextButton(onPressed: retry, child: const Text('Try again')),
            ],
          ),
        ),
      ),
    ),
  );
}
