#!/bin/zsh
# Installs the Mac app from a green cloud run on John's Mac: download, sign, move the live app to the backups, put the new one in, reopen.
# Usage: scripts/install-mac.sh <run-id>. No compiling here.
set -euo pipefail
cd "$(dirname "$0")/.."
RUN="${1:?usage: scripts/install-mac.sh <run-id>}"
# Only the Mac job's result counts here: its tests and the app it built are what get installed.
read -r CONCLUSION SHA BRANCH <<< "$(gh run view "$RUN" -R B0xfan/ChatShelf --json jobs,headSha,headBranch -q '"\(.jobs[]|select(.name=="mac")|.conclusion) \(.headSha) \(.headBranch)"')"
[[ "$CONCLUSION" == success ]] || { echo "run $RUN: the Mac job is not green"; exit 1; }
echo "installing run $RUN: $BRANCH ${SHA:0:7}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
gh run download "$RUN" -R B0xfan/ChatShelf -n mac-app -D "$WORK"
ditto -x -k "$WORK/ChatShelf-mac.zip" "$WORK"
# Same certificate and entitlements (from the built commit) as before, so macOS keeps the app's data container and permissions.
git fetch -q origin "$SHA"
git show "$SHA:Config/ChatShelf.entitlements" > "$WORK/ent.plist"
/usr/libexec/PlistBuddy -c "Add :com.apple.security.get-task-allow bool true" "$WORK/ent.plist"
# The certificate (ID 5K7N774Q68) is looked up on this Mac, so no personal details live in the public project.
CERT=$(security find-identity -v -p codesigning | awk '/Apple Development: .*\(5K7N774Q68\)/ { print $2; exit }' || true)
[[ -n "$CERT" ]] || { echo "Apple Development certificate 5K7N774Q68 not found on this Mac"; exit 1; }
codesign --force --options runtime --timestamp=none --entitlements "$WORK/ent.plist" --sign "$CERT" "$WORK/ChatShelf.app"
codesign --verify --strict "$WORK/ChatShelf.app"
LIVE="/Applications/Chat Shelf.app" NEW="/Applications/.Chat Shelf.new.app"
BACKUP=~/Backups/ChatShelf/"Chat Shelf-$(date +%Y%m%d-%H%M%S).app"
mkdir -p ~/Backups/ChatShelf
rm -rf "$NEW"
ditto "$WORK/ChatShelf.app" "$NEW"   # copied in full before the live app is touched
osascript -e 'quit app "Chat Shelf"'
for i in $(seq 30); do pgrep -f "Chat Shelf.app/Contents/MacOS/ChatShelf$" >/dev/null || break; sleep 0.5; done
pgrep -f "Chat Shelf.app/Contents/MacOS/ChatShelf$" >/dev/null && { rm -rf "$NEW"; echo "Chat Shelf did not quit; nothing changed"; exit 1; }
# Two renames, so an agent that relaunches the app in between never finds a half-copied bundle.
mv "$LIVE" "$BACKUP"
mv "$NEW" "$LIVE" || { mv "$BACKUP" "$LIVE"; echo "swap failed; the old app is back"; exit 1; }
# Only the live app answers chatshelf:// links, never a backup (which would quit at once, as a second copy).
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREG" -u "$BACKUP" 2>/dev/null || true
"$LSREG" -f "$LIVE" || echo "warning: macOS did not take the chatshelf:// links for the new app"
open "$LIVE"
echo "installed; old app kept at $BACKUP"
