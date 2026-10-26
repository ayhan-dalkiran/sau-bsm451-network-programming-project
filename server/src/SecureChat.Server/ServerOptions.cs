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

    public int MaxFrameBytes { get; set; } = 1024 * 1024;

    public int HandshakeTimeoutSeconds { get; set; } = 10;

    /// <summary>A recipient that does not accept a packet within this time is disconnected.</summary>
    public int SendTimeoutSeconds { get; set; } = 10;
}

public sealed class DatabaseOptions
{
    public const string Section = "Database";

    /// <summary>PostgreSQL (Npgsql) connection string. Required.</summary>
    public string? ConnectionString { get; set; }
}
