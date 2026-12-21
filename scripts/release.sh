#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Support/Info.plist)"
IDENTITY="${CODESIGN_IDENTITY:--}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
# Release artifacts are universal (Apple Silicon + Intel) by default.
UNIVERSAL="${UNIVERSAL:-1}"

echo "==> Checking privacy guarantees"
./scripts/check-privacy.sh

echo "==> Running tests"
./scripts/test.sh

echo "==> Building release app (identity: $IDENTITY, universal: $UNIVERSAL)"
CODESIGN_IDENTITY="$IDENTITY" UNIVERSAL="$UNIVERSAL" ./scripts/build-app.sh

APP="$ROOT/dist/EyePause.app"
ZIP="$ROOT/dist/EyePause-${VERSION}.zip"

if [[ "$IDENTITY" != "-" ]]; then
    echo "==> Verifying Developer ID signature"
    codesign --verify --deep --strict --verbose=2 "$APP"
    spctl --assess --type execute --verbose=2 "$APP" || true

    if [[ -n "$NOTARY_PROFILE" ]]; then
        echo "==> Submitting for notarization (profile: $NOTARY_PROFILE)"
        NOTARY_ZIP="$ROOT/dist/notarize.zip"
        ditto -c -k --keepParent "$APP" "$NOTARY_ZIP"
        xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$APP"
        rm -f "$NOTARY_ZIP"
    else
        echo "Skipping notarization (set NOTARY_PROFILE to a notarytool keychain profile to enable)."
    fi
else
    echo "Built an ad-hoc signed local build. Set CODESIGN_IDENTITY to a Developer ID Application identity for distribution."
fi

echo "==> Creating distributable archive"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
# Store only the file name so the checksum verifies after download from any directory.
ZIP_NAME="$(basename "$ZIP")"
( cd "$(dirname "$ZIP")" && shasum -a 256 "$ZIP_NAME" > "${ZIP_NAME}.sha256" )

echo "Release artifacts:"
echo "  $ZIP"
echo "  $ZIP.sha256"
cat "$ZIP.sha256"
