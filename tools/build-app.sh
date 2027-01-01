#!/bin/bash
# Build TailCurtain.app.
#
#   tools/build-app.sh <where/TailCurtain.app> [signing identity]
#   ARCHS="arm64 x86_64" tools/build-app.sh …      for Macs other than this one
#
# Without an identity the app is signed ad hoc. TC_KEYCHAIN: look for the identity in this keychain.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="$1"; SIGN_ID="${2:--}"
LABEL="local.tailcurtain"; MIN="13.0"
VERSION="$(sed -n 's/^let appVersion = "\(.*\)".*/\1/p' Sources/main.swift)"
[ -n "$VERSION" ] || { echo "no version in Sources/main.swift"; exit 1; }

mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources"
SLICES=()
for arch in ${ARCHS:-$(uname -m)}; do
  # without -target the app would need the macOS version it was built on
  swiftc -O -swift-version 5 -target "$arch-apple-macos$MIN" Sources/*.swift -o "build/tailcurtain-$arch"
  SLICES+=("build/tailcurtain-$arch")
done
lipo -create "${SLICES[@]}" -output build/tailcurtain
cp build/tailcurtain "$APP/Contents/MacOS/tailcurtain"
# app icon: rendered from the same vector code as the menu bar mark
swiftc -O Sources/Icon.swift tools/make-icons/main.swift -o build/make-icons
build/make-icons build/icons >/dev/null
iconutil -c icns build/icons/TailCurtain.iconset -o "$APP/Contents/Resources/TailCurtain.icns"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>TailCurtain</string>
  <key>CFBundleExecutable</key><string>tailcurtain</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>TailCurtain</string>
  <key>LSMinimumSystemVersion</key><string>$MIN</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PL
STAMP=(); case "$SIGN_ID" in "Developer ID"*) STAMP=(--timestamp);; esac
codesign --force --options runtime ${STAMP[@]+"${STAMP[@]}"} ${TC_KEYCHAIN:+--keychain "$TC_KEYCHAIN"} -s "$SIGN_ID" --identifier "$LABEL" "$APP"
