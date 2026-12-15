// Measures the cryptography cost and the behaviour of a running SecureChat server, with clients that speak
// the real protocol. Results are printed as Markdown tables and written to the output file.
//
//   dotnet run -c Release --project benchmarks/SecureChat.Benchmarks -- <securechat-server.json> [results.md]
//
// Use a server with an empty database: the run registers the maximum of 256 users, then checks that the
// next registration is refused with SERVER_FULL.

using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json;
using SecureChat.Benchmarks;
using SecureChat.Protocol;
using SecureChat.Server.Security;

if (args.Length < 1)
{
    Console.Error.WriteLine("usage: SecureChat.Benchmarks <securechat-server.json> [results.md]");
    return 2;
}

using var config = JsonDocument.Parse(File.ReadAllText(args[0]));
var server = new ServerInfo(
    config.RootElement.GetProperty("host").GetString()!,
    config.RootElement.GetProperty("port").GetInt32(),
    X509Certificate2.CreateFromPem(config.RootElement.GetProperty("caCertificate").GetString()!));
string outputPath = args.Length > 1 ? args[1] : "benchmark-results.md";

const int MaxUsers = 256;
string runId = Guid.NewGuid().ToString("N")[..6];
string text = new string('a', 200); // a typical chat message: 200 characters
var report = new StringBuilder();

void Line(string s = "")
{
    Console.WriteLine(s);
    report.AppendLine(s);
}

string Ms(double v) => v.ToString(v < 10 ? "0.00" : "0.0", System.Globalization.CultureInfo.InvariantCulture);

string StatsRow(string label, IReadOnlyList<double> ms)
{
    var sorted = ms.Order().ToArray();
    double P(double p) => sorted[Math.Min(sorted.Length - 1, (int)Math.Ceiling(p * sorted.Length) - 1)];
    return $"| {label} | {sorted.Length} | {Ms(sorted.Average())} | {Ms(P(0.5))} | {Ms(P(0.95))} | {Ms(P(0.99))} | {Ms(sorted[^1])} |";
}

const string StatsHeader = "| Ölçüm | n | Ort. (ms) | Medyan (ms) | p95 (ms) | p99 (ms) | En çok (ms) |\n|---|---|---|---|---|---|---|";

List<double> Time(int runs, Action action)
{
    var list = new List<double>(runs);
    for (int i = 0; i < runs; i++)
    {
        long start = Stopwatch.GetTimestamp();
        action();
        list.Add(Stopwatch.GetElapsedTime(start).TotalMilliseconds);
    }
    return list;
}

Line("# SecureChat ölçüm sonuçları");
Line();
Line($"- Tarih: {DateTime.Now:yyyy-MM-dd HH:mm}");
Line($"- İşlemci: {CpuName()}, {Environment.ProcessorCount} mantıksal çekirdek");
Line($"- İşletim sistemi: {RuntimeInformation.OSDescription}, {RuntimeInformation.FrameworkDescription}");
Line($"- Sunucu: {server.Host}:{server.Port} (istemciler ve sunucu aynı makinede, loopback)");
Line($"- Mesaj boyutu: {text.Length} karakter");
Line();

// ---------------------------------------------------------------------------------------------------------
// 1. Registration up to the limit
// ---------------------------------------------------------------------------------------------------------
var users = new BenchClient[MaxUsers];
var registerTimes = new List<double>();
for (int i = 0; i < 20; i++)
{
    var (client, rtt) = await BenchClient.RegisterAsync(server, $"b{runId}u{i}");
    users[i] = client;
    registerTimes.Add(rtt.TotalMilliseconds);
}
long bulkStart = Stopwatch.GetTimestamp();
await Parallel.ForAsync(20, MaxUsers, new ParallelOptions { MaxDegreeOfParallelism = 16 }, async (i, _) =>
{
    users[i] = (await BenchClient.RegisterAsync(server, $"b{runId}u{i}")).Client;
});
double bulkSeconds = Stopwatch.GetElapsedTime(bulkStart).TotalSeconds;

string serverFull;
try
{
    await BenchClient.RegisterAsync(server, $"b{runId}extra");
    serverFull = "kabul edildi (BEKLENMEYEN)";
}
catch (InvalidOperationException ex) when (ex.Message.Contains(ErrorCodes.ServerFull))
{
    serverFull = "SERVER_FULL ile reddedildi (beklenen)";
}
var allCerts = users.Select(u => u.PublicCertificate).ToList();

