#!/bin/bash
# Stop TailCurtain and remove the app (from either Applications folder) and its login item. The display comes
# back immediately.
set -euo pipefail
LABEL="local.tailcurtain"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/TailCurtain.app" "/Applications/TailCurtain.app"
echo "TailCurtain removed. (Logs kept in ~/Library/Logs/TailCurtain; the Accessibility entry can be removed in System Settings.)"
