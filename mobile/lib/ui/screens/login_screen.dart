import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/protocol/packet.dart';
import '../../core/protocol/payloads.dart';
import '../../l10n/app_localizations.dart';
import '../../services/chat_client.dart';
import '../../state/providers.dart';
import '../../state/servers.dart';
import '../error_text.dart';
import '../widgets/server_rail.dart';
import 'server_settings_screen.dart';

/// Signing in to [server]. Sign in and create account share one form; the button switches between them.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, required this.server});

  final ServerProfile server;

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
  var _enrolling = false;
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
    final sessions = ref.read(sessionsProvider.notifier);
    final serverId = widget.server.id;
    final username = _username.text.trim();
    final password = _password.text;
    try {
      if (_registering) {
        await sessions.register(serverId, username, password, remember: _remember);
        return;
      }
      try {
        await sessions.login(serverId, username, password, remember: _remember);
      } on Object catch (e) {
        // No key here (a new device), or this device's key was replaced by another device's:
        // offer to move the account here, which signs out the other device.
        final otherDevice = e is NoIdentityException || (e is ServerError && e.code == ErrorCodes.deviceReplaced);
        if (!otherDevice || !mounted || !await _confirmNewDevice(username)) rethrow;
        setState(() => _enrolling = true);
        await sessions.login(serverId, username, password, remember: _remember, newDevice: true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(l, e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _enrolling = false;
        });
      }
    }
  }

  Future<bool> _confirmNewDevice(String username) async {
    final l = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.newDeviceTitle),
        content: Text(l.newDeviceBody(username)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l.useThisDevice)),
        ],
      ),
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final server = widget.server;
    final signedOutElsewhere = ref.watch(sessionsProvider.select((s) => s.signedOutElsewhere.contains(server.id)));

    return Scaffold(
      appBar: AppBar(
        leading: const RailToggleButton(),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(server.label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${server.host}:${server.port}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: l.editServer,
            icon: const Icon(Icons.dns_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => ServerSettingsScreen(server: server))),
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
                  if (signedOutElsewhere) ...[
                    const SizedBox(height: 12),
                    Text(l.loggedInElsewhere, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                  ],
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
                  if (_busy && (_registering || _enrolling)) ...[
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
