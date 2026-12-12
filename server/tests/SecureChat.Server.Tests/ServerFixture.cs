using System.Security.Cryptography.X509Certificates;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using SecureChat.Server.Data;
using SecureChat.Server.Networking;

namespace SecureChat.Server.Tests;

/// <summary>
/// Runs the real server on a free localhost port with a throwaway PostgreSQL database and CA.
/// Connects to the compose database (docker compose up -d db) unless SECURECHAT_TEST_POSTGRES holds another
/// connection string without a database name. A temporary database is created and dropped.
/// </summary>
public class ServerFixture : IAsyncLifetime
{
    private static readonly string PostgresConnection =
        Environment.GetEnvironmentVariable("SECURECHAT_TEST_POSTGRES")
        ?? "Host=localhost;Username=securechat;Password=securechat-dev";

    private readonly string _dataDirectory = Path.Combine(Path.GetTempPath(), "securechat-tests-" + Guid.NewGuid().ToString("N"));
    private IHost? _host;
    private int _userCounter;

    public int Port { get; private set; }

    public X509Certificate2 CaCertificate { get; private set; } = null!;

    /// <summary>Holds ca.pfx, ca.crt and the client config file.</summary>
    public string DataDirectory => _dataDirectory;

    /// <summary>Extra configuration a derived fixture sets, such as Server:BroadcastToOfflineUsers.</summary>
    protected virtual IEnumerable<KeyValuePair<string, string?>> ExtraSettings => [];

    public async Task InitializeAsync()
    {
        var builder = ServerHost.CreateBuilder([]);
        var settings = new Dictionary<string, string?>
        {
            ["Server:BindAddress"] = "127.0.0.1",
            ["Server:Port"] = "0",
            ["Server:DataDirectory"] = _dataDirectory,
            ["Database:ConnectionString"] = $"{PostgresConnection};Database=securechat_test_{Guid.NewGuid():N}",
        };
        foreach (var (key, value) in ExtraSettings)
        {
            settings[key] = value;
        }
        builder.Configuration.AddInMemoryCollection(settings);
        builder.Logging.ClearProviders();

        _host = builder.Build();
        await ServerHost.InitializeAsync(_host.Services);
        await _host.StartAsync();

        Port = _host.Services.GetRequiredService<ChatServer>().LocalEndPoint.Port;
        CaCertificate = X509Certificate2.CreateFromPem(await File.ReadAllTextAsync(Path.Combine(_dataDirectory, "ca.crt")));
    }

    /// <summary>A username no other test has used.</summary>
    public string NewUsername(string prefix) => $"{prefix}{Interlocked.Increment(ref _userCounter)}";

    public Task<ChatDbContext> CreateDbContextAsync() =>
        _host!.Services.GetRequiredService<IDbContextFactory<ChatDbContext>>().CreateDbContextAsync();

    public async Task DisposeAsync()
    {
        if (_host is not null)
        {
            await _host.StopAsync();
            await using (var db = await CreateDbContextAsync())
            {
                await db.Database.EnsureDeletedAsync();
            }
            _host.Dispose();
        }
        CaCertificate?.Dispose();
        Directory.Delete(_dataDirectory, recursive: true);
    }
}
