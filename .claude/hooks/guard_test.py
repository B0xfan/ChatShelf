#!/usr/bin/env python3
"""Checks for guard.py, using commands from real Chat Shelf sessions. Run: python3 .claude/hooks/guard_test.py"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from guard import reason

ROOT = "/Users/johnhesch/Projects/ChatShelf"
os.environ["CLAUDE_PROJECT_DIR"] = ROOT
bash = lambda c: reason({"tool_name": "Bash", "tool_input": {"command": c}})
edit = lambda p: reason({"tool_name": "Edit", "tool_input": {"file_path": p}})

BLOCKED = [
    "osascript -e 'quit app \"Chat Shelf\"'",
    "osascript -e 'tell application \"Chat Shelf\" to quit'",
    "killall 'Chat Shelf'",
    "pkill -f ChatShelf",
    "open \"/Applications/Chat Shelf.app\"",
    "open -a 'Chat Shelf'",
    "scripts/install-mac.sh 48315888108",
    "cd x && zsh scripts/install-mac.sh 1",
    "xcrun simctl boot ABC",
    "open -a Simulator",
    "scripts/ios-check.sh dd/x.app out",
    "npx playwright test",
    "python3 -m playwright install",
    "open -a 'Google Chrome' https://web.whatsapp.com",
    "xcodebuild test -project ChatShelf.xcodeproj -scheme ChatShelf",
    "xcodebuild build -project ChatShelf.xcodeproj -scheme ChatShelfPhone -configuration Debug -destination 'generic/platform=iOS Simulator'",
    "taskpolicy -b xcodebuild -scheme ChatShelf build",
    "echo hi; xcodebuild -scheme ChatShelf build",
    "xcodebuild -scheme ChatShelfPhone -destination id=X test-without-building",
    "xcodebuild -scheme ChatShelfPhone -destination id=X build-for-testing",
    "xcodebuild -scheme ChatShelfPhoneTests -destination id=X build",
]
ALLOWED = [
    "xcodebuild -project ChatShelf.xcodeproj -scheme ChatShelfPhone -configuration Release -destination 'id=00008140-001A40AA266A801C' -derivedDataPath $S/dd-device -allowProvisioningUpdates build 2>&1 | grep -E 'error|BUILD'",
    "xcodebuild -scheme ChatShelfPhone -destination 'id=X' -derivedDataPath /tmp/test/dd build",
    "xcodebuild -scheme \"ChatShelfPhone\" -destination \"id=X\" build",
    "taskpolicy -b nice -n 19 xcodebuild -scheme ChatShelfPhone -destination id=X -jobs 1 build",
    "xcrun devicectl device install app --device X dd/ChatShelfPhone.app",
    "JOHN_SAID_YES=1 scripts/install-mac.sh 48315888108",
    "chatshelf status --json",
    "cat scripts/install-mac.sh",
    "grep -rn simctl scripts .github",
    "grep -n xcodebuild .github/workflows/build.yml",
    "grep -rn playwright docs",
    "scripts/cloud-build.sh",
    "gh run watch 123 --exit-status",
    "git add ChatShelfPhone/ShelfScreen.swift",
]

for c in BLOCKED:
    assert bash(c), f"should block: {c}"
for c in ALLOWED:
    assert not bash(c), f"should allow: {c} -> {bash(c)}"
assert edit(f"{ROOT}/ChatShelf/AppDelegate.swift")
assert edit(f"{ROOT}/ChatShelf/Agent/AgentCLI.swift")
assert edit(f"{ROOT}/chatshelf/Theme.swift")
assert not edit(f"{ROOT}/ChatShelfPhone/ShelfScreen.swift")
assert not edit(f"{ROOT}/ChatShelfShared/AccountPage.swift")
assert not edit(f"{ROOT}/docs/IPHONE.md")
assert not edit("/private/tmp/scratch/ChatShelf/notes.md")
print(f"guard: {len(BLOCKED) + len(ALLOWED) + 7} checks passed")
