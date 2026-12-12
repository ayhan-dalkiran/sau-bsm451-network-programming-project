# Design Documents

UML diagrams for the secure messaging application (BSM-451, Topic 1), written in PlantUML.

## Diagrams

| File | Type | Shows |
|---|---|---|
| [01-registration.puml](uml/01-registration.puml) | Sequence | Key pair generation, CSR, certificate issued by the private CA |
| [02-login.puml](uml/02-login.puml) | Sequence | Mutual TLS, password login, one session per user, disconnect |
| [03-direct-message.puml](uml/03-direct-message.puml) | Sequence | E2E encrypted message to a single user; refreshing a stale cached certificate |
| [04-group-message.puml](uml/04-group-message.puml) | Sequence | Group creation and E2E encrypted group message |
| [05-broadcast-message.puml](uml/05-broadcast-message.puml) | Sequence | E2E encrypted message to all connected users (optionally also offline ones); the server, not the sender, decides who receives it |
| [06-offline-delivery.puml](uml/06-offline-delivery.puml) | Sequence | Delivering stored messages when a user comes online |
| [07-class-diagram.puml](uml/07-class-diagram.puml) | Class | Client, server and shared protocol classes |
| [08-database-er.puml](uml/08-database-er.puml) | ER | Database tables and relations |
| [09-deployment.puml](uml/09-deployment.puml) | Deployment | Machines, components and trust boundaries |
| [10-device-enrollment.puml](uml/10-device-enrollment.puml) | Sequence | Moving an account to a new device; the old device is signed out; others notice via `CERT_CHANGED` |

`_style.iuml` holds the shared styling and is included by every diagram.

## Rendering

```sh
# PNG or SVG next to the sources
plantuml -tpng docs/uml/*.puml
plantuml -tsvg docs/uml/*.puml
```

In VS Code, the **PlantUML** extension (`jebbs.plantuml`) previews with `Alt+D`.

## Design summary

- **Transport:** TCP with mutual TLS. Both sides present certificates signed by the project's private CA.
- **Trust anchor:** each chat server has its own CA. The app bundles none; users import the server's `securechat-server.json` (name, host, port, CA certificate) or paste its `ca.crt`.
- **End-to-end encryption:** hybrid scheme. Each message is encrypted once with a random AES-256-GCM key; that key is wrapped with RSA-OAEP for every recipient (and the sender). Messages are signed with RSA-PSS.
- **Server role:** relays and stores ciphertext only. It never sees plaintext or private keys.
- **Storage:** every message is saved with `content_hash = SHA-256(ciphertext || iv)`. A hash alone is one-way and cannot be shown to the user later, so the ciphertext is stored alongside it.
- **Devices:** one active device per user and server. `ENROLL_DEVICE` (password + new CSR) replaces the user's certificate; the old device is signed out (`LOGGED_IN_ELSEWHERE`) and later logins with its certificate fail with `DEVICE_REPLACED`.
- **Stale certificates:** clients cache other users' certificates, and nobody is told when a user logs in, logs out or changes device. Every `SEND_*` names the certificate each key was wrapped for (`certFingerprints`); the server answers `CERT_CHANGED` if one is no longer current, and the client fetches it again and re-sends. A received signature that fails with a cached certificate is checked once more with a freshly fetched one.
- **Presence is private:** no packet tells a client who is online. A broadcast is encrypted for every registered user (`GET_CERTS`), and the server keeps only the key owners connected at that moment. With `BROADCAST_TO_OFFLINE_USERS=true` it keeps every key owner instead, and offline users get the broadcast at their next login.
- **Size:** at most 256 registered users per server (`SERVER_FULL` after that), so a broadcast with one wrapped key per user always fits in a frame.
- **Offline users:** each recipient has a `message_recipients` row with `delivered_at = NULL` until the client ACKs. Pending rows are delivered at the next login.
- **Framing:** each packet is `[4-byte length][JSON body]` on the TLS stream.