Line("## 1. Kayıt");
Line();
Line(StatsHeader);
Line(StatsRow("REGISTER isteği (CSR imzalama + PBKDF2, sırayla)", registerTimes));
Line();
Line($"- Kalan {MaxUsers - 20} kullanıcı 16 paralel istemciyle {bulkSeconds:0.0} s içinde kaydedildi ({(MaxUsers - 20) / bulkSeconds:0.0} kayıt/s).");
Line($"- {MaxUsers + 1}. kullanıcının kaydı: {serverFull}.");
Line();

// ---------------------------------------------------------------------------------------------------------
// 2. Cryptography cost on one core
// ---------------------------------------------------------------------------------------------------------
var hasher = new PasswordHasher();
var keygen = Time(10, () => RSA.Create(2048).ExportParameters(true));
var pbkdf2 = Time(10, () => hasher.Hash("benchmark-password"));
var sample = users[0].BuildMessage(MessageType.Direct, users[1].Username, text, [allCerts[0], allCerts[1]]);
var sampleDeliver = new DeliverMessage(
    sample.MessageId, users[0].Username, MessageType.Direct, users[1].Username, sample.Ciphertext, sample.Iv,
    sample.WrappedKeys[users[1].Username], sample.Signature, sample.Timestamp,
    MessageSigning.ContentHash(sample.Ciphertext, sample.Iv));
users[1].Open(sampleDeliver, allCerts[0]);
var open = Time(500, () => users[1].Open(sampleDeliver, allCerts[0]));
var signedData = MessageSigning.BuildSignedData(MessageType.Direct, users[1].Username, sample.Ciphertext, sample.Iv, sample.Timestamp);
using var senderPublic = X509Certificate2.CreateFromPem(allCerts[0].CertificatePem).GetRSAPublicKey()!;
var sign = Time(500, () => MessageSigning.Sign(users[0].Key, signedData));
var verify = Time(500, () => MessageSigning.Verify(senderPublic, signedData, sample.Signature));
var hash = Time(500, () => MessageSigning.ContentHash(sample.Ciphertext, sample.Iv));

Line("## 2. Kriptografik işlemlerin maliyeti (tek çekirdek)");
Line();
Line(StatsHeader);
Line(StatsRow("RSA-2048 anahtar çifti üretimi", keygen));
Line(StatsRow("Parola özeti: PBKDF2-HMAC-SHA256, 600.000 tur", pbkdf2));
Line(StatsRow("RSA-PSS-SHA256 imzalama", sign));
Line(StatsRow("RSA-PSS-SHA256 imza doğrulama", verify));
Line(StatsRow("SHA-256 içerik hash'i", hash));
Line(StatsRow("Alıcı: hash + imza denetimi + RSA-OAEP açma + AES-GCM çözme", open));
Line();

Line("### Alıcı sayısına göre şifreleme süresi ve çerçeve boyutu");
Line();
Line("| Alıcı sayısı (gönderen dahil) | Şifreleme + imza, medyan (ms) | SEND çerçevesi (bayt) | Çerçeve sınırına oranı (1 MiB) |");
Line("|---|---|---|---|");
foreach (int n in new[] { 2, 10, 50, 100, 200, 256 })
{
    var recipients = allCerts.Take(n).ToList();
    SendMessageRequest last = null!;
    var times = Time(n > 100 ? 10 : 30, () => last = users[0].BuildMessage(MessageType.Broadcast, "*", text, recipients));
    int frameBytes = 4 + JsonSerializer.SerializeToUtf8Bytes(Packet.Create(PacketType.SendBroadcast, last, "1"), ProtocolJson.Options).Length;
    Line($"| {n} | {Ms(times.Order().ElementAt(times.Count / 2))} | {frameBytes:N0} | {100.0 * frameBytes / FrameCodec.DefaultMaxFrameBytes:0.0} % |");
}
Line();

// ---------------------------------------------------------------------------------------------------------
// 3. Login
// ---------------------------------------------------------------------------------------------------------
var loginTimes = new List<double>();
for (int i = 0; i < 20; i++)
{
    loginTimes.Add((await users[i].LoginAsync()).TotalMilliseconds);
    await users[i].DisconnectAsync();
}

