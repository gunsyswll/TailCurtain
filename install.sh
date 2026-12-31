#!/bin/bash
# Build TailCurtain from source, install it to ~/Applications and start it at login.
#
#   ./install.sh            build + install + (re)start
#   TC_LEARN=1 ./install.sh also log every distinct input source (for checking a new Mac)
#
# Signing: ad hoc ("-") changes the code requirement on every build, so macOS drops the Accessibility
# grant each time and asks again (System Settings → Privacy & Security → Accessibility). A real
# certificate keeps it: TC_SIGN_IDENTITY, else the first valid code-signing identity in the keychain,
# else ad hoc. Until Accessibility is granted the menu bar shows ⚠ and nothing is blacked out.
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/Applications/TailCurtain.app"
[ "$(uname -s)" = Darwin ] || { echo "macOS only"; exit 1; }
command -v swiftc >/dev/null || { echo "needs the Xcode command line tools: xcode-select --install"; exit 1; }

SIGN_ID="${TC_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk 'NR==1 && $2 ~ /^[0-9A-F]{40}$/ {print $2}')}"
SIGN_ID="${SIGN_ID:--}"
tools/build-app.sh "$APP" "$SIGN_ID"
if [ "$SIGN_ID" = "-" ]; then
  echo "Signed ad hoc: macOS will ask for the Accessibility grant again after every rebuild."
else
  echo "Signed with a certificate: the Accessibility grant survives rebuilds."
fi
# the app writes its own login item, the same way as when it is opened from Finder
"$APP/Contents/MacOS/tailcurtain" --install || { echo "the login item did not start"; exit 1; }
echo "TailCurtain installed: $APP"
echo "First install: follow the Set Up TailCurtain window. Later: menu bar icon → Check Setup…"
