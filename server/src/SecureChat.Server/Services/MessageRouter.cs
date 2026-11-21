using System.Globalization;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using SecureChat.Protocol;
using SecureChat.Server.Data;
using SecureChat.Server.Networking;

namespace SecureChat.Server.Services;

/// <summary>
/// Stores and delivers end-to-end encrypted messages. The server never sees plaintext: it checks that the
/// wrapped keys cover exactly the right recipients and that the sender's signature is valid, then stores the
/// ciphertext with its SHA-256 hash. Once every recipient has ACKed, the ciphertext, IV, signature and wrapped
/// keys are removed and only the hash and metadata remain. See docs/uml/03 to 06.
/// </summary>
public sealed class MessageRouter(
    IDbContextFactory<ChatDbContext> dbFactory,
    SessionRegistry registry,
    ILogger<MessageRouter> logger)
{
    public const string BroadcastTarget = "*";

    /// <summary>A message that has been saved and is ready to deliver.</summary>
    /// <param name="AlreadyStored">The client re-sent a message id it had sent before; nothing new was saved.</param>
    public sealed record StoredMessage(
        Guid MessageId,
        string Sender,
        MessageType Type,
        SendMessageRequest Request,
        string ContentHash,
        bool AlreadyStored);

    public async Task<StoredMessage> StoreAsync(string sender, MessageType type, SendMessageRequest request, CancellationToken ct)
    {
        ValidateShape(request);

        await using var db = await dbFactory.CreateDbContextAsync(ct);

        var existing = await db.Messages
            .Where(m => m.Id == request.MessageId)
            .Select(m => new { m.Sender.Username, m.ContentHash })
            .SingleOrDefaultAsync(ct);
        if (existing is not null)
        {
            return existing.Username == sender
                ? new StoredMessage(request.MessageId, sender, type, request, existing.ContentHash, AlreadyStored: true)
                : throw new ChatException(ErrorCodes.DuplicateId, "Message id is already in use.");
        }

        var senderUser = await db.Users.SingleAsync(u => u.Username == sender, ct);
        var (recipients, groupId) = await ResolveRecipientsAsync(db, sender, type, request, ct);

        if (!VerifySignature(senderUser.CertPem, type, request))
        {
            throw new ChatException(ErrorCodes.BadSignature, "Message signature does not verify with the sender's certificate.");
        }

        var now = DateTime.UtcNow;
        string contentHash = MessageSigning.ContentHash(request.Ciphertext, request.Iv);
        // With no recipient besides the sender (a group or broadcast of one), nobody will ever fetch the
        // content, so only the hash is stored.
        bool keepContent = recipients.Any(u => u.Id != senderUser.Id);
        db.Messages.Add(new Message
        {
            Id = request.MessageId,
            Sender = senderUser,
            Type = type,
            Target = request.Target,
            GroupId = groupId,
            Ciphertext = keepContent ? request.Ciphertext : null,
            Iv = keepContent ? request.Iv : null,
            Signature = keepContent ? request.Signature : null,
            ContentHash = contentHash,
            SentAt = request.Timestamp,
            CreatedAt = now,
            Recipients = recipients.Select(u => new MessageRecipient
            {
                Recipient = u,
                WrappedKey = keepContent ? request.WrappedKeys[u.Username] : null,
                // The sender's own copy is for reading history, so it never counts as pending.
                DeliveredAt = u.Id == senderUser.Id ? now : null,
            }).ToList(),
        });
        await db.SaveChangesAsync(ct);

        return new StoredMessage(request.MessageId, sender, type, request, contentHash, AlreadyStored: false);
    }

    /// <summary>Pushes the message to every recipient that is online now. Offline ones get it at their next login.</summary>
    public async Task DeliverAsync(StoredMessage message)
    {
        if (message.AlreadyStored)
        {
            return;
        }

        var sends = new List<Task>();
        foreach (var (username, wrappedKey) in message.Request.WrappedKeys)
        {
            if (username == message.Sender || registry.Get(username) is not { } session)
            {
                continue;
            }
            var deliver = new DeliverMessage(
                message.MessageId, message.Sender, message.Type, message.Request.Target,
                message.Request.Ciphertext, message.Request.Iv, wrappedKey,
                message.Request.Signature, message.Request.Timestamp, message.ContentHash);
            sends.Add(session.SendAsync(Packet.Create(PacketType.Deliver, deliver)));
        }
        await Task.WhenAll(sends);
    }

    /// <summary>Sends PENDING and then every undelivered message, oldest first. See docs/uml/06-offline-delivery.puml.</summary>
    public async Task DeliverPendingAsync(ClientSession session, CancellationToken ct)
    {
        string username = session.Username!;
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        var pending = await db.MessageRecipients
            .Where(r => r.Recipient.Username == username && r.DeliveredAt == null)
            .OrderBy(r => r.Message.CreatedAt)
            // A pending row always has its content; it is only removed once no row is pending.
            .Select(r => new DeliverMessage(
                r.MessageId, r.Message.Sender.Username, r.Message.Type, r.Message.Target,
                r.Message.Ciphertext!, r.Message.Iv!, r.WrappedKey!,
                r.Message.Signature!, r.Message.SentAt, r.Message.ContentHash))
            .ToListAsync(ct);

        await session.SendAsync(Packet.Create(PacketType.Pending, new PendingNotice(pending.Count)));
        foreach (var message in pending)
        {
            await session.SendAsync(Packet.Create(PacketType.Deliver, message));
        }

        if (pending.Count > 0)
        {
            logger.LogInformation("Sent {Count} pending messages to {User}", pending.Count, username);
        }
    }

    public async Task AcknowledgeAsync(string username, Guid messageId, CancellationToken ct)
    {
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        await db.MessageRecipients
            .Where(r => r.MessageId == messageId && r.Recipient.Username == username && r.DeliveredAt == null)
            .ExecuteUpdateAsync(s => s.SetProperty(r => r.DeliveredAt, DateTime.UtcNow), ct);

        // Runs after the ACK update has committed, so when the last two recipients ACK at the same time,
        // the later purge sees both and removes the content.
        await PurgeDeliveredAsync(db, messageId, ct);
    }

    /// <summary>
    /// Removes the ciphertext, IV, signature and wrapped keys of messages that every recipient has ACKed,
    /// keeping only the metadata and content_hash. With no id, it does this for every such message
    /// (used at startup for messages delivered before this rule existed).
    /// </summary>
    public static async Task PurgeDeliveredAsync(ChatDbContext db, Guid? messageId, CancellationToken ct)
    {
        await using var tx = await db.Database.BeginTransactionAsync(ct);

        await db.MessageRecipients
            .Where(r => (messageId == null || r.MessageId == messageId)
                && r.WrappedKey != null
                && !r.Message.Recipients.Any(other => other.DeliveredAt == null))
            .ExecuteUpdateAsync(s => s.SetProperty(r => r.WrappedKey, (byte[]?)null), ct);

        await db.Messages
            .Where(m => (messageId == null || m.Id == messageId)
                && m.Ciphertext != null
                && !m.Recipients.Any(r => r.DeliveredAt == null))
            .ExecuteUpdateAsync(s => s
                .SetProperty(m => m.Ciphertext, (byte[]?)null)
                .SetProperty(m => m.Iv, (byte[]?)null)
                .SetProperty(m => m.Signature, (byte[]?)null), ct);

        await tx.CommitAsync(ct);
    }

    private static void ValidateShape(SendMessageRequest request)
    {
        if (request.Iv.Length != MessageCrypto.NonceSize)
        {
            throw new ChatException(ErrorCodes.BadRequest, $"IV must be {MessageCrypto.NonceSize} bytes.");
        }
        if (request.Ciphertext.Length is < MessageCrypto.TagSize or > Validation.MaxCiphertextBytes)
        {
            throw new ChatException(ErrorCodes.BadRequest,
                $"Ciphertext must be {MessageCrypto.TagSize}-{Validation.MaxCiphertextBytes} bytes.");
        }
        if (request.Signature.Length is 0 or > Validation.MaxSignatureBytes)
        {
            throw new ChatException(ErrorCodes.BadRequest, "Signature is missing or too long.");
        }
        if (request.WrappedKeys.Count is 0 or > Validation.MaxRecipients)
        {
            throw new ChatException(ErrorCodes.BadRequest, $"A message needs 1-{Validation.MaxRecipients} wrapped keys.");
        }
        if (request.WrappedKeys.Values.Any(k => k.Length is 0 or > Validation.MaxWrappedKeyBytes))
        {
            throw new ChatException(ErrorCodes.BadRequest, "A wrapped key is empty or too long.");
        }
    }

    /// <summary>
    /// Works out who must receive the message and checks that WrappedKeys has exactly one key per recipient
    /// (the sender included). Returns the recipient users and, for group messages, the group id.
    /// </summary>
    private static async Task<(List<User> Recipients, long? GroupId)> ResolveRecipientsAsync(
        ChatDbContext db, string sender, MessageType type, SendMessageRequest request, CancellationToken ct)
    {
        var keyOwners = request.WrappedKeys.Keys.ToHashSet(StringComparer.Ordinal);

        switch (type)
        {
            case MessageType.Direct:
            {
                var expected = new HashSet<string>(StringComparer.Ordinal) { sender, request.Target };
                var users = await db.Users.Where(u => expected.Contains(u.Username)).ToListAsync(ct);
                if (users.Count != expected.Count)
                {
                    throw new ChatException(ErrorCodes.UserNotFound, $"User '{request.Target}' does not exist.");
                }
                if (!keyOwners.SetEquals(expected))
                {
                    throw new ChatException(ErrorCodes.KeysMismatch, "Direct messages need wrapped keys for exactly the sender and the recipient.");
                }
                return (users, null);
            }

            case MessageType.Group:
            {
                if (!long.TryParse(request.Target, NumberStyles.None, CultureInfo.InvariantCulture, out long groupId))
                {
                    throw new ChatException(ErrorCodes.BadRequest, "Group target must be a group id.");
                }
                var members = await DirectoryService.LoadMembersAsync(db, groupId, ct);
                if (!members.Any(m => m.Username == sender))
                {
                    throw new ChatException(ErrorCodes.NotAMember, "You are not a member of this group.");
                }
                if (!keyOwners.SetEquals(members.Select(m => m.Username)))
                {
                    throw new ChatException(ErrorCodes.MembersChanged, "Wrapped keys do not match the current group members. Fetch the members again.");
                }
                return (members, groupId);
            }

            case MessageType.Broadcast:
            {
                if (request.Target != BroadcastTarget)
                {
                    throw new ChatException(ErrorCodes.BadRequest, $"Broadcast target must be '{BroadcastTarget}'.");
                }
                if (!keyOwners.Contains(sender))
                {
                    throw new ChatException(ErrorCodes.KeysMismatch, "Include a wrapped key for yourself.");
                }
                // Recipients are whoever the sender saw online. Some may have gone offline since;
                // they still get the message at their next login.
                var users = await db.Users.Where(u => keyOwners.Contains(u.Username)).ToListAsync(ct);
                if (users.Count != keyOwners.Count)
                {
                    var missing = keyOwners.Except(users.Select(u => u.Username));
                    throw new ChatException(ErrorCodes.UserNotFound, $"Unknown users: {string.Join(", ", missing)}.");
                }
                return (users, null);
            }

            default:
                throw new ChatException(ErrorCodes.BadRequest, $"Unknown message type {type}.");
        }
    }

    private static bool VerifySignature(string senderCertPem, MessageType type, SendMessageRequest request)
    {
        using var certificate = X509Certificate2.CreateFromPem(senderCertPem);
        using RSA? publicKey = certificate.GetRSAPublicKey();
        if (publicKey is null)
        {
            return false;
        }

        byte[] signedData = MessageSigning.BuildSignedData(type, request.Target, request.Ciphertext, request.Iv, request.Timestamp);
        try
        {
            return MessageSigning.Verify(publicKey, signedData, request.Signature);
        }
        catch (CryptographicException)
        {
            return false;
        }
    }
}