var concurrent = users.Skip(20).Take(100).ToArray();
long concurrentStart = Stopwatch.GetTimestamp();
var concurrentTimes = await Task.WhenAll(concurrent.Select(async u => (await u.LoginAsync()).TotalMilliseconds));
double concurrentTotal = Stopwatch.GetElapsedTime(concurrentStart).TotalMilliseconds;
foreach (var u in concurrent)
{
    await u.DisconnectAsync();
}

Line("## 3. Oturum açma (TCP + karşılıklı TLS el sıkışması + LOGIN)");
Line();
Line(StatsHeader);
Line(StatsRow("Tek kullanıcı, sırayla", loginTimes));
Line(StatsRow("100 kullanıcı aynı anda (kullanıcı başına)", concurrentTimes));
Line();
Line($"- 100 eşzamanlı oturum açma toplam {concurrentTotal / 1000:0.00} s sürdü ({100 / (concurrentTotal / 1000):0.0} oturum/s).");
Line();

// ---------------------------------------------------------------------------------------------------------
// 4. Direct message latency
// ---------------------------------------------------------------------------------------------------------
var alice = users[0];
var bob = users[1];
await alice.LoginAsync();
await bob.LoginAsync();
await Task.WhenAll(alice.Pending.Task, bob.Pending.Task);

TaskCompletionSource<long> opened = new();
bob.OnDeliver = (m, _) =>
{
    bob.Open(m, allCerts[0]);
    opened.TrySetResult(Stopwatch.GetTimestamp());
};
var sentRtt = new List<double>();
var endToEnd = new List<double>();
for (int i = 0; i < 1000 + 50; i++)
{
    opened = new TaskCompletionSource<long>(TaskCreationOptions.RunContinuationsAsynchronously);
    long start = Stopwatch.GetTimestamp();
    var message = alice.BuildMessage(MessageType.Direct, bob.Username, text, [allCerts[0], allCerts[1]]);
    long sendStart = Stopwatch.GetTimestamp();
    var reply = await alice.RequestAsync(PacketType.SendDirect, message);
    long sentAt = Stopwatch.GetTimestamp();
    BenchClient.Expect(PacketType.Sent, reply);
    long openedAt = await opened.Task.WaitAsync(TimeSpan.FromSeconds(30));
    if (i >= 50) // the first 50 warm up the JIT and the database connection pool
    {
        sentRtt.Add(Stopwatch.GetElapsedTime(sendStart, sentAt).TotalMilliseconds);
        endToEnd.Add(Stopwatch.GetElapsedTime(start, openedAt).TotalMilliseconds);
    }
}
bob.OnDeliver = null;

Line("## 4. Tek kullanıcıya mesaj gecikmesi");
Line();
Line(StatsHeader);
Line(StatsRow("SEND_DIRECT → SENT (sunucu doğrulama + veritabanı kaydı)", sentRtt));
Line(StatsRow("Uçtan uca: şifreleme → alıcıda çözülmüş metin", endToEnd));
Line();

// ---------------------------------------------------------------------------------------------------------
// 5. Throughput with several sender/receiver pairs
// ---------------------------------------------------------------------------------------------------------
await alice.DisconnectAsync();
await bob.DisconnectAsync();
Line("## 5. Eşzamanlı gönderenlerle iş hacmi");
Line();
Line("Her gönderen kendi alıcısına 200 mesajı arka arkaya gönderir (her mesaj için SENT beklenir). Mesajlar önceden şifrelenir; ölçülen, sunucunun doğrulama, kayıt ve iletim hızıdır.");
Line();
Line("| Gönderen–alıcı çifti | Toplam mesaj | Süre (s) | Mesaj/s | SENT medyan (ms) | SENT p95 (ms) |");
Line("|---|---|---|---|---|---|");
foreach (int pairs in new[] { 1, 10, 50 })
{
    const int perSender = 200;
    var senders = users.Skip(2).Take(pairs).ToArray();
    var receivers = users.Skip(2 + pairs).Take(pairs).ToArray();
    await Task.WhenAll(senders.Concat(receivers).Select(u => u.LoginAsync()));
    var done = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
    int remaining = pairs * perSender;
    foreach (var r in receivers)
    {
        r.OnDeliver = (_, _) =>
        {
            if (Interlocked.Decrement(ref remaining) == 0)
            {
                done.TrySetResult();
            }
        };
    }
    var prepared = senders.Select((s, i) => Enumerable.Range(0, perSender)
        .Select(_ => s.BuildMessage(MessageType.Direct, receivers[i].Username, text,
            [s.PublicCertificate, receivers[i].PublicCertificate]))
        .ToArray()).ToArray();

    var rtts = new System.Collections.Concurrent.ConcurrentBag<double>();
    long start = Stopwatch.GetTimestamp();
    await Task.WhenAll(senders.Select(async (s, i) =>
    {
        foreach (var message in prepared[i])
        {
            long t = Stopwatch.GetTimestamp();
            BenchClient.Expect(PacketType.Sent, await s.RequestAsync(PacketType.SendDirect, message));
            rtts.Add(Stopwatch.GetElapsedTime(t).TotalMilliseconds);
        }
    }));
    await done.Task.WaitAsync(TimeSpan.FromMinutes(2));
    double seconds = Stopwatch.GetElapsedTime(start).TotalSeconds;
    var sorted = rtts.Order().ToArray();
    Line($"| {pairs} | {pairs * perSender} | {seconds:0.00} | {pairs * perSender / seconds:0} | {Ms(sorted[sorted.Length / 2])} | {Ms(sorted[(int)(sorted.Length * 0.95)])} |");

    foreach (var u in senders.Concat(receivers))
    {
        u.OnDeliver = null;
        await u.DisconnectAsync();
    }
}
Line();

