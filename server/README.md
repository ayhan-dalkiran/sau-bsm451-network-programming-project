# SecureChat Server

C#/.NET 10 TCP server for the BSM-451 secure messaging project. It implements the flows in [docs/uml](../docs/uml).

- **Transport:** TCP + TLS 1.2/1.3. Clients log in with a client certificate issued by the server's own CA.
- **End-to-end encryption:** clients encrypt with AES-256-GCM and wrap the key per recipient with RSA-OAEP. The server only stores and relays ciphertext.
- **Integrity:** the server verifies every message's RSA-PSS signature and stores `SHA-256(ciphertext || iv)` as `content_hash`.
- **Offline delivery:** messages stay pending per recipient until the client sends ACK, and are pushed again at the next login.
- **Minimal retention:** ciphertext, IV, signature and wrapped keys are kept only while some recipient has not ACKed. Once all have, only `content_hash` and the metadata remain.
- **Database:** PostgreSQL through EF Core (Npgsql).

## Layout

```
src/SecureChat.Protocol/    Shared with clients: packet types, payloads, framing, signing, E2E crypto
src/SecureChat.Server/
  Networking/               ChatServer (TCP accept loop), ClientSession (TLS + request handling), SessionRegistry
  Services/                 AuthService, DirectoryService (certs, groups, online users), MessageRouter
  Security/                 CertificateAuthority, PasswordHasher (PBKDF2)
  Data/                     EF Core entities and ChatDbContext (tables match docs/uml/08-database-er.puml)
tests/SecureChat.Server.Tests/  Integration tests over real TLS sockets, plus TestClient, a reference client
```

## Running with Docker

[compose.yaml](compose.yaml) runs PostgreSQL 17 and the server:

```sh
cd server
docker compose up -d --build
docker compose logs -f server
docker compose cp server:/app/data/ca.crt ./ca.crt    # give this to clients
docker compose exec db psql -U securechat              # SQL shell
docker compose down                                    # stop (data is kept)
docker compose down -v                                 # stop and delete database + CA
```

For clients on other machines, create `server/.env` with `SERVER_HOST=<your LAN IP>` before starting, so the server certificate is valid for that address. Set `POSTGRES_PASSWORD` there as well for anything beyond local development.

The CA lives in the `serverdata` volume and the database in `pgdata`, so both survive rebuilds.

## Running locally (development)

Start only the database in Docker and run the server and tests with the .NET SDK:

```sh
cd server
docker compose up -d db
dotnet run --project src/SecureChat.Server     # listens on 0.0.0.0:9000
dotnet test                                    # 17 integration tests
```

The default connection string in [appsettings.json](src/SecureChat.Server/appsettings.json) points at this database. Each test run creates a temporary `securechat_test_*` database and drops it afterwards. Set `SECURECHAT_TEST_POSTGRES` (a connection string without `Database=`) to test against a different server.

On first start the server creates `data/` in the working directory:

| File | Purpose |
|---|---|
| `data/ca.pfx` | CA certificate **and private key**. Keep it secret; anyone with it can issue certificates. |
| `data/ca.crt` | CA certificate only. Give this to every client as its trust anchor. |

Deleting `data/` creates a new CA, and existing client certificates stop working. Users also have to register again, because the database still holds their old certificates.

## Configuration

Set values in [appsettings.json](src/SecureChat.Server/appsettings.json), with environment variables (`Server__Port=9100`), or on the command line (`--Server:Port 9100`).

| Setting | Default | Notes |
|---|---|---|
| `Server:Port` | `9000` | |
| `Server:BindAddress` | `0.0.0.0` | |
| `Server:HostNames` | `localhost`, `127.0.0.1` | Written into the server certificate. Add the LAN IP or host name clients connect to. |
| `Server:DataDirectory` | `data` | Relative to the working directory. |
| `Database:ConnectionString` | the compose database on localhost | PostgreSQL connection string. Required. |

Tables are created automatically on start (`EnsureCreated`).

## Protocol

Every packet is a frame: a 4-byte big-endian length followed by a UTF-8 JSON body:

```json
{"type":"SEND_DIRECT","payload":{...},"requestId":"42"}
```

Responses echo the request's `requestId`. Server pushes (`DELIVER`, `PENDING`, `PRESENCE`) have none. Byte arrays are base64. Payload shapes are in [Payloads.cs](src/SecureChat.Protocol/Payloads.cs).

| Request | Response | Notes |
|---|---|---|
| `REGISTER {username, password, csrPem}` | `REGISTERED {certificatePem}` | Connect **without** a client certificate. CSR subject must be `CN=<username>`, RSA ≥ 2048. |
| `LOGIN {username, password}` | `LOGIN_OK {onlineUsers}`, then `PENDING {count}` and one `DELIVER` per pending message | The TLS client certificate must be the user's. |
| `LOGOUT` | (connection closes) | |
| `GET_CERT {username}` | `CERT {username, certificatePem}` | |
| `CREATE_GROUP {name, members}` | `GROUP_CREATED {groupId}` | The creator is added automatically. |
| `GET_GROUPS` | `GROUPS {groups}` | Groups the caller belongs to. |
| `GET_GROUP_MEMBERS {groupId}` | `MEMBERS {groupId, members[{username, certificatePem}]}` | Members only. |
| `GET_ONLINE_USERS` | `ONLINE_USERS {users[{username, certificatePem}]}` | |
| `SEND_DIRECT` / `SEND_GROUP` / `SEND_BROADCAST` | `SENT {messageId}` | See below. |
| `ACK {messageId}` | (none) | Marks the message delivered for the caller. |

Any request can instead get `ERROR {code, message}`. The codes are in `ErrorCodes`.

### Sending a message

The body is `{messageId, target, ciphertext, iv, wrappedKeys, signature, timestamp}`. [MessageCrypto](src/SecureChat.Protocol/MessageCrypto.cs) and [MessageSigning](src/SecureChat.Protocol/MessageSigning.cs) do this for C# clients:

1. Get the recipients' certificates (`GET_CERT`, `GET_GROUP_MEMBERS` or `GET_ONLINE_USERS`) and verify them against `ca.crt`.
2. Encrypt the text once with a random AES-256-GCM key and a 12-byte IV.
3. Wrap the AES key with RSA-OAEP-SHA256 for **every recipient and yourself**, and put the results in `wrappedKeys` keyed by username.
4. Sign `MessageSigning.BuildSignedData(type, target, ciphertext, iv, timestamp)` with RSA-PSS-SHA256.

`target` is the recipient's username (direct), the group id as a string (group), or `*` (broadcast). The server rejects the message if the wrapped keys don't match the recipients exactly (`KEYS_MISMATCH`, or `MEMBERS_CHANGED` for groups) or if the signature fails (`BAD_SIGNATURE`).

Receivers get `DELIVER {messageId, from, type, target, ciphertext, iv, wrappedKey, signature, timestamp, contentHash}`. They should verify the signature with the sender's certificate, check `contentHash`, decrypt, then send `ACK`. When every recipient has ACKed, the server deletes the message content and keeps only its hash, so clients must keep their own history. A message may arrive twice (for example after a reconnect before the ACK), so clients should ignore message ids they have already shown.
