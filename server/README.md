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

[compose.yaml](compose.yaml) runs one chat server (`chat`, port 9000) and its PostgreSQL 17 database:

```sh
cd server
docker compose up -d --build
docker compose ps                                      # chat should be "healthy"
docker compose logs -f chat
docker compose cp chat:/app/data/ca.crt ./ca.crt       # give this to the clients
docker compose exec db psql -U securechat              # SQL shell
docker compose down                                    # stop (data is kept)
docker compose down -v                                 # stop and delete the database and CA
```

### Several chat servers

To run more chat servers on one machine, start the same compose file again under another project name (`-p`). Compose prefixes containers, volumes and the network with the project name, so each project is a separate stack with its own PostgreSQL, CA and users. An account registered on one server does not exist on another, and each server's clients need that server's `ca.crt`.

Give each extra server an env file with its own host ports, for example `chat-b.env` next to `compose.yaml`:

```sh
POSTGRES_PASSWORD=<a long random password>
SERVER_HOST=<public IP or DNS name>
CHAT_PORT=9001
POSTGRES_LOCAL_PORT=5433
```

Then use `-p` and `--env-file` on every command for that server:

```sh
docker compose up -d --build                                       # first server: project "server", .env
docker compose -p chat-b --env-file chat-b.env up -d --no-build    # second server, same image
docker compose -p chat-b --env-file chat-b.env logs -f chat
docker compose -p chat-b --env-file chat-b.env cp chat:/app/data/ca.crt ./chat-b-ca.crt
docker compose -p chat-b --env-file chat-b.env down                # stops only chat-b
```

Keep the first server on the default project name (`server`, the folder name) and `.env`. Its volumes are `server_pgdata` and `server_serverdata`, so starting it under another name would create an empty CA and database. `docker compose ls` lists the running projects.

If you are upgrading from the earlier setup with `chat1` and `chat2` in one file, run `docker compose up -d --build --remove-orphans` once. `chat` takes over `chat1`'s database and CA volume, so its accounts and `ca.crt` keep working. `chat2`'s database (`securechat_chat2` in `server_pgdata`) and CA volume (`server_chat2data`) are kept but no longer used.

## Deploying to a server

The target machine needs Docker with the Compose plugin. Open each chat server's port (9000, 9001, ...) in the firewall. PostgreSQL is only bound to `127.0.0.1` and should stay closed.

1. Create `server/.env` on the target machine (and one env file per extra chat server, as above):

   ```sh
   POSTGRES_PASSWORD=<a long random password>
   SERVER_HOST=<public IP or DNS name clients connect to>
   # Optional: change the host port
   # CHAT_PORT=9000
   ```

   `SERVER_HOST` is written into the server certificate, so clients must connect with exactly that name or IP. `POSTGRES_PASSWORD` only takes effect when the database volume is first created. Set it before the first start.

2. Get the image onto the machine. Pick one:

   - **Build on the server:** copy or clone the `server/` folder there and run `docker compose up -d --build`.
   - **Build elsewhere, copy only the image:** on your machine, `docker compose build` and `docker save securechat-server:latest | ssh <host> docker load`. On the server you need only `compose.yaml` and the env files. Start with `docker compose up -d --no-build`.
   - **Registry:** tag and push the image, set `SECURECHAT_IMAGE=<registry>/securechat-server:<tag>` in each env file, then `docker compose pull` and `docker compose up -d --no-build`.

3. Give the clients the CA: `docker compose cp chat:/app/data/ca.crt ./ca.crt`, and the same with `-p` and `--env-file` for each extra server.

The containers restart automatically after a crash or reboot (`restart: unless-stopped`), and logs are capped at 3 × 10 MB per container. To update, rebuild or pull the image and run `docker compose up -d` again for each project. The CAs and databases live in volumes and survive this.

**Back up** each server's CA volume and database. Losing a CA means every user of that server has to register again:

```sh
docker compose exec -T db pg_dumpall -U securechat > securechat-backup.sql
docker run --rm -v server_serverdata:/data -v "$PWD":/backup debian:13.7 tar czf /backup/server-ca.tgz -C /data .
```

(Volume names are prefixed with the project name: `server_` for the first server, `chat-b_` for one started with `-p chat-b`.)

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
