using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text.Json;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using SecureChat.Protocol;
using SecureChat.Server.Security;
using SecureChat.Server.Services;

namespace SecureChat.Server.Networking;

/// <summary>
/// One connected client: TLS handshake, then a loop that reads packets and answers them in order.
/// Other sessions may push packets (DELIVER, PRESENCE) concurrently through <see cref="SendAsync"/>.
/// </summary>
public sealed class ClientSession(
    TcpClient tcp,
    IOptions<ServerOptions> options,
    CertificateAuthority ca,
    SessionRegistry registry,
    AuthService auth,
    DirectoryService directory,
    MessageRouter router,
    ILogger<ClientSession> logger) : IAsyncDisposable
{
    private readonly ServerOptions _options = options.Value;
    private readonly SemaphoreSlim _writeLock = new(1, 1);
    private readonly CancellationTokenSource _closed = new();
    private readonly string _remote = tcp.Client.RemoteEndPoint?.ToString() ?? "unknown";
    private SslStream? _ssl;

    /// <summary>Null until LOGIN succeeds.</summary>
    public string? Username { get; private set; }

    /// <summary>The certificate the client presented in the TLS handshake, if any. Absent while registering.</summary>
    public X509Certificate2? ClientCertificate { get; private set; }

    public async Task RunAsync(CancellationToken serverStopping)
    {
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(serverStopping, _closed.Token);
        var ct = linked.Token;
        try
        {
            await HandshakeAsync(ct);
            logger.LogInformation("{Remote} connected (client certificate: {Subject})",
                _remote, ClientCertificate?.Subject ?? "none");
            await ReadLoopAsync(ct);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
        }
        catch (AuthenticationException ex)
        {
            logger.LogWarning("{Remote} TLS handshake failed: {Reason}", _remote, ex.Message);
        }
        catch (Exception ex) when (ex is IOException or InvalidDataException or SocketException or ObjectDisposedException)
        {
            logger.LogDebug("{Remote} connection error: {Reason}", _remote, ex.Message);
        }
        catch (Exception ex)
        {
            logger.LogError(ex, "{Remote} session crashed", _remote);
        }
        finally
        {
            await OnClosedAsync();
        }
    }

    /// <summary>
    /// Sends a packet. Never throws: if the client cannot take it within the send timeout,
    /// the session is closed and the message stays pending in the database.
    /// </summary>
    public async Task SendAsync(Packet packet)
    {
        if (_ssl is null || _closed.IsCancellationRequested)
        {
            return;
        }

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(_closed.Token);
        timeout.CancelAfter(TimeSpan.FromSeconds(_options.SendTimeoutSeconds));
        bool locked = false;
        try
        {
            await _writeLock.WaitAsync(timeout.Token);
            locked = true;
            await FrameCodec.WriteAsync(_ssl, packet, timeout.Token);
        }
        catch (Exception ex) when (ex is OperationCanceledException or IOException or ObjectDisposedException or SocketException)
        {
            if (!_closed.IsCancellationRequested)
            {
                logger.LogWarning("{Remote} ({User}) send failed, closing: {Reason}", _remote, Username, ex.Message);
                Close();
            }
        }
        finally
        {
            if (locked)
            {
                _writeLock.Release();
            }
        }
    }

    public void Close()
    {
        try
        {
            _closed.Cancel();
        }
        catch (ObjectDisposedException)
        {
        }
    }

    private async Task HandshakeAsync(CancellationToken ct)
    {
        _ssl = new SslStream(tcp.GetStream(), leaveInnerStreamOpen: false);

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromSeconds(_options.HandshakeTimeoutSeconds));

        await _ssl.AuthenticateAsServerAsync(new SslServerAuthenticationOptions
        {
            ServerCertificate = ca.ServerCertificate,
            EnabledSslProtocols = SslProtocols.Tls12 | SslProtocols.Tls13,
            // Ask for a client certificate, but allow connecting without one so new users can REGISTER.
            // LOGIN refuses a connection without the user's certificate.
            ClientCertificateRequired = true,
            CertificateRevocationCheckMode = X509RevocationMode.NoCheck,
            RemoteCertificateValidationCallback = (_, certificate, _, _) =>
                certificate is null || ca.ValidateClientCertificate(AsCertificate2(certificate)),
        }, timeout.Token);

        if (_ssl.RemoteCertificate is { } remote)
        {
            ClientCertificate = AsCertificate2(remote);
        }
    }

    private async Task ReadLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            Packet? packet;
            try
            {
                packet = await FrameCodec.ReadAsync(_ssl!, _options.MaxFrameBytes, ct);
            }
            catch (JsonException)
            {
                // The whole frame was read, so the stream is still in sync.
                await SendErrorAsync(null, ErrorCodes.BadRequest, "Malformed packet.");
                continue;
            }

            if (packet is null)
            {
                return;
            }
            if (!await HandleAsync(packet, ct))
            {
                return;
            }
        }
    }

    /// <returns>False when the connection should be closed.</returns>
    private async Task<bool> HandleAsync(Packet packet, CancellationToken ct)
    {
        string? id = packet.RequestId;
        try
        {
            switch (packet.Type)
            {
                case PacketType.Register:
                    RequireAnonymous();
                    string certPem = await auth.RegisterAsync(packet.Read<RegisterRequest>(), ct);
                    logger.LogInformation("{Remote} registered {User}", _remote, packet.Read<RegisterRequest>().Username);
                    await SendAsync(Packet.Create(PacketType.Registered, new RegisteredResponse(certPem), id));
                    return true;

                case PacketType.EnrollDevice:
                    RequireAnonymous();
                    await EnrollDeviceAsync(packet.Read<EnrollDeviceRequest>(), id, ct);
                    return true;

                case PacketType.Login:
                    RequireAnonymous();
                    await LoginAsync(packet.Read<LoginRequest>(), id, ct);
                    return true;

                case PacketType.Logout:
                    return false;
            }

            if (Username is null)
            {
                throw new ChatException(ErrorCodes.NotAuthenticated, "Log in first.");
            }

            switch (packet.Type)
            {
                case PacketType.GetCert:
                    var cert = await directory.GetCertificateAsync(packet.Read<GetCertRequest>().Username, ct);
                    await SendAsync(Packet.Create(PacketType.Cert, cert, id));
                    break;

                case PacketType.CreateGroup:
                    long groupId = await directory.CreateGroupAsync(Username, packet.Read<CreateGroupRequest>(), ct);
                    await SendAsync(Packet.Create(PacketType.GroupCreated, new GroupCreatedResponse(groupId), id));
                    break;

                case PacketType.GetGroups:
                    await SendAsync(Packet.Create(PacketType.Groups, await directory.GetGroupsAsync(Username, ct), id));
                    break;

                case PacketType.GetGroupMembers:
                    var members = await directory.GetGroupMembersAsync(Username, packet.Read<GetGroupMembersRequest>().GroupId, ct);
                    await SendAsync(Packet.Create(PacketType.Members, members, id));
                    break;

                case PacketType.GetOnlineUsers:
                    await SendAsync(Packet.Create(PacketType.OnlineUsers, await directory.GetOnlineUsersAsync(ct), id));
                    break;

                case PacketType.GetUsers:
                    await SendAsync(Packet.Create(PacketType.Users, await directory.GetUsersAsync(ct), id));
                    break;

                case PacketType.SendDirect:
                    await SendMessageAsync(MessageType.Direct, packet, ct);
                    break;

                case PacketType.SendGroup:
                    await SendMessageAsync(MessageType.Group, packet, ct);
                    break;

                case PacketType.SendBroadcast:
                    await SendMessageAsync(MessageType.Broadcast, packet, ct);
                    break;

                case PacketType.Ack:
                    await router.AcknowledgeAsync(Username, packet.Read<AckRequest>().MessageId, ct);
                    break;

                default:
                    throw new ChatException(ErrorCodes.BadRequest, $"{packet.Type} is not a request.");
            }
        }
        catch (ChatException ex)
        {
            await SendErrorAsync(id, ex.Code, ex.Message);
            // A failed login or enrollment closes the connection, as in docs/uml/02-login.puml.
            return !(packet.Type is PacketType.Login or PacketType.EnrollDevice
                && ex.Code is ErrorCodes.AuthFailed or ErrorCodes.DeviceReplaced);
        }
        catch (JsonException)
        {
            await SendErrorAsync(id, ErrorCodes.BadRequest, $"Invalid payload for {packet.Type}.");
        }
        catch (Exception ex) when (ex is not OperationCanceledException)
        {
            logger.LogError(ex, "{Remote} ({User}) failed to handle {Type}", _remote, Username, packet.Type);
            await SendErrorAsync(id, ErrorCodes.Internal, "Internal server error.");
        }
        return true;
    }

    /// <summary>
    /// Issues a certificate for the new device's key, then signs out the old device if it is online.
    /// The connection stays anonymous: the client reconnects with the new certificate and logs in.
    /// </summary>
    private async Task EnrollDeviceAsync(EnrollDeviceRequest request, string? requestId, CancellationToken ct)
    {
        string certPem = await auth.EnrollDeviceAsync(request, ct);
        logger.LogInformation("{Remote} enrolled a new device for {User}", _remote, request.Username);
        await SendAsync(Packet.Create(PacketType.DeviceEnrolled, new RegisteredResponse(certPem), requestId));

        if (registry.Get(request.Username) is { } previous)
        {
            await previous.SendErrorAsync(null, ErrorCodes.LoggedInElsewhere, "You signed in on another device.");
            previous.Close();
        }
    }

    private async Task LoginAsync(LoginRequest request, string? requestId, CancellationToken ct)
    {
        await auth.LoginAsync(request, ClientCertificate, ct);
        Username = request.Username;

        if (registry.Add(Username, this) is { } previous)
        {
            await previous.SendErrorAsync(null, ErrorCodes.LoggedInElsewhere, "You logged in from another connection.");
            previous.Close();
        }
        logger.LogInformation("{Remote} logged in as {User}", _remote, Username);

        var others = registry.OnlineUsers().Where(u => u != Username).ToList();
        await SendAsync(Packet.Create(PacketType.LoginOk, new LoginOkResponse(others), requestId));
        await registry.BroadcastAsync(Packet.Create(PacketType.Presence, new PresenceNotice(Username, true)), Username);
        await router.DeliverPendingAsync(this, ct);
    }

    private async Task SendMessageAsync(MessageType type, Packet packet, CancellationToken ct)
    {
        var stored = await router.StoreAsync(Username!, type, packet.Read<SendMessageRequest>(), ct);
        await SendAsync(Packet.Create(PacketType.Sent, new SentResponse(stored.MessageId), packet.RequestId));
        await router.DeliverAsync(stored);
    }

    private void RequireAnonymous()
    {
        if (Username is not null)
        {
            throw new ChatException(ErrorCodes.AlreadyAuthenticated, "Already logged in.");
        }
    }

    private Task SendErrorAsync(string? requestId, string code, string message) =>
        SendAsync(Packet.Create(PacketType.Error, new ErrorResponse(code, message), requestId));

    private async Task OnClosedAsync()
    {
        Close();
        if (Username is not null && registry.Remove(Username, this))
        {
            logger.LogInformation("{Remote} ({User}) disconnected", _remote, Username);
            try
            {
                await auth.UpdateLastSeenAsync(Username, CancellationToken.None);
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Could not update last_seen_at for {User}", Username);
            }
            await registry.BroadcastAsync(Packet.Create(PacketType.Presence, new PresenceNotice(Username, false)), Username);
        }
        else
        {
            logger.LogDebug("{Remote} disconnected", _remote);
        }
    }

    private static X509Certificate2 AsCertificate2(X509Certificate certificate) =>
        certificate as X509Certificate2 ?? X509CertificateLoader.LoadCertificate(certificate.GetRawCertData());

    public async ValueTask DisposeAsync()
    {
        if (_ssl is not null)
        {
            await _ssl.DisposeAsync();
        }
        tcp.Dispose();
        ClientCertificate?.Dispose();
        _closed.Dispose();
    }
}
