using System.Net;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using SecureChat.Protocol;

namespace SecureChat.Server.Security;

/// <summary>
/// The project's private CA. It is created on first start and kept in the data directory:
/// <list type="bullet">
/// <item><c>ca.pfx</c>: CA certificate and private key. Keep this secret.</item>
/// <item><c>ca.crt</c>: CA certificate only (PEM), the clients' trust anchor. The app bundles none: users import securechat-server.json or paste this file in the server settings.</item>
/// <item><c>securechat-server.json</c>: the address, port and ca.crt together, for the app to import (see <see cref="ClientConfigFile"/>).</item>
/// </list>
/// A fresh TLS server certificate is issued from the CA on every start.
/// </summary>
public sealed class CertificateAuthority : IDisposable
{
    private const string ServerAuthOid = "1.3.6.1.5.5.7.3.1";
    private const string ClientAuthOid = "1.3.6.1.5.5.7.3.2";
    private const int MinUserKeyBits = 2048;

    private readonly X509Certificate2 _root;
    private readonly X509Certificate2 _rootPublic;

    public CertificateAuthority(IOptions<ServerOptions> options, ILogger<CertificateAuthority> logger)
    {
        var opts = options.Value;
        Directory.CreateDirectory(opts.DataDirectory);

        string pfxPath = Path.Combine(opts.DataDirectory, "ca.pfx");
        if (File.Exists(pfxPath))
        {
            _root = X509CertificateLoader.LoadPkcs12FromFile(pfxPath, password: null);
            logger.LogInformation("Loaded CA {Subject} from {Path}", _root.Subject, pfxPath);
        }
        else
        {
            _root = CreateRoot();
            File.WriteAllBytes(pfxPath, _root.Export(X509ContentType.Pfx));
            if (!OperatingSystem.IsWindows())
            {
                File.SetUnixFileMode(pfxPath, UnixFileMode.UserRead | UnixFileMode.UserWrite);
            }
            logger.LogInformation("Created new CA {Subject} at {Path}", _root.Subject, pfxPath);
        }

        _rootPublic = X509CertificateLoader.LoadCertificate(_root.RawData);
        RootCertificatePath = Path.Combine(opts.DataDirectory, "ca.crt");
        RootCertificatePem = _rootPublic.ExportCertificatePem();
        File.WriteAllText(RootCertificatePath, RootCertificatePem);

        string[] hostNames = opts.CertificateHostNames();
        ServerCertificate = IssueServerCertificate(hostNames);
        logger.LogInformation("Issued server certificate for {HostNames}", string.Join(", ", hostNames));
    }

    public string RootCertificatePath { get; }

    /// <summary>The CA certificate (ca.crt) as PEM.</summary>
    public string RootCertificatePem { get; }

    public X509Certificate2 ServerCertificate { get; }

    /// <summary>
    /// Checks the CSR signature, that its subject is exactly CN=<paramref name="username"/>, and that the key is
    /// RSA of at least 2048 bits (clients need RSA to wrap message keys). Returns a client certificate valid for one year.
    /// </summary>
    public X509Certificate2 SignCsr(string csrPem, string username)
    {
        CertificateRequest csr;
        try
        {
            // Default options verify the CSR's self-signature, proving the client holds the private key.
            csr = CertificateRequest.LoadSigningRequestPem(csrPem, HashAlgorithmName.SHA256);
        }
        catch (Exception ex) when (ex is CryptographicException or ArgumentException)
        {
            throw new ChatException(ErrorCodes.InvalidCsr, "CSR could not be parsed or its signature is invalid.");
        }

        string? commonName = csr.SubjectName.EnumerateRelativeDistinguishedNames()
            .Where(rdn => !rdn.HasMultipleElements && rdn.GetSingleElementType().Value == "2.5.4.3")
            .Select(rdn => rdn.GetSingleElementValue())
            .SingleOrDefault();
        if (commonName != username)
        {
            throw new ChatException(ErrorCodes.InvalidCsr, $"CSR subject must be CN={username}.");
        }

        using RSA? rsa = csr.PublicKey.GetRSAPublicKey();
        if (rsa is null || rsa.KeySize < MinUserKeyBits)
        {
            throw new ChatException(ErrorCodes.InvalidCsr, $"CSR key must be RSA with at least {MinUserKeyBits} bits.");
        }

        // Build a new request so nothing the client put in the CSR (extensions, extra RDNs) is copied over.
        var subject = new X500DistinguishedNameBuilder();
        subject.AddCommonName(username);
        var request = new CertificateRequest(subject.Build(), csr.PublicKey, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(new X509BasicConstraintsExtension(false, false, 0, true));
        request.CertificateExtensions.Add(new X509KeyUsageExtension(
            X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment, true));
        request.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension([new Oid(ClientAuthOid)], false));
        request.CertificateExtensions.Add(new X509SubjectKeyIdentifierExtension(request.PublicKey, false));
        request.CertificateExtensions.Add(X509AuthorityKeyIdentifierExtension.CreateFromCertificate(_root, true, false));

        return Issue(request, TimeSpan.FromDays(365));
    }

