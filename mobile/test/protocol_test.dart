import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:securechat_mobile/core/protocol/frame_codec.dart';
import 'package:securechat_mobile/core/protocol/packet.dart';

void main() {
  test('frame is a 4-byte big-endian length followed by the JSON body', () {
    final frame = FrameCodec.encode(const Packet(PacketType.getCert, {'username': 'bob'}, '7'));
    final length = ByteData.sublistView(frame).getInt32(0, Endian.big);
    expect(length, frame.length - 4);

    final json = jsonDecode(utf8.decode(frame.sublist(4))) as Map<String, dynamic>;
    expect(json['type'], 'GET_CERT');
    expect(json['requestId'], '7');
    expect(json['payload'], {'username': 'bob'});
  });

  test('a payload is always present and requestId is omitted when null', () {
    final json = const Packet(PacketType.logout).toJson();
    expect(json['payload'], isEmpty);
    expect(json.containsKey('requestId'), isFalse);
  });

  test('decoder handles split and coalesced frames', () {
    final a = FrameCodec.encode(const Packet(PacketType.ack, {'messageId': 'x'}));
    final b = FrameCodec.encode(const Packet(PacketType.pending, {'count': 2}));
    final all = Uint8List.fromList([...a, ...b]);

    final decoder = FrameDecoder();
    final got = <Packet>[];
    for (var i = 0; i < all.length; i += 5) {
      got.addAll(decoder.add(all.sublist(i, i + 5 > all.length ? all.length : i + 5)));
    }
    expect(got.map((p) => p.type), [PacketType.ack, PacketType.pending]);
    expect(got[1].payload['count'], 2);
  });

  test('decoder rejects oversized frames', () {
    final header = Uint8List(4)..buffer.asByteData().setInt32(0, FrameCodec.maxFrameBytes + 1, Endian.big);
    expect(() => FrameDecoder().add(header), throwsFormatException);
  });

  test('wire names round-trip for every packet type', () {
    for (final t in PacketType.values) {
      expect(PacketType.parse(t.wire), t);
    }
  });
}
