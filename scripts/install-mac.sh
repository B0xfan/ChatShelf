#!/bin/zsh
# Installs the Mac app from a green cloud run on John's Mac: download, sign, back up the live app, swap, reopen.
# Usage: scripts/install-mac.sh <run-id>. No compiling here.
set -euo pipefail
cd "$(dirname "$0")/.."
RUN="$1"
[[ "$(gh run view "$RUN" -R B0xfan/ChatShelf --json conclusion -q .conclusion)" == success ]] || { echo "run $RUN is not green"; exit 1; }
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
gh run download "$RUN" -R B0xfan/ChatShelf -n mac-app -D "$WORK"
ditto -x -k "$WORK/ChatShelf-mac.zip" "$WORK"
APP="$WORK/ChatShelf.app"
# Same certificate and entitlements as before, so macOS keeps the app's data container and permissions.
cp Config/ChatShelf.entitlements "$WORK/ent.plist"
/usr/libexec/PlistBuddy -c "Add :com.apple.security.get-task-allow bool true" "$WORK/ent.plist"
codesign --force --options runtime --timestamp=none --entitlements "$WORK/ent.plist" \
  --sign "Apple Development: jhesch@gmail.com (5K7N774Q68)" "$APP"
codesign --verify --strict "$APP"
LIVE="/Applications/Chat Shelf.app"
mkdir -p ~/Backups/ChatShelf
ditto "$LIVE" ~/Backups/ChatShelf/"Chat Shelf-$(date +%Y%m%d-%H%M).app"
osascript -e 'quit app "Chat Shelf"'
for i in $(seq 30); do pgrep -f "Chat Shelf.app/Contents/MacOS/ChatShelf$" >/dev/null || break; sleep 0.5; done
pgrep -f "Chat Shelf.app/Contents/MacOS/ChatShelf$" >/dev/null && { echo "Chat Shelf did not quit; nothing changed"; exit 1; }
rm -rf "$LIVE"
ditto "$APP" "$LIVE"
open "$LIVE"
echo "installed from run $RUN"
