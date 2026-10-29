import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../protocol/frame_codec.dart';
import '../protocol/packet.dart';

/// One TLS connection to the server (UML class ClientConnection). Replies are matched to requests by
/// requestId; everything else (DELIVER, PENDING, PRESENCE and unsolicited ERRORs) goes to [pushes].
class ChatConnection {
  ChatConnection({required this.host, required this.port, required this.caPem});

  static const requestTimeout = Duration(seconds: 10);

  final String host;
  final int port;
  final String caPem;

  final _waiting = <String, Completer<Packet>>{};
  final _pushes = StreamController<Packet>.broadcast();
  final _closed = Completer<void>();
  final _decoder = FrameDecoder();
  SecureSocket? _socket;
  var _nextId = 0;

  Stream<Packet> get pushes => _pushes.stream;

  /// Completes when the connection ends, whichever side ended it.
  Future<void> get closed => _closed.future;

  bool get isOpen => _socket != null && !_closed.isCompleted;

  /// Connects with mutual TLS. Registration connects without a client certificate.
  Future<void> connect({String? certificatePem, String? privateKeyPem}) async {
    final context = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(Uint8List.fromList(caPem.codeUnits));
    if (certificatePem != null && privateKeyPem != null) {
      context
        ..useCertificateChainBytes(Uint8List.fromList(certificatePem.codeUnits))
        ..usePrivateKeyBytes(Uint8List.fromList(privateKeyPem.codeUnits));
    }

    final socket = await SecureSocket.connect(host, port, context: context, timeout: requestTimeout);
    _socket = socket;
    socket.listen(_onData, onError: (_) => _close(), onDone: _close, cancelOnError: true);
  }

  /// Sends a request and waits for its reply. Throws [ServerError] when the server answers with ERROR,
  /// and [TimeoutException] or [SocketException] when the connection fails.
  Future<Packet> request(PacketType type, [Map<String, dynamic> payload = const {}]) async {
    final id = '${++_nextId}';
    final reply = Completer<Packet>();
    _waiting[id] = reply;
    try {
      _write(Packet(type, payload, id));
      final packet = await reply.future.timeout(requestTimeout);
      if (packet.type == PacketType.error) {
        throw ServerError(packet.payload['code'] as String, packet.payload['message'] as String);
      }
      return packet;
    } finally {
      _waiting.remove(id);
    }
  }

  /// Sends without waiting for a reply (ACK, LOGOUT).
  void send(PacketType type, [Map<String, dynamic> payload = const {}]) => _write(Packet(type, payload));

  void _write(Packet packet) {
    final socket = _socket;
    if (socket == null || _closed.isCompleted) {
      throw const SocketException('Not connected.');
    }
    socket.add(FrameCodec.encode(packet));
  }

  void _onData(Uint8List chunk) {
    final List<Packet> packets;
    try {
      packets = _decoder.add(chunk);
    } on FormatException {
      _close();
      return;
    }
    for (final packet in packets) {
      final waiter = packet.requestId == null ? null : _waiting[packet.requestId];
      if (waiter != null && !waiter.isCompleted) {
        waiter.complete(packet);
      } else {
        _pushes.add(packet);
      }
    }
  }

  void _close() {
    if (_closed.isCompleted) return;
    _closed.complete();
    for (final waiter in _waiting.values) {
      if (!waiter.isCompleted) waiter.completeError(const SocketException('Connection closed.'));
    }
    _socket?.destroy();
    _pushes.close();
  }

  Future<void> close() async {
    _close();
  }
}
