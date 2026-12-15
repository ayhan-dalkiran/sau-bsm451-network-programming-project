# SecureChat

An end-to-end encrypted, certificate-based messaging app built with socket programming. Term project for **BSM-451 Network Programming** at Sakarya University (Topic 1).

<p>
  <img src="docs/screenshots/acik-sohbetler.png" width="200" alt="Chat list, light theme">
  <img src="docs/screenshots/acik-grup-sohbeti.png" width="200" alt="Group chat, light theme">
  <img src="docs/screenshots/koyu-birebir-sohbet.png" width="200" alt="Direct chat, dark theme">
</p>

## What it does

- **Direct, group and broadcast messages** in real time over a persistent TCP connection.
- **End-to-end encryption:** each message is encrypted once with AES-256-GCM. The key is wrapped with RSA-OAEP for every recipient, and the sender signs the message with RSA-PSS. The server only ever sees ciphertext.
- **Certificates:** every server runs its own CA. The app creates an RSA key pair on the device and gets an X.509 certificate through a CSR, and the client logs in with mutual TLS.
- **Message hashes:** the server stores `SHA-256(ciphertext || iv)` for every message. Once every recipient has acknowledged a message, the ciphertext is deleted and only the hash remains.
- **Offline delivery:** messages wait on the server and are delivered at the recipient's next login.
- **Android app:** several servers at once, Turkish and English, light and dark themes.

## Architecture

```
 Android app (Flutter)                 Chat server (C# / .NET 10)          PostgreSQL
 ┌──────────────────────┐   TCP +      ┌─────────────────────────┐        ┌──────────────┐
 │ encrypts, signs,     │  mutual TLS  │ CA, sessions, routing,  │  EF    │ users, groups│
 │ decrypts; keeps the  │◄────────────►│ signature checks; sees  │◄──────►│ messages     │
 │ private key          │  [len][JSON] │ ciphertext only         │  Core  │ (hash + meta)│
 └──────────────────────┘              └─────────────────────────┘        └──────────────┘
```

Each packet is framed as a 4-byte length followed by a JSON body. The protocol, the security design and the UML diagrams are in [docs/](docs/README.md).

## Project layout

| Folder | Contents |
|---|---|
| [server/](server/README.md) | C# server, shared protocol library, integration tests, benchmark program, Docker setup |
| [mobile/](mobile/README.md) | Flutter Android client |
| [docs/uml/](docs/README.md) | PlantUML sequence, class, ER and deployment diagrams |
| [docs/report/](docs/report/) | Project report (ODT and PDF, in Turkish) and raw measurement results |

## Quick start

Requirements: Docker, Flutter 3.47 or newer with the Android SDK, and an emulator or phone.

```sh
# 1. Start the server and its database.
#    First create server/.env with the address the app connects to, for example
#    SERVER_HOST=10.0.2.2   (the host machine as seen from the Android emulator)
cd server
docker compose up -d --build

# 2. Get the server file (name, address, port and CA certificate) and copy it to the phone
docker compose cp chat:/app/data/securechat-server.json .

# 3. Run the app, then import the file from the server rail (+ → Import from file)
cd ../mobile
flutter pub get
flutter run
```

Running without Docker, deploying to a real server and the configuration options are covered in [server/README.md](server/README.md) and [mobile/README.md](mobile/README.md).

## Tests and measurements

```sh
cd server && docker compose up -d db && dotnet test     # 32 integration tests over real TLS sockets
cd mobile && flutter test                               # 32 client unit tests
```

The client also has integration tests that run against a live server (`mobile/test/integration`), and [server/README.md](server/README.md#benchmarks) explains how to run the benchmark program. Results on an i7-13650HX over loopback:

| Measurement | Result |
|---|---|
| Direct message, encrypting on the sender to decrypted text on the receiver | 9.1 ms median, 18.3 ms p99 |
| Server throughput | about 1,300 messages/s |
| Broadcast to all 256 users | one 120 KB frame |
| Messages lost or left as ciphertext on the server after delivery (15,004 sent) | 0 |

Full results and their interpretation are in chapter 8 of the [report](docs/report/g221210020_g231210002_g231210080_rapor.pdf).

## Team

| Student | Area |
|---|---|
| Ayhan Dalkıran (G221210020) | Server |
| Ömer Faruk Türkdoğdu (G231210002) | Mobile client |
| Hansın Evren Taşel (G231210080) | Packet structure and protocol |

## License

[MIT](LICENSE)
