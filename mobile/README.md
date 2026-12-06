# SecureChat Mobile

Flutter Android client for the [SecureChat server](../server). It implements the client side of the flows in [docs/uml](../docs/uml) with a WhatsApp-style interface.

- **Transport:** TCP + TLS straight to the server, with the user's client certificate (mutual TLS). No gateway in between.
- **End-to-end encryption:** AES-256-GCM per message, key wrapped with RSA-OAEP-SHA256 for every recipient and the sender, signed with RSA-PSS-SHA256. Byte-for-byte compatible with `SecureChat.Protocol`.
- **Certificates:** the app creates the RSA-2048 key pair on the device, sends a CSR and checks every certificate it receives against the CA certificate imported for that server.
- **Key storage:** the private key never leaves the device. It is encrypted with a key derived from the password (PBKDF2-HMAC-SHA256, 100 000 rounds, then AES-256-GCM) and kept in Android secure storage.
- **History:** stored in a local SQLite database per server and user. The server has no history request, so a message read on one device is not shown on another.
- **Several servers:** a Discord-style rail lists your servers; the menu button left of the title shows and hides it. Each keeps its own sign-in, keys and history, and stays connected while you look at another one.
- **Interface:** chat list, direct chats, groups, an "Everyone" broadcast channel, unread badges, sent ticks, Turkish and English, light, dark and system themes.

## Layout

```
lib/core/protocol/   Packet types, payloads and framing (Dart port of SecureChat.Protocol)
lib/core/crypto/     Message encryption and signing, CSR, certificate check, key store
lib/core/net/        ChatConnection: TLS socket, request/response matching, pushes
lib/data/            LocalDb: chats and messages in SQLite
lib/services/        ChatClient: register, login, send, receive + ACK, reconnect
lib/state/           Riverpod providers and settings
lib/ui/              Screens, widgets, theme
lib/l10n/            app_en.arb, app_tr.arb
test/                Unit tests; test/integration runs against a live server
```

UML 07 mapping: `ClientConnection` → `ChatConnection`, `CryptoService` → `MessageCrypto` + `MessageSigning`, `LocalKeyStore` → `KeyStore` + `CertVerifier`, `ChatClient` → `ChatClient`.

## Requirements

- Flutter 3.47 or newer, Android SDK 36, JDK 17
- An Android emulator or phone
- A running SecureChat server (see below)

## Running

### 1. Start the server

The server certificate must contain the address the app connects to. The Android emulator reaches the host machine as `10.0.2.2`.

With Docker (from `server/`):

```sh
# server/.env
SERVER_HOST=10.0.2.2

docker compose up -d --build
```

Or with the .NET SDK and a local PostgreSQL (database `securechat`, user `securechat`, password `securechat-dev`):

```sh
cd server
# PowerShell: $env:Server__HostNames__2 = "10.0.2.2"
Server__HostNames__2=10.0.2.2 dotnet run --project src/SecureChat.Server
```

For a phone on the same Wi-Fi, use the computer's LAN IP instead of `10.0.2.2`, here and in the app's server settings.

### 2. Give the app the server file

The CA root is the app's only trust anchor, and the app ships without one. On every start the server writes `securechat-server.json`, which holds its name, the address and port clients use, and the CA certificate, so the app can add the whole server from one file:

```sh
# Docker (from server/)
docker compose cp chat:/app/data/securechat-server.json .
# dotnet run
cat server/data/securechat-server.json
```

Copy it to the phone. In the app, open the server rail with the menu button at the top left and tap **+** (or use the server icon on the sign-in screen to edit the current one), tap **Import from file**, pick the file, then **Save**.

The address in the file is the server's `Server:PublicHost` (with Docker, `SERVER_HOST`). For `dotnet run` it defaults to the last non-loopback entry in `Server:HostNames`, so `10.0.2.2` in the command above. If it is not right for this phone, edit **Server address** after importing.

Importing a plain `ca.crt` (or any text or Markdown file that contains the certificate) fills in only the certificate, and you can also paste it into **CA certificate**. Until a certificate is set, login and registration fail with "No CA certificate". Each server has its own CA. If the server's `data/` folder (or CA volume) is deleted, a new CA is created and the app needs the new file; old accounts stop working.

### 3. Run the app

```sh
cd mobile
flutter pub get
flutter run            # or: flutter build apk --debug
```

A new server's address starts as `10.0.2.2:9000`. Long-press a server in the server rail (menu button at the top left), or use the server icon on its sign-in screen, to edit or remove it.

## Using it

1. **Create account** on the sign-in screen. Key generation takes a few seconds. A server takes at most 256 accounts.
2. Start a chat with the button at the bottom right: pick anyone from the user list or type to search.
3. **New group** is in the top-right menu and on the new chat screen. Groups others add you to appear after sign-in or with their first message.
4. **Everyone** sends one message to all users who are online at that moment.
5. A message the server did not accept shows a red mark. Tap it to send again.

An account is signed in on one device at a time. Signing in on a device without the account's key asks to move the account there: the app creates a new key, the server replaces the account's certificate, and the old device is signed out (it can move the account back the same way). Chat history stays on the old device, and messages that were still waiting for it arrive on the new one as unreadable. Other users' apps are not told about the move: the server refuses a message encrypted for the old key (`CERT_CHANGED`), and the app fetches the new certificate and sends it again by itself.

## Tests

```sh
flutter test                         # unit tests: framing, crypto, key store
```

The integration tests talk to a live server and are skipped unless `SECURECHAT_CONFIG` (the server's `securechat-server.json`) or `SECURECHAT_CA` (its `ca.crt`, with `SECURECHAT_HOST` and `SECURECHAT_PORT`) is set:

```sh
# PowerShell
$env:SECURECHAT_CONFIG = "..\server\data\securechat-server.json"
flutter test test/integration
```

They register two users and check login, direct, group and broadcast messages, offline delivery, a wrong password, the user list and moving an account to a new device against the real server.

To demo receiving messages, a second user can write to an account that is signed in on the emulator:

```sh
$env:SECURECHAT_SEND_TO = "your_username"
flutter test test/integration --plain-name "peer"
```

## Limits

These come from the server protocol, not the app:

- No delivered or read receipts (one tick means the server stored the message), no typing indicator, no media.
- No message history on the server side for a new device.
- The server sends no notice when you are added to a group; the app picks the group up at sign-in or with its first message.
