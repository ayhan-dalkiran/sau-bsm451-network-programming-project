import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../error_text.dart';
import 'server_settings_screen.dart';

/// Sign in and create account share one form; the button switches between them.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  static final _usernamePattern = RegExp(r'^[a-z0-9_.-]{3,32}$');

  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  var _registering = false;
  var _busy = false;
  var _remember = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final l = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = ref.read(sessionProvider.notifier);
    try {
      final username = _username.text.trim();
      _registering
          ? await session.register(username, _password.text, remember: _remember)
          : await session.login(username, _password.text, remember: _remember);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(l, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l.appName),
        actions: [
          IconButton(
            tooltip: l.serverSettings,
            icon: const Icon(Icons.dns_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ServerSettingsScreen())),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline, size: 56, color: theme.colorScheme.primary),
                  const SizedBox(height: 8),
                  Text(_registering ? l.createAccount : l.signIn, style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _username,
                    enabled: !_busy,
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(labelText: l.username, helperText: _registering ? l.usernameRule : null),
                    validator: (v) => _usernamePattern.hasMatch(v?.trim() ?? '') ? null : l.usernameRule,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    enabled: !_busy,
                    obscureText: true,
                    onFieldSubmitted: (_) => _submit(),
                    decoration: InputDecoration(labelText: l.password, helperText: _registering ? l.passwordRule : null),
                    validator: (v) => (v ?? '').length >= 8 && v!.length <= 128 ? null : l.passwordRule,
                  ),
                  CheckboxListTile(
                    value: _remember,
                    onChanged: _busy ? null : (v) => setState(() => _remember = v ?? false),
                    title: Text(l.rememberMe),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                          : Text(_registering ? l.createAccount : l.signIn),
                    ),
                  ),
                  if (_busy && _registering) ...[
                    const SizedBox(height: 12),
                    Text(l.generatingKeys, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                  ],
                  TextButton(
                    onPressed: _busy ? null : () => setState(() => _registering = !_registering),
                    child: Text(_registering ? l.switchToSignIn : l.switchToRegister),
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
