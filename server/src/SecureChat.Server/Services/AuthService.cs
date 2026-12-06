using System.Security.Cryptography.X509Certificates;
using Microsoft.EntityFrameworkCore;
using SecureChat.Protocol;
using SecureChat.Server.Data;
using SecureChat.Server.Security;

namespace SecureChat.Server.Services;

/// <summary>Registration and login. See docs/uml/01-registration.puml and 02-login.puml.</summary>
public sealed class AuthService(
    IDbContextFactory<ChatDbContext> dbFactory,
    CertificateAuthority ca,
    PasswordHasher hasher)
{
    /// <summary>PostgreSQL advisory lock held while a registration counts and inserts users.</summary>
    private const long RegistrationLockKey = 0x5EC_0451;

    /// <returns>The issued client certificate as PEM.</returns>
    /// <exception cref="ChatException">BAD_REQUEST, INVALID_CSR, USERNAME_TAKEN or SERVER_FULL.</exception>
    public async Task<string> RegisterAsync(RegisterRequest request, CancellationToken ct)
    {
        if (!Validation.Username().IsMatch(request.Username))
        {
            throw new ChatException(ErrorCodes.BadRequest, "Username must be 3-32 characters of a-z, 0-9, '_', '.', '-'.");
        }
        if (request.Password.Length is < Validation.MinPasswordLength or > Validation.MaxPasswordLength)
        {
            throw new ChatException(ErrorCodes.BadRequest,
                $"Password must be {Validation.MinPasswordLength}-{Validation.MaxPasswordLength} characters.");
        }

        await using var db = await dbFactory.CreateDbContextAsync(ct);
        if (await db.Users.AnyAsync(u => u.Username == request.Username, ct))
        {
            throw new ChatException(ErrorCodes.UsernameTaken, "Username is already taken.");
        }

        // The slow parts (CSR check and signing, PBKDF2) run before taking the lock below.
        using X509Certificate2 certificate = ca.SignCsr(request.CsrPem, request.Username);
        string certPem = certificate.ExportCertificatePem();
        string passwordHash = hasher.Hash(request.Password);

        // One registration at a time from here on, so two connections cannot both take the last free place.
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        await db.Database.ExecuteSqlRawAsync("SELECT pg_advisory_xact_lock({0})", [RegistrationLockKey], ct);
        if (await db.Users.CountAsync(ct) >= Validation.MaxUsers)
        {
            throw new ChatException(ErrorCodes.ServerFull, $"This server already has the maximum of {Validation.MaxUsers} users.");
        }

        db.Users.Add(new User
        {
            Username = request.Username,
            PasswordHash = passwordHash,
            CertPem = certPem,
            CertSerial = certificate.SerialNumber,
            CreatedAt = DateTime.UtcNow,
        });
        try
        {
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);
        }
        catch (DbUpdateException)
        {
            // Another connection registered the same name between the check and the insert.
            throw new ChatException(ErrorCodes.UsernameTaken, "Username is already taken.");
        }

        return certPem;
    }

    /// <summary>
    /// Signs a new device's key for an existing user and makes it the user's only certificate, so the
    /// previous device can no longer log in. Needs only the password, like signing in on a new phone.
    /// Messages still pending for the user were encrypted for the old key; they are delivered as usual and
    /// the new device shows them as unreadable.
    /// </summary>
    /// <returns>The issued client certificate as PEM.</returns>
    public async Task<string> EnrollDeviceAsync(EnrollDeviceRequest request, CancellationToken ct)
    {
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        var user = await db.Users.SingleOrDefaultAsync(u => u.Username == request.Username, ct);

        if (user is null)
        {
            hasher.VerifyDummy(request.Password);
            throw new ChatException(ErrorCodes.AuthFailed, "Invalid username or password.");
        }
        if (!hasher.Verify(request.Password, user.PasswordHash))
        {
            throw new ChatException(ErrorCodes.AuthFailed, "Invalid username or password.");
        }

        using X509Certificate2 certificate = ca.SignCsr(request.CsrPem, request.Username);
        string certPem = certificate.ExportCertificatePem();
        user.CertPem = certPem;
        user.CertSerial = certificate.SerialNumber;
        await db.SaveChangesAsync(ct);
        return certPem;
    }

    /// <summary>
    /// Requires the right password and that the TLS client certificate is the one issued to this user.
    /// The certificate chain itself was already checked during the TLS handshake.
    /// </summary>
    public async Task LoginAsync(LoginRequest request, X509Certificate2? tlsCertificate, CancellationToken ct)
    {
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        var user = await db.Users.SingleOrDefaultAsync(u => u.Username == request.Username, ct);

        if (user is null)
        {
            hasher.VerifyDummy(request.Password);
            throw new ChatException(ErrorCodes.AuthFailed, "Invalid username or password.");
        }
        if (!hasher.Verify(request.Password, user.PasswordHash))
        {
            throw new ChatException(ErrorCodes.AuthFailed, "Invalid username or password.");
        }
        if (tlsCertificate is null)
        {
            throw new ChatException(ErrorCodes.AuthFailed, "The TLS client certificate does not belong to this user.");
        }
        if (tlsCertificate.SerialNumber != user.CertSerial)
        {
            // The CA only issues CN=<username> to this user, so an older certificate with this name means
            // the account was enrolled on another device since (see EnrollDeviceAsync).
            throw tlsCertificate.GetNameInfo(X509NameType.SimpleName, forIssuer: false) == request.Username
                ? new ChatException(ErrorCodes.DeviceReplaced, "This account is now used on another device.")
                : new ChatException(ErrorCodes.AuthFailed, "The TLS client certificate does not belong to this user.");
        }

        user.LastSeenAt = DateTime.UtcNow;
        await db.SaveChangesAsync(ct);
    }

    public async Task UpdateLastSeenAsync(string username, CancellationToken ct)
    {
        await using var db = await dbFactory.CreateDbContextAsync(ct);
        await db.Users
            .Where(u => u.Username == username)
            .ExecuteUpdateAsync(s => s.SetProperty(u => u.LastSeenAt, DateTime.UtcNow), ct);
    }
}
