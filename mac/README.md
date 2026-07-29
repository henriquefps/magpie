# magpie (Mac host)

The host side of magpie — see the [top-level README](../README.md) for the
overall architecture and wire protocol. Same skeleton as
[quill](../../quill) and [parrot](../../parrot): single Swift binary,
menu-bar tray, no app bundle.

## Build & install

```sh
cd mac
swift build -c release
sudo cp .build/release/magpie /usr/local/bin/magpie
magpie install --launch-at-login   # optional — runs in the background on login
```

**Requires:** macOS 14+.

## How to use

1. **Run it** (`magpie` in a terminal, or the LaunchAgent).
2. **Click the bird in the menu bar → Show QR code…**
3. **Scan it with the Android app.** That's the whole pairing flow — the QR
   carries the IP, port, one-time code, and this Mac's TLS certificate
   fingerprint, so there's nothing to type.
4. Once paired, copying text or an image on either device shows up on the
   other's clipboard. Files sent from the phone land in `~/Downloads`.
   Use **Manage devices…** in the menu to see paired phones or revoke one.

Pairing codes are single-use in the real sense: pairing mints the phone a
separate permanent token and immediately retires the code, so it can't
pair a second device or be replayed by anyone who saw the QR later.
Already-paired phones keep working after that — their token is remembered
in `~/.config/magpie/paired-devices.json`, independent of the current code.

## CLI

```sh
magpie                        # run the menu-bar daemon (^C to quit)
magpie run --port <n>         # custom port (default 7420)
magpie pair                   # show the current pairing code (reference only — pairing is QR-only)
magpie pair --regenerate      # issue a new code (doesn't affect already-paired phones)
magpie doctor                 # check port + Downloads folder
magpie install --launch-at-login
magpie install --uninstall
```

## Uninstall

```sh
magpie install --uninstall              # stops it and removes the LaunchAgent
sudo rm /usr/local/bin/magpie           # removes the binary
rm -rf ~/.config/magpie                 # optional — pairing codes, paired devices, TLS identity
```

`install --uninstall` only removes the LaunchAgent (`~/Library/LaunchAgents/dev.hfps.magpie.plist`)
and stops the running daemon — it doesn't touch the binary or your data.
If you're just moving the LaunchAgent aside temporarily (not uninstalling
for good), stop there and skip the other two.

Note the third command *does* delete paired-device tokens and the TLS
identity — if you reinstall later and re-pair, that's fine (fresh QR,
fresh code), but any phone still holding the old pairing will need to
scan a new QR since the old one references a now-gone device token and
certificate.

## Stack

- **Swift** — single SPM executable target, zero third-party Swift
  dependencies (does shell out to the system's `/usr/bin/openssl` once, to
  generate the self-signed TLS identity — see below)
- **Network.framework** (`NWListener` + `NWProtocolTLS` + `NWProtocolWebSocket`)
  — WSS server, no external WS/TLS library
- **NSPasteboard** — clipboard read (polled, no push API) and write
- **NSStatusItem** — the whole UI

## TLS

There's no public CA for a LAN with no domain name, so magpie generates a
self-signed certificate once (`~/.config/magpie/identity.p12`, via
`/usr/bin/openssl` — part of the base macOS install) and pairs it with a
trust-on-first-use model: the pairing QR carries the certificate's SHA-256
fingerprint, and the phone pins to that exact certificate rather than
validating a chain. This is also why pairing dropped manual IP/port/code
entry — a 64-character fingerprint isn't practical to type by hand, so the
QR is the only path in.

## Gotchas

- macOS will prompt for **Local Network** permission on first run (System
  Settings → Privacy & Security → Local Network) — required for any
  incoming LAN connections. If a phone can't connect, check this first.
- The port-availability check in `magpie doctor` is a best-effort probe
  (bind-and-release); it can't fully rule out a race with something else
  grabbing the port between the check and `magpie run` actually starting.
- If `~/.config/magpie/identity.p12` is ever deleted, magpie generates a
  new certificate on next launch — every already-paired phone will then
  see a fingerprint mismatch and refuse to reconnect (correctly — from
  their side, the server's identity genuinely changed) until re-paired via
  a fresh QR scan.
