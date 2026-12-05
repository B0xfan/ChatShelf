# Chat Shelf

John Hesch's Mac app: several WhatsApp accounts (Personal or Business) in one window,
each signed in through WhatsApp Web in its own isolated WebKit data store.

- Native SwiftUI and AppKit, macOS 14 or later.
- Built and tested in Xcode Cloud (scheme `ChatShelf`: build plus the `ChatShelfTests` unit tests).
- No analytics, no AI, no in-app purchases. Logins stay on the Mac in each account's own store.

## Layout

- `ChatShelfCore/` account list, unread counts, Quiet switch and saving. Plain Swift, no UI.
- `ChatShelf/` the app: window, sidebar, sheets, web pages, notifications, self-test and screenshots.
- `ChatShelfTests/` unit tests, plus the self-test and screenshots run as hosted tests.
- `Config/ChatShelf.entitlements` app sandbox, outgoing network, camera and microphone (voice and video notes).

## Self-test and screenshots

Both run on fake local pages with throwaway data stores and a throwaway account list, never WhatsApp
and never the Keychain:

    ChatShelf.app/Contents/MacOS/ChatShelf --selftest
    ChatShelf.app/Contents/MacOS/ChatShelf --shots /tmp/chatshelf-shots

The cloud test run does the same through `SelfTestTests` and `ShotTests` and keeps the screenshots
as test attachments.
