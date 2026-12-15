using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using SecureChat.Protocol;

namespace SecureChat.Benchmarks;

/// <summary>Where the server is and which CA it uses, read from its securechat-server.json.</summary>
public sealed record ServerInfo(string Host, int Port, X509Certificate2 Ca);

/// <summary>
/// A client that speaks the real protocol, like the app: mutual TLS, framed JSON packets, end-to-end encryption.
/// Every DELIVER is timestamped when it is read, handed to <see cref="OnDeliver"/> and then ACKed.
/// </summary>
public sealed class BenchClient : IAsyncDisposable
{
    public const string Password = "benchmark-password";

    private static readonly TimeSpan Timeout = TimeSpan.FromSeconds(60);
    private static readonly ConcurrentDictionary<string, RSA> PublicKeys = new();

    private readonly ServerInfo _server;
    private readonly ConcurrentDictionary<string, TaskCompletionSource<Packet>> _waiting = new();
    private readonly SemaphoreSlim _writeLock = new(1, 1);
    private TcpClient? _tcp;
    private SslStream? _ssl;
    private Task? _reader;
    private int _nextRequestId;

    private BenchClient(ServerInfo server, string username)
    {
        _server = server;
        Username = username;
    }

    public string Username { get; }

    public RSA Key { get; } = RSA.Create(2048);

    public X509Certificate2 Certificate { get; private set; } = null!;

    public UserCertificate PublicCertificate { get; private set; } = null!;

    /// <summary>Called on the read loop for each DELIVER, before the ACK is sent.</summary>
    public Action<DeliverMessage, long>? OnDeliver { get; set; }

    /// <summary>Count from the last PENDING notice.</summary>
    public TaskCompletionSource<int> Pending { get; private set; } = new();

    /// <summary>Creates the key pair and sends REGISTER. Returns the client and the REGISTER round trip.</summary>
    public static async Task<(BenchClient Client, TimeSpan RoundTrip)> RegisterAsync(ServerInfo server, string username)
    {
        var client = new BenchClient(server, username);
        await client.ConnectAsync(certificate: null);
        string csr = new CertificateRequest($"CN={username}", client.Key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1)
            .CreateSigningRequestPem();

        long start = Stopwatch.GetTimestamp();
        var reply = await client.RequestAsync(PacketType.Register, new RegisterRequest(username, Password, csr));
        var elapsed = Stopwatch.GetElapsedTime(start);
        Expect(PacketType.Registered, reply);

        string pem = reply.Read<RegisteredResponse>().CertificatePem;
        using var issued = X509Certificate2.CreateFromPem(pem);
        client.Certificate = issued.CopyWithPrivateKey(client.Key);
        client.PublicCertificate = new UserCertificate(username, pem);
        await client.DisconnectAsync();
        return (client, elapsed);
    }

    /// <summary>TCP connect, mutual TLS handshake and LOGIN until LOGIN_OK. Returns the time it took.</summary>
    public async Task<TimeSpan> LoginAsync()
    {
        Pending = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
        long start = Stopwatch.GetTimestamp();
        await ConnectAsync(Certificate);
        var reply = await RequestAsync(PacketType.Login, new LoginRequest(Username, Password));
        var elapsed = Stopwatch.GetElapsedTime(start);
        Expect(PacketType.LoginOk, reply);
        return elapsed;
    }

    public async Task<Packet> RequestAsync<T>(PacketType type, T payload)
    {
        string id = Interlocked.Increment(ref _nextRequestId).ToString();
        var reply = new TaskCompletionSource<Packet>(TaskCreationOptions.RunContinuationsAsynchronously);
        _waiting[id] = reply;
        await WriteAsync(Packet.Create(type, payload, id));
        return await reply.Task.WaitAsync(Timeout);
    }

    /// <summary>Encrypts and signs <paramref name="text"/> as the app does, for every certificate given.</summary>
    public SendMessageRequest BuildMessage(MessageType type, string target, string text, IReadOnlyList<UserCertificate> recipients)
    {
        var keys = recipients.ToDictionary(r => r.Username, PublicKey);
        var fingerprints = recipients.ToDictionary(r => r.Username, r => CertificateFingerprint.Compute(r.CertificatePem));
        var encrypted = MessageCrypto.Encrypt(text, keys);
        long timestamp = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        byte[] signed = MessageSigning.BuildSignedData(type, target, encrypted.Ciphertext, encrypted.Iv, timestamp);
        return new SendMessageRequest(
            Guid.NewGuid(), target, encrypted.Ciphertext, encrypted.Iv, encrypted.WrappedKeys, fingerprints,
            MessageSigning.Sign(Key, signed), timestamp);
    }

