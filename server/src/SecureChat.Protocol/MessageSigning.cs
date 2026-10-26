using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;

namespace SecureChat.Protocol;

/// <summary>
/// The exact bytes a sender signs and every receiver (and the server) verifies.
/// Each field is length-prefixed so that no two different messages produce the same bytes.
/// </summary>
public static class MessageSigning
{
    private static readonly byte[] Domain = "SecureChat/v1/message"u8.ToArray();

    public static byte[] BuildSignedData(MessageType type, string target, byte[] ciphertext, byte[] iv, long timestamp)
    {
        using var buffer = new MemoryStream();
        WriteField(buffer, Domain);
        WriteField(buffer, Encoding.UTF8.GetBytes(type.ToString()));
        WriteField(buffer, Encoding.UTF8.GetBytes(target));
        WriteField(buffer, ciphertext);
        WriteField(buffer, iv);

        Span<byte> ts = stackalloc byte[8];
        BinaryPrimitives.WriteInt64BigEndian(ts, timestamp);
        buffer.Write(ts);

        return buffer.ToArray();
    }

    public static byte[] Sign(RSA privateKey, byte[] signedData) =>
        privateKey.SignData(signedData, HashAlgorithmName.SHA256, RSASignaturePadding.Pss);

    public static bool Verify(RSA publicKey, byte[] signedData, byte[] signature) =>
        publicKey.VerifyData(signedData, signature, HashAlgorithmName.SHA256, RSASignaturePadding.Pss);

    /// <summary>SHA-256(ciphertext || iv) as lowercase hex. This is the value stored in messages.content_hash.</summary>
    public static string ContentHash(byte[] ciphertext, byte[] iv)
    {
        byte[] data = new byte[ciphertext.Length + iv.Length];
        ciphertext.CopyTo(data, 0);
        iv.CopyTo(data, ciphertext.Length);
        return Convert.ToHexStringLower(SHA256.HashData(data));
    }

    private static void WriteField(Stream stream, byte[] value)
    {
        Span<byte> length = stackalloc byte[4];
        BinaryPrimitives.WriteInt32BigEndian(length, value.Length);
        stream.Write(length);
        stream.Write(value);
    }
}
