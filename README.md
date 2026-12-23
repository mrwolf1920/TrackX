# TrackX — Encrypted MacBook Trackpad (Android + macOS)

Turn any Android phone into a silky-smooth **120 Hz**, end-to-end encrypted precision trackpad for your MacBook—with zero hardcoded device targets and a minimalist monochrome UI.

![TrackX Connecting](docs/screenshot_connecting.png)
![TrackX Trackpad](docs/screenshot_trackpad.png)

## Features
- **Auto-Discovery (Zero Hardcoding):** Dynamically discovers any nearby Mac running `TrackX.app` over local Wi‑Fi / Personal Hotspot (UDP `47651`) or direct USB link.
- **Dual Transport:**
  - **Wireless:** Works over home Wi‑Fi or phone/Mac **Personal Hotspot** (no internet required).
  - **USB Tethering / Direct Cable:** Plug in with USB Tethering or `adb reverse tcp:47653 tcp:47653` for zero-Wi‑Fi operation.
- **End-to-End Encrypted:** Ephemeral **ECDH P-256** key exchange (ANSI X9.63) + **SHA-256** session key derivation + **AES-256-GCM** encrypted `TCP_NODELAY` frames with monotonic sequence numbers and a 64-packet replay window.
- **120 Hz Smooth Cursor:** macOS daemon runs an 8 ms exponential glide interpolator tuned to macOS's default `1.0` tracking speed with a gentle acceleration curve.
- **Locked Portrait UI + Auto-Rotating Movement:** Trackpad stays full-height in Portrait while an orientation sensor (`SENSOR_DELAY_FASTEST`) rotates cursor, scroll, and gesture deltas seamlessly in Landscape.
- **Subtle Haptic Feedback:** Soft `CLOCK_TICK` and crisp `KEYBOARD_TAP` feedback on taps, pinches, and gestures (silent while gliding).
- **Screen Pinning & Clean Exit:** Uses immersive sticky fullscreen, edge gesture exclusion, and `startLockTask()` while active. Red **`X`** explicitly disconnects without auto-reconnecting; **`EXIT`** closes the app and restores normal phone controls.
- **Dark / Light Theme:** Built-in monochrome theme toggle.

## Supported MacBook Gestures
| Gesture | Action on Mac |
|---|---|
| 1-finger drag | Smooth 120 Hz cursor move |
| 1-finger tap | Left click |
| 1-finger double-tap | Double click |
| 1-finger double-tap & drag | Drag & drop |
| 2-finger drag | Smooth horizontal & vertical scroll |
| 2-finger tap | Right click |
| 2-finger pinch in / out | Zoom out (`⌘-`) / Zoom in (`⌘+`) |
| 3-finger swipe up / down | Mission Control (`⌃↑`) / App Exposé (`⌃↓`) |
| 3-finger swipe left / right | Switch Spaces (`⌃←` / `⌃→`) |
| 4-finger spread out | Show Desktop (`F11`) |
| 4-finger pinch in | Apps / Launchpad (`Apps.app` on macOS 27, `Launchpad.app` fallback) |

## Quick Start

### 1. macOS Companion (`TrackX.app` / `TrackX.dmg`)
1. Download `TrackX.dmg` from Releases (or build with `python3 scripts/build_macos.py`).
2. Drag **`TrackX.app`** into **`/Applications`** and launch it (runs quietly in your menu bar).
3. Click the TrackX cursor icon in the menu bar → **Grant Accessibility Permission…** and toggle **TrackX** **ON** in **System Settings → Privacy & Security → Accessibility**.
4. Allow **Local Network** access if macOS prompts.

### 2. Android App (`TrackX.apk`)
1. Download `TrackX.apk` from Releases (or build with `python3 scripts/build_apk.py`).
2. Install on your phone:
   ```bash
   adb install -r TrackX.apk
   ```
3. Open TrackX—it automatically finds and interlocks with your Mac.
   - *Tip for Android phones with OEM 3-finger screenshot / split-screen gestures (e.g. Vivo/Funtouch OS):* Disable those two toggles once in **Settings → Shortcuts & Accessibility** so Android doesn't intercept 3-finger Mac swipes.

## Build from Source
Requirements: macOS with Xcode Command Line Tools (`swiftc`, `codesign`, `hdiutil`), OpenJDK, Android SDK (`platforms/android-34`, `build-tools/34.0.0`), Python 3.

```bash
python3 scripts/build_macos.py   # builds dist/TrackX.app & dist/TrackX.dmg
python3 scripts/build_apk.py     # builds signed dist/TrackX.apk
```

## Project Structure
- `web/` — Monochrome TrackX UI & multi-finger gesture engine (`index.html`, `styles.css`, `app.js`)
- `android/` — Android WebView host, `TrackXCrypto.java` (ECDH P-256 + AES-256-GCM), `TrackXOrientationListener.java`, and discovery/TCP client
- `macos/` — Headless Swift menu-bar daemon (`TrackXMac.swift`) with CoreGraphics 120 Hz interpolator & CryptoKit E2EE
- `scripts/` — Zero-dependency APK & DMG build scripts
