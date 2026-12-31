#!/bin/bash
# Build build/TailCurtain.dmg: open it, drag the app to Applications.
#
# With a "Developer ID Application" certificate in the keychain and TC_NOTARY_PROFILE set (see
# `xcrun notarytool store-credentials`), the result is signed and notarized, and opens without a
# warning. Otherwise the app is signed ad hoc and macOS asks for "Open Anyway" once.
# An "Apple Development" certificate is never used here: it carries the developer's e-mail address.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v uv >/dev/null || { echo "needs uv (brew install uv), which fetches dmgbuild"; exit 1; }
OUT="build/TailCurtain.dmg"; STAGE="build/dmg"
SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"
NOTARIZE=0; [ -n "$SIGN_ID" ] && [ -n "${TC_NOTARY_PROFILE:-}" ] && NOTARIZE=1
NOTE=""; [ $NOTARIZE = 1 ] || NOTE="First start blocked by macOS? System Settings → Privacy & Security → Open Anyway."

rm -rf "$STAGE" "$OUT"; mkdir -p "$STAGE"
ARCHS="arm64 x86_64" tools/build-app.sh "$STAGE/TailCurtain.app" "${SIGN_ID:--}"
swiftc -O tools/dmg/background.swift -o build/dmg-background
build/dmg-background "$STAGE/bg.png" 1 "$NOTE"; build/dmg-background "$STAGE/bg@2x.png" 2 "$NOTE"
tiffutil -cathidpicheck "$STAGE/bg.png" "$STAGE/bg@2x.png" -out "$STAGE/bg.tiff" 2>/dev/null
uvx --from dmgbuild==1.6.5 dmgbuild -s tools/dmg/settings.py -D app="$STAGE/TailCurtain.app" -D background="$STAGE/bg.tiff" \
  -D icon="$STAGE/TailCurtain.app/Contents/Resources/TailCurtain.icns" TailCurtain "$OUT" >/dev/null
if [ $NOTARIZE = 1 ]; then
  codesign --timestamp -s "$SIGN_ID" "$OUT"
  xcrun notarytool submit "$OUT" --keychain-profile "$TC_NOTARY_PROFILE" --wait
  xcrun stapler staple "$OUT"
  echo "Signed and notarized."
else
  echo "Not notarized: the first start needs System Settings → Privacy & Security → Open Anyway."
fi
echo "$OUT ($(du -h "$OUT" | cut -f1 | tr -d ' '))"
