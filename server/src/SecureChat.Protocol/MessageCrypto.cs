using System.Security.Cryptography;
using System.Text;

namespace SecureChat.Protocol;

/// <summary>
/// Client-side end-to-end encryption. The server never calls this; it lives here so every C# client
/// (and the integration tests) encrypt the same way.
/// <para>The message is encrypted once with a random AES-256-GCM key, then that key is wrapped
/// with RSA-OAEP-SHA256 for each recipient.</para>
/// </summary>
public static class MessageCrypto
{
    public const int KeySize = 32;
    public const int NonceSize = 12;
    public const int TagSize = 16;

    public sealed record EncryptedPayload(byte[] Ciphertext, byte[] Iv, Dictionary<string, byte[]> WrappedKeys);

    /// <param name="recipients">Username to public key, including the sender so they can read their own history.</param>
    public static EncryptedPayload Encrypt(string plaintext, IReadOnlyDictionary<string, RSA> recipients)
    {
        byte[] key = RandomNumberGenerator.GetBytes(KeySize);
        byte[] iv = RandomNumberGenerator.GetBytes(NonceSize);
        byte[] plainBytes = Encoding.UTF8.GetBytes(plaintext);

        // Ciphertext layout: [encrypted bytes][16-byte GCM tag]
        byte[] ciphertext = new byte[plainBytes.Length + TagSize];
        using (var aes = new AesGcm(key, TagSize))
        {
            aes.Encrypt(iv, plainBytes, ciphertext.AsSpan(0, plainBytes.Length), ciphertext.AsSpan(plainBytes.Length));
        }

        var wrappedKeys = recipients.ToDictionary(
            r => r.Key,
            r => r.Value.Encrypt(key, RSAEncryptionPadding.OaepSHA256));

        CryptographicOperations.ZeroMemory(key);
        return new EncryptedPayload(ciphertext, iv, wrappedKeys);
    }

    /// <exception cref="CryptographicException">The key cannot be unwrapped or the ciphertext was modified.</exception>
    public static string Decrypt(RSA privateKey, byte[] wrappedKey, byte[] ciphertext, byte[] iv)
    {
        if (ciphertext.Length < TagSize)
        {
            throw new CryptographicException("Ciphertext is shorter than the GCM tag.");
        }

        byte[] key = privateKey.Decrypt(wrappedKey, RSAEncryptionPadding.OaepSHA256);
        try
        {
            int dataLength = ciphertext.Length - TagSize;
            byte[] plainBytes = new byte[dataLength];
            using var aes = new AesGcm(key, TagSize);
            aes.Decrypt(iv, ciphertext.AsSpan(0, dataLength), ciphertext.AsSpan(dataLength), plainBytes);
            return Encoding.UTF8.GetString(plainBytes);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(key);
        }
    }
}
