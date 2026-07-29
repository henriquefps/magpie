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
2. **Click the bird in the menu bar** to see the pairing code and how many
   phones are connected.
3. On the Android app, enter this Mac's IP address, port (`7420` by
   default), and the pairing code shown in the menu.
4. Once paired, copying text or an image on either device shows up on the
   other's clipboard. Files sent from the phone land in `~/Downloads`.

Pairing codes are one-time-to-enter, not one-time-to-use: once a phone
pairs, it stays paired (remembered in
`~/.config/magpie/paired-devices.json`) even after you regenerate the code
for the *next* new device.

## CLI

```sh
magpie                        # run the menu-bar daemon (^C to quit)
magpie run --port <n>         # custom port (default 7420)
magpie pair                   # show the current pairing code
magpie pair --regenerate      # issue a new code (doesn't affect already-paired phones)
magpie doctor                 # check port + Downloads folder
magpie install --launch-at-login
magpie install --uninstall
```

## Stack

- **Swift** — single SPM executable target, zero third-party dependencies
- **Network.framework** (`NWListener` + `NWProtocolWebSocket`) — WebSocket
  server, no external WS library
- **NSPasteboard** — clipboard read (polled, no push API) and write
- **NSStatusItem** — the whole UI

## Gotchas

- macOS will prompt for **Local Network** permission on first run (System
  Settings → Privacy & Security → Local Network) — required for any
  incoming LAN connections. If a phone can't connect, check this first.
- The port-availability check in `magpie doctor` is a best-effort probe
  (bind-and-release); it can't fully rule out a race with something else
  grabbing the port between the check and `magpie run` actually starting.
