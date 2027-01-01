#!/bin/bash
# Build a release: build/TailCurtain.dmg (open it, drag the app to Applications), and for the updater
# build/TailCurtain.zip and build/update.json. All three go into the GitHub release "v<version>".
#
# With a "Developer ID Application" certificate in the keychain and TC_NOTARY_PROFILE set (see
# `xcrun notarytool store-credentials`), the result is signed and notarized, and opens without a
# warning. Otherwise macOS asks for "Open Anyway" once, and the app is signed with the self-signed certificate in
# TC_RELEASE_KEYS: the same one each time, so macOS sees an update as the same app and keeps its permissions.
# An "Apple Development" certificate is never used here: it carries the developer's e-mail address.
#
# TC_RELEASE_KEYS is a folder outside the repository: signing.keychain-db, its password in `pass`, cert.pem, and
# `update.key` from tools/sign-update.swift. Without it the app is signed ad hoc and there are no update files.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v uv >/dev/null || { echo "needs uv (brew install uv), which fetches dmgbuild"; exit 1; }
OUT="build/TailCurtain.dmg"; STAGE="build/dmg"
SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"
KEYS="${TC_RELEASE_KEYS:-$HOME/.config/tailcurtain-signing}"
if [ -z "$SIGN_ID" ] && [ -f "$KEYS/signing.keychain-db" ]; then
  export TC_KEYCHAIN="$KEYS/signing.keychain-db"
  security unlock-keychain -p "$(cat "$KEYS/pass")" "$TC_KEYCHAIN"
  SIGN_ID="$(openssl x509 -in "$KEYS/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
fi
NOTARIZE=0; [ -z "${TC_KEYCHAIN:-}" ] && [ -n "$SIGN_ID" ] && [ -n "${TC_NOTARY_PROFILE:-}" ] && NOTARIZE=1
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

rm -f build/TailCurtain.zip build/update.json
if [ -f "$KEYS/update.key" ]; then
  VERSION="$(defaults read "$PWD/$STAGE/TailCurtain.app/Contents/Info" CFBundleShortVersionString)"
  MINIMUM="$(defaults read "$PWD/$STAGE/TailCurtain.app/Contents/Info" LSMinimumSystemVersion)"
  NOTES="$(awk -v v="$VERSION" '/^## /{on=($2==v)} on && sub(/^- /,"")' CHANGELOG.md)"
  ditto -c -k --keepParent "$STAGE/TailCurtain.app" build/TailCurtain.zip
  swiftc -O tools/sign-update.swift -o build/sign-update
  PUBLIC="$(build/sign-update "$KEYS/update.key" build/TailCurtain.zip "$VERSION" "$MINIMUM" <<<"$NOTES" 2>&1 >build/update.json | sed -n 's/^signed for public key //p')"
  [ -n "$PUBLIC" ] && grep -qF "\"$PUBLIC\"" Sources/Update.swift || { rm -f build/update.json; echo "update.key does not belong to the public key in Sources/Update.swift"; exit 1; }
  echo "build/TailCurtain.zip and build/update.json for $VERSION"
fi
