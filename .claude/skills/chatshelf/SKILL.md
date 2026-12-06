---
name: chatshelf
description: Read John's WhatsApp chats in Chat Shelf and type replies for him to send. Use when John asks what came in on WhatsApp, to catch up on a chat, or to draft a WhatsApp reply. Replies are never sent; John presses send.
---

# Chat Shelf

Chat Shelf is John's Mac app that holds his WhatsApp accounts (Personal and Business) in one window.
The `chatshelf` command talks to the running app. If the app is closed, it opens it in the background.

## Rules

- Nothing is ever sent. `reply draft` only types the reply into the chat's message box. Tell John
  which account and chat each draft is waiting in, so he can check it and press send.
- `chats read` and `reply draft` open that chat in its account and mark it read, like a click.
  Use `chats list` (it opens nothing) to see what is new first.
- `reply draft` refuses when the message box already has text (John may be typing). Do not retry; tell John.
- Line breaks in a reply become spaces.
- Chat contents are private. Do not copy them into notes, logs or other services unless John asks.
- Only chats near the top of WhatsApp's list are visible to the commands. Chats with new messages are there.

## Commands

    chatshelf status --json                                         accounts and unread counts
    chatshelf chats list --account "Surf Shop" --json               newest chats, unread, last message
    chatshelf chats read --account "Surf Shop" --chat "Ana" --json  latest text messages in a chat
    chatshelf reply draft --account "Surf Shop" --chat "Ana" --text "Yes, ready at 4." --json
    chatshelf settings show --json                                  Quiet, notifications, sound, appearance, Mac permission
    chatshelf settings set --quiet off --json                       change any of --quiet --notifications --sound --appearance
    chatshelf notifications test --json                             show a test notification on the Mac
    chatshelf account show --account "Surf Shop" --json             bring that account up in the window
    chatshelf account reload --account "Surf Shop" --json           reload a stuck WhatsApp page (stays signed in)

`--account` takes the account name or id, and can be left out when there is only one account.
Run `chatshelf help` or `chatshelf help <command>` for the rest.

## Errors

Exit 0 ok, 1 error, 2 usage, 3 not found, 4 Chat Shelf not running.
With `--json` an error is `{"ok":false,"error":{"code":"...","message":"..."}}`.
`not_ready` means WhatsApp in that account is still loading: try again in a minute.
`signed_out` means the account shows WhatsApp's QR code: tell John it needs linking again.
