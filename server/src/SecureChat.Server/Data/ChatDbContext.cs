using System.Text;
using Microsoft.EntityFrameworkCore;

namespace SecureChat.Server.Data;

public sealed class ChatDbContext(DbContextOptions<ChatDbContext> options) : DbContext(options)
{
    public DbSet<User> Users => Set<User>();
    public DbSet<ChatGroup> Groups => Set<ChatGroup>();
    public DbSet<GroupMember> GroupMembers => Set<GroupMember>();
    public DbSet<Message> Messages => Set<Message>();
    public DbSet<MessageRecipient> MessageRecipients => Set<MessageRecipient>();

    protected override void OnModelCreating(ModelBuilder model)
    {
        model.Entity<User>(e =>
        {
            e.ToTable("users");
            e.Property(u => u.Username).HasMaxLength(32);
            e.Property(u => u.PasswordHash).HasMaxLength(255);
            e.Property(u => u.CertSerial).HasMaxLength(64);
            e.HasIndex(u => u.Username).IsUnique();
            e.HasIndex(u => u.CertSerial).IsUnique();
        });

        model.Entity<ChatGroup>(e =>
        {
            e.ToTable("groups");
            e.Property(g => g.Name).HasMaxLength(64);
            e.HasOne(g => g.Owner).WithMany().HasForeignKey(g => g.OwnerId);
        });

        model.Entity<GroupMember>(e =>
        {
            e.ToTable("group_members");
            e.HasKey(m => new { m.GroupId, m.UserId });
            e.HasOne(m => m.Group).WithMany(g => g.Members).HasForeignKey(m => m.GroupId);
            e.HasOne(m => m.User).WithMany().HasForeignKey(m => m.UserId);
        });

        model.Entity<Message>(e =>
        {
            e.ToTable("messages");
            e.Property(m => m.Id).ValueGeneratedNever();
            e.Property(m => m.Type).HasConversion<string>().HasMaxLength(10);
            e.Property(m => m.Target).HasMaxLength(64);
            e.Property(m => m.ContentHash).HasMaxLength(64).IsFixedLength();
            e.HasOne(m => m.Sender).WithMany().HasForeignKey(m => m.SenderId);
            e.HasOne(m => m.Group).WithMany().HasForeignKey(m => m.GroupId);
        });

        model.Entity<MessageRecipient>(e =>
        {
            e.ToTable("message_recipients");
            e.HasKey(r => new { r.MessageId, r.RecipientId });
            e.HasOne(r => r.Message).WithMany(m => m.Recipients).HasForeignKey(r => r.MessageId);
            e.HasOne(r => r.Recipient).WithMany().HasForeignKey(r => r.RecipientId);
            // Serves the "pending messages at login" query.
            e.HasIndex(r => new { r.RecipientId, r.DeliveredAt });
        });

        foreach (var entity in model.Model.GetEntityTypes())
        {
            foreach (var property in entity.GetProperties())
            {
                property.SetColumnName(ToSnakeCase(property.Name));
            }
            // Nothing is ever deleted; Restrict makes an accidental delete fail instead of cascading.
            foreach (var foreignKey in entity.GetForeignKeys())
            {
                foreignKey.DeleteBehavior = DeleteBehavior.Restrict;
            }
        }
    }

    private static string ToSnakeCase(string name)
    {
        var sb = new StringBuilder(name.Length + 4);
        for (int i = 0; i < name.Length; i++)
        {
            if (char.IsUpper(name[i]) && i > 0)
            {
                sb.Append('_');
            }
            sb.Append(char.ToLowerInvariant(name[i]));
        }
        return sb.ToString();
    }
}
