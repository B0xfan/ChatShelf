# Chat Shelf for iPhone: job notes

## John's yes
- 2026-12-06 12:15 CST: John APPROVED all 7 iPhone screens and the choices in the Workbench artifact
  "Chat Shelf for iPhone" (https://claude.ai/artifact/GpqCFFAzmjZntFEd5QYbRp). This yes covers the
  whole job: build, test, review, and installing it on his iPhone. Do not ask again.

## What was approved
- Accounts as a row of chips at the top (unread in red, + at the end). Press and hold a chip for
  Rename, Mark as Personal/Business, Mute, Color (6), Move Left/Right, Reload, Remove.
- ••• menu: Reload, Text size per account, Hide Chats, Settings. Quiet pill top left.
- Add Account sheet: name, Personal/Business, color. Then WhatsApp's page, with a help card for
  "Log in with phone number" (the phone can't scan its own screen).
- Settings: alerts, sound, Quiet, appearance, hide chats when leaving the app (on), agents stay on the Mac.
- WhatsApp's page is drawn at computer width and shrunk to fit; pinch to zoom.
- Alerts only while the app is open (iPhone pauses apps). Agents, menu bar icon, open at login,
  global shortcut and Agent Activity are Mac only.
- Installed straight onto his iPhone from his developer account (not App Store for now).

## Status 2026-12-06 13:05 CST
- Cloud build on GitHub (`scripts/cloud-build.sh`, manual start): Mac 47 tests pass, iPhone self-test 27/27, 12 screen pictures.
- Both reviews run; findings fixed (pause cover, live text size, Rename guard, trimmed list saved, simulator guard).
- Installed on John's iPhone 16 Pro Max (Release build, version 0.1 build 1).
- Not checked yet: WhatsApp's real sign-in page on the phone (button label, fit) and how long alerts keep coming after leaving the app. Both need John's own use.
- Xcode Cloud: the App Store Connect key sees no Chat Shelf app or Xcode Cloud product (only Audrey Mail, Dateline, Daymark).
