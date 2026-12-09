#!/bin/bash
# Builds PureSweep.app and PureSweep.dmg for macOS.
#   ./build.sh            universal (Apple silicon + Intel) release build
#   ./build.sh --native   this Mac's architecture only (faster)
# Output: macOS/dist/PureSweep.app and macOS/dist/PureSweep.dmg (git-ignored).
# Signing, in order of preference:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"   signs the app and the DMG
#   a "PureSweep Self-Signed" certificate in your keychain (free, see "Signing without a developer
#       account" in macOS/README.md): used automatically. Gatekeeper still asks once after a download,
#       but macOS keeps PureSweep's permissions (Full Disk Access and so on) from one version to the next.
#   otherwise ad-hoc: every build looks like a new app to macOS, so users must grant permissions again.
# For a download anyone can open without a warning, see "Release" in macOS/README.md:
#   NOTARY_PROFILE=puresweep    also notarizes the DMG with Apple and staples the ticket
#                               (profile created once with: xcrun notarytool store-credentials puresweep)
set -euo pipefail
cd "$(dirname "$0")"

ARCHS=(--arch arm64 --arch x86_64)
[[ "${1:-}" == "--native" ]] && ARCHS=()

swift build -c release ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/PureSweep"

APP=dist/PureSweep.app
rm -rf "$APP" dist/PureSweep.dmg
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PureSweep"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Icon: drawn by tools/make-icon.swift, regenerated only when missing.
if [[ ! -f Resources/AppIcon.icns ]]; then
    TMP="$(mktemp -d)"
    swift tools/make-icon.swift "$TMP/AppIcon.iconset"
    iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
    rm -rf "$TMP"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

SELF_SIGNED="PureSweep Self-Signed"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    # Hardened runtime and a secure timestamp are both required for notarization.
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
elif security find-certificate -c "$SELF_SIGNED" >/dev/null 2>&1; then
    # Apple's timestamp service only accepts Apple-issued certificates, so no --timestamp here.
    codesign --force --options runtime --sign "$SELF_SIGNED" "$APP"
    echo "Signed with \"$SELF_SIGNED\"."
else
    echo "warning: no \"$SELF_SIGNED\" certificate found; signing ad-hoc. Users will have to grant permissions again after updating." >&2
    codesign --force --options runtime --sign - "$APP"
fi
codesign --verify --strict "$APP"

# Disk image with an Applications shortcut for drag-to-install.
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
# Builds that aren't notarized are blocked by Gatekeeper after a download; tell the recipient how to open them.
NOTE="How to open PureSweep.txt"
if [[ -z "${NOTARY_PROFILE:-}" ]]; then cp "Resources/$NOTE" "$STAGE/"; fi
mkdir "$STAGE/.background"
swift tools/make-dmg-background.swift "$STAGE/.background/background.tiff" >/dev/null

# Window layout (size, icon positions, background) is a saved Finder .DS_Store, made once with
# tools/make-dmg-layout.sh. Scripting Finder on every build was unreliable: it often dropped the background.
cp Resources/dmg-layout.DS_Store "$STAGE/.DS_Store"
hdiutil create -quiet -volname PureSweep -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov dist/PureSweep.dmg
rm -rf "$STAGE"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" dist/PureSweep.dmg
fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    [[ -n "${SIGN_IDENTITY:-}" ]] || { echo "NOTARY_PROFILE needs SIGN_IDENTITY (a Developer ID Application certificate)." >&2; exit 1; }
    echo "Submitting to Apple for notarization (usually a few minutes)…"
    xcrun notarytool submit dist/PureSweep.dmg --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple dist/PureSweep.dmg
    spctl --assess --type open --context context:primary-signature -v dist/PureSweep.dmg
fi

echo "Built $(pwd)/$APP and $(pwd)/dist/PureSweep.dmg"
