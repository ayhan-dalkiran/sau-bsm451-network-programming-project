import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/crypto/cert_verifier.dart';
import 'settings.dart';

/// No CA certificate pasted in the server settings.
class CaMissingException implements Exception {
  const CaMissingException();
}

/// A chat server the user has added: where it is and which CA to trust.
class ServerProfile {
  const ServerProfile({required this.id, this.name = '', required this.host, required this.port, this.caPem = ''});

  /// The id of the server configured before the app supported several. Its keys, history and
  /// remembered sign-in keep their old, unscoped names (see KeyStore, LocalDb and RememberStore).
  static const legacyId = '';

  final String id;

  /// Optional display name; [label] falls back to the host.
  final String name;
  final String host;
  final int port;

  /// Pasted CA certificate (the server's ca.crt). Required; the app bundles none.
  final String caPem;

  String get label => name.trim().isEmpty ? host : name.trim();

  /// True when [other] connects to the same place with the same trust anchor.
  bool sameConnection(ServerProfile other) => host == other.host && port == other.port && caPem == other.caPem;

  /// The CA that signs the server and every user certificate, our only trust anchor.
  Future<String> loadCaPem() async {
    if (caPem.trim().isEmpty) throw const CaMissingException();
    return caPem;
  }

  ServerProfile copyWith({String? name, String? host, int? port, String? caPem}) => ServerProfile(
        id: id,
        name: name ?? this.name,
        host: host ?? this.host,
        port: port ?? this.port,
        caPem: caPem ?? this.caPem,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'host': host, 'port': port, 'caPem': caPem};

  factory ServerProfile.fromJson(Map<String, dynamic> json) => ServerProfile(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        host: json['host'] as String,
        port: json['port'] as int,
        caPem: json['caPem'] as String? ?? '',
      );
}

/// The server's securechat-server.json (see ClientConfigFile.cs): its name, the address and port clients
/// connect to, and the CA certificate, so adding a server takes one file.
class ServerConfigFile {
  const ServerConfigFile({this.name, required this.host, required this.port, required this.caPem});

  static const fileName = 'securechat-server.json';
  static const _formatPrefix = 'securechat-server/';
  static const _supportedFormat = 'securechat-server/1';

  final String? name;
  final String host;
  final int port;
  final String caPem;

  /// Returns null when [text] is not a server config file at all (for example a plain ca.crt).
  /// Throws [FormatException] when it is one but cannot be used: a newer format or a missing field.
  static ServerConfigFile? tryParse(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, dynamic>) return null;
    final format = json['format'];
    if (format is! String || !format.startsWith(_formatPrefix)) return null;
    if (format != _supportedFormat) throw FormatException('Unsupported server file format "$format".');

    final host = json['host'];
    final port = json['port'];
    final ca = json['caCertificate'];
    final pem = ca is String ? extractCertificatePem(ca) : null;
    if (host is! String || host.trim().isEmpty || port is! int || port < 1 || port > 65535 || pem == null) {
      throw const FormatException('The server file is missing its host, port or CA certificate.');
    }
    final name = json['name'];
    return ServerConfigFile(
      name: name is String && name.trim().isNotEmpty ? name.trim() : null,
      host: host.trim(),
      port: port,
      caPem: pem,
    );
  }
}

class ServerList {
  const ServerList(this.servers, this.activeId);

  final List<ServerProfile> servers;

  /// The server shown on screen. Null only when there are no servers.
  final String? activeId;

  ServerProfile? byId(String id) => servers.where((s) => s.id == id).firstOrNull;
  ServerProfile? get active => activeId == null ? null : byId(activeId!);
}

/// The user's servers, in the order shown in the server rail. Persisted in SharedPreferences.
class ServersNotifier extends Notifier<ServerList> {
  static const _serversKey = 'servers';
  static const _activeKey = 'active_server';
  static const _uuid = Uuid();

  @override
  ServerList build() {
    final prefs = ref.read(prefsProvider);
    final raw = prefs.getString(_serversKey);
    final servers = raw == null
        ? _migrateSingleServer()
        : (jsonDecode(raw) as List).cast<Map<String, dynamic>>().map(ServerProfile.fromJson).toList();
    final activeId = prefs.getString(_activeKey);
    return ServerList(servers, _validActive(servers, activeId));
  }

  /// Turns the single server of earlier versions into the first profile, keeping its keys and history.
  List<ServerProfile> _migrateSingleServer() {
    final prefs = ref.read(prefsProvider);
    if (!prefs.containsKey('host') && !prefs.containsKey('ca_pem')) return [];

    final server = ServerProfile(
      id: ServerProfile.legacyId,
      // 10.0.2.2 was the default: how the Android emulator reaches the host machine.
      host: prefs.getString('host') ?? '10.0.2.2',
      port: prefs.getInt('port') ?? 9000,
      caPem: prefs.getString('ca_pem') ?? '',
    );
    _save([server], server.id);
    for (final key in ['host', 'port', 'ca_pem']) {
      prefs.remove(key);
    }
    return [server];
  }

  static String? _validActive(List<ServerProfile> servers, String? id) =>
      servers.any((s) => s.id == id) ? id : servers.firstOrNull?.id;

  void _save(List<ServerProfile> servers, String? activeId) {
    final prefs = ref.read(prefsProvider);
    prefs.setString(_serversKey, jsonEncode(servers.map((s) => s.toJson()).toList()));
    activeId == null ? prefs.remove(_activeKey) : prefs.setString(_activeKey, activeId);
  }

  void _set(List<ServerProfile> servers, String? activeId) {
    final active = _validActive(servers, activeId);
    _save(servers, active);
    state = ServerList(List.unmodifiable(servers), active);
  }

  /// Adds a server and switches to it. Returns its id.
  String add({required String name, required String host, required int port, required String caPem}) {
    final server = ServerProfile(id: _uuid.v4(), name: name, host: host, port: port, caPem: caPem);
    _set([...state.servers, server], server.id);
    return server.id;
  }

  void update(ServerProfile server) =>
      _set([for (final s in state.servers) s.id == server.id ? server : s], state.activeId);

  void remove(String id) => _set(state.servers.where((s) => s.id != id).toList(), state.activeId);

  void select(String id) => _set(state.servers, id);
}

final serversProvider = NotifierProvider<ServersNotifier, ServerList>(ServersNotifier.new);
