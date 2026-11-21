using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Options;
using SecureChat.Server.Data;
using SecureChat.Server.Networking;
using SecureChat.Server.Security;
using SecureChat.Server.Services;

namespace SecureChat.Server;

/// <summary>Wires up the server. Shared by Program.cs and the integration tests.</summary>
public static class ServerHost
{
    public static HostApplicationBuilder CreateBuilder(string[] args)
    {
        var builder = Host.CreateApplicationBuilder(new HostApplicationBuilderSettings
        {
            Args = args,
            // appsettings.json is copied next to the executable, so find it there wherever the server is started from.
            ContentRootPath = AppContext.BaseDirectory,
        });

        builder.Services.Configure<ServerOptions>(builder.Configuration.GetSection(ServerOptions.Section));
        builder.Services.Configure<DatabaseOptions>(builder.Configuration.GetSection(DatabaseOptions.Section));

        builder.Services.AddDbContextFactory<ChatDbContext>((sp, db) =>
        {
            string? connectionString = sp.GetRequiredService<IOptions<DatabaseOptions>>().Value.ConnectionString;
            db.UseNpgsql(string.IsNullOrWhiteSpace(connectionString)
                ? throw new InvalidOperationException("Database:ConnectionString is required.")
                : connectionString);
        });

        builder.Services.AddSingleton<CertificateAuthority>();
        builder.Services.AddSingleton<PasswordHasher>();
        builder.Services.AddSingleton<SessionRegistry>();
        builder.Services.AddSingleton<AuthService>();
        builder.Services.AddSingleton<DirectoryService>();
        builder.Services.AddSingleton<MessageRouter>();
        builder.Services.AddSingleton<ChatServer>();
        builder.Services.AddHostedService(sp => sp.GetRequiredService<ChatServer>());

        return builder;
    }

    /// <summary>Creates the tables if they do not exist and loads (or creates) the CA.</summary>
    public static async Task InitializeAsync(IServiceProvider services, CancellationToken ct = default)
    {
        var server = services.GetRequiredService<IOptions<ServerOptions>>().Value;
        Directory.CreateDirectory(server.DataDirectory);

        var factory = services.GetRequiredService<IDbContextFactory<ChatDbContext>>();
        await using var db = await factory.CreateDbContextAsync(ct);
        await db.Database.EnsureCreatedAsync(ct);

        // EnsureCreated never changes existing tables. Databases created before message content became
        // removable still have NOT NULL on these columns; dropping it again is a no-op.
        await db.Database.ExecuteSqlRawAsync("""
            ALTER TABLE messages
                ALTER COLUMN ciphertext DROP NOT NULL,
                ALTER COLUMN iv DROP NOT NULL,
                ALTER COLUMN signature DROP NOT NULL;
            ALTER TABLE message_recipients
                ALTER COLUMN wrapped_key DROP NOT NULL;
            """, ct);
        await MessageRouter.PurgeDeliveredAsync(db, messageId: null, ct);

        services.GetRequiredService<CertificateAuthority>();
    }
}
