using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

namespace SecureChat.Protocol;

/// <summary>
/// Identifies one certificate: SHA-256 of its DER encoding as lowercase hex. A user's fingerprint changes
/// when they move to a new device, which lets the server spot a message encrypted for their old key.
/// </summary>
public static class CertificateFingerprint
{
    public static string Compute(string certificatePem)
    {
        using var certificate = X509Certificate2.CreateFromPem(certificatePem);
        return Convert.ToHexStringLower(SHA256.HashData(certificate.RawData));
    }
}
