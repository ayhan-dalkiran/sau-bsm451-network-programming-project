namespace SecureChat.Protocol;

/// <summary>
/// Every packet on the wire carries one of these. Serialized as SCREAMING_SNAKE_CASE ("SEND_DIRECT").
/// </summary>
public enum PacketType
{
    // Client -> server requests
    Register,
    Login,
    Logout,
    GetCert,
    CreateGroup,
    GetGroups,
    GetGroupMembers,
    GetOnlineUsers,
    SendDirect,
    SendGroup,
    SendBroadcast,
    Ack,

    // Server -> client responses (echo the request's requestId)
    Registered,
    LoginOk,
    Cert,
    GroupCreated,
    Groups,
    Members,
    OnlineUsers,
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
