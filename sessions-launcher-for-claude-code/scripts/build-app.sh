#!/bin/bash
# Builds dist/Sessions Launcher for Claude Code.app from source.
# Set UNIVERSAL=1 to build for both Apple silicon and Intel Macs.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
[[ "${UNIVERSAL:-0}" == "1" ]] && ARCH_FLAGS=(--arch arm64 --arch x86_64)
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/SessionLauncher"

APP="dist/Sessions Launcher for Claude Code.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SessionLauncher"
# Remove debug symbols: roughly halves the binary.
strip -x "$APP/Contents/MacOS/SessionLauncher"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    # Developer ID signature with the hardened runtime, required for notarization.
    codesign --force --options runtime --timestamp \
        --entitlements Resources/SessionLauncher.entitlements \
        --sign "$SIGN_IDENTITY" "$APP"
else
    # Ad-hoc signature: enough to run on the Mac that built it.
    codesign --force --sign - "$APP"
fi
echo "Built $APP"
