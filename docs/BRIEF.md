# ChatShelf

<!-- Belongs at /Users/johnhesch/Projects/ChatShelf/docs/BRIEF.md -->

A native Mac app that keeps several WhatsApp accounts (Personal and Business) side by side in one
window, each with its own login, for one owner who runs a personal number and one or more business
numbers. Written after the fact for an app that already exists (built 2026-12-05/06), so later BAMA
skills have one page to read.

Name: Chat Shelf (folder and target `ChatShelf`). Bundle id: as set in the Xcode project.

## Replaces
WhatsApp Desktop (one account at a time, with a switch) plus browser tabs or a second browser
profile for the business number. Also replaces Ferdium/Rambox-style "all messengers" wrappers,
which are heavier and not Mac-native.

## Main jobs
1. See at a glance which account has unread chats (sidebar badges, one Dock total) and switch to it
   with one click or Command-1 to Command-9, without the page reloading.
2. Read and answer chats in any account, with Mac notifications that say which account they came
   from and open that account when clicked.
3. Go Quiet (Command-Shift-D) to hold every notification back, and let an AI agent catch up on chats
   and draft replies that wait on the Drafts page until the owner checks and sends them himself.

## Data
- Account: id, name (max 40 characters), kind (Personal or Business), data store id (one WebKit
  store per account, never shared, never reused).
- Shelf state: account order, selected account, Quiet, notifications on, sound on, appearance,
  data stores waiting to be deleted.
- Unread count per account: read live from each page's title, not saved.
- Logins: only inside each account's WebKit data store. Nothing in the Keychain.

## Shape
One window with a sidebar of account tiles and the selected account's WhatsApp Web page on the
right; Quiet button in the toolbar. macOS 14 or later (built with Xcode 26, tested in Xcode Cloud).
Needs the internet (WhatsApp Web). No Chat Shelf account, no analytics, no AI inside the app,
no in-app purchases.

## System hooks
- Dock badge with the total unread count.
- Mac notifications (UserNotifications), grouped per account, click opens the account.
- Main menu: Account menu with Command-1 to 9, Reload (Command-R), Quiet (Command-Shift-D),
  Appearance.
- Agent door: a local socket plus the `chatshelf` command line and `chatshelf mcp` (an MCP server):
  status, chats list, chats read, reply draft (adds to the Drafts page, never sends), drafts discard, settings show and set,
  notifications test, account show and reload. There is deliberately no send command: only the owner's
  Send click on the Drafts page sends (docs/DRAFTS.md).
  A chat can be named by phone number with its + country code: with no chat in the list, the account's
  page loads WhatsApp's send?phone= address to start one (refused while John has text in a box).
  Reply line breaks are typed like Shift+Enter, never Enter; `chats read` returns any text waiting in the box,
  fromMe per message, placeholders for photos and voice notes and the chat's number; `chats list` gives lastFromMe.
  Sign-in links are hidden from agents; replies and their messages need English (docs/DRAFTS.md).
  Checked live 2026-12-07: five new-number welcome drafts typed exact, nothing sent, and drafts survive a reload.
- Camera and microphone, asked only when WhatsApp Web needs them (voice and video notes).

## Reference
WhatsApp Desktop for Mac (what WhatsApp itself looks like) and the multi-account wrappers in
`docs/research/multi-whatsapp-mac.md` (ChatMate, Ferdium, Rambox, Wavebox, Shift, Beeper).
No `clone` pass: the app already has its own look.

## Look
Native Mac window (unified toolbar, sidebar, system fonts) with its own warm accent: orange and
plum, as in the icon (one chat bubble split into two halves = two accounts in one place). Never
WhatsApp's green or logo: account tiles show a plain "W" letter, not the official mark.

## Not in version one
- Sending messages from the agent door (drafts only, the owner presses send). Decided on purpose.
- Other messengers (Telegram, Signal, Messenger). Chat Shelf is WhatsApp only.
- Sync of the account list between Macs, and any server of our own.
- Reading chat contents into notes or logs, or any AI running inside the app.
- Unofficial WhatsApp protocol libraries (ban risk): Chat Shelf only shows WhatsApp's own web page.
