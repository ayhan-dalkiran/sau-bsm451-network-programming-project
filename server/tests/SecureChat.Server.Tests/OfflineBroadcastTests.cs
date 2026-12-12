using Microsoft.EntityFrameworkCore;
using SecureChat.Protocol;
using static SecureChat.Server.Tests.TestClient;

namespace SecureChat.Server.Tests;

/// <summary>A server started with Server:BroadcastToOfflineUsers = true.</summary>
public sealed class OfflineBroadcastServerFixture : ServerFixture
{
    protected override IEnumerable<KeyValuePair<string, string?>> ExtraSettings =>
        [new("Server:BroadcastToOfflineUsers", "true")];
}

/// <summary>Broadcasts when the server also delivers them to users who are offline. See docs/uml/05 and 06.</summary>
public sealed class OfflineBroadcastTests(OfflineBroadcastServerFixture server) : IClassFixture<OfflineBroadcastServerFixture>
{
    [Fact]
    public async Task Broadcast_ReachesAnOfflineUserAtTheirNextLogin()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await using var dave = await RegisterAsync(server, server.NewUsername("dave"));
        await alice.LoginAsync();
        await bob.LoginAsync();

        const string text = "Herkese merhaba!";
        var message = alice.BuildMessage(MessageType.Broadcast, "*", text,
            [alice.PublicCertificate, bob.PublicCertificate, dave.PublicCertificate]);
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendBroadcast, message));

        var online = (await bob.WaitForAsync(PacketType.Deliver)).Read<DeliverMessage>();
        Assert.Equal(text, bob.Open(online, alice.PublicCertificate));

        await using (var db = await server.CreateDbContextAsync())
        {
            var recipients = await db.MessageRecipients
                .Where(r => r.MessageId == message.MessageId)
                .Select(r => r.Recipient.Username)
                .ToListAsync();
            Assert.Equal(new[] { alice.Username, bob.Username, dave.Username }.Order(), recipients.Order());
        }

        Assert.Equal(1, (await dave.LoginAsync()).Count);
        var pending = (await dave.WaitForAsync(PacketType.Deliver)).Read<DeliverMessage>();
        Assert.Equal(MessageType.Broadcast, pending.Type);
        Assert.Equal(text, dave.Open(pending, alice.PublicCertificate));
    }

    [Fact]
    public async Task Broadcast_RejectsTheStaleCertificateOfAnOfflineUser()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var oldPhone = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();
        await using var newPhone = await EnrollDeviceAsync(server, oldPhone.Username, oldPhone.Password);

        // Bob is offline, but he is a recipient now, so his old certificate is caught.
        var message = alice.BuildMessage(MessageType.Broadcast, "*", "hi", [alice.PublicCertificate, oldPhone.PublicCertificate]);
        AssertError(ErrorCodes.CertChanged, await alice.RequestAsync(PacketType.SendBroadcast, message));
    }
}
