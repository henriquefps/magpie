# magpie (Android client)

The phone side of magpie — see the [top-level README](../README.md) for
the overall architecture and wire protocol.

## Build & install

**Easiest:** open `android/` in Android Studio, plug in your phone (USB
debugging on), and hit Run. A normal debug install — there's no release
signing or Play Store distribution involved, so debug is the "real" build
here, not a lesser one.

**Command line**, if you'd rather not open Android Studio (requires the
Android SDK, compileSdk 36, and JDK 17):

```sh
cd android
JAVA_HOME=$(/usr/libexec/java_home -v 17) ./gradlew assembleDebug
adb install app/build/outputs/apk/debug/app-debug.apk
```

(If `java_home` doesn't find a JDK 17, point `JAVA_HOME` directly at one —
e.g. `/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home` on an
Apple Silicon Mac with `brew install openjdk@17`.)

## How to use

1. On the Mac, click the bird in the menu bar → **Show QR code…**
2. Open the app, tap **Scan QR code**, and scan it. That's the entire
   pairing flow — there's no manual IP/port/code entry, since the QR also
   carries the Mac's TLS certificate fingerprint (not something you'd type
   by hand), and pairing is TLS-pinned to it.
3. Grant the camera permission (for scanning) and the notification
   permission when prompted (Android 13+) — the sync service runs as a
   foreground service and needs a persistent notification to keep running.
4. Copy text or an image on either device; it should show up on the
   other's clipboard. Files sent from the Mac land in your phone's
   Downloads via a notification (tap it to open the file with any app);
   files/images copied or shared on the phone sync to the Mac the same way.

Once paired, the app reconnects automatically — reopening it, or
rebooting the phone, doesn't require scanning again.

## Background clipboard sync — read this

Android has restricted background clipboard **reads** since API 29: an app
without input focus generally can't see clipboard changes made in other
apps unless it's the default IME or holds a foreground service with an
active listener. Writing the clipboard (Mac → phone) has no such
restriction and always works in the background. Files always sync too,
since they're sent explicitly rather than clipboard-triggered.

For phone → Mac, there are two ways to get text/images across:

1. **Automatic while the app is open.** `ClipboardSyncService`'s
   `OnPrimaryClipChangedListener` fires and reads succeed whenever the app
   has focus — no setup needed.
2. **Manual, from the app, works regardless of foreground/background.**
   The "Sync clipboard now" button reads and sends at the moment you tap
   it — a real foreground button press, so it always works.

Two things were tried and dropped after testing confirmed they don't
actually work, on-device:

- **A notification action** that routed the read through an invisible
  trampoline Activity (focus happening in `onResume()`) — still didn't
  restore a working background read.
- **An opt-in Accessibility Service**, the technique some clipboard-manager
  apps rely on for a background-read exemption — also didn't restore
  automatic background sync in testing. This isn't part of Android's
  documented API contract, and it appears to no longer work (Google has
  tightened background clipboard access over several OS versions).

So: open the app when you want phone → Mac sync, or tap "Sync clipboard
now" if you don't want to fully switch to it. Mac → phone and file
transfers both work regardless.

## Stack

- **Kotlin**, single-module Gradle project (no multi-module split — this
  is a small app)
- **Jetpack Compose** (Material 3) — pairing screen only, no other UI
- **OkHttp** — WebSocket client over `wss://`, with a pinned
  `X509TrustManager` (`PinnedTrustManager`) instead of normal CA validation
- **zxing-android-embedded** — QR scanning (camera + decode handled by the
  library)
- **org.json** (built into the Android SDK) — wire protocol encoding, no
  serialization library needed
- **MediaStore.Downloads** — scoped-storage-compliant file writes, no
  legacy storage permission
- **FileProvider** — hands the Mac's images to the clipboard as a
  `content://` URI, since `ClipData` can't carry raw bytes

## TLS / pairing security

There's no CA for a LAN with no domain name, so this isn't normal
certificate validation — `PinnedTrustManager` pins to the *exact*
certificate fingerprint scanned from the Mac's QR (trust-on-first-use,
same idea as SSH host keys). Hostname verification is disabled
(`hostnameVerifier { _, _ -> true }`) because the connection is to a raw
IP the certificate's CN was never going to match anyway — the fingerprint
pin is the real identity check here, and it's strictly stronger than
hostname matching would have been. This is also why there's no manual
pairing fallback: a 64-character hex fingerprint isn't practical to type,
so scanning the QR is the only way in.

## Gotchas

- `minSdk` is 29 (Android 10) — chosen because that's also where the
  clipboard background restriction starts, so there was no compatibility
  branch worth keeping for older versions here.
- The foreground service type is `dataSync`; Android 14+ enforces that a
  declared type match what the service actually does, and denies startup
  otherwise.
- If the Mac's certificate ever changes (e.g. `identity.p12` was deleted
  and regenerated), the pinned fingerprint on the phone no longer matches
  and the connection is correctly rejected — re-pair via a fresh QR scan.
