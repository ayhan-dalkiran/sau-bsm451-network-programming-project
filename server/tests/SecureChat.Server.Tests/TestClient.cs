using System.Collections.Concurrent;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Threading.Channels;
using SecureChat.Protocol;

namespace SecureChat.Server.Tests;

/// <summary>
/// A minimal client that speaks the real protocol: TLS with a client certificate, framed JSON packets,
/// and end-to-end encryption via <see cref="MessageCrypto"/>. Responses are matched to requests by requestId;
/// everything else (DELIVER, PENDING, unsolicited ERROR) is queued as a push.
/// </summary>
public sealed class TestClient : IAsyncDisposable
{
    private static readonly TimeSpan Timeout = TimeSpan.FromSeconds(10);

    private readonly ServerFixture _server;
    private readonly ConcurrentDictionary<string, TaskCompletionSource<Packet>> _waiting = new();
    private Channel<Packet> _pushes = Channel.CreateUnbounded<Packet>();
    private TcpClient? _tcp;
    private SslStream? _ssl;
    private Task? _reader;
    private int _nextRequestId;

    private TestClient(ServerFixture server, string username, string password)
    {
        _server = server;
        Username = username;
        Password = password;
    }

    public string Username { get; }

    public string Password { get; }

    public RSA Key { get; } = RSA.Create(2048);

    /// <summary>Issued by the server's CA, with <see cref="Key"/> attached.</summary>
    public X509Certificate2 Certificate { get; private set; } = null!;

    public UserCertificate PublicCertificate => new(Username, Certificate.ExportCertificatePem());

    /// <summary>A client with a fresh key and no certificate yet, for sending REGISTER by hand.</summary>
    public static TestClient Unregistered(ServerFixture server, string username, string password = "correct-horse") =>
        new(server, username, password);

    /// <summary>Registers a new user over a connection without a client certificate, then disconnects.</summary>
    public static async Task<TestClient> RegisterAsync(ServerFixture server, string username, string password = "correct-horse")
    {
        var client = new TestClient(server, username, password);
        await client.ConnectAsync(certificate: null);

        var reply = await client.RequestAsync(PacketType.Register, new RegisterRequest(username, password, client.CreateCsr(username)));
        AssertType(PacketType.Registered, reply);

        using var issued = X509Certificate2.CreateFromPem(reply.Read<RegisteredResponse>().CertificatePem);
        client.Certificate = issued.CopyWithPrivateKey(client.Key);
        await client.DisconnectAsync();
        return client;
    }

    /// <summary>
    /// A second device for an existing user: a fresh key, enrolled with ENROLL_DEVICE over a connection
    /// without a client certificate, then disconnected.
    /// </summary>
    public static async Task<TestClient> EnrollDeviceAsync(ServerFixture server, string username, string password = "correct-horse")
    {
        var client = new TestClient(server, username, password);
        await client.ConnectAsync(certificate: null);

        var reply = await client.RequestAsync(PacketType.EnrollDevice, new EnrollDeviceRequest(username, password, client.CreateCsr(username)));
        AssertType(PacketType.DeviceEnrolled, reply);

        using var issued = X509Certificate2.CreateFromPem(reply.Read<RegisteredResponse>().CertificatePem);
        client.Certificate = issued.CopyWithPrivateKey(client.Key);
        await client.DisconnectAsync();
        return client;
    }

    public string CreateCsr(string commonName) =>
        new CertificateRequest($"CN={commonName}", Key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1)
            .CreateSigningRequestPem();

    /// <summary>Connects with this user's certificate and logs in. Expects LOGIN_OK followed by PENDING.</summary>
    public async Task<PendingNotice> LoginAsync()
    {
        var reply = await TryLoginAsync();
        AssertType(PacketType.LoginOk, reply);
        return (await WaitForAsync(PacketType.Pending)).Read<PendingNotice>();
    }

    /// <summary>Connects with <paramref name="certificate"/> (default: own) and sends LOGIN. Returns the reply.</summary>
    public async Task<Packet> TryLoginAsync(string? password = null, X509Certificate2? certificate = null, bool noCertificate = false)
    {
        await ConnectAsync(noCertificate ? null : certificate ?? Certificate);
        return await RequestAsync(PacketType.Login, new LoginRequest(Username, password ?? Password));
    }

    public async Task ConnectAsync(X509Certificate2? certificate)
    {
        await DisconnectAsync();
        _pushes = Channel.CreateUnbounded<Packet>();
        _tcp = new TcpClient();
        await _tcp.ConnectAsync(IPAddress.Loopback, _server.Port);
        _ssl = new SslStream(_tcp.GetStream(), leaveInnerStreamOpen: false);

        await _ssl.AuthenticateAsClientAsync(new SslClientAuthenticationOptions
        {
            TargetHost = "localhost",
            EnabledSslProtocols = SslProtocols.Tls12 | SslProtocols.Tls13,
            LocalCertificateSelectionCallback = (_, _, _, _, _) => certificate!,
            RemoteCertificateValidationCallback = (_, cert, _, errors) => ValidateServerCertificate(cert, errors),
        });

        _reader = Task.Run(ReadLoopAsync);
    }

