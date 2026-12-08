# Drafts page

## Approval
- 2026-12-07 15:31 CST: John approved the mockup "Chat Shelf Drafts section"
  (Workbench artifact https://claude.ai/artifact/6XNEF3Lm2jjnF8KdqWejZj). His word: "yes".
  The yes covers build, test, review, commit, push of branch feat/drafts-page, merge to main
  and install on his Mac (installed app backed up first). Do not ask him again.

- 2026-12-07 20:24 CST: John approved the card redesign (Workbench artifact
  https://claude.ai/artifact/FKtjSnJHbM1GmiFEGtdqf7). Same coverage: build, test, review, commit, merge, install.
- 2026-12-07 evening: John asked for chat reading to "work perfectly" (fromMe, lastFromMe, placeholders, hidden sign-in
  links, English checks, wrong-chat guards). That request is his yes to build, test and install; do not ask again.

## What it is
Replies the helper drafts (`chatshelf reply draft`) wait on a Drafts page in Chat Shelf instead of
being typed into WhatsApp's message box. John reads each one (with English under Spanish), then
presses Send, Edit or Discard. Only his Send click sends; no agent command can send.

## How it works
- `reply draft` opens the chat to note their newest message and the chat's last line in WhatsApp's chat list,
  then saves the draft in drafts.json next to accounts.json (Chat Shelf's own folder). Nothing goes into
  WhatsApp. A newer draft for the same chat replaces the older one.
- "They wrote" is always their newest message as read from the chat; an agent's --their-text is ignored.
  English lines are labelled "Helper's English". The note's button opens only https://playapages.com pages
  and shows the address; other links are dropped.
- "They wrote again": when the Drafts page opens and when a message comes in for an account with drafts, the
  chat list is checked (a changed last line that is not John's own, sent-tick message) as a heads-up. Send itself
  opens the chat and compares their newest message every time: if it changed, Send refuses, shows the warning
  and takes that message as seen (the button reads Send Anyway), so the next press sends unless they write again.
- Send waits its turn behind agents, types the reply (refusing if the box already has text), presses WhatsApp's
  send button (Enter if there is none) and takes the card off once the box empties. If send can't be pressed,
  the box is emptied again so a second Send can't send twice.
- Edit drops the English, which no longer matches; an agent can't replace a draft John changed or is editing.
  Removing an account drops its drafts.

- `drafts discard --account --chat` lets an agent take its own outdated draft off (sends nothing; drafts John
  changed or is editing stay).

## Reading chats (branch fix/chat-reading)
- John's own messages: WhatsApp no longer marks them with a "message-out" class. Chat Shelf now reads each message row's
  WhatsApp id ("true_<chat>@c.us_..." is the account's own, away and greeting messages too); without an id, a sent tick
  (or the sender name of a ticked message). A sent tick on a message read as theirs, or messages on John's side with none
  read as his, makes `chats read` fail ("invalid", with the page's shape, no text) instead of guessing.
  The test page builds rows the same way (no message-out class).
- `chats list` gives `lastFromMe` per chat (sent tick on the chat's last line), `lastTime` (the row's time), `number`
  (only from the chat's name, so not proof of identity) and `isGroup` (WhatsApp's default group picture, best effort).
- A draft's number (card, Send button, wrong-chat guard) is `chats read`'s number, else the chat's name when WhatsApp
  shows the chat as a bare number. Send fails closed: a draft with a number sends only to a chat reading as that number.
- `chats read` gives `jid` (WhatsApp's own chat address from its message ids), `number` (only from an @c.us address,
  never from the chat's name; none for groups or hidden "@lid" ids) and `isGroup` (from the address), and placeholders: [photo], [voice note 0:19], [sticker], [video],
  [document: name.pdf], with `media` set.
- Every answer to an agent hides https://playapages.com/me/in?t=<token> as [sign-in link hidden]; the app's screens and
  John's sending keep the links.
- `reply draft` refuses (usage) a reply clearly not in English without --english, and their messages since John's last
  reply not in English without --their-english (given once per message, once per non-English message, or once for all;
  repeat the flag or pass a JSON list). Short text, emoji, links and bilingual messages never count.
- New optional flags: --business, --listing, --did, --unsure. The draft keeps every message of theirs since John's last
  reply, the time of that reply, the links John already sent in the chat, and the chat's number.
- Wrong-chat guards: every chat switch (agent reads and drafts, and Send) refuses while any WhatsApp box has text, and
  waits up to 10 s while John typed in the last 3 s.
- Helper text (--business, --listing, --did, --unsure, --note) is one line, control characters removed, clipped. The card
  always shows Chat Shelf's own number (or "number unknown") and the WhatsApp chat name beside a different business name.

## Card (approved redesign)
Header: account, business (else chat name), the number, drafted time, Open chat. Listing line. Amber "Helper not sure"
bar (Send then asks once more), blue "Before you send" bar with its button, the red newer-message warning. Left: since
your last reply (time), each message with time and English, photos and voice notes as grey labels. Right: the reply with
its English and "Links in this reply" (new, or already sent at a time). "What the helper did". Send to <number>.

## Checked
- Cloud run 47933694420 green (Mac self-test with the drafts checks, iPhone). Screens: drafts and drafts-empty,
  light and dark, in the run's mac-shots. An earlier run failed once on the old "remove deletes its data store"
  flake (docs/IPHONE.md) and once on an iPhone notice-layout check that passed before and after; neither touches drafts.
- Installed 2026-12-07 (old app in ~/Backups/ChatShelf/Chat Shelf-20261207-162252.app). Both accounts present. A real
  TEST draft to a Playa Pages chat landed in Drafts with WhatsApp's box left empty, survived an app restart, and
  was discarded. Send was never pressed on a real chat: Send is checked only against the test page.

## Not built
- iPhone version (Mac only), Send All.
- English for a message that arrives after the draft: the red strip asks John to read it in the chat.

## Installed 2026-12-07 (run 47977323657)
- Old app kept at ~/Backups/ChatShelf/Chat Shelf-20261207-212314.app.
- Live checks, read-only: `chats list` on Playa Pages shows lastFromMe true on the five chats whose last line is John's and false on the others; lastTime matches the list. `chats read` shows John's messages as fromMe true (earlier build, full chat) and a voice note as "[voice note 0:19]". A Spanish reply was refused without --english; one test draft was made and removed with `drafts discard`, and the message box was left empty.
- Live WhatsApp message ids carry no chat address, so `chats read` returns number, jid and isGroup as null. A draft's number then comes from a chat name that is a bare number; Send refuses when it can't confirm the number.
