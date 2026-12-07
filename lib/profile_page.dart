import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'account_api.dart';
import 'app_brand.dart';
import 'blood_requests.dart';
import 'location_service.dart';
import 'member_store.dart';
import 'profile_editor.dart';
import 'profile_photo.dart';
import 'ui.dart';
import 'widgets/donor_preferences.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    required this.store,
    required this.profile,
    required this.user,
    required this.locationService,
    required this.onChanged,
    required this.onOpenSaved,
  });

  final MemberStore store;
  final MemberProfile profile;
  final User user;
  final LocationService locationService;
  final VoidCallback onChanged;
  final VoidCallback onOpenSaved;

  void _edit(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (page) => Scaffold(
          appBar: AppBar(title: const Text('Profile settings')),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ProfileEditor(
                    store: store,
                    profile: profile,
                    locationService: locationService,
                    onSaved: () {
                      Navigator.pop(page);
                      onChanged();
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isIndividual = profile.kind == AccountKind.individual;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScreenHeading(
          'Your profile',
          'Manage your private details and account preferences.',
        ),
        const SizedBox(height: 15),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProfileAvatar(name: profile.name, photo: profile.photo, size: 64),
              const SizedBox(height: 10),
              Text(profile.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                '${isIndividual ? profile.role.label : profile.kind.label} · ${profile.city}',
                style: const TextStyle(color: brandMuted),
              ),
              const SizedBox(height: 14),
              SelectableText(user.email ?? ''),
              if (profile.phone.isNotEmpty) SelectableText(profile.phone),
              if (!isIndividual && profile.organizationName.isNotEmpty)
                Text(profile.organizationName),
              if (isIndividual) ...[
                const SizedBox(height: 4),
                if (profile.address.isNotEmpty) SelectableText(profile.address),
                const SizedBox(height: 4),
                Text(
                  'Blood group · ${bloodGroups[profile.bloodGroup] ?? 'Unknown'}',
                ),
                if (profile.donationCount case final count?)
                  Text('Times donated · $count (self-reported)'),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _edit(context),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit profile and location'),
              ),
            ],
          ),
        ),
        if (profile.role == Participation.donor) ...[
          const SizedBox(height: 12),
          Surface(
            padding: 0,
            child: ListTile(
              leading: const Icon(
                Icons.notifications_outlined,
                color: brandRed,
              ),
              title: const Text('Availability & alerts'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DonorPreferencesPage(
                    store: BloodRequestStore(store.database, store.uid),
                    profile: profile,
                  ),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Surface(
          padding: 0,
          child: ListTile(
            leading: const Icon(Icons.bookmark_outline, color: brandRed),
            title: const Text('Saved listings'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenSaved,
          ),
        ),
        const SizedBox(height: 12),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Directory visibility',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                profile.listed
                    ? 'Your listing is public. Your email and exact personal address stay private.'
                    : 'Only you can see your profile.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => showAccountRemoval(context, user, store),
            child: const Text('Delete account'),
          ),
        ),
      ],
    );
  }
}

Future<void> showAccountRemoval(
  BuildContext context,
  User user,
  MemberStore store,
) => showDialog<void>(
  context: context,
  builder: (_) => _DeleteAccountDialog(user: user, store: store),
);

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.user, required this.store});
  final User user;
  final MemberStore store;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || _password.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var privateDataRemoved = false;
    try {
      await widget.user.reauthenticateWithCredential(
        EmailAuthProvider.credential(
          email: widget.user.email!,
          password: _password.text,
        ),
      );
      await widget.store.clearPrivateData();
      privateDataRemoved = true;
      await widget.user.delete();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = privateDataRemoved
            ? 'Your private profile was removed. Account deletion did not finish. Enter your password again to retry.'
            : accountMessage(error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Delete your account?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'This permanently removes your login, profile, bookmarks, public listing and requests you posted.',
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _password,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Confirm with your password',
            ),
            onSubmitted: (_) => _delete(),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Notice(error, error: true),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy ? null : _delete,
        child: Text(_busy ? 'Deleting…' : 'Delete account'),
      ),
    ],
  );
}
