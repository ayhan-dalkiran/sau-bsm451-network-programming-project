using SecureChat.Protocol;

namespace SecureChat.Server.Data;

// Mirrors docs/uml/08-database-er.puml. All timestamps are UTC.

public sealed class User
{
    public long Id { get; set; }
    public required string Username { get; set; }
    public required string PasswordHash { get; set; }
    public required string CertPem { get; set; }
    public required string CertSerial { get; set; }
    public DateTime CreatedAt { get; set; }
    public DateTime? LastSeenAt { get; set; }
}

public sealed class ChatGroup
{
    public long Id { get; set; }
    public required string Name { get; set; }
    public long OwnerId { get; set; }
    public User Owner { get; set; } = null!;
    public DateTime CreatedAt { get; set; }
    public List<GroupMember> Members { get; set; } = [];
}

public sealed class GroupMember
{
    public long GroupId { get; set; }
    public ChatGroup Group { get; set; } = null!;
    public long UserId { get; set; }
    public User User { get; set; } = null!;
    public DateTime JoinedAt { get; set; }
}

public sealed class Message
{
    public Guid Id { get; set; }
    public long SenderId { get; set; }
    public User Sender { get; set; } = null!;
    public MessageType Type { get; set; }

    /// <summary>Recipient username, group id or "*", exactly as the sender signed it.</summary>
    public required string Target { get; set; }

    public long? GroupId { get; set; }
    public ChatGroup? Group { get; set; }

    // Ciphertext, Iv and Signature are kept only while some recipient has not ACKed the message.
    // After that they are set to null and only ContentHash remains. See MessageRouter.PurgeDeliveredAsync.
    public byte[]? Ciphertext { get; set; }
    public byte[]? Iv { get; set; }
    public byte[]? Signature { get; set; }

    /// <summary>SHA-256(ciphertext || iv), lowercase hex. Kept after the content is removed.</summary>
    public required string ContentHash { get; set; }

    /// <summary>Client timestamp (Unix milliseconds) covered by the signature.</summary>
    public long SentAt { get; set; }

    public DateTime CreatedAt { get; set; }
    public List<MessageRecipient> Recipients { get; set; } = [];
}

public sealed class MessageRecipient
{
    public Guid MessageId { get; set; }
    public Message Message { get; set; } = null!;
    public long RecipientId { get; set; }
    public User Recipient { get; set; } = null!;

    /// <summary>Null once every recipient has ACKed the message.</summary>
    public byte[]? WrappedKey { get; set; }

    /// <summary>Null until the recipient ACKs the message.</summary>
    public DateTime? DeliveredAt { get; set; }
}
