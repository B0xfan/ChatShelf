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

## chatshelf:// links (Mac)

Playa Pages' admin page on a Mac opens chats with links like

    chatshelf://chat?account=Playa%20Pages&phone=50687349268&text=Hola

(2026-12-08, John: "force the WhatsApp buttons to open in Chat Shelf in my business account"). Any page or app can
fire one, so a link is treated as untrusted: only the Playa Pages account, the phone in digits only, then a
confirmation showing the account, number and full text (Open is the default button). After that the text goes into
that chat's message box with the notification Reply's guards (never while John is typing). It is never sent, never
put on the clipboard, and the page doesn't get the keyboard. With no text it only opens the chat. Every link goes in
Agent Activity. `scripts/install-mac.sh` unregisters the backed-up app so only the live one answers links.
