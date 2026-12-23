<div align="center">

# ◈ TrackX

### Your Android phone, reborn as a **240 Hz encrypted MacBook trackpad.**

Zero cloud. Zero router lock-in. Zero third-party bloat.  
Just instant auto-discovery, **ECDH P-256 + AES-256-GCM** end-to-end encryption, and silky sub-pixel MacBook precision.

<p>
  <img src="https://img.shields.io/badge/Android-APK%20(41%20KB)-black?style=for-the-badge&logo=android&logoColor=58bd7d" alt="Android APK" />
  <img src="https://img.shields.io/badge/macOS-13%2B%20Menu%20Bar%20Daemon-black?style=for-the-badge&logo=apple&logoColor=white" alt="macOS" />
  <img src="https://img.shields.io/badge/Interpolation-240%20Hz%20Sub--Pixel-black?style=for-the-badge" alt="240 Hz" />
  <img src="https://img.shields.io/badge/Crypto-ECDH%20P--256%20%2B%20AES--256--GCM-black?style=for-the-badge&color=58bd7d" alt="Encrypted" />
</p>

<p>
  <a href="https://github.com/mrwolf1920/TrackX/releases/latest"><strong>⬇ Download TrackX.apk &amp; TrackX.dmg</strong></a>
</p>

</div>

---

## Screenshots

<p align="center">
  <img src="docs/screenshot_connecting.png" alt="TrackX Auto-Pairing Screen" width="260" />
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/screenshot_trackpad.png" alt="TrackX Active Trackpad Screen" width="260" />
</p>

---

## Why TrackX?

- **Silky 240 Hz Glass-Glide Cursor:** The native Swift macOS daemon runs a **4 ms (240 fps)** sub-pixel exponential interpolator calibrated to macOS's default `1.0` tracking speed with zero stepping on tiny fingertip rolls or fast flicks.
- **Full Native Gesture Fidelity:** Built on an isolated `CGEventSource(.privateState)` engine that explicitly resets modifier flags after every shortcut—so Space switches never leave `Control` stuck and clicks reliably activate unfocused windows.
- **Locked Portrait UI, Smart Landscape Tracking:** Your trackpad stays full-height and spacious in Portrait while a `SENSOR_DELAY_FASTEST` orientation sensor rotates cursor, scroll, and gesture deltas seamlessly in Landscape.
- **End-to-End Encrypted by Default:** Ephemeral **ECDH P-256** key exchange (ANSI X9.63) + **SHA-256** session key derivation + **AES-256-GCM** encrypted `TCP_NODELAY` frames with monotonic 64-bit sequence numbers and replay protection.
- **Works Anywhere — Zero Hardcoding:** Dynamically discovers *any* Mac running `TrackX.app` over home Wi‑Fi, phone/Mac **Personal Hotspot** (no internet required), or **USB Tethering / `adb reverse`**.
- **Subtle Haptics & Clean Lockdown:** Crisp `CLOCK_TICK` / `KEYBOARD_TAP` feedback (silent while gliding), `startLockTask()` screen pinning, explicit **`X`** disconnect (no unwanted auto-reconnect), and a dedicated **`EXIT`** button that cleanly closes and restores normal phone controls.
- **Featherweight Zero-Dependency Builds:** Signed **41 KB** Android APK and **65 KB** native macOS DMG—no Electron, no npm runtime, no Gradle bloat.

---

## Architecture

```mermaid
flowchart LR
  A["Android Phone\n(TrackX.apk)"] -- "1. UDP 47651 Discovery\n(Wi-Fi / Hotspot / USB)" --> B["MacBook Daemon\n(TrackX.app)"]
  A <-- "2. ECDH P-256 Handshake\n(TCP 47653)" --> B
  A == "3. AES-256-GCM Encrypted\nTCP_NODELAY Control Stream" ==> B
  B --> C["240 Hz Sub-Pixel\nCGEvent Interpolator"]
```

---

## Supported MacBook Gestures

