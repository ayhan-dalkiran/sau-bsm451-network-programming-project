using Microsoft.EntityFrameworkCore;
using SecureChat.Protocol;
using SecureChat.Server.Data;
using static SecureChat.Server.Tests.TestClient;

namespace SecureChat.Server.Tests;

/// <summary>
/// Fills a server up to <see cref="Validation.MaxUsers"/>. A class fixture belongs to one test class, so this
/// runs against its own server and database and does not affect <see cref="ServerTests"/>.
/// </summary>
public sealed class UserLimitTests(ServerFixture server) : IClassFixture<ServerFixture>
{
    [Fact]
    public async Task Register_StopsAtTheUserLimit_AndABroadcastToEveryoneStillFits()
    {
        await using var alice = await RegisterAsync(server, "alice");

        // Registering hundreds of users over the protocol is slow (PBKDF2), so the database is filled directly,
        // leaving one free place. The fillers reuse Alice's certificate, which is enough for encrypting to them.
        await using (var db = await server.CreateDbContextAsync())
        {
            for (int i = 0; i < Validation.MaxUsers - 2; i++)
            {
                db.Users.Add(new User
                {
                    Username = $"filler{i}",
                    PasswordHash = "unused",
                    CertPem = alice.PublicCertificate.CertificatePem,
                    CertSerial = $"filler-{i}",
                    CreatedAt = DateTime.UtcNow,
                });
            }
            await db.SaveChangesAsync();
        }

        await using var bob = await RegisterAsync(server, "bob");

        await using var carol = Unregistered(server, "carol");
        await carol.ConnectAsync(certificate: null);
        var refused = await carol.RequestAsync(PacketType.Register, new RegisterRequest("carol", carol.Password, carol.CreateCsr("carol")));
        AssertError(ErrorCodes.ServerFull, refused);

        await using (var db = await server.CreateDbContextAsync())
        {
            Assert.Equal(Validation.MaxUsers, await db.Users.CountAsync());
        }

        // With every place taken, a broadcast for all users is the largest message there can be; it must fit.
        await alice.LoginAsync();
        await bob.LoginAsync();
        var everyone = (await alice.RequestAsync(PacketType.GetCerts, new { })).Read<CertsResponse>().Users;
        Assert.Equal(Validation.MaxUsers, everyone.Count);

        string text = new('x', 1000);
        var message = alice.BuildMessage(MessageType.Broadcast, "*", text, everyone);
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendBroadcast, message));
        var delivered = (await bob.WaitForAsync(PacketType.Deliver)).Read<DeliverMessage>();
        Assert.Equal(text, bob.Open(delivered, alice.PublicCertificate));
    }
}
