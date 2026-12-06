import 'dart:convert';
import 'dart:typed_data';

import 'packet.dart';

// Payload shapes for each PacketType (Payloads.cs). Keys are camelCase on the wire.

Uint8List b64d(String value) => base64Decode(value);
String b64e(List<int> value) => base64Encode(value);

class UserCertificate {
  const UserCertificate(this.username, this.certificatePem);
  final String username;
  final String certificatePem;

  factory UserCertificate.fromJson(Map<String, dynamic> json) =>
      UserCertificate(json['username'] as String, json['certificatePem'] as String);
}

class GroupInfo {
  const GroupInfo(this.groupId, this.name, this.members);
  final int groupId;
  final String name;
  final List<String> members;

  factory GroupInfo.fromJson(Map<String, dynamic> json) => GroupInfo(
        json['groupId'] as int,
        json['name'] as String,
        (json['members'] as List).cast<String>(),
      );
}

/// Body of SEND_DIRECT, SEND_GROUP and SEND_BROADCAST.
class SendMessageRequest {
  const SendMessageRequest({
    required this.messageId,
    required this.target,
    required this.ciphertext,
    required this.iv,
    required this.wrappedKeys,
    required this.certFingerprints,
    required this.signature,
    required this.timestamp,
  });

  final String messageId;
  final String target;
  final Uint8List ciphertext;
  final Uint8List iv;
  final Map<String, Uint8List> wrappedKeys;

  /// The same usernames as [wrappedKeys], each mapped to [ParsedCertificate.fingerprint] of the certificate
  /// whose key was used. The server answers CERT_CHANGED if one is no longer that user's certificate.
  final Map<String, String> certFingerprints;
  final Uint8List signature;
  final int timestamp;

  Map<String, dynamic> toJson() => {
        'messageId': messageId,
        'target': target,
        'ciphertext': b64e(ciphertext),
        'iv': b64e(iv),
        'wrappedKeys': wrappedKeys.map((user, key) => MapEntry(user, b64e(key))),
        'certFingerprints': certFingerprints,
        'signature': b64e(signature),
        'timestamp': timestamp,
      };
}

/// A message pushed to this client. [contentHash] is SHA-256(ciphertext || iv) as lowercase hex.
class DeliverMessage {
  const DeliverMessage({
    required this.messageId,
    required this.from,
    required this.type,
    required this.target,
    required this.ciphertext,
    required this.iv,
    required this.wrappedKey,
    required this.signature,
    required this.timestamp,
    required this.contentHash,
  });

  final String messageId;
  final String from;
  final MessageType type;
  final String target;
  final Uint8List ciphertext;
  final Uint8List iv;
  final Uint8List wrappedKey;
  final Uint8List signature;
  final int timestamp;
  final String contentHash;

  factory DeliverMessage.fromJson(Map<String, dynamic> json) => DeliverMessage(
        messageId: json['messageId'] as String,
        from: json['from'] as String,
        type: MessageType.parse(json['type'] as String),
        target: json['target'] as String,
        ciphertext: b64d(json['ciphertext'] as String),
        iv: b64d(json['iv'] as String),
        wrappedKey: b64d(json['wrappedKey'] as String),
        signature: b64d(json['signature'] as String),
        timestamp: json['timestamp'] as int,
        contentHash: json['contentHash'] as String,
      );
}

/// Error codes from ErrorCodes in Payloads.cs.
abstract final class ErrorCodes {
  static const badRequest = 'BAD_REQUEST';
  static const notAuthenticated = 'NOT_AUTHENTICATED';
  static const alreadyAuthenticated = 'ALREADY_AUTHENTICATED';
  static const usernameTaken = 'USERNAME_TAKEN';
  static const serverFull = 'SERVER_FULL';
  static const invalidCsr = 'INVALID_CSR';
  static const authFailed = 'AUTH_FAILED';
  static const userNotFound = 'USER_NOT_FOUND';
  static const groupNotFound = 'GROUP_NOT_FOUND';
  static const notAMember = 'NOT_A_MEMBER';
  static const keysMismatch = 'KEYS_MISMATCH';
  static const membersChanged = 'MEMBERS_CHANGED';
  static const certChanged = 'CERT_CHANGED';
  static const badSignature = 'BAD_SIGNATURE';
  static const duplicateId = 'DUPLICATE_ID';
  static const loggedInElsewhere = 'LOGGED_IN_ELSEWHERE';
  static const deviceReplaced = 'DEVICE_REPLACED';
  static const internal = 'INTERNAL_ERROR';
}