    /// <summary>True if the certificate chains to this CA and is a currently valid client certificate.</summary>
    public bool ValidateClientCertificate(X509Certificate2 certificate)
    {
        using var chain = new X509Chain();
        chain.ChainPolicy.TrustMode = X509ChainTrustMode.CustomRootTrust;
        chain.ChainPolicy.CustomTrustStore.Add(_rootPublic);
        chain.ChainPolicy.RevocationMode = X509RevocationMode.NoCheck;
        chain.ChainPolicy.ApplicationPolicy.Add(new Oid(ClientAuthOid));
        return chain.Build(certificate);
    }

    private X509Certificate2 IssueServerCertificate(IEnumerable<string> hostNames)
    {
        using RSA key = RSA.Create(2048);
        var subject = new X500DistinguishedNameBuilder();
        subject.AddCommonName("SecureChat Server");
        var request = new CertificateRequest(subject.Build(), key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);

        var san = new SubjectAlternativeNameBuilder();
        foreach (string name in hostNames)
        {
            if (IPAddress.TryParse(name, out var ip))
            {
                san.AddIpAddress(ip);
            }
            else
            {
                san.AddDnsName(name);
            }
        }
        request.CertificateExtensions.Add(san.Build());
        request.CertificateExtensions.Add(new X509BasicConstraintsExtension(false, false, 0, true));
        request.CertificateExtensions.Add(new X509KeyUsageExtension(
            X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment, true));
        request.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension([new Oid(ServerAuthOid)], false));
        request.CertificateExtensions.Add(new X509SubjectKeyIdentifierExtension(request.PublicKey, false));
        request.CertificateExtensions.Add(X509AuthorityKeyIdentifierExtension.CreateFromCertificate(_root, true, false));

        using X509Certificate2 issued = Issue(request, TimeSpan.FromDays(365));
        using X509Certificate2 withKey = issued.CopyWithPrivateKey(key);
        // Round-trip through PKCS#12: Windows TLS (SChannel) cannot use an ephemeral in-memory key.
        return X509CertificateLoader.LoadPkcs12(withKey.Export(X509ContentType.Pfx), password: null);
    }

    private X509Certificate2 Issue(CertificateRequest request, TimeSpan lifetime)
    {
        var notBefore = DateTimeOffset.UtcNow.AddMinutes(-5);
        var notAfter = notBefore + lifetime;
        if (notAfter > _root.NotAfter)
        {
            notAfter = _root.NotAfter;
        }
        return request.Create(_root, notBefore, notAfter, RandomNumberGenerator.GetBytes(16));
    }

    private static X509Certificate2 CreateRoot()
    {
        using RSA key = RSA.Create(3072);
        var subject = new X500DistinguishedNameBuilder();
        subject.AddCommonName("SecureChat Root CA");
        var request = new CertificateRequest(subject.Build(), key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(new X509BasicConstraintsExtension(true, true, 0, true));
        request.CertificateExtensions.Add(new X509KeyUsageExtension(
            X509KeyUsageFlags.KeyCertSign | X509KeyUsageFlags.CrlSign, true));
        request.CertificateExtensions.Add(new X509SubjectKeyIdentifierExtension(request.PublicKey, false));

        using X509Certificate2 root = request.CreateSelfSigned(DateTimeOffset.UtcNow.AddMinutes(-5), DateTimeOffset.UtcNow.AddYears(10));
        return X509CertificateLoader.LoadPkcs12(root.Export(X509ContentType.Pfx), password: null, X509KeyStorageFlags.Exportable);
    }

    public void Dispose()
    {
        ServerCertificate.Dispose();
        _rootPublic.Dispose();
        _root.Dispose();
    }
}