| Gesture | Action on Mac |
|---|---|
| **1-finger drag** | Smooth 240 Hz cursor move (supports stationary finger-roll) |
| **1-finger tap** | Left click (activates unfocused windows) |
| **1-finger double-tap** | Double click |
| **1-finger double-tap & move (>6 px)** | Drag & drop |
| **2-finger drag** | Smooth horizontal & vertical scroll *(never zooms)* |
| **2-finger tap** | Right click |
| **3-finger pinch in / out** | Zoom out (`⌘-`) / Zoom in (`⌘+`) |
| **3-finger swipe up / down** | Mission Control (`⌃↑`) / App Exposé (`⌃↓`) |
| **3-finger swipe left / right** | Switch Spaces (`⌃←` / `⌃→`) |
| **4-finger spread out** | Show Desktop (`F11`) |
| **4-finger pinch in** | Apps / Launchpad (`Apps.app` on macOS 27, `Launchpad.app` fallback) |

---

## Quick Start (60 Seconds)

### 1. Install on macOS
1. Download **`TrackX.dmg`** from the [Latest Release](https://github.com/mrwolf1920/TrackX/releases/latest).
2. Open the DMG and drag **`TrackX.app`** into **`/Applications`**.
3. Launch **`TrackX.app`** (it runs quietly in your top-right menu bar with no Dock icon).
4. Click the TrackX cursor icon → **`Grant Accessibility Permission…`** and toggle **`TrackX`** **ON** under **System Settings → Privacy & Security → Accessibility**.
5. Click **Allow** if macOS asks for **Local Network** permission.

### 2. Install on Android
1. Download **`TrackX.apk`** from the [Latest Release](https://github.com/mrwolf1920/TrackX/releases/latest) and install it (or run `adb install -r TrackX.apk`).
2. Open **TrackX** while your MacBook is on the same Wi‑Fi, connected to your phone's **Personal Hotspot**, or plugged in via **USB**:
   - **USB Direct (zero Wi‑Fi):** Run `adb reverse tcp:47653 tcp:47653` and open TrackX.
3. It auto-discovers and interlocks via encrypted ping—your phone becomes a trackpad instantly.

---

## Troubleshooting

- **Cursor doesn't move after updating/rebuilding `TrackX.app`:**  
  Because local builds are ad-hoc signed, macOS resets Accessibility trust on binary replacement. Open **System Settings → Privacy & Security → Accessibility** and toggle **`TrackX`** **OFF → ON** once.
- **3-finger swipe triggers a phone screenshot or split-screen:**  
  Android intercepts OEM system gestures *before* apps receive touches. On Vivo/Funtouch OS (and similar skins), toggle those two off once under **Settings → Shortcuts & Accessibility** (`S-capture` 3-finger screenshot and `Smart Split` 3-finger swipe up).
- **Strict Wi‑Fi blocks auto-discovery:**  
  Use your phone's **Personal Hotspot** (no mobile data needed), type your Mac's IP in the manual **Link** bar, or connect via **USB cable**.

---

## Build from Source

No Gradle or Xcode project needed—pure stdlib Python build scripts:

**Requirements:** macOS with Xcode Command Line Tools (`swiftc`, `codesign`, `hdiutil`), OpenJDK, Android SDK (`platforms/android-34`, `build-tools/34.0.0`), Python 3.

```bash
git clone https://github.com/mrwolf1920/TrackX.git
cd TrackX

python3 scripts/build_macos.py   # -> dist/TrackX.app & dist/TrackX.dmg
python3 scripts/build_apk.py     # -> signed dist/TrackX.apk
```

## Project Layout

```text
TrackX/
├── android/                 # Android WebView host, ECDH+AES crypto, orientation & haptics
│   └── src/com/trackx/app/
├── macos/                   # Headless Swift menu-bar daemon (240 Hz CGEvent + CryptoKit)
├── web/                     # Monochrome UI & multi-finger gesture engine
├── scripts/                 # Zero-dependency APK & DMG builders + icon generator
└── docs/                    # Preview screenshots
```

---

<div align="center">
  Built with zero fluff. <strong>Star the repo</strong> if TrackX turns your phone into your favorite spare trackpad.
</div>
