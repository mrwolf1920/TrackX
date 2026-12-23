#!/usr/bin/env python3
"""Builds headless encrypted macOS companion app: dist/TrackX.app & dist/TrackX.dmg."""

import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MACOS_DIR = ROOT / "macos"
DIST_DIR = ROOT / "dist"
APP_DIR = DIST_DIR / "TrackX.app"
DMG_PATH = DIST_DIR / "TrackX.dmg"


def build():
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    if APP_DIR.exists():
        shutil.rmtree(APP_DIR)

    contents = APP_DIR / "Contents"
    macos_bin_dir = contents / "MacOS"
    macos_bin_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(MACOS_DIR / "Info.plist", contents / "Info.plist")

    bin_path = macos_bin_dir / "TrackX"
    cmd = [
        "swiftc",
        "-O",
        "-parse-as-library" if False else "-whole-module-optimization",
        "-framework", "Cocoa",
        "-framework", "CoreGraphics",
        "-framework", "CryptoKit",
        str(MACOS_DIR / "TrackXMac.swift"),
        "-o", str(bin_path),
    ]
    print("Compiling macOS daemon:", " ".join(cmd))
    subprocess.run(cmd, check=True)

    # Ad-hoc codesign so macOS Accessibility permissions persist cleanly
    subprocess.run(["codesign", "--force", "--deep", "--sign", "-", str(APP_DIR)], check=True)

    # Package DMG
    if DMG_PATH.exists():
        DMG_PATH.unlink()
    staging = DIST_DIR / "dmg_staging"
    if staging.exists():
        shutil.rmtree(staging)
    staging.mkdir(parents=True, exist_ok=True)
    shutil.copytree(APP_DIR, staging / "TrackX.app")
    subprocess.run(
        ["hdiutil", "create", "-volname", "TrackX", "-srcfolder", str(staging), "-ov", "-format", "UDZO", str(DMG_PATH)],
        check=True,
    )
    shutil.rmtree(staging)
    print(f"Built {APP_DIR} and {DMG_PATH}")


if __name__ == "__main__":
    build()
