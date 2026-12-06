using System.Security.Cryptography.X509Certificates;
using System.Text;
using Microsoft.EntityFrameworkCore;
using SecureChat.Protocol;
using static SecureChat.Server.Tests.TestClient;

namespace SecureChat.Server.Tests;

/// <summary>End-to-end tests over real TLS sockets. Each test follows one of the sequence diagrams in docs/uml.</summary>
public sealed class ServerTests(ServerFixture server) : IClassFixture<ServerFixture>
{
    // Client config file

    [Fact]
    public void ClientConfigFile_HoldsTheAddressPortAndCa()
    {
        var config = ClientConfigFile.Read(Path.Combine(server.DataDirectory, ClientConfigFile.FileName));

        Assert.Equal(ClientConfigFile.CurrentFormat, config.Format);
        Assert.Equal("localhost", config.Host);
        Assert.Equal(server.Port, config.Port);
        Assert.Equal(server.CaCertificate.ExportCertificatePem().Trim(), config.CaCertificate.Trim());
    }

    [Theory]
    [InlineData(new[] { "localhost", "127.0.0.1", "10.0.2.2" }, null, "10.0.2.2")]
    [InlineData(new[] { "localhost", "chat.example.org", "::1" }, null, "chat.example.org")]
    [InlineData(new string[0], null, "localhost")]
    [InlineData(new[] { "localhost" }, "203.0.113.10", "203.0.113.10")]
    public void PublicHost_DefaultsToTheLastNonLoopbackHostName(string[] hostNames, string? publicHost, string expected)
    {
        var options = new ServerOptions { HostNames = hostNames, PublicHost = publicHost };
        Assert.Equal(expected, options.ResolvePublicHost());
        Assert.Contains(expected, options.CertificateHostNames());
    }

    // 01 - Registration

