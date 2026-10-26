using System.Buffers.Binary;
using System.Text.Json;

namespace SecureChat.Protocol;

/// <summary>
/// Frames packets on a byte stream: [4-byte big-endian length][UTF-8 JSON body].
/// </summary>
public static class FrameCodec
{
    public const int DefaultMaxFrameBytes = 1024 * 1024;

    public static async Task WriteAsync(Stream stream, Packet packet, CancellationToken ct = default)
    {
        byte[] body = JsonSerializer.SerializeToUtf8Bytes(packet, ProtocolJson.Options);
        byte[] frame = new byte[4 + body.Length];
        BinaryPrimitives.WriteInt32BigEndian(frame, body.Length);
        body.CopyTo(frame, 4);

        await stream.WriteAsync(frame, ct);
        await stream.FlushAsync(ct);
    }

    /// <summary>
    /// Reads one packet. Returns null when the peer closed the connection cleanly between frames.
    /// </summary>
    /// <exception cref="InvalidDataException">The frame is too large or the stream ended mid-frame.</exception>
    /// <exception cref="JsonException">The body is not a valid packet.</exception>
    public static async Task<Packet?> ReadAsync(Stream stream, int maxFrameBytes = DefaultMaxFrameBytes, CancellationToken ct = default)
    {
        byte[] header = new byte[4];
        int read = await stream.ReadAtLeastAsync(header, 4, throwOnEndOfStream: false, ct);
        if (read == 0)
        {
            return null;
        }
        if (read < 4)
        {
            throw new InvalidDataException("Connection closed inside a frame header.");
        }

        int length = BinaryPrimitives.ReadInt32BigEndian(header);
        if (length <= 0 || length > maxFrameBytes)
        {
            throw new InvalidDataException($"Frame length {length} is outside 1..{maxFrameBytes}.");
        }

        byte[] body = new byte[length];
        await stream.ReadExactlyAsync(body, ct);

        return JsonSerializer.Deserialize<Packet>(body, ProtocolJson.Options)
            ?? throw new JsonException("Frame body is null.");
    }
}
