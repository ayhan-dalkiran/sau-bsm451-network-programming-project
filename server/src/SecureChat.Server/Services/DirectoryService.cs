using Microsoft.EntityFrameworkCore;
using SecureChat.Protocol;
using SecureChat.Server.Data;
using SecureChat.Server.Networking;

namespace SecureChat.Server.Services;

/// <summary>Look-ups clients need before encrypting: certificates, groups, online and registered users.</summary>
public sealed class DirectoryService(IDbContextFactory<ChatDbContext> dbFactory, SessionRegistry registry)
{
    public async Task<CertResponse> GetCertificateAsync(string username, CancellationToken ct)
    {
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        string? certPem = await db.Users
            .Where(u => u.Username == username)
            .Select(u => u.CertPem)
            .SingleOrDefaultAsync(ct);

        return certPem is null
            ? throw new ChatException(ErrorCodes.UserNotFound, $"User '{username}' does not exist.")
            : new CertResponse(username, certPem);
    }

    /// <summary>Creates a group. The owner is always a member.</summary>
    public async Task<long> CreateGroupAsync(string owner, CreateGroupRequest request, CancellationToken ct)
    {
        string name = request.Name.Trim();
        if (name.Length is 0 or > Validation.MaxGroupNameLength)
        {
            throw new ChatException(ErrorCodes.BadRequest, $"Group name must be 1-{Validation.MaxGroupNameLength} characters.");
        }

        var memberNames = request.Members.Append(owner).ToHashSet(StringComparer.Ordinal);
        if (memberNames.Count > Validation.MaxGroupMembers)
        {
            throw new ChatException(ErrorCodes.BadRequest, $"A group can have at most {Validation.MaxGroupMembers} members.");
        }

        await using var db = await dbFactory.CreateDbContextAsync(ct);
        var users = await db.Users.Where(u => memberNames.Contains(u.Username)).ToListAsync(ct);
        var missing = memberNames.Except(users.Select(u => u.Username)).ToList();
        if (missing.Count > 0)
        {
            throw new ChatException(ErrorCodes.UserNotFound, $"Unknown users: {string.Join(", ", missing)}.");
        }

        var now = DateTime.UtcNow;
        var group = new ChatGroup
        {
            Name = name,
            Owner = users.Single(u => u.Username == owner),
            CreatedAt = now,
            Members = users.Select(u => new GroupMember { User = u, JoinedAt = now }).ToList(),
        };
        db.Groups.Add(group);
        await db.SaveChangesAsync(ct);
        return group.Id;
    }

    public async Task<GroupsResponse> GetGroupsAsync(string username, CancellationToken ct)
    {
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        var groups = await db.Groups
            .Where(g => g.Members.Any(m => m.User.Username == username))
            .OrderBy(g => g.Id)
            .Select(g => new GroupInfo(g.Id, g.Name, g.Members.Select(m => m.User.Username).ToList()))
            .ToListAsync(ct);
        return new GroupsResponse(groups);
    }

    public async Task<MembersResponse> GetGroupMembersAsync(string username, long groupId, CancellationToken ct)
    {
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        var members = await LoadMembersAsync(db, groupId, ct);
        if (!members.Any(m => m.Username == username))
        {
            throw new ChatException(ErrorCodes.NotAMember, "You are not a member of this group.");
        }
        return new MembersResponse(groupId, members.Select(u => new UserCertificate(u.Username, u.CertPem)).ToList());
    }

    /// <summary>Currently connected users and their certificates, including the caller.</summary>
    public async Task<OnlineUsersResponse> GetOnlineUsersAsync(CancellationToken ct)
    {
        var online = registry.OnlineUsers();
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        var users = await db.Users
            .Where(u => online.Contains(u.Username))
            .OrderBy(u => u.Username)
            .Select(u => new UserCertificate(u.Username, u.CertPem))
            .ToListAsync(ct);
        return new OnlineUsersResponse(users);
    }

    /// <summary>Every registered user, including the caller and users who are offline.</summary>
    public async Task<UsersResponse> GetUsersAsync(CancellationToken ct)
    {
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        var users = await db.Users.OrderBy(u => u.Username).Select(u => u.Username).ToListAsync(ct);
        return new UsersResponse(users);
    }

    /// <exception cref="ChatException">GROUP_NOT_FOUND</exception>
    internal static async Task<List<User>> LoadMembersAsync(ChatDbContext db, long groupId, CancellationToken ct)
    {
        if (!await db.Groups.AnyAsync(g => g.Id == groupId, ct))
        {
            throw new ChatException(ErrorCodes.GroupNotFound, $"Group {groupId} does not exist.");
        }
        return await db.GroupMembers
            .Where(m => m.GroupId == groupId)
            .Select(m => m.User)
            .OrderBy(u => u.Username)
            .ToListAsync(ct);
    }
}
