#!/bin/bash
# Builds a signed, notarized universal release: dist/SessionsLauncher-<version>-macOS.dmg and .zip
# Needs a "Developer ID Application" certificate in the keychain and notarytool credentials saved with:
#   xcrun notarytool store-credentials "$NOTARY_PROFILE" --apple-id <email> --team-id <team id>
# Usage: SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=sessions-launcher ./scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_IDENTITY:?Set SIGN_IDENTITY to your Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to the notarytool keychain profile name}"

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
NAME="Sessions Launcher for Claude Code"
APP="dist/$NAME.app"
DMG="dist/SessionsLauncher-$VERSION-macOS.dmg"
ZIP="dist/SessionsLauncher-$VERSION-macOS.zip"

rm -rf dist
UNIVERSAL=1 SIGN_IDENTITY="$SIGN_IDENTITY" ./scripts/build-app.sh
codesign --verify --strict --deep "$APP"

# Disk image with an Applications shortcut, signed so it can be notarized as a whole.
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" > /dev/null
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"

# Notarize the disk image (this covers the app inside), then attach the tickets for offline checks.
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun stapler staple "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"

spctl --assess --type open --context context:primary-signature -v "$DMG"
spctl --assess --type execute -v "$APP"
shasum -a 256 "$DMG" "$ZIP"