    /// <summary>What a receiving app does: check the hash and signature, then decrypt.</summary>
    public string Open(DeliverMessage message, UserCertificate sender)
    {
        if (MessageSigning.ContentHash(message.Ciphertext, message.Iv) != message.ContentHash)
        {
            throw new InvalidOperationException("content hash mismatch");
        }
        byte[] signed = MessageSigning.BuildSignedData(message.Type, message.Target, message.Ciphertext, message.Iv, message.Timestamp);
        if (!MessageSigning.Verify(PublicKey(sender), signed, message.Signature))
        {
            throw new InvalidOperationException("bad signature");
        }
        return MessageCrypto.Decrypt(Key, message.WrappedKey, message.Ciphertext, message.Iv);
    }

    public static void Expect(PacketType expected, Packet packet)
    {
        if (packet.Type != expected)
        {
            throw new InvalidOperationException($"Expected {expected} but got {packet.Type}: {packet.Payload}");
        }
    }

    private static RSA PublicKey(UserCertificate certificate) =>
        PublicKeys.GetOrAdd(certificate.CertificatePem, pem => X509Certificate2.CreateFromPem(pem).GetRSAPublicKey()!);

    private async Task WriteAsync(Packet packet)
    {
        await _writeLock.WaitAsync();
        try
        {
            await FrameCodec.WriteAsync(_ssl!, packet);
        }
        finally
        {
            _writeLock.Release();
        }
    }

    private async Task ConnectAsync(X509Certificate2? certificate)
    {
        await DisconnectAsync();
        _tcp = new TcpClient { NoDelay = true };
        await _tcp.ConnectAsync(_server.Host, _server.Port);
        _ssl = new SslStream(_tcp.GetStream(), leaveInnerStreamOpen: false);
        await _ssl.AuthenticateAsClientAsync(new SslClientAuthenticationOptions
        {
            TargetHost = _server.Host,
            EnabledSslProtocols = SslProtocols.Tls12 | SslProtocols.Tls13,
            LocalCertificateSelectionCallback = (_, _, _, _, _) => certificate!,
            RemoteCertificateValidationCallback = (_, cert, _, errors) => ValidateServer(cert, errors),
        });
        _reader = Task.Run(ReadLoopAsync);
    }

    private bool ValidateServer(X509Certificate? certificate, SslPolicyErrors errors)
    {
        if (certificate is null || (errors & ~SslPolicyErrors.RemoteCertificateChainErrors) != SslPolicyErrors.None)
        {
            return false;
        }
        using var chain = new X509Chain();
        chain.ChainPolicy.TrustMode = X509ChainTrustMode.CustomRootTrust;
        chain.ChainPolicy.CustomTrustStore.Add(_server.Ca);
        chain.ChainPolicy.RevocationMode = X509RevocationMode.NoCheck;
        return chain.Build(X509CertificateLoader.LoadCertificate(certificate.GetRawCertData()));
    }

    private async Task ReadLoopAsync()
    {
        try
        {
            while (await FrameCodec.ReadAsync(_ssl!) is { } packet)
            {
                long received = Stopwatch.GetTimestamp();
                if (packet.RequestId is not null && _waiting.TryRemove(packet.RequestId, out var reply))
                {
                    reply.SetResult(packet);
                }
                else if (packet.Type == PacketType.Deliver)
                {
                    var message = packet.Read<DeliverMessage>();
                    OnDeliver?.Invoke(message, received);
                    await WriteAsync(Packet.Create(PacketType.Ack, new AckRequest(message.MessageId)));
                }
                else if (packet.Type == PacketType.Pending)
                {
                    Pending.TrySetResult(packet.Read<PendingNotice>().Count);
                }
            }
        }
        catch (Exception ex) when (ex is IOException or ObjectDisposedException or InvalidDataException)
        {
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
