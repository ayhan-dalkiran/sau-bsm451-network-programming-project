using System.Net;

namespace SecureChat.Server;

public sealed class ServerOptions
{
    public const string Section = "Server";

    public string BindAddress { get; set; } = "0.0.0.0";

    /// <summary>0 picks a free port (used by tests).</summary>
    public int Port { get; set; } = 9000;

    /// <summary>Holds the CA key (ca.pfx) and the CA certificate for clients (ca.crt). Relative to the working directory.</summary>
    public string DataDirectory { get; set; } = "data";

    /// <summary>
    /// DNS names and IP addresses written into the server certificate. Clients must connect using one of these.
    /// Empty means localhost and 127.0.0.1. (No default here: config binding appends to an initialized array.)
    /// </summary>
    public string[] HostNames { get; set; } = [];

    /// <summary>
    /// Shown as the server's name in the app. Written into the client config file; optional.
    /// </summary>
    public string? Name { get; set; }

    /// <summary>
    /// The address clients connect to, written into the client config file. Defaults to the last
    /// <see cref="HostNames"/> entry that is not localhost or a loopback address. Always added to the server certificate.
    /// </summary>
    public string? PublicHost { get; set; }

    /// <summary>
    /// The port clients connect to, written into the client config file. Defaults to <see cref="Port"/>;
    /// set it when the port is mapped (Docker's CHAT_PORT).
    /// </summary>
    public int? PublicPort { get; set; }

    /// <summary>The names written into the server certificate: <see cref="HostNames"/> plus <see cref="PublicHost"/>.</summary>
    public string[] CertificateHostNames()
    {
        string[] names = HostNames.Length > 0 ? HostNames : ["localhost", "127.0.0.1"];
        return names.Append(ResolvePublicHost()).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
    }

    public string ResolvePublicHost()
    {
        if (!string.IsNullOrWhiteSpace(PublicHost))
        {
            return PublicHost.Trim();
        }
        return HostNames.LastOrDefault(h => !IsLoopback(h)) ?? HostNames.FirstOrDefault() ?? "localhost";
    }

    private static bool IsLoopback(string host) =>
        host.Equals("localhost", StringComparison.OrdinalIgnoreCase)
        || (IPAddress.TryParse(host, out var ip) && IPAddress.IsLoopback(ip));

    public int MaxFrameBytes { get; set; } = 1024 * 1024;

    public int HandshakeTimeoutSeconds { get; set; } = 10;

    /// <summary>A recipient that does not accept a packet within this time is disconnected.</summary>
    public int SendTimeoutSeconds { get; set; } = 10;

    /// <summary>
    /// When false (the default), a broadcast reaches only the users connected when it arrives and the keys of the
    /// others are dropped. When true, every key owner becomes a recipient, and the ones offline get the broadcast
    /// at their next login, like a direct message.
    /// </summary>
    public bool BroadcastToOfflineUsers { get; set; }
}

public sealed class DatabaseOptions
{
    public const string Section = "Database";

    /// <summary>PostgreSQL (Npgsql) connection string. Required.</summary>
    public string? ConnectionString { get; set; }
}
