#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# Generate icon once if missing.
if [[ ! -f "$ROOT/Support/AppIcon.icns" ]]; then
    ICONSET="$ROOT/.build/AppIcon.iconset"
    mkdir -p "$ICONSET"
    swift "$ROOT/scripts/make-icon.swift" "$ICONSET"
    iconutil -c icns -o "$ROOT/Support/AppIcon.icns" "$ICONSET"
fi

# Generate bundled original alert tones once if missing.
if [[ ! -f "$ROOT/Support/Sounds/Aurora.wav" ]]; then
    swift "$ROOT/scripts/make-sounds.swift" "$ROOT/Support/Sounds" >/dev/null
fi

UNIVERSAL="${UNIVERSAL:-0}"
if [[ "$UNIVERSAL" == "1" ]]; then
    # Build one app that runs on both Apple Silicon and Intel Macs.
    swift build -c release --arch arm64 --arch x86_64
    BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path 2>/dev/null | tail -n 1)"
else
    swift build -c release
    BIN_DIR="$(swift build -c release --show-bin-path 2>/dev/null | tail -n 1)"
fi
BIN="$BIN_DIR/EyePause"
if [[ ! -x "$BIN" ]]; then
    BIN="$ROOT/.build/release/EyePause"
fi
if [[ ! -x "$BIN" ]]; then
    echo "Could not locate the built EyePause binary" >&2
    exit 1
fi

plutil -lint "$ROOT/Support/Info.plist" >/dev/null
plutil -lint "$ROOT/Support/PrivacyInfo.xcprivacy" >/dev/null

APP="$ROOT/dist/EyePause.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Sounds"
cp -f "$BIN" "$APP/Contents/MacOS/EyePause"
cp -f "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
cp -f "$ROOT/Support/PrivacyInfo.xcprivacy" "$APP/Contents/Resources/PrivacyInfo.xcprivacy"
cp -f "$ROOT/Support/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp -f "$ROOT"/Support/Sounds/*.wav "$APP/Contents/Resources/Sounds/"
IDENTITY="${CODESIGN_IDENTITY:--}"
if [[ "$IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP" >/dev/null
else
    # Distribution builds: Developer ID + hardened runtime + secure timestamp.
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP" >/dev/null
fi

echo "Built $APP"
