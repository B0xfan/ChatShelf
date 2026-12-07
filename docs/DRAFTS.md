# Drafts page

## Approval
- 2026-12-07 15:31 CST: John approved the mockup "Chat Shelf Drafts section"
  (Workbench artifact https://claude.ai/artifact/6XNEF3Lm2jjnF8KdqWejZj). His word: "yes".
  The yes covers build, test, review, commit, push of branch feat/drafts-page, merge to main
  and install on his Mac (installed app backed up first). Do not ask him again.

## What it is
Replies the helper drafts (`chatshelf reply draft`) wait on a Drafts page in Chat Shelf instead of
being typed into WhatsApp's message box. John reads each one (with English under Spanish), then
presses Send, Edit or Discard. Only his Send click sends; no agent command can send.

## How it works
- `reply draft` opens the chat to note their newest message and the chat's last line in WhatsApp's chat list,
  then saves the draft in drafts.json next to accounts.json (Chat Shelf's own folder). Nothing goes into
  WhatsApp. A newer draft for the same chat replaces the older one.
- "They wrote again": when the Drafts page opens, when a message comes in for an account with drafts, and at
  Send, the chat list is checked (a changed last line that is not John's own, sent-tick message). At Send the
  chat is also opened and their newest message compared. Send then refuses once and the button becomes
  Send Anyway.
- Send waits its turn behind agents, types the reply (refusing if the box already has text), presses WhatsApp's
  send button (Enter if there is none) and takes the card off once the box empties.
- Edit drops the English, which no longer matches. Removing an account drops its drafts.

## Not built
- iPhone version (Mac only), Send All.
- English for a message that arrives after the draft: the red strip asks John to read it in the chat.
