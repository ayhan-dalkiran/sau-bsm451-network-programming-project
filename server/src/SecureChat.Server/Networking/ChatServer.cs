using System.Collections.Concurrent;
using System.Net;
using System.Net.Sockets;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using SecureChat.Server.Security;

namespace SecureChat.Server.Networking;

/// <summary>Accepts TCP connections and runs a <see cref="ClientSession"/> for each.</summary>
public sealed class ChatServer(
    IServiceProvider services,
    IOptions<ServerOptions> options,
    CertificateAuthority ca,
    ILogger<ChatServer> logger) : BackgroundService
{
    private readonly ConcurrentDictionary<ClientSession, Task> _sessions = new();
    private TcpListener? _listener;

    /// <summary>The address actually bound. Useful when Port is 0.</summary>
    public IPEndPoint LocalEndPoint => (IPEndPoint)(_listener?.LocalEndpoint
        ?? throw new InvalidOperationException("Server has not started."));

    public override Task StartAsync(CancellationToken cancellationToken)
    {
        var opts = options.Value;
        _listener = new TcpListener(IPAddress.Parse(opts.BindAddress), opts.Port);
        _listener.Start();
        logger.LogInformation("Listening on {EndPoint}", LocalEndPoint);

        var config = ClientConfigFile.Create(opts, ca.RootCertificatePem, LocalEndPoint.Port);
        string configPath = config.Write(opts.DataDirectory);
        logger.LogInformation("Wrote {Path} for clients connecting to {Host}:{Port}", configPath, config.Host, config.Port);
        return base.StartAsync(cancellationToken);
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        while (!stoppingToken.IsCancellationRequested)
        {
            TcpClient tcp;
            try
            {
                tcp = await _listener!.AcceptTcpClientAsync(stoppingToken);
            }
            catch (Exception ex) when (ex is OperationCanceledException
                || (ex is SocketException or ObjectDisposedException && stoppingToken.IsCancellationRequested))
            {
                break;
            }

            var session = ActivatorUtilities.CreateInstance<ClientSession>(services, tcp);
            _sessions[session] = RunSessionAsync(session, stoppingToken);
        }
    }

    public override async Task StopAsync(CancellationToken cancellationToken)
    {
        // Cancel the accept loop first, then close the socket.
        await base.StopAsync(cancellationToken);
        _listener?.Stop();
        await Task.WhenAll(_sessions.Values).WaitAsync(cancellationToken);
    }

    private async Task RunSessionAsync(ClientSession session, CancellationToken stoppingToken)
    {
        // Leave the accept loop before doing any work for this client.
        await Task.Yield();
        try
        {
            await session.RunAsync(stoppingToken);
        }
        finally
        {
            await session.DisposeAsync();
            _sessions.TryRemove(session, out _);
        }
    }
}
