#!/usr/bin/env python3
"""Blocks the actions John has ruled out for Chat Shelf (see CLAUDE.md) before they run.
Claude Code PreToolUse hook: reads the tool call as JSON on stdin; exit 2 blocks it and shows the reason to the agent.
Checks: python3 .claude/hooks/guard_test.py"""
import json, os, re, sys

YES = "JOHN_SAID_YES=1"  # put in front of the command only after John said yes to this exact install or restart

# Where a command starts (after ; & | ( or a newline, past VAR=x, sudo, nice, taskpolicy and xcrun),
# so reading or grepping a file that mentions a tool is not blocked, only running it.
# shortcut: commands inside quotes (zsh -c "...") are not seen as starts; add the quote if that ever slips through.
START = r"(?:^|[;&|(\n]|\bthen\b|\bdo\b)\s*(?:\w+=\S*\s+)*(?:(?:sudo|time|nice|xcrun|taskpolicy(?:\s+-\w+(?:\s+[\w-]+)?)*)\s+)*"

LIVE_APP = [  # quitting, reopening or reinstalling the Chat Shelf John is using
    r'quit app "chat shelf"', r'application "chat shelf"[^;&|\n]*\bquit\b',
    START + r"(?:killall|pkill)\b[^;&|\n]*chat ?shelf",
    START + r"open\b[^;&|\n]*chat shelf\.app",
    START + r"open\b[^;&|\n]*-a\s+['\"]?chat shelf",
    START + r"(?:zsh\s+|bash\s+)?(?:\S*/)?install-mac\.sh",
]
SIMULATOR = [
    START + r"simctl\b",
    START + r"open\b[^;&|\n]*-a\s+['\"]?simulator\b",
    START + r"(?:zsh\s+|bash\s+)?(?:\S*/)?ios-check\.sh",
]
BROWSER = [
    START + r"(?:npx|bunx|pnpm dlx)\s+playwright", r"\bpython3?\s+-m\s+playwright", START + r"puppeteer\b",
    START + r"open\b[^;&|\n]*-a\s+['\"]?(?:google chrome|chromium)", r"google chrome\.app/contents/macos",
]


def bash_reason(cmd):
    c = cmd.lower()
    if any(re.search(p, c) for p in LIVE_APP) and YES.lower() not in c:
        return ("That would quit, reopen or reinstall John's live Chat Shelf. Never do it to test. "
                "A Mac install needs John's yes for this build; only then run it again with "
                f"{YES} in front.")
    if any(re.search(p, c) for p in SIMULATOR):
        return "No iPhone Simulator on John's Mac (it froze the Mac). Use the cloud-check skill instead."
    if any(re.search(p, c) for p in BROWSER):
        return "No Chrome or Playwright for Chat Shelf, not even hidden. Read web pages with scrapling."
    for m in re.finditer(START + r"xcodebuild\b[^;&|\n]*", c):
        line = m.group(0)
        phone_install = (re.search(r"-scheme[\s=]+['\"]?chatshelfphone['\"]?(?:\s|$)", line)
                         and re.search(r"-destination[\s=]+['\"]?id=", line)
                         and not re.search(r"(?:^|\s)(?:test|build-for-testing|test-without-building)(?:\s|$)", line))
        if not phone_install:
            return ("No compiling on John's Mac. Builds and tests run on GitHub (cloud-check skill). "
                    "The only local build is the iPhone install: -scheme ChatShelfPhone with his phone as -destination id=.")
    return None


def edit_reason(path):
    root = os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()
    rel = os.path.relpath(os.path.abspath(path), root)
    if rel.lower().startswith("chatshelf" + os.sep):  # the Mac's disk ignores case
        return ("That file is Mac-only code. Chat Shelf work is iPhone only since 2026-12-08: "
                "ask John before any Mac change.")
    return None


def reason(call):
    args = call.get("tool_input") or {}
    if call.get("tool_name") == "Bash":
        return bash_reason(args.get("command", ""))
    path = args.get("file_path") or args.get("notebook_path")
    return edit_reason(path) if path else None


if __name__ == "__main__":
    why = reason(json.load(sys.stdin))
    if why:
        print("Blocked by the Chat Shelf guard: " + why, file=sys.stderr)
        sys.exit(2)
