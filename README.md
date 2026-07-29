# magpie

A minimal, local-network universal clipboard + file drop between a Mac and
one or more Android phones. Mac is the host (a menu-bar daemon, same
skeleton as [quill](../quill) and [parrot](../parrot)); phones are clients,
connecting by fixed IP — no discovery service, no cloud, nothing leaves your
LAN.

Named for the bird that collects shiny things and carries them off.

## Install

**Mac** (requires macOS 14+):

```sh
cd mac
swift build -c release
sudo cp .build/release/magpie /usr/local/bin/magpie
magpie install --launch-at-login   # runs in the background from login on
```

**Android** (requires Android Studio, or the SDK + JDK 17 for the command
line — see [android/README.md](android/README.md)):

Open `android/` in Android Studio and run it onto your device — no release
signing or special setup needed, a normal debug install is enough.

Then pair once: click the bird in the Mac's menu bar → **Show QR code…**,
and scan it from the Android app. Full details, the uninstall steps, and
the "why" behind the setup are in [mac/README.md](mac/README.md) and
[android/README.md](android/README.md).

## How it works

```
┌─────────────────────┐        WebSocket over TLS (wss://<mac-ip>:7420)        ┌──────────────────────┐
│   Mac (host)         │◀──────────────────────────────────────────────────────▶│  Android (client)     │
│                       │           one connection per paired phone              │                       │
│ • NWListener+WS+TLS   │                                                        │ • Foreground service  │
│ • NSPasteboard watch  │                                                        │ • ClipboardManager    │
│ • writes ~/Downloads  │                                                        │ • writes Downloads/   │
└─────────────────────┘                                                        └──────────────────────┘
```

- **Mac is always the host.** It listens on a fixed TCP port (default
  `7420`) and accepts WSS connections from any paired phone. Multiple
  phones can be connected at once — a clipboard change on the Mac fans out
  to every paired, connected client; a change from any phone updates the
  Mac and every *other* paired phone.
- **Fixed IP, no discovery.** Both sides already have static IPs on the LAN
  (per your network setup), so there's no mDNS/Bonjour layer to get right —
  the phone learns the Mac's IP from the pairing QR, not by scanning.
- **Encrypted, self-signed, trust-on-first-use.** There's no public CA for
  a LAN with no domain name, so the Mac generates a self-signed certificate
  once (`~/.config/magpie/identity.p12`) and the pairing QR carries its
  SHA-256 fingerprint. The phone pins to that exact certificate the moment
  it scans — not a CA chain, since none exists — so anything presenting a
  different certificate afterward (a real MITM on the LAN, not just an
  untrusted-cert warning) is rejected outright. This is also why pairing is
  QR-only: a 64-character hex fingerprint isn't something you type by hand,
  so there's no manual IP/port/code entry fallback.
- **Pairing token, not open access, and the pairing code is single-use.**
  The QR encodes `magpie://<ip>:<port>/<code>?fp=<cert-sha256>`. That
  one-time code and the phone's ongoing credential are deliberately
  different strings: on a successful pair, the Mac mints a brand-new
  permanent device token, sends it back in `pair-accepted`, and immediately
  retires the pairing code by generating the next one — so the code that
  was just used can't pair a second device, and doesn't even work as a
  reconnect credential for anyone who merely saw it (an old QR screenshot,
  a shoulder-surfed code). The phone swaps to the new token transparently.
  Paired devices persist in `~/.config/magpie/paired-devices.json` and can
  be revoked from the Mac's menu bar (Manage devices…); anything on the LAN
  without a valid token — or presenting the wrong certificate — is rejected
  at the WebSocket handshake.
- **Background on Android, honestly:** Android blocks background clipboard
  *reads* since API 29 unless the app holds input focus or runs as a
  foreground service with an active listener — this is a documented
  platform restriction, not a bug we can route around. magpie's Android
  side runs the sync as a foreground service (persistent low-priority
  notification) to get that listener to fire as reliably as the platform
  allows; Mac → phone delivery (writing the phone's clipboard) has no such
  restriction and always works in the background.

## Wire protocol

One WebSocket connection per paired phone. Every message is a JSON **control
frame** (WS text frame); binary payloads (image bytes, file bytes) follow
immediately as a **binary frame**, correlated by `id`. This keeps small
clipboard-text messages cheap (no base64 bloat) while still riding one
connection.

Control frame shape:

```json
{ "id": "uuid", "type": "clipboard-text", "text": "copied string" }
{ "id": "uuid", "type": "clipboard-image", "mime": "image/png", "bytes": 48213 }
{ "id": "uuid", "type": "file", "name": "invoice.pdf", "mime": "application/pdf", "bytes": 1839213 }
{ "id": "uuid", "type": "pair-request", "token": "K7QX-9F2M", "deviceName": "Pixel 9" }
{ "id": "uuid", "type": "pair-accepted", "token": "Q4MZ-7WXA", "deviceName": "Henrique's Mac" }
{ "id": "uuid", "type": "pair-rejected", "reason": "invalid token" }
```

- `pair-accepted.token` is the phone's new *permanent* device token, not
  an echo of the one-time code it just used — the client must persist it
  and send it (not the original code) on every future `pair-request`.
- `clipboard-text` / `pair-*` are control-only — no binary frame follows.
- `clipboard-image` and `file` are immediately followed by one binary WS
  frame of exactly `bytes` length — the raw payload.
- The receiver applying a `clipboard-text`/`clipboard-image` locally must
  suppress its own watcher from re-broadcasting that exact change back
  (echo suppression) — otherwise a two-device setup ping-pongs the same
  clipboard entry forever.
- `id` is a UUID the sender generates; used for echo suppression and future
  ack/retry, not required to be globally unique beyond that.

## Repo layout

```
magpie/
├── mac/       Swift Package — the host daemon (magpie CLI + menu bar)
└── android/   Kotlin/Gradle — the phone client (foreground service + UI)
```

See [mac/README.md](mac/README.md) and [android/README.md](android/README.md)
for platform-specific build/install instructions.

## License

GPLv3 — see [LICENSE](LICENSE).
