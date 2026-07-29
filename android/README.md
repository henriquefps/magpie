# magpie (Android client)

The phone side of magpie — see the [top-level README](../README.md) for
the overall architecture and wire protocol.

## Build & install

Requires the Android SDK (compileSdk 36) and JDK 17.

```sh
cd android
JAVA_HOME=$(/usr/libexec/java_home -v 17) ./gradlew assembleDebug
adb install app/build/outputs/apk/debug/app-debug.apk
```

(If `java_home` doesn't find a JDK 17, point `JAVA_HOME` directly at one —
e.g. `/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home` on an
Apple Silicon Mac with `brew install openjdk@17`.)

## How to use

1. On the Mac, run `magpie pair` (or open the menu bar item) to get the
   current pairing code.
2. Open the app, enter the Mac's IP address, port (`7420` by default), and
   the pairing code, then tap **Connect**.
3. Grant the notification permission when prompted (Android 13+) — the
   sync service runs as a foreground service and needs a persistent
   notification to keep running.
4. Copy text or an image on either device; it should show up on the
   other's clipboard. Files sent from the Mac land in your phone's
   Downloads via a notification; files/images copied on the phone sync to
   the Mac the same way.

## Background clipboard sync — read this

Android has restricted background clipboard **reads** since API 29: an app
without input focus generally can't see clipboard changes made in other
apps unless it's the default IME or holds a foreground service with an
active listener. magpie runs `ClipboardSyncService` as a foreground service
(low-priority persistent notification) specifically to get
`OnPrimaryClipChangedListener` the best realistic chance of firing while
backgrounded — this matches what other clipboard-sync apps (e.g. KDE
Connect) do — but it's **not guaranteed on every device/Android version**;
some OEM skins are more aggressive about killing background listeners than
stock Android.

What's unaffected by this restriction:
- **Mac → phone always works in the background** — writing the clipboard
  has no such restriction.
- **Files always sync** regardless of clipboard state, since they're sent
  explicitly (not clipboard-triggered).

If phone → Mac clipboard sync feels flaky while the app is backgrounded on
your specific device, that's the platform restriction, not a magpie bug —
opening the app briefly after copying is the reliable workaround.

## Stack

- **Kotlin**, single-module Gradle project (no multi-module split — this
  is a small app)
- **Jetpack Compose** (Material 3) — pairing screen only, no other UI
- **OkHttp** — WebSocket client (the one real dependency; everything else
  is androidx/platform APIs)
- **org.json** (built into the Android SDK) — wire protocol encoding, no
  serialization library needed
- **MediaStore.Downloads** — scoped-storage-compliant file writes, no
  legacy storage permission
- **FileProvider** — hands the Mac's images to the clipboard as a
  `content://` URI, since `ClipData` can't carry raw bytes

## Gotchas

- `minSdk` is 29 (Android 10) — chosen because that's also where the
  clipboard background restriction starts, so there was no compatibility
  branch worth keeping for older versions here.
- The foreground service type is `dataSync`; Android 14+ enforces that a
  declared type match what the service actually does, and denies startup
  otherwise.
