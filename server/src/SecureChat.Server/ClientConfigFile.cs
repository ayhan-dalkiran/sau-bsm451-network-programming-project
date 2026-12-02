using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace SecureChat.Server;

/// <summary>
/// Everything a client needs to connect, in one file the app can import: the server's name, the address and
/// port clients use, and the CA certificate. Written to the data directory on every start, next to ca.crt.
/// </summary>
/// <example>
/// {"format":"securechat-server/1","name":"Lab","host":"203.0.113.10","port":9000,"caCertificate":"-----BEGIN CERTIFICATE-----\n..."}
/// </example>
public sealed record ClientConfigFile(
    string Format,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string? Name,
    string Host,
    int Port,
    string CaCertificate)
{
    public const string FileName = "securechat-server.json";
    public const string CurrentFormat = "securechat-server/1";

    // Relaxed escaping keeps the certificate readable ("+" instead of "\u002B"); the file is never embedded in HTML.
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        WriteIndented = true,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    /// <param name="boundPort">The port actually listened on, used when neither PublicPort nor Port names one (Port 0).</param>
    public static ClientConfigFile Create(ServerOptions options, string caCertificatePem, int boundPort) => new(
        CurrentFormat,
        string.IsNullOrWhiteSpace(options.Name) ? null : options.Name.Trim(),
        options.ResolvePublicHost(),
        options.PublicPort is > 0 and var publicPort ? publicPort : options.Port > 0 ? options.Port : boundPort,
        caCertificatePem);

    /// <returns>The path written.</returns>
    public string Write(string directory)
    {
        string path = Path.Combine(directory, FileName);
        File.WriteAllText(path, JsonSerializer.Serialize(this, Json));
        return path;
    }

    public static ClientConfigFile Read(string path) =>
        JsonSerializer.Deserialize<ClientConfigFile>(File.ReadAllText(path), Json)
        ?? throw new InvalidDataException($"{path} is empty.");
}
