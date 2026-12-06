namespace SecureChat.Protocol;

/// <summary>
/// Every packet on the wire carries one of these. Serialized as SCREAMING_SNAKE_CASE ("SEND_DIRECT").
/// </summary>
public enum PacketType
{
    // Client -> server requests
    Register,
    EnrollDevice,
    Login,
    Logout,
    GetCert,
    GetCerts,
    CreateGroup,
    GetGroups,
    GetGroupMembers,
    GetUsers,
    SendDirect,
    SendGroup,
    SendBroadcast,
    Ack,

    // Server -> client responses (echo the request's requestId)
    Registered,
    DeviceEnrolled,
    LoginOk,
    Cert,
    Certs,
    GroupCreated,
    Groups,
    Members,
    Users,
    Sent,
    Error,

    // Server -> client pushes (no requestId)
    Deliver,
    Pending,
}

public enum MessageType
{
    Direct,
    Group,
    Broadcast,
}
