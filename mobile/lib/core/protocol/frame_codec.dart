import 'dart:convert';
import 'dart:typed_data';

import 'packet.dart';

/// Frames packets on a byte stream: [4-byte big-endian length][UTF-8 JSON body].
/// Mirrors server/src/SecureChat.Protocol/FrameCodec.cs.
class FrameCodec {
  static const maxFrameBytes = 1024 * 1024;

  static Uint8List encode(Packet packet) {
    final body = utf8.encode(jsonEncode(packet.toJson()));
    final frame = Uint8List(4 + body.length);
    ByteData.sublistView(frame).setInt32(0, body.length, Endian.big);
    frame.setRange(4, frame.length, body);
    return frame;
  }
}

/// Collects incoming chunks and yields whole packets. A chunk may hold part of a
/// frame or several frames.
class FrameDecoder {
  var _pending = Uint8List(0);

  /// Throws [FormatException] when a frame is oversized or its body is not a packet.
  List<Packet> add(List<int> chunk) {
    final data = Uint8List(_pending.length + chunk.length)
      ..setRange(0, _pending.length, _pending)
      ..setRange(_pending.length, _pending.length + chunk.length, chunk);

    final packets = <Packet>[];
    var offset = 0;
    while (data.length - offset >= 4) {
      final size = ByteData.sublistView(data, offset, offset + 4).getInt32(0, Endian.big);
      if (size <= 0 || size > FrameCodec.maxFrameBytes) {
        throw FormatException('Frame length $size is outside 1..${FrameCodec.maxFrameBytes}.');
      }
      if (data.length - offset - 4 < size) break;

      final body = utf8.decode(Uint8List.sublistView(data, offset + 4, offset + 4 + size));
      packets.add(Packet.fromJson(jsonDecode(body) as Map<String, dynamic>));
      offset += 4 + size;
    }

    _pending = Uint8List.sublistView(data, offset);
    return packets;
  }
}
