import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// "Remember me": keeps the credentials in Android's secure storage for 30 days from the sign-in,
/// so the app can sign in again by itself. The password has to be kept because it unlocks the private
/// key and the server asks for it at every login.
///
/// Kept per server [scope] (the server's id); the empty scope is the entry from before there were several servers.
class RememberStore {
  RememberStore({this.scope = '', FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  static const lifetime = Duration(days: 30);

  final String scope;
  final FlutterSecureStorage _storage;

  String get _key => scope.isEmpty ? 'remember' : 'remember/$scope';

  Future<void> save(String username, String password, {DateTime? now}) => _storage.write(
        key: _key,
        value: jsonEncode({
          'username': username,
          'password': password,
          'expiresAt': (now ?? DateTime.now()).add(lifetime).millisecondsSinceEpoch,
        }),
      );

  /// The saved credentials, or null when there are none or the 30 days are over (then they are deleted).
  Future<({String username, String password})?> load({DateTime? now}) async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;

    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final expiresAt = DateTime.fromMillisecondsSinceEpoch(json['expiresAt'] as int);
      if ((now ?? DateTime.now()).isBefore(expiresAt)) {
        return (username: json['username'] as String, password: json['password'] as String);
      }
    } on Object {
      // A damaged entry is treated like an expired one.
    }
    await clear();
    return null;
  }

  Future<void> clear() => _storage.delete(key: _key);
}
