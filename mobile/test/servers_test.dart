import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:securechat_mobile/state/remember_store.dart';
import 'package:securechat_mobile/state/servers.dart';
import 'package:securechat_mobile/state/settings.dart';
import 'package:securechat_mobile/ui/screens/new_chat_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> containerWith(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final container = ProviderContainer(overrides: [prefsProvider.overrideWithValue(await SharedPreferences.getInstance())]);
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('ServersNotifier', () {
    test('starts empty on a fresh install', () async {
      final c = await containerWith({});
      expect(c.read(serversProvider).servers, isEmpty);
      expect(c.read(serversProvider).active, isNull);
    });

    test('servers survive a restart', () async {
      final c = await containerWith({});
      c.read(serversProvider.notifier).add(name: 'Lab', host: '192.168.1.5', port: 9100, caPem: 'PEM');

      final again = ProviderContainer(overrides: [prefsProvider.overrideWithValue(c.read(prefsProvider))]);
      addTearDown(again.dispose);
      final server = again.read(serversProvider).active!;
      expect((server.name, server.host, server.port, server.caPem), ('Lab', '192.168.1.5', 9100, 'PEM'));
    });

    test('adding switches to the new server; removing the active one falls back to another', () async {
      final c = await containerWith({});
      final servers = c.read(serversProvider.notifier);
      final home = servers.add(name: 'Home', host: 'a', port: 1, caPem: '');
      final school = servers.add(name: '', host: 'b', port: 2, caPem: '');
      expect(c.read(serversProvider).activeId, school);
      expect(c.read(serversProvider).active!.label, 'b');

      servers.select(home);
      expect(c.read(serversProvider).active!.label, 'Home');

      servers.remove(home);
      expect(c.read(serversProvider).activeId, school);
    });
  });

  group('ServerConfigFile', () {
    // A test certificate body; the parser only finds the PEM block, the screen checks it on save.
    const pem = '-----BEGIN CERTIFICATE-----\nMIIBszCCAVmgAwIBAgIUQ0FfVEVTVA==\n-----END CERTIFICATE-----\n';
    String file(Map<String, Object?> fields) => jsonEncode({'format': 'securechat-server/1', ...fields});

    test('reads the file the server writes', () {
      final config = ServerConfigFile.tryParse(
          file({'name': 'Lab', 'host': '203.0.113.10', 'port': 9001, 'caCertificate': pem}))!;
      expect((config.name, config.host, config.port, config.caPem), ('Lab', '203.0.113.10', 9001, pem));
    });

    test('the name is optional', () {
      final config = ServerConfigFile.tryParse(file({'host': 'chat.example.org', 'port': 9000, 'caCertificate': pem}))!;
      expect(config.name, isNull);
    });

    test('a ca.crt or other JSON is not a server file', () {
      expect(ServerConfigFile.tryParse(pem), isNull);
      expect(ServerConfigFile.tryParse('{"host": "x", "port": 1}'), isNull);
      expect(ServerConfigFile.tryParse('[1, 2]'), isNull);
    });

    test('a broken or newer server file is refused', () {
      expect(() => ServerConfigFile.tryParse(file({'host': 'x', 'port': 70000, 'caCertificate': pem})), throwsFormatException);
      expect(() => ServerConfigFile.tryParse(file({'host': 'x', 'port': 9000, 'caCertificate': 'nope'})), throwsFormatException);
      expect(
        () => ServerConfigFile.tryParse(jsonEncode({'format': 'securechat-server/2', 'host': 'x', 'port': 1, 'caCertificate': pem})),
        throwsFormatException,
      );
    });
  });

  group('RememberStore scope', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('keeps each server separate', () async {
      await RememberStore(scope: 'srv1').save('ali', 'pw-1');
      await RememberStore(scope: 'srv2').save('veli', 'pw-2');

      expect((await RememberStore(scope: 'srv1').load())?.username, 'ali');
      expect((await RememberStore(scope: 'srv2').load())?.username, 'veli');

      await RememberStore(scope: 'srv2').clear();
      expect(await RememberStore(scope: 'srv2').load(), isNull);
      expect(await RememberStore(scope: 'srv1').load(), isNotNull);
    });
  });

  test('sortUsers puts online users first, each part alphabetically', () {
    expect(sortUsers(['dan', 'ali', 'cem', 'bora'], {'dan', 'bora'}), ['bora', 'dan', 'ali', 'cem']);
  });
}
