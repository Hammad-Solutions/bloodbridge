import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'account_api.dart';
import 'app_brand.dart';
import 'ui.dart';

enum AccountMode { login, register, reset }

class AccountPage extends StatefulWidget {
  const AccountPage({
    super.key,
    required this.services,
    required this.onSignedIn,
    required this.initialMode,
  });
  final VoidCallback onSignedIn;
  final AccountMode initialMode;
  final AppServices services;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  late AccountMode _mode = widget.initialMode;
  bool _remember = false;
  bool _show = false;
  bool _busy = false;
  bool _error = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _switchMode(AccountMode mode) {
    final email = _email.text;
    _form.currentState?.reset();
    _email.text = email;
    _password.clear();
    _confirmation.clear();
    setState(() {
      _mode = mode;
      _message = null;
      _show = false;
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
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
    final email = _email.text.trim();
    final password = _password.text;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      switch (_mode) {
        case AccountMode.register:
          await widget.services.register(email, password);
          if (!mounted) return;
          TextInput.finishAutofillContext(shouldSave: true);
          _switchMode(AccountMode.login);
          setState(() {
            _error = false;
            _message = 'Account created. Sign in to complete your profile.';
          });
        case AccountMode.login:
          await widget.services.signIn(email, password, _remember);
          if (!mounted) return;
          TextInput.finishAutofillContext(shouldSave: true);
          widget.onSignedIn();
        case AccountMode.reset:
          await widget.services.sendResetLink(email);
          if (!mounted) return;
          setState(() {
            _error = false;
            _message = 'If this email has an account, a password reset link will arrive shortly.';
          });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _message = accountMessage(error);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _formPanel() {
    final registering = _mode == AccountMode.register;
    final resetting = _mode == AccountMode.reset;
    final title = switch (_mode) {
      AccountMode.login => 'Sign in',
      AccountMode.register => 'Create your account',
      AccountMode.reset => 'Reset your password',
    };
    return Surface(
      padding: 20,
      child: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              if (resetting) ...[
                const SizedBox(height: 8),
                const Text(
                  'Enter the email address for your BloodBridge account.',
                ),
              ],
              const SizedBox(height: 18),
              TextFormField(
                enabled: !_busy,
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: resetting
                    ? TextInputAction.done
                    : TextInputAction.next,
                autofillHints: registering
                    ? const [AutofillHints.newUsername, AutofillHints.email]
                    : const [AutofillHints.username, AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'Email address',
                  prefixIcon: Icon(Icons.mail_outline),
                ),
                validator: (value) =>
                    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                        .hasMatch(value?.trim() ?? '')
                    ? null
                    : 'Enter a valid email address.',
                onFieldSubmitted: resetting ? (_) => _submit() : null,
              ),
              if (!resetting) ...[
                const SizedBox(height: 12),
                TextFormField(
                  enabled: !_busy,
                  controller: _password,
                  obscureText: !_show,
                  enableSuggestions: false,
                  autocorrect: false,
                  textInputAction: registering
                      ? TextInputAction.next
                      : TextInputAction.done,
                  autofillHints: [
                    registering
                        ? AutofillHints.newPassword
                        : AutofillHints.password,
                  ],
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    helperText: registering ? 'At least 8 characters' : null,
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _show = !_show),
                      tooltip: _show ? 'Hide password' : 'Show password',
                      icon: Icon(
                        _show
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  ),
                  validator: (value) {
                    if ((value ?? '').isEmpty) return 'Enter your password.';
                    if (registering &&
                        (value!.length < 8 || value.length > 128)) {
                      return 'Enter 8 to 128 characters.';
                    }
                    return null;
                  },
                  onFieldSubmitted: registering ? null : (_) => _submit(),
                ),
              ],
              if (registering) ...[
                const SizedBox(height: 12),
                TextFormField(
                  enabled: !_busy,
                  controller: _confirmation,
                  textInputAction: TextInputAction.done,
                  obscureText: !_show,
                  autofillHints: const [AutofillHints.newPassword],
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Confirm password',
                  ),
                  validator: (value) =>
                      value == _password.text ? null : 'Passwords must match.',
                  onFieldSubmitted: (_) => _submit(),
                ),
              ],
              if (kIsWeb && _mode == AccountMode.login)
                CheckboxListTile(
                  value: _remember,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Keep me signed in on this browser'),
                  onChanged: _busy
                      ? null
                      : (checked) =>
                            setState(() => _remember = checked ?? false),
                ),
              if (_message case final message?) ...[
                const SizedBox(height: 12),
                Notice(message, error: _error),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(
                  _busy
                      ? registering
                            ? 'Creating account…'
                            : resetting
                            ? 'Sending link…'
                            : 'Signing in…'
                      : resetting
                      ? 'Send reset link'
                      : title,
                ),
              ),
              if (_mode == AccountMode.login)
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _switchMode(AccountMode.register),
                      child: const Text('Create account'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _switchMode(AccountMode.reset),
                      child: const Text('Forgot password?'),
                    ),
                  ],
                )
              else
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _switchMode(AccountMode.login),
                  child: const Text('Back to sign in'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: brandCanvas,
    appBar: AppBar(
      title: const Text('BloodBridge account'),
      backgroundColor: brandCanvas,
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: BrandMark()),
                const SizedBox(height: 22),
                _formPanel(),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
