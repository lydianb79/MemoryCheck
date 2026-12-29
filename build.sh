#!/bin/zsh
# Builds MemoryCheck.app next to this script.
set -euo pipefail
cd "$(dirname "$0")"

APP=MemoryCheck.app
# Keep the bundle folder itself so Finder doesn't hold on to a stale cached icon.
rm -rf "$APP/Contents"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

swiftc -O -parse-as-library \
  -target "$(uname -m)-apple-macos13.0" \
  Sources/MemoryCheck.swift \
  -o "$APP/Contents/MacOS/MemoryCheck"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>MemoryCheck</string>
  <key>CFBundleIdentifier</key><string>local.memorycheck</string>
  <key>CFBundleExecutable</key><string>MemoryCheck</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature by default; make_dmg.sh passes a Developer ID in SIGN_ID.
if [[ -n "${SIGN_ID:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
else
  codesign --force --sign - "$APP" >/dev/null
fi

# Tell Finder / Launch Services the bundle changed so the icon refreshes.
touch "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
echo "Built $(pwd)/$APP"
