using System.Text.Json;
using System.Text.Json.Serialization;

namespace SecureChat.Protocol;

/// <summary>
/// The envelope for everything sent over the TLS stream.
/// </summary>
/// <example>{"type":"GET_CERT","payload":{"username":"bob"},"requestId":"7"}</example>
/// <remarks>RequestId is omitted on server pushes (DELIVER, PRESENCE, PENDING) and on ACK/LOGOUT.</remarks>
public sealed record Packet(PacketType Type, JsonElement Payload, string? RequestId = null)
{
    public static Packet Create<T>(PacketType type, T payload, string? requestId = null) =>
        new(type, JsonSerializer.SerializeToElement(payload, ProtocolJson.Options), requestId);

    /// <summary>Deserializes the payload. Throws <see cref="JsonException"/> if it is missing or malformed.</summary>
    public T Read<T>() =>
        Payload.Deserialize<T>(ProtocolJson.Options)
        ?? throw new JsonException($"{Type} packet has an empty payload.");
}

public static class ProtocolJson
{
    public static readonly JsonSerializerOptions Options = new(JsonSerializerDefaults.Web)
    {
        Converters = { new JsonStringEnumConverter(JsonNamingPolicy.SnakeCaseUpper) },
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        RespectNullableAnnotations = true,
        RespectRequiredConstructorParameters = true,
    };
}
