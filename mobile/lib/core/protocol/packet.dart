import 'dart:typed_data';

/// Mirrors server/src/SecureChat.Protocol/PacketType.cs. The wire name is SCREAMING_SNAKE_CASE.
enum PacketType {
  // Client -> server requests
  register('REGISTER'),
  enrollDevice('ENROLL_DEVICE'),
  login('LOGIN'),
  logout('LOGOUT'),
  getCert('GET_CERT'),
  createGroup('CREATE_GROUP'),
  getGroups('GET_GROUPS'),
  getGroupMembers('GET_GROUP_MEMBERS'),
  getOnlineUsers('GET_ONLINE_USERS'),
  getUsers('GET_USERS'),
  sendDirect('SEND_DIRECT'),
  sendGroup('SEND_GROUP'),
  sendBroadcast('SEND_BROADCAST'),
  ack('ACK'),

  // Server -> client responses (echo the request's requestId)
  registered('REGISTERED'),
  deviceEnrolled('DEVICE_ENROLLED'),
  loginOk('LOGIN_OK'),
  cert('CERT'),
  groupCreated('GROUP_CREATED'),
  groups('GROUPS'),
  members('MEMBERS'),
  onlineUsers('ONLINE_USERS'),
  users('USERS'),
  sent('SENT'),
  error('ERROR'),

  // Server -> client pushes (no requestId)
  deliver('DELIVER'),
  pending('PENDING'),
  presence('PRESENCE');

  const PacketType(this.wire);
  final String wire;

  static PacketType parse(String wire) =>
      PacketType.values.firstWhere((t) => t.wire == wire,
          orElse: () => throw FormatException('Unknown packet type "$wire".'));
}

/// Mirrors MessageType. The JSON form is SCREAMING_SNAKE, but the signed data
/// uses the C# enum name ("Direct"), see MessageSigning.
enum MessageType {
  direct('DIRECT', 'Direct'),
  group('GROUP', 'Group'),
  broadcast('BROADCAST', 'Broadcast');

  const MessageType(this.wire, this.signedName);
  final String wire;
  final String signedName;

  static MessageType parse(String wire) =>
      MessageType.values.firstWhere((t) => t.wire == wire,
          orElse: () => throw FormatException('Unknown message type "$wire".'));
}

/// The envelope for everything sent over the TLS stream: {"type", "payload", "requestId"}.
/// The server requires a payload on every packet, so an empty one is sent as `{}`.
class Packet {
  const Packet(this.type, [this.payload = const {}, this.requestId]);

  final PacketType type;
  final Map<String, dynamic> payload;
  final String? requestId;

  Map<String, dynamic> toJson() => {
        'type': type.wire,
        'payload': payload,
        if (requestId != null) 'requestId': requestId,
      };

  factory Packet.fromJson(Map<String, dynamic> json) => Packet(
        PacketType.parse(json['type'] as String),
        (json['payload'] as Map?)?.cast<String, dynamic>() ?? const {},
        json['requestId'] as String?,
      );
}

/// Thrown when the server answers a request with ERROR {code, message}.
class ServerError implements Exception {
  const ServerError(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

typedef Bytes = Uint8List;
