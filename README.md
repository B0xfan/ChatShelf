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

Playa Pages' admin page on a Mac opens chats with signed links like

    chatshelf://chat?account=Playa%20Pages&phone=50687349268&text=Hola&exp=<unix seconds>&sig=<hex>

(2026-12-07, John: "force the WhatsApp buttons to open in Chat Shelf in my business account"; 2026-12-08 06:21, John:
"I don't want the safety check", so there is no confirmation box and links are signed instead). `sig` is HMAC-SHA256,
in lowercase hex, over the lines `chatshelf-link-v1`, account, phone, text and exp joined with "\n", keyed with the key that
only the Worker's `CHATSHELF_LINK_KEY` secret and Chat Shelf's own folder (`link-key`, owner-only) hold. The Worker's links
last 15 minutes. Set the key with `printf %s "$KEY" | chatshelf links key set --key - --json` (never printed). It is
write-once for agents: the command works only while no key is set, refuses (noted in Agent Activity) after that, is not
offered over MCP, and nothing reads the key back. To change it, John clicks Settings › Agents › Forget Link Key, then
the command runs again with the new key, and the Worker gets the same one (`wrangler secret put CHATSHELF_LINK_KEY`).
Key set 2026-12-08 on both sides. The admin page's links fall back to wa.me when the Worker has no key, and on iPhone.

Any page or app can fire a chatshelf:// link, so a link that is unsigned, badly signed, expired, or for an account other
than Playa Pages is ignored without a word and only noted in Agent Activity. A signed one goes straight into that chat's
message box with the notification Reply's guards (never while John is typing). It is never sent, never put on the
clipboard, and the page doesn't get the keyboard. With no text it only opens the chat. Every link goes in Agent Activity.
`scripts/install-mac.sh` unregisters the backed-up app so only the live one answers links.