// ---------------------------------------------------------------------------------------------------------
// 6. Group message
// ---------------------------------------------------------------------------------------------------------
var members = users.Take(20).ToArray();
await Task.WhenAll(members.Select(u => u.LoginAsync()));
var created = await members[0].RequestAsync(PacketType.CreateGroup,
    new CreateGroupRequest("benchmark", members.Skip(1).Select(u => u.Username).ToList()));
BenchClient.Expect(PacketType.GroupCreated, created);
long groupId = created.Read<GroupCreatedResponse>().GroupId;
var memberCerts = (await members[0].RequestAsync(PacketType.GetGroupMembers, new GetGroupMembersRequest(groupId)))
    .Read<MembersResponse>().Members;

var groupLatency = new List<double>();
for (int round = 0; round < 110; round++)
{
    int left = members.Length - 1;
    long lastAt = 0;
    var all = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
    foreach (var m in members.Skip(1))
    {
        var member = m;
        member.OnDeliver = (msg, _) =>
        {
            member.Open(msg, allCerts[0]);
            long now = Stopwatch.GetTimestamp();
            lock (all) { lastAt = Math.Max(lastAt, now); }
            if (Interlocked.Decrement(ref left) == 0)
            {
                all.TrySetResult();
            }
        };
    }
    long start = Stopwatch.GetTimestamp();
    var message = members[0].BuildMessage(MessageType.Group, groupId.ToString(), text, memberCerts);
    BenchClient.Expect(PacketType.Sent, await members[0].RequestAsync(PacketType.SendGroup, message));
    await all.Task.WaitAsync(TimeSpan.FromSeconds(30));
    if (round >= 10)
    {
        groupLatency.Add(Stopwatch.GetElapsedTime(start, lastAt).TotalMilliseconds);
    }
}
foreach (var u in members)
{
    u.OnDeliver = null;
    await u.DisconnectAsync();
}

Line("## 6. Gruba mesaj (20 üye, hepsi çevrimiçi)");
Line();
Line(StatsHeader);
Line(StatsRow("Uçtan uca: şifreleme → 19 üyenin sonuncusunda çözülmüş metin", groupLatency));
Line();

