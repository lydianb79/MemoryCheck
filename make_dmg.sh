#!/bin/zsh
# Builds MemoryCheck.app and packs it into a DMG, both signed with your
# Developer ID Application certificate (found in the keychain, or set SIGN_ID).
# Set NOTARY_PROFILE to a saved notarytool profile to notarize the DMG as well.
set -euo pipefail
cd "$(dirname "$0")"

if [[ -z "${SIGN_ID:-}" ]]; then
  SIGN_ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application/{print $2; exit}')
fi
if [[ -z "$SIGN_ID" ]]; then
  echo "No 'Developer ID Application' certificate found in the keychain." >&2
  exit 1
fi

SIGN_ID="$SIGN_ID" ./build.sh

VERSION=$(plutil -extract CFBundleShortVersionString raw MemoryCheck.app/Contents/Info.plist)
DMG="MemoryCheck-$VERSION.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

ditto MemoryCheck.app "$STAGE/MemoryCheck.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "MemoryCheck $VERSION" -srcfolder "$STAGE" -format UDZO -ov "$DMG" >/dev/null
codesign --force --timestamp --sign "$SIGN_ID" "$DMG"

codesign --verify --deep --strict MemoryCheck.app
codesign --verify --strict "$DMG"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"   # fails if Apple rejected the submission
fi
echo "Built and signed $(pwd)/$DMG"
