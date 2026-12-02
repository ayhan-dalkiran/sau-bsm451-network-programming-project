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
    CreateGroup,
    GetGroups,
    GetGroupMembers,
    GetOnlineUsers,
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
    GroupCreated,
    Groups,
    Members,
    OnlineUsers,
    Users,
    Sent,
    Error,

    // Server -> client pushes (no requestId)
    Deliver,
    Pending,
    Presence,
}

public enum MessageType
{
    Direct,
    Group,
    Broadcast,
}