    public async Task<Packet> RequestAsync<T>(PacketType type, T payload)
    {
        string id = Interlocked.Increment(ref _nextRequestId).ToString();
        var reply = new TaskCompletionSource<Packet>(TaskCreationOptions.RunContinuationsAsynchronously);
        _waiting[id] = reply;
        await FrameCodec.WriteAsync(_ssl!, Packet.Create(type, payload, id));
        return await reply.Task.WaitAsync(Timeout);
    }

    /// <summary>Sends without waiting for a reply (ACK, LOGOUT).</summary>
    public Task SendAsync<T>(PacketType type, T payload) => FrameCodec.WriteAsync(_ssl!, Packet.Create(type, payload));

    /// <summary>Returns the next pushed packet of this type, skipping others (e.g. PENDING).</summary>
    public async Task<Packet> WaitForAsync(PacketType type)
    {
        using var cts = new CancellationTokenSource(Timeout);
        while (true)
        {
            var packet = await _pushes.Reader.ReadAsync(cts.Token);
            if (packet.Type == type)
            {
                return packet;
            }
        }
    }

    /// <summary>
    /// Encrypts <paramref name="text"/> for the given recipients and signs it, as a real client would,
    /// naming the certificate each key was wrapped for.
    /// </summary>
    public SendMessageRequest BuildMessage(MessageType type, string target, string text, IEnumerable<UserCertificate> recipients)
    {
        var certificates = recipients.ToList();
        var publicKeys = certificates.ToDictionary(
            r => r.Username,
            r => X509Certificate2.CreateFromPem(r.CertificatePem).GetRSAPublicKey()!);
        var fingerprints = certificates.ToDictionary(r => r.Username, r => CertificateFingerprint.Compute(r.CertificatePem));
        var encrypted = MessageCrypto.Encrypt(text, publicKeys);

        long timestamp = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        byte[] signedData = MessageSigning.BuildSignedData(type, target, encrypted.Ciphertext, encrypted.Iv, timestamp);
        byte[] signature = MessageSigning.Sign(Key, signedData);

        return new SendMessageRequest(
            Guid.NewGuid(), target, encrypted.Ciphertext, encrypted.Iv, encrypted.WrappedKeys, fingerprints, signature, timestamp);
    }

    /// <summary>Verifies the sender's signature and the content hash, then decrypts.</summary>
    public string Open(DeliverMessage message, UserCertificate sender)
    {
        Assert.Equal(sender.Username, message.From);
        Assert.Equal(MessageSigning.ContentHash(message.Ciphertext, message.Iv), message.ContentHash);

        using var senderCert = X509Certificate2.CreateFromPem(sender.CertificatePem);
        byte[] signedData = MessageSigning.BuildSignedData(message.Type, message.Target, message.Ciphertext, message.Iv, message.Timestamp);
        Assert.True(MessageSigning.Verify(senderCert.GetRSAPublicKey()!, signedData, message.Signature), "signature");

        return MessageCrypto.Decrypt(Key, message.WrappedKey, message.Ciphertext, message.Iv);
    }

    public static void AssertType(PacketType expected, Packet packet)
    {
        if (packet.Type != expected)
        {
            Assert.Fail($"Expected {expected} but got {packet.Type}: {packet.Payload}");
        }
    }

    public static void AssertError(string code, Packet packet)
    {
        AssertType(PacketType.Error, packet);
        Assert.Equal(code, packet.Read<ErrorResponse>().Code);
    }

    private bool ValidateServerCertificate(X509Certificate? certificate, SslPolicyErrors errors)
    {
        // Chain errors are expected (the CA is not in the OS store); a name mismatch is not.
        if (certificate is null || (errors & ~SslPolicyErrors.RemoteCertificateChainErrors) != SslPolicyErrors.None)
        {
            return false;
        }
        using var chain = new X509Chain();
        chain.ChainPolicy.TrustMode = X509ChainTrustMode.CustomRootTrust;
        chain.ChainPolicy.CustomTrustStore.Add(_server.CaCertificate);
        chain.ChainPolicy.RevocationMode = X509RevocationMode.NoCheck;
        return chain.Build(X509CertificateLoader.LoadCertificate(certificate.GetRawCertData()));
    }

    private async Task ReadLoopAsync()
    {
        try
        {
            while (await FrameCodec.ReadAsync(_ssl!) is { } packet)
            {
                if (packet.RequestId is not null && _waiting.TryRemove(packet.RequestId, out var reply))
                {
                    reply.SetResult(packet);
                }
                else
                {
                    _pushes.Writer.TryWrite(packet);
                }
            }
        }
        catch (Exception ex) when (ex is IOException or ObjectDisposedException or InvalidDataException)
        {
        }
        finally
        {
            _pushes.Writer.TryComplete();
        }
    }

    public async Task DisconnectAsync()
    {
        if (_ssl is not null)
        {
            await _ssl.DisposeAsync();
        }
        _tcp?.Dispose();
        if (_reader is not null)
        {
            await _reader;
        }
        _ssl = null;
        _tcp = null;
        _reader = null;
    }

    public async ValueTask DisposeAsync()
    {
        await DisconnectAsync();
        Certificate?.Dispose();
        Key.Dispose();
    }
}
