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

## Not built
- iPhone version (Mac only), Send All.
- English for a message that arrives after the draft: the red strip asks John to read it in the chat.
