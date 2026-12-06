using System.Text.RegularExpressions;

namespace SecureChat.Server;

/// <summary>
/// A request failure the client should see. The session turns it into an ERROR packet with this code.
/// </summary>
public sealed class ChatException(string code, string message) : Exception(message)
{
    public string Code { get; } = code;
}

public static partial class Validation
{
    public const int MinPasswordLength = 8;
    public const int MaxPasswordLength = 128;
    public const int MaxGroupNameLength = 64;
    public const int MaxGroupMembers = 50;

    /// <summary>
    /// Registered users per server. A broadcast carries a wrapped key for every user, so this is also the
    /// most keys one message may carry; at this size a broadcast still fits in one frame.
    /// </summary>
    public const int MaxUsers = 256;
    public const int MaxRecipients = MaxUsers;
    public const int MaxCiphertextBytes = 256 * 1024;
    public const int MaxWrappedKeyBytes = 1024;
    public const int MaxSignatureBytes = 1024;

    [GeneratedRegex("^[a-z0-9_.-]{3,32}$")]
    public static partial Regex Username();
}