    [Fact]
    public async Task Register_IssuesClientCertificateSignedByCa()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));

        Assert.Equal($"CN={alice.Username}", alice.Certificate.Subject);
        using var chain = new X509Chain();
        chain.ChainPolicy.TrustMode = X509ChainTrustMode.CustomRootTrust;
        chain.ChainPolicy.CustomTrustStore.Add(server.CaCertificate);
        chain.ChainPolicy.RevocationMode = X509RevocationMode.NoCheck;
        Assert.True(chain.Build(alice.Certificate));
    }

    [Fact]
    public async Task Register_DuplicateUsername_IsRejected()
    {
        string name = server.NewUsername("dup");
        await using var first = await RegisterAsync(server, name);

        await using var second = await RegisterAsync(server, server.NewUsername("other"));
        await second.ConnectAsync(certificate: null);
        var reply = await second.RequestAsync(PacketType.Register, new RegisterRequest(name, "password123", second.CreateCsr(name)));

        AssertError(ErrorCodes.UsernameTaken, reply);
    }

    [Fact]
    public async Task Register_CsrForAnotherName_IsRejected()
    {
        await using var mallory = await RegisterAsync(server, server.NewUsername("mallory"));
        await mallory.ConnectAsync(certificate: null);

        string wanted = server.NewUsername("victim");
        var reply = await mallory.RequestAsync(PacketType.Register, new RegisterRequest(wanted, "password123", mallory.CreateCsr("someone-else")));

        AssertError(ErrorCodes.InvalidCsr, reply);
    }

    // 02 - Login

    [Fact]
    public async Task Login_WithWrongPassword_Fails()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        AssertError(ErrorCodes.AuthFailed, await alice.TryLoginAsync(password: "wrong-password"));
    }

    [Fact]
    public async Task Login_WithAnotherUsersCertificate_Fails()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));

        // Correct password for Alice, but the TLS connection proves Bob's key.
        AssertError(ErrorCodes.AuthFailed, await alice.TryLoginAsync(certificate: bob.Certificate));
    }

    [Fact]
    public async Task Login_WithoutCertificate_Fails()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        AssertError(ErrorCodes.AuthFailed, await alice.TryLoginAsync(noCertificate: true));
    }

    [Fact]
    public async Task Request_BeforeLogin_IsRejected()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await alice.ConnectAsync(alice.Certificate);

        AssertError(ErrorCodes.NotAuthenticated, await alice.RequestAsync(PacketType.GetCert, new GetCertRequest(alice.Username)));
    }

    [Fact]
    public async Task Login_Twice_ClosesTheFirstSession()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await alice.LoginAsync();

        await using var aliceAgain = await RegisterAsync(server, server.NewUsername("tmp"));
        await aliceAgain.ConnectAsync(alice.Certificate);
        AssertType(PacketType.LoginOk, await aliceAgain.RequestAsync(PacketType.Login, new LoginRequest(alice.Username, alice.Password)));

        AssertError(ErrorCodes.LoggedInElsewhere, await alice.WaitForAsync(PacketType.Error));
    }

    // Moving to another device

    [Fact]
    public async Task EnrollDevice_SignsOutTheOldDevice_AndOnlyTheNewKeyCanLogIn()
    {
        await using var oldPhone = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await oldPhone.LoginAsync();
        await bob.LoginAsync();

        await using var newPhone = await EnrollDeviceAsync(server, oldPhone.Username, oldPhone.Password);
        AssertError(ErrorCodes.LoggedInElsewhere, await oldPhone.WaitForAsync(PacketType.Error));

        Assert.Equal(0, (await newPhone.LoginAsync()).Count);
        AssertError(ErrorCodes.DeviceReplaced, await oldPhone.TryLoginAsync());

        // Others now encrypt for the new key.
        var cert = (await bob.RequestAsync(PacketType.GetCert, new GetCertRequest(oldPhone.Username))).Read<CertResponse>();
        Assert.Equal(newPhone.PublicCertificate.CertificatePem, cert.CertificatePem);
    }

    [Fact]
    public async Task EnrollDevice_WithWrongPassword_IsRejectedAndKeepsTheOldCertificate()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var intruder = await RegisterAsync(server, server.NewUsername("tmp"));
        await intruder.ConnectAsync(certificate: null);

        var reply = await intruder.RequestAsync(PacketType.EnrollDevice,
            new EnrollDeviceRequest(alice.Username, "wrong-password", intruder.CreateCsr(alice.Username)));

        AssertError(ErrorCodes.AuthFailed, reply);
        await alice.LoginAsync();
    }

    [Fact]
    public async Task DirectMessage_ForAReplacedCertificate_IsRejectedUntilResentForTheNewOne()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var oldPhone = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();

        // Alice still has the certificate of Bob's old phone, as a client with a cache would.
        var staleBob = oldPhone.PublicCertificate;
        await using var newPhone = await EnrollDeviceAsync(server, oldPhone.Username, oldPhone.Password);
        await newPhone.LoginAsync();

        var stale = alice.BuildMessage(MessageType.Direct, newPhone.Username, "old key", [alice.PublicCertificate, staleBob]);
        var rejected = await alice.RequestAsync(PacketType.SendDirect, stale);
        AssertError(ErrorCodes.CertChanged, rejected);
        Assert.Contains(newPhone.Username, rejected.Read<ErrorResponse>().Message);

        await using (var db = await server.CreateDbContextAsync())
        {
            Assert.False(await db.Messages.AnyAsync(m => m.Id == stale.MessageId));
        }

        // After fetching the certificate again, the same message id goes through and the new phone can read it.
        var fresh = (await alice.RequestAsync(PacketType.GetCert, new GetCertRequest(newPhone.Username))).Read<CertResponse>();
        var retry = alice.BuildMessage(MessageType.Direct, newPhone.Username, "new key",
            [alice.PublicCertificate, new UserCertificate(fresh.Username, fresh.CertificatePem)]) with { MessageId = stale.MessageId };
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendDirect, retry));

        var delivered = (await newPhone.WaitForAsync(PacketType.Deliver)).Read<DeliverMessage>();
        Assert.Equal("new key", newPhone.Open(delivered, alice.PublicCertificate));
    }

    [Fact]
    public async Task GroupMessage_ForAReplacedCertificate_IsRejected()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var oldPhone = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();
        long groupId = (await alice.RequestAsync(PacketType.CreateGroup, new CreateGroupRequest("team", [oldPhone.Username])))
            .Read<GroupCreatedResponse>().GroupId;

        await using var newPhone = await EnrollDeviceAsync(server, oldPhone.Username, oldPhone.Password);

        var stale = alice.BuildMessage(MessageType.Group, groupId.ToString(), "old key", [alice.PublicCertificate, oldPhone.PublicCertificate]);
        AssertError(ErrorCodes.CertChanged, await alice.RequestAsync(PacketType.SendGroup, stale));
    }

    [Fact]
    public async Task Message_WhoseFingerprintsDoNotMatchItsKeys_IsRejected()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();

        var message = alice.BuildMessage(MessageType.Direct, bob.Username, "hi", [alice.PublicCertificate, bob.PublicCertificate]);
        var missingBob = message with
        {
            CertFingerprints = message.CertFingerprints.Where(f => f.Key == alice.Username).ToDictionary(),
        };

        AssertError(ErrorCodes.BadRequest, await alice.RequestAsync(PacketType.SendDirect, missingBob));
    }

    [Fact]
    public async Task GetUsers_ListsOfflineUsersToo()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var offline = await RegisterAsync(server, server.NewUsername("carol"));
        await alice.LoginAsync();

        var reply = await alice.RequestAsync(PacketType.GetUsers, new { });
        AssertType(PacketType.Users, reply);
        var users = reply.Read<UsersResponse>().Users;
        Assert.Contains(alice.Username, users);
        Assert.Contains(offline.Username, users);
    }

    // 03 - Direct message

    [Fact]
    public async Task DirectMessage_ToOnlineUser_IsStoredAsCiphertextUntilAckThenOnlyAsHash()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();
        await bob.LoginAsync();

        var bobCert = await alice.RequestAsync(PacketType.GetCert, new GetCertRequest(bob.Username));
        AssertType(PacketType.Cert, bobCert);
        var recipients = new[] { alice.PublicCertificate, new UserCertificate(bob.Username, bobCert.Read<CertResponse>().CertificatePem) };

        const string text = "Merhaba Bob, bu mesaj uçtan uca şifreli.";
        var message = alice.BuildMessage(MessageType.Direct, bob.Username, text, recipients);
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendDirect, message));

        var delivered = (await bob.WaitForAsync(PacketType.Deliver)).Read<DeliverMessage>();
        Assert.Equal(text, bob.Open(delivered, alice.PublicCertificate));

        // Until Bob ACKs, the full ciphertext is kept so it can be sent again.
        await using (var db = await server.CreateDbContextAsync())
        {
            var stored = await db.Messages.SingleAsync(m => m.Id == message.MessageId);
            Assert.Equal(MessageSigning.ContentHash(message.Ciphertext, message.Iv), stored.ContentHash);
            Assert.NotNull(stored.Ciphertext);
            Assert.DoesNotContain(text, Encoding.UTF8.GetString(stored.Ciphertext));
        }

        await bob.SendAsync(PacketType.Ack, new AckRequest(delivered.MessageId));
        await WaitUntilContentRemovedAsync(message.MessageId);
    }

    [Fact]
    public async Task DirectMessage_WithTamperedCiphertext_IsRejected()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();

        var message = alice.BuildMessage(MessageType.Direct, bob.Username, "original", [alice.PublicCertificate, bob.PublicCertificate]);
        message.Ciphertext[0] ^= 0xFF;

        AssertError(ErrorCodes.BadSignature, await alice.RequestAsync(PacketType.SendDirect, message));
    }

    [Fact]
    public async Task DirectMessage_WithKeysForWrongUsers_IsRejected()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();

        // Forgot the sender's own key.
        var message = alice.BuildMessage(MessageType.Direct, bob.Username, "hi", [bob.PublicCertificate]);

        AssertError(ErrorCodes.KeysMismatch, await alice.RequestAsync(PacketType.SendDirect, message));
    }

    // 06 - Offline delivery

    [Fact]
    public async Task DirectMessage_ToOfflineUser_IsDeliveredAtNextLogin()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();

        const string text = "You were offline when I sent this.";
        var message = alice.BuildMessage(MessageType.Direct, bob.Username, text, [alice.PublicCertificate, bob.PublicCertificate]);
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendDirect, message));

        Assert.Equal(1, (await bob.LoginAsync()).Count);
        var delivered = (await bob.WaitForAsync(PacketType.Deliver)).Read<DeliverMessage>();
        Assert.Equal(text, bob.Open(delivered, alice.PublicCertificate));
        await bob.SendAsync(PacketType.Ack, new AckRequest(delivered.MessageId));

        // Once acknowledged only the hash is kept, and it is not sent again.
        await WaitUntilContentRemovedAsync(message.MessageId);
        await bob.DisconnectAsync();
        Assert.Equal(0, (await bob.LoginAsync()).Count);
    }

    [Fact]
    public async Task UnacknowledgedMessage_IsDeliveredAgain()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();

        var message = alice.BuildMessage(MessageType.Direct, bob.Username, "ack me", [alice.PublicCertificate, bob.PublicCertificate]);
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendDirect, message));

        Assert.Equal(1, (await bob.LoginAsync()).Count);
        await bob.WaitForAsync(PacketType.Deliver);
        await bob.DisconnectAsync();

        Assert.Equal(1, (await bob.LoginAsync()).Count);
    }

    // 04 - Group message

    [Fact]
    public async Task GroupMessage_ReachesEveryMember_AndOutsidersAreRejected()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await using var carol = await RegisterAsync(server, server.NewUsername("carol"));
        await using var eve = await RegisterAsync(server, server.NewUsername("eve"));
        foreach (var c in new[] { alice, bob, carol, eve })
        {
            await c.LoginAsync();
        }

        var created = await alice.RequestAsync(PacketType.CreateGroup, new CreateGroupRequest("proje", [bob.Username, carol.Username]));
        AssertType(PacketType.GroupCreated, created);
        long groupId = created.Read<GroupCreatedResponse>().GroupId;

        var members = await alice.RequestAsync(PacketType.GetGroupMembers, new GetGroupMembersRequest(groupId));
        AssertType(PacketType.Members, members);
        var memberCerts = members.Read<MembersResponse>().Members;
        Assert.Equal(3, memberCerts.Count);

        const string text = "Grup toplantısı yarın 10:00'da.";
        var message = alice.BuildMessage(MessageType.Group, groupId.ToString(), text, memberCerts);
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendGroup, message));

        foreach (var member in new[] { bob, carol })
        {
            var delivered = (await member.WaitForAsync(PacketType.Deliver)).Read<DeliverMessage>();
            Assert.Equal(MessageType.Group, delivered.Type);
            Assert.Equal(text, member.Open(delivered, alice.PublicCertificate));
        }

        // The content stays while Carol has not ACKed, and goes once she has.
        await bob.SendAsync(PacketType.Ack, new AckRequest(message.MessageId));
        await WaitUntilAsync(async () =>
        {
            await using var db = await server.CreateDbContextAsync();
            return await db.MessageRecipients.AnyAsync(r =>
                r.MessageId == message.MessageId && r.Recipient.Username == bob.Username && r.DeliveredAt != null);
        });
        await using (var db = await server.CreateDbContextAsync())
        {
            Assert.NotNull((await db.Messages.SingleAsync(m => m.Id == message.MessageId)).Ciphertext);
            Assert.All(await db.MessageRecipients.Where(r => r.MessageId == message.MessageId).ToListAsync(),
                r => Assert.NotNull(r.WrappedKey));
        }
        await carol.SendAsync(PacketType.Ack, new AckRequest(message.MessageId));
        await WaitUntilContentRemovedAsync(message.MessageId);

        AssertError(ErrorCodes.NotAMember, await eve.RequestAsync(PacketType.GetGroupMembers, new GetGroupMembersRequest(groupId)));
        var intrusion = eve.BuildMessage(MessageType.Group, groupId.ToString(), "let me in", [.. memberCerts, eve.PublicCertificate]);
        AssertError(ErrorCodes.NotAMember, await eve.RequestAsync(PacketType.SendGroup, intrusion));

        var groups = await bob.RequestAsync(PacketType.GetGroups, new { });
        Assert.Contains(groups.Read<GroupsResponse>().Groups, g => g.GroupId == groupId && g.Name == "proje");
    }

    [Fact]
    public async Task GroupMessage_WithStaleMemberList_IsRejected()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await using var carol = await RegisterAsync(server, server.NewUsername("carol"));
        await alice.LoginAsync();

        var created = await alice.RequestAsync(PacketType.CreateGroup, new CreateGroupRequest("team", [bob.Username, carol.Username]));
        long groupId = created.Read<GroupCreatedResponse>().GroupId;

        // Carol is missing from the wrapped keys.
        var message = alice.BuildMessage(MessageType.Group, groupId.ToString(), "hi", [alice.PublicCertificate, bob.PublicCertificate]);

        AssertError(ErrorCodes.MembersChanged, await alice.RequestAsync(PacketType.SendGroup, message));
    }

    // 05 - Broadcast

    [Fact]
    public async Task Broadcast_ForEveryone_ReachesOnlyTheUsersOnlineNow()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var bob = await RegisterAsync(server, server.NewUsername("bob"));
        await using var carol = await RegisterAsync(server, server.NewUsername("carol"));
        await using var dave = await RegisterAsync(server, server.NewUsername("dave"));
        foreach (var c in new[] { alice, bob, carol })
        {
            await c.LoginAsync();
        }

        // GET_CERTS lists every registered user, online or not, so the sender cannot tell who is online.
        var reply = await alice.RequestAsync(PacketType.GetCerts, new { });
        AssertType(PacketType.Certs, reply);
        var listed = reply.Read<CertsResponse>().Users.Select(u => u.Username).ToList();
        Assert.Contains(dave.Username, listed);
        Assert.Contains(bob.Username, listed);

        // The fixture's database also holds other tests' users; encrypt for this test's four.
        const string text = "Herkese merhaba!";
        var message = alice.BuildMessage(MessageType.Broadcast, "*", text,
            [alice.PublicCertificate, bob.PublicCertificate, carol.PublicCertificate, dave.PublicCertificate]);
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendBroadcast, message));

        foreach (var member in new[] { bob, carol })
        {
            var delivered = (await member.WaitForAsync(PacketType.Deliver)).Read<DeliverMessage>();
            Assert.Equal(MessageType.Broadcast, delivered.Type);
            Assert.Equal(text, member.Open(delivered, alice.PublicCertificate));
        }

        // Dave was offline: his key was dropped, so the message is not waiting for him.
        await using (var db = await server.CreateDbContextAsync())
        {
            var recipients = await db.MessageRecipients
                .Where(r => r.MessageId == message.MessageId)
                .Select(r => r.Recipient.Username)
                .ToListAsync();
            Assert.Equal(new[] { alice.Username, bob.Username, carol.Username }.Order(), recipients.Order());
        }
        Assert.Equal(0, (await dave.LoginAsync()).Count);
    }

    [Fact]
    public async Task Broadcast_IgnoresTheStaleCertificateOfAnOfflineUser()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await using var oldPhone = await RegisterAsync(server, server.NewUsername("bob"));
        await alice.LoginAsync();
        await using var newPhone = await EnrollDeviceAsync(server, oldPhone.Username, oldPhone.Password);

        // Bob is offline, so the key for his old certificate is dropped instead of rejected.
        var message = alice.BuildMessage(MessageType.Broadcast, "*", "hi", [alice.PublicCertificate, oldPhone.PublicCertificate]);
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendBroadcast, message));

        // Once he is online, the same mistake is caught.
        await newPhone.LoginAsync();
        var stale = alice.BuildMessage(MessageType.Broadcast, "*", "hi again", [alice.PublicCertificate, oldPhone.PublicCertificate]);
        AssertError(ErrorCodes.CertChanged, await alice.RequestAsync(PacketType.SendBroadcast, stale));
    }

    [Fact]
    public async Task Broadcast_WithNoOtherRecipients_StoresOnlyTheHash()
    {
        await using var alice = await RegisterAsync(server, server.NewUsername("alice"));
        await alice.LoginAsync();

        var message = alice.BuildMessage(MessageType.Broadcast, "*", "nobody else is online", [alice.PublicCertificate]);
        AssertType(PacketType.Sent, await alice.RequestAsync(PacketType.SendBroadcast, message));

        await using var db = await server.CreateDbContextAsync();
        var stored = await db.Messages.Include(m => m.Recipients).SingleAsync(m => m.Id == message.MessageId);
        Assert.Equal(MessageSigning.ContentHash(message.Ciphertext, message.Iv), stored.ContentHash);
        Assert.Null(stored.Ciphertext);
        Assert.Null(stored.Iv);
        Assert.Null(stored.Signature);
        Assert.All(stored.Recipients, r => Assert.Null(r.WrappedKey));
    }

    private static async Task WaitUntilAsync(Func<Task<bool>> condition)
    {
        var deadline = DateTime.UtcNow.AddSeconds(5);
        while (!await condition())
        {
            Assert.True(DateTime.UtcNow < deadline, "Condition was not met within 5 seconds.");
            await Task.Delay(50);
        }
    }

    /// <summary>Waits until only the hash and metadata of the message are left in the database.</summary>
    private async Task WaitUntilContentRemovedAsync(Guid messageId)
    {
        await WaitUntilAsync(async () =>
        {
            await using var db = await server.CreateDbContextAsync();
            var message = await db.Messages.Include(m => m.Recipients).SingleAsync(m => m.Id == messageId);
            return message.Ciphertext is null && message.Iv is null && message.Signature is null
                && message.ContentHash.Length == 64
                && message.Recipients.All(r => r.WrappedKey is null && r.DeliveredAt != null);
        });
    }
}
