#!/usr/bin/env python3
"""Builds standalone signed Android APK: dist/TrackX.apk."""

import shutil
import subprocess
import zipfile
from pathlib import Path

from icon_gen import export_icon_png

ROOT_DIR = Path(__file__).resolve().parent.parent
WEB_DIR = ROOT_DIR / "web"
ANDROID_DIR = ROOT_DIR / "android"
DIST_DIR = ROOT_DIR / "dist"

JAVA_BIN = "/opt/homebrew/opt/openjdk/bin/java"
JAVAC_BIN = "/opt/homebrew/opt/openjdk/bin/javac"
KEYTOOL_BIN = "/opt/homebrew/opt/openjdk/bin/keytool"

SDK_ROOT = Path("/opt/homebrew/share/android-commandlinetools")
ANDROID_JAR = SDK_ROOT / "platforms" / "android-34" / "android.jar"
BUILD_TOOLS = SDK_ROOT / "build-tools" / "34.0.0"
AAPT2_BIN = BUILD_TOOLS / "aapt2"
D8_JAR = BUILD_TOOLS / "lib" / "d8.jar"
ZIPALIGN_BIN = BUILD_TOOLS / "zipalign"
APKSIGNER_JAR = BUILD_TOOLS / "lib" / "apksigner.jar"


def run(cmd):
    print(">>", " ".join(str(c) for c in cmd))
    subprocess.run([str(c) for c in cmd], check=True)


def build_apk() -> Path:
    build_work = ANDROID_DIR / "build"
    if build_work.exists():
        shutil.rmtree(build_work)
    build_work.mkdir(parents=True, exist_ok=True)
    DIST_DIR.mkdir(parents=True, exist_ok=True)

    # Sync web assets
    assets_web = ANDROID_DIR / "assets" / "web"
    if assets_web.exists():
        shutil.rmtree(assets_web)
    shutil.copytree(WEB_DIR, assets_web)

    # Generate launcher icons
    for density, sz in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)]:
        export_icon_png(ANDROID_DIR / "res" / f"mipmap-{density}" / "ic_launcher.png", sz)

    # 1. aapt2 compile resources
    res_zip = build_work / "res.zip"
    run([AAPT2_BIN, "compile", "--dir", ANDROID_DIR / "res", "-o", res_zip])

    # 2. aapt2 link
    unsigned_apk = build_work / "unsigned.apk"
    gen_dir = build_work / "gen"
    gen_dir.mkdir(parents=True, exist_ok=True)
    run([
        AAPT2_BIN, "link",
        "-I", ANDROID_JAR,
        "--manifest", ANDROID_DIR / "AndroidManifest.xml",
        "-A", ANDROID_DIR / "assets",
        "--java", gen_dir,
        "-o", unsigned_apk,
        res_zip,
    ])

    # 3. Compile Java sources
    classes_dir = build_work / "classes"
    classes_dir.mkdir(parents=True, exist_ok=True)
    java_files = list((ANDROID_DIR / "src").rglob("*.java")) + list(gen_dir.rglob("*.java"))
    run([JAVAC_BIN, "--release", "8", "-classpath", ANDROID_JAR, "-d", classes_dir, *java_files])

    # 4. Dex with d8
    dex_dir = build_work / "dex"
    dex_dir.mkdir(parents=True, exist_ok=True)
    class_files = list(classes_dir.rglob("*.class"))
    run([JAVA_BIN, "-cp", D8_JAR, "com.android.tools.r8.D8", "--release", "--min-api", "24", "--lib", ANDROID_JAR, "--output", dex_dir, *class_files])

    # 5. Add classes.dex to APK
    with zipfile.ZipFile(unsigned_apk, "a", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.write(dex_dir / "classes.dex", "classes.dex")

    # 6. Align
    aligned_apk = build_work / "aligned.apk"
    run([ZIPALIGN_BIN, "-f", "4", unsigned_apk, aligned_apk])

    # 7. Debug keystore & sign
    keystore = build_work / "debug.jks"
    run([
        KEYTOOL_BIN, "-genkeypair", "-v",
        "-keystore", keystore,
        "-storepass", "android",
        "-alias", "androiddebugkey",
        "-keypass", "android",
        "-keyalg", "RSA", "-keysize", "2048", "-validity", "10000",
        "-dname", "CN=TrackX,O=TrackX,C=US",
    ])
    out_apk = DIST_DIR / "TrackX.apk"
    run([
        JAVA_BIN, "-jar", APKSIGNER_JAR, "sign",
        "--ks", keystore,
        "--ks-pass", "pass:android",
        "--key-pass", "pass:android",
        "--out", out_apk,
        aligned_apk,
    ])
    print(f"Built signed APK: {out_apk} ({out_apk.stat().st_size} bytes)")
    return out_apk


if __name__ == "__main__":
    build_apk()
