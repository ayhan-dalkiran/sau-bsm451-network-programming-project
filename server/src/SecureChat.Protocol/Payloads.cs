namespace SecureChat.Protocol;

// Payload shapes for each PacketType. Byte arrays travel as base64 strings.

public sealed record RegisterRequest(string Username, string Password, string CsrPem);
public sealed record RegisteredResponse(string CertificatePem);

/// <summary>
/// Moves an existing account to a new device: the new key's certificate replaces the old one, so the old
/// device can no longer log in. Answered with DEVICE_ENROLLED and a <see cref="RegisteredResponse"/> body.
/// </summary>
public sealed record EnrollDeviceRequest(string Username, string Password, string CsrPem);

public sealed record LoginRequest(string Username, string Password);
/// <summary>Empty: PENDING and the stored messages follow it.</summary>
public sealed record LoginOkResponse;

public sealed record GetCertRequest(string Username);
public sealed record CertResponse(string Username, string CertificatePem);

public sealed record CreateGroupRequest(string Name, IReadOnlyList<string> Members);
public sealed record GroupCreatedResponse(long GroupId);

public sealed record GroupInfo(long GroupId, string Name, IReadOnlyList<string> Members);
public sealed record GroupsResponse(IReadOnlyList<GroupInfo> Groups);

public sealed record GetGroupMembersRequest(long GroupId);
public sealed record UserCertificate(string Username, string CertificatePem);
public sealed record MembersResponse(long GroupId, IReadOnlyList<UserCertificate> Members);

/// <summary>
/// Every registered user with their current certificate, the caller included. A broadcast is encrypted for all
/// of them; the server keeps only the ones connected when it arrives. Clients never learn who is online.
/// </summary>
public sealed record CertsResponse(IReadOnlyList<UserCertificate> Users);

/// <summary>Every registered username, online or not.</summary>
public sealed record UsersResponse(IReadOnlyList<string> Users);

/// <summary>
/// Body of SEND_DIRECT, SEND_GROUP and SEND_BROADCAST.
/// <para>Target is the recipient's username (direct), the group id as a string (group) or "*" (broadcast).</para>
/// <para>WrappedKeys maps each recipient username, including the sender, to the AES key encrypted with that user's RSA public key.</para>
/// <para>CertFingerprints maps the same usernames to the <see cref="CertificateFingerprint"/> of the certificate whose key
/// was used. The server rejects the message with CERT_CHANGED if one is no longer the user's current certificate.</para>
/// <para>Signature is RSA-PSS/SHA-256 over <see cref="MessageSigning.BuildSignedData"/>.</para>
/// </summary>
public sealed record SendMessageRequest(
    Guid MessageId,
    string Target,
    byte[] Ciphertext,
    byte[] Iv,
    IReadOnlyDictionary<string, byte[]> WrappedKeys,
    IReadOnlyDictionary<string, string> CertFingerprints,
    byte[] Signature,
    long Timestamp);

public sealed record SentResponse(Guid MessageId);

/// <summary>
/// A message pushed to one recipient. ContentHash is SHA-256(ciphertext || iv) as lowercase hex.
/// </summary>
public sealed record DeliverMessage(
    Guid MessageId,
    string From,
    MessageType Type,
    string Target,
    byte[] Ciphertext,
    byte[] Iv,
    byte[] WrappedKey,
    byte[] Signature,
    long Timestamp,
    string ContentHash);

public sealed record AckRequest(Guid MessageId);

public sealed record PendingNotice(int Count);

public sealed record ErrorResponse(string Code, string Message);

public static class ErrorCodes
{
    public const string BadRequest = "BAD_REQUEST";
    public const string NotAuthenticated = "NOT_AUTHENTICATED";
    public const string AlreadyAuthenticated = "ALREADY_AUTHENTICATED";
    public const string UsernameTaken = "USERNAME_TAKEN";

    /// <summary>REGISTER on a server that already has its maximum number of users (256).</summary>
    public const string ServerFull = "SERVER_FULL";
    public const string InvalidCsr = "INVALID_CSR";
    public const string AuthFailed = "AUTH_FAILED";
    public const string UserNotFound = "USER_NOT_FOUND";
    public const string GroupNotFound = "GROUP_NOT_FOUND";
    public const string NotAMember = "NOT_A_MEMBER";
    public const string KeysMismatch = "KEYS_MISMATCH";
    public const string MembersChanged = "MEMBERS_CHANGED";

    /// <summary>A wrapped key was made for a certificate the user no longer has: they moved to another device.</summary>
    public const string CertChanged = "CERT_CHANGED";
    public const string BadSignature = "BAD_SIGNATURE";
    public const string DuplicateId = "DUPLICATE_ID";
    public const string LoggedInElsewhere = "LOGGED_IN_ELSEWHERE";

    /// <summary>LOGIN with an older certificate of this user: the account has moved to another device.</summary>
    public const string DeviceReplaced = "DEVICE_REPLACED";
    public const string Internal = "INTERNAL_ERROR";
}
