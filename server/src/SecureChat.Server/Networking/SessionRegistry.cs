using System.Collections.Concurrent;
using SecureChat.Protocol;

namespace SecureChat.Server.Networking;

/// <summary>Logged-in users and their sessions. Thread-safe.</summary>
public sealed class SessionRegistry
{
    private readonly ConcurrentDictionary<string, ClientSession> _sessions = new(StringComparer.Ordinal);

    /// <returns>The session this one replaced, if the user was already logged in elsewhere.</returns>
    public ClientSession? Add(string username, ClientSession session)
    {
        ClientSession? previous = null;
        _sessions.AddOrUpdate(username, session, (_, old) =>
        {
            previous = old;
            return session;
        });
        return previous == session ? null : previous;
    }

    /// <summary>Removes the user only if <paramref name="session"/> is still their current session.</summary>
    public bool Remove(string username, ClientSession session) =>
        _sessions.TryRemove(KeyValuePair.Create(username, session));

    public ClientSession? Get(string username) => _sessions.GetValueOrDefault(username);

    public IReadOnlyList<string> OnlineUsers() => _sessions.Keys.Order(StringComparer.Ordinal).ToList();

    public Task BroadcastAsync(Packet packet, string exceptUsername) =>
        Task.WhenAll(_sessions
            .Where(s => s.Key != exceptUsername)
            .Select(s => s.Value.SendAsync(packet)));
}
