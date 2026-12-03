# CP Share

Send text, images, and files between your **Fedora PC** and **Android phone** over the same Wi‑Fi network. No cloud account — traffic stays on your LAN.

<p><img src="docs/images/android-pairing.png" width="320" alt="CPShare Android pairing interface captured on a disposable emulator" /></p>

Actual Android pairing screen captured from the CI-built debug APK on a disposable
emulator. The preview does not demonstrate a physical cross-device transfer.

## Network and privacy

CPShare uses HTTP and WebSocket connections on the local network, without TLS.
The pairing token authenticates clients but does not encrypt traffic. Use a trusted
private LAN; do not forward port 8787 to the internet. Tokens, conversation history,
and attachments are stored locally. Host filesystem paths are omitted from network
transfer metadata, and request URLs are not logged by the server. Android release builds currently use the debug
signing configuration and are intended for development/sideload testing.

## How it works

1. Run the app on Fedora — it starts a local server and shows a QR code.
2. Run the same app on Android, scan the QR (or enter the PC address + token).
3. Use **Chat** on either device. Text, images and files appear together in one conversation.

## Prerequisites

### Fedora (desktop)

```bash
# Flutter SDK (if not already installed)
# git clone https://github.com/flutter/flutter.git -b stable ~/development/flutter
# export PATH="$HOME/development/flutter/bin:$PATH"

sudo dnf install -y clang cmake ninja-build gtk3-devel pkgconf-pkg-config \
  mesa-libGL-devel xz-devel

# Allow the share port through the firewall (default 8787)
sudo firewall-cmd --add-port=8787/tcp
# Persist across reboots:
sudo firewall-cmd --add-port=8787/tcp --permanent
sudo firewall-cmd --reload
```

### Android

- Android SDK / Android Studio (for `flutter run` on a device), **or**
- Build an APK and sideload it:

```bash
flutter build apk --release
# APK: build/app/outputs/flutter-apk/app-release.apk
```

## Run

```bash
git clone https://github.com/Defom09/cpshare.git
cd cpshare
export PATH="$HOME/development/flutter/bin:$PATH"
flutter pub get

# On the PC
flutter run -d linux

# On a phone (USB debugging enabled) or emulator
flutter run -d android
```

Both devices must be on the **same Wi‑Fi**. Cellular hotspot works if the PC is also on that hotspot.

## Pairing

| On PC | On phone |
|-------|----------|
| Open **Pair** — QR + address + token | **Scan QR code**, or type the address (`192.168.x.x:8787`) and token |

If connection fails, refresh the IP on the PC, confirm firewall port `8787/tcp`, and ensure both devices share a network (guest Wi‑Fi often isolates clients).

## Features

- Bidirectional **text**
- Bidirectional **images / files** (desktop drag-and-drop supported)
- Conversation with sent/received bubbles, timestamps, image previews, copy and open
- Download images and files to **Downloads/CP Share**
- Conversation history saved locally across restarts
- Incoming-transfer notifications on Linux and Android
- Android and GNOME Quick Settings shortcuts
- Connection status chip (Waiting / Connected / Offline)

## API (LAN server on the PC)

| Method | Path | Purpose |
|--------|------|---------|
| GET | `/health` | Ping |
| POST | `/pair` | `{ "token": "…" }` |
| GET | `/ws` | WebSocket (auth message first) |
| POST | `/text` | `{ "text": "…" }` + `X-Token` |
| POST | `/upload` | multipart file + `X-Token` |
| GET | `/download/:id` | File bytes + `X-Token` |
| GET | `/inbox` | List items + `X-Token` |

## Project layout

```
lib/
  main.dart / app.dart
  models/transfer_item.dart
  services/   # server, client, discovery, storage, share_controller
  screens/    # pair, conversation, home
  widgets/    # transfer_tile, drop_zone
```

## Verified release preparation

The audit ran Flutter 3.44.7 / Dart 3.12.2: static analysis reported no issues,
all 14 tests passed, and the Linux release bundle built successfully. The Android
debug APK also built successfully in GitHub Actions and installed/launched on a
disposable emulator. These results do not claim camera, notifications, or
cross-device behavior was verified on physical hardware.

## Validation

```bash
flutter analyze
flutter test
flutter build linux
```

The test suite covers dark layouts at phone and desktop widths, navigation and
text draft preservation, offline send failures, token rejection, pairing,
history synchronization, and text/file transfers in both directions against a
real local HTTP/WebSocket server. Camera scanning still needs a physical-device check. Conversation history and
cached attachments are stored locally in the application support directory.

The desktop release executable is `build/linux/x64/release/bundle/cp_share`.
Keep the entire `bundle` directory together when moving the app.

## Conversation and downloads

After pairing, both devices open the conversation and hide the Pair page. On the PC, settings → **Pair another device** opens the QR code again. Use the **+**
button to attach images or files. On the PC, you can also drop files directly
into the conversation. Ctrl+Enter sends text on desktop. A checkmark means the
send operation completed; it is not a read receipt.

Tap **Download** on any attachment to save a copy under **Downloads/CP Share**.
Existing downloads are preserved when names collide. Android 10 and newer use
public Downloads without broad storage permission; older Android versions show
Save As. **View** opens an image preview; **Open** uses your file's default app.

## Notifications and Quick Settings

Allow Android notifications when prompted. While paired, a foreground connection
service keeps the phone ready to receive in the background. Force-stopping the
app or restarting the device requires opening CP Share again. Connection loss
triggers automatic reconnect attempts; both devices still need network access.

Use the top-bar settings button → **Add to Quick Settings** on Android. Add the
tile in the system prompt, or use Quick Settings → Edit. Tapping the tile opens
CP Share. Use **Unpair device** in the same settings dialog to change PCs.

Install the Linux desktop integration after building:

```bash
python3 scripts/install-desktop.py
```

This installs the app bundle, launcher and GNOME Quick Settings extension for
the current user. GNOME must load a newly installed extension on the next login;
log out and back in once. It targets GNOME Shell 45–50. Closing the PC window
keeps receiving active; use settings → **Quit CP Share** to stop it. Clicking an
incoming notification opens the conversation. The launcher reopens the existing
window rather than starting another server.