// ---------------------------------------------------------------------------------------------------------
// 7. Broadcast fan-out
// ---------------------------------------------------------------------------------------------------------
Line("## 7. Yayın mesajı (256 kayıtlı kullanıcının hepsi için şifrelenir)");
Line();
Line("| Çevrimiçi alıcı | Şifreleme + imza, medyan (ms) | Çerçeve (bayt) | Gönderimden son alıcıya, medyan (ms) | En çok (ms) |");
Line("|---|---|---|---|---|");
var broadcaster = users[0];
await broadcaster.LoginAsync();
var certsReply = await broadcaster.RequestAsync(PacketType.GetCerts, new { });
var everyone = certsReply.Read<CertsResponse>().Users;
foreach (int online in new[] { 10, 50, 100, 255 })
{
    var listeners = users.Skip(1).Take(online).ToArray();
    await Task.WhenAll(listeners.Select(u => u.LoginAsync()));
    var encryptTimes = new List<double>();
    var fanout = new List<double>();
    int frame = 0;
    for (int round = 0; round < 11; round++)
    {
        int left = listeners.Length;
        long lastAt = 0;
        var all = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        foreach (var l in listeners)
        {
            l.OnDeliver = (_, received) =>
            {
                lock (all) { lastAt = Math.Max(lastAt, received); }
                if (Interlocked.Decrement(ref left) == 0)
                {
                    all.TrySetResult();
                }
            };
        }
        long t0 = Stopwatch.GetTimestamp();
        var message = broadcaster.BuildMessage(MessageType.Broadcast, "*", text, everyone);
        long t1 = Stopwatch.GetTimestamp();
        frame = 4 + JsonSerializer.SerializeToUtf8Bytes(Packet.Create(PacketType.SendBroadcast, message, "1"), ProtocolJson.Options).Length;
        BenchClient.Expect(PacketType.Sent, await broadcaster.RequestAsync(PacketType.SendBroadcast, message));
        await all.Task.WaitAsync(TimeSpan.FromSeconds(60));
        if (round > 0)
        {
            encryptTimes.Add(Stopwatch.GetElapsedTime(t0, t1).TotalMilliseconds);
            fanout.Add(Stopwatch.GetElapsedTime(t1, lastAt).TotalMilliseconds);
        }
    }
    var f = fanout.Order().ToArray();
    Line($"| {online} | {Ms(encryptTimes.Order().ElementAt(encryptTimes.Count / 2))} | {frame:N0} | {Ms(f[f.Length / 2])} | {Ms(f[^1])} |");
    foreach (var l in listeners)
    {
        l.OnDeliver = null;
        await l.DisconnectAsync();
    }
}
await broadcaster.DisconnectAsync();
Line();

// ---------------------------------------------------------------------------------------------------------
// 8. Offline delivery
// ---------------------------------------------------------------------------------------------------------
Line("## 8. Çevrimdışı kullanıcıya bekleyen mesajların iletilmesi");
Line();
Line("| Bekleyen mesaj | PENDING sayısı | Oturum açma başından son mesajın çözülmesine (s) | Mesaj/s | Kayıp |");
Line("|---|---|---|---|---|");
int pairIndex = 0;
foreach (int count in new[] { 100, 500, 1000 })
{
    var sender = users[200 + pairIndex * 2];
    var receiver = users[201 + pairIndex * 2];
    pairIndex++;
    await sender.LoginAsync();
    for (int i = 0; i < count; i++)
    {
        var message = sender.BuildMessage(MessageType.Direct, receiver.Username, $"{i}:{text}", [sender.PublicCertificate, receiver.PublicCertificate]);
        BenchClient.Expect(PacketType.Sent, await sender.RequestAsync(PacketType.SendDirect, message));
    }
    await sender.DisconnectAsync();

    var seen = new HashSet<int>();
    var allIn = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
    receiver.OnDeliver = (m, _) =>
    {
        string plain = receiver.Open(m, sender.PublicCertificate);
        lock (seen)
        {
            seen.Add(int.Parse(plain[..plain.IndexOf(':')]));
            if (seen.Count == count)
            {
                allIn.TrySetResult();
            }
        }
    };
    long start = Stopwatch.GetTimestamp();
    await receiver.LoginAsync();
    int pending = await receiver.Pending.Task.WaitAsync(TimeSpan.FromSeconds(30));
    await allIn.Task.WaitAsync(TimeSpan.FromMinutes(2));
    double seconds = Stopwatch.GetElapsedTime(start).TotalSeconds;
    receiver.OnDeliver = null;
    await Task.Delay(500); // let the last ACKs reach the server before disconnecting
    await receiver.DisconnectAsync();
    Line($"| {count} | {pending} | {seconds:0.00} | {count / seconds:0} | {count - seen.Count} |");
}
Line();

await File.WriteAllTextAsync(outputPath, report.ToString());
Console.Error.WriteLine($"Written to {outputPath}");
foreach (var u in users)
{
    await u.DisposeAsync();
}
return 0;

static string CpuName()
{
    try
    {
        return File.ReadLines("/proc/cpuinfo").First(l => l.StartsWith("model name")).Split(':', 2)[1].Trim();
    }
    catch (Exception)
    {
        return RuntimeInformation.ProcessArchitecture.ToString();
    }
}
