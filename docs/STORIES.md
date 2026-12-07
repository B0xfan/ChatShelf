# Chat Shelf stories

<!-- Belongs at /Users/johnhesch/Projects/ChatShelf/docs/STORIES.md -->

Written 2026-12-06 for an app that already exists. Stories marked `done` were checked against the
code and the self-test (`ChatShelf --selftest`) or the screenshot run (`ChatShelf --shots`).
Snapshot pages named below are the ones `Shots.swift` writes (`<page>-light.png`, `<page>-dark.png`);
new stories name the page they should add.

Ranking for the `todo` stories is in `## Not built yet, by value` at the end.

## M1 Core loop (done)

### S-001 Add a WhatsApp account
As the owner, I choose Account > Add Account (Command-N), pick Personal or Business, name it, and
sign in by scanning the QR code in that account's own page.
Screens: add-sheet, one-account
Acceptance:
- [self] Each account gets its own data store and none uses the shared default store.
- [self] A login cookie set in one account is not visible in another.
- [unit] An empty name is refused; names are cut at 40 characters.
Status: done

### S-002 See unread counts per account and in the Dock
Screens: unread-badges, accounts
Acceptance:
- [self] Each tile's badge follows its page title; the Dock shows the total.
- [self] Removing an account drops its count from the Dock total.
Status: done

### S-003 Switch accounts without reloading
As the owner, I click a tile or press Command-1 to Command-9 and that account shows at once.
Screens: accounts
Acceptance:
- [self] Every account's page stays loaded; switching does not reload it.
- [self] A hidden account keeps running, so its badge and notifications keep working.
Status: done

### S-004 Get a Mac notification that names the account
Acceptance:
- [self] A WhatsApp Web notification becomes a Mac notification with the account in the subtitle.
- [manual] Clicking it brings that account to the front.
Status: done

### S-005 Go Quiet
As the owner, I click Quiet in the toolbar or press Command-Shift-D and no notification shows
until I turn it off.
Screens: quiet-on, quiet-button-on
Acceptance:
- [self] Quiet and Notifications-off hold notifications back; Sound-off notifies silently.
- [self] Quiet is remembered after a restart.
Status: done

### S-006 The shelf survives a restart and a Mac sleep
Acceptance:
- [self] Account list, last account and Quiet are saved.
- [self] After wake the visible account reloads; others reload when next shown.
Status: done

## M2 Organize

### S-010 Rename an account or mark it Personal or Business
Screens: rename-sheet
Acceptance:
- [self] Rename and relabel keep the same data store and login.
Status: done

### S-011 Remove an account and its login
Screens: remove-confirm
Acceptance:
- [self] The account and its data store are deleted; other accounts keep their login.
- [self] A store WebKit could not delete yet is retried on the next launch.
Status: done

### S-012 Reorder accounts by dragging tiles
As the owner, I drag a tile up or down the sidebar and Command-1 to 9 follow the new order.
Screens: accounts (new page: accounts-reordered)
Acceptance:
- [unit] `AccountBook.move` already exists; a drag calls it and the order is saved.
- [self] After a move, Command-1 opens the tile now on top.
Note: the model half is built; nothing in the sidebar calls it yet.
Status: todo

### S-013 Mute one account
As the owner, I choose Mute from an account's context menu so its notifications and sound stop,
while its badge still counts (for example, mute Personal during work hours).
Screens: accounts (new page: muted-account: a muted tile shows a small bell-slash of our own drawing)
Acceptance:
- [unit] The notification gate skips a muted account and still posts for the others.
- [self] A muted account's badge still updates and still counts in the Dock total (or not, per a
  setting decided in UX).
- [self] Mute is saved per account.
Status: todo

### S-014 Give each account a color
As the owner, I pick a color for an account so I can tell Personal from Business at a glance in the
sidebar, the window title and the notification.
Screens: accounts (new page: account-colors)
Acceptance:
- [snap] The tile uses the chosen color in light and dark.
- [unit] The color is saved and survives a restart; old saved files load with a default.
Status: todo

### S-015 See that an account is signed out, and link it again
As the owner, I see a signed-out account marked on its tile (and get one notification), and choose
Link Again to show its QR code.
Screens: accounts (new page: signed-out)
Acceptance:
- [self] A fake page showing the QR marker flags the tile within a minute; signing in clears it.
- [self] One notification per sign-out, not one per check; it ignores Quiet (it is about the app, not
  a chat) or not, per UX.
Note: the agent door already detects the QR page (`ChatReader.swift`); the sidebar does not.
Status: todo

### S-016 Hide chats with a privacy blur
As the owner, I press a shortcut to blur the whole page (for screen sharing or a client at my desk)
and press it again to show it.
Screens: new page: privacy-blur
Acceptance:
- [snap] Blurred page in light and dark; the sidebar names still show.
- [self] The blur stays on when switching accounts.
Status: todo

## M3 Everyday use inside WhatsApp Web

### S-020 Attach a file with the paperclip
As the owner, I click WhatsApp Web's attach button, pick a photo or document in the Mac's open
panel, and it is attached.
Acceptance:
- [manual] The open panel appears and the chosen file is attached (needs the web view's open-panel
  handler; nothing in the code handles it today, so this is likely broken).
- [self] A fake page with a file input gets the file back.
Status: todo

### S-021 Download a photo, video or document
As the owner, I choose Download on a file in a chat and it lands in Downloads.
Acceptance:
- [manual] The file appears in Downloads with its real name; the Dock Downloads stack bounces.
- [self] A fake page's download link produces a file in a throwaway folder.
Note: no download handling exists in the code; needs testing against real WhatsApp Web.
Status: todo

### S-022 Make the page text bigger or smaller
As the owner, I press Command-Plus, Command-Minus or Command-0 to zoom the selected account.
Acceptance:
- [self] Page zoom changes and is saved per account.
Status: todo

### S-023 Drag a file from Finder into a chat
Acceptance:
- [manual] Dropping a file on the open chat attaches it, like in Safari.
Status: todo (likely works already through WebKit; test before building anything)

## M4 Speed

### S-030 Jump to the next account with unread chats
As the owner, I press a shortcut (for example Command-Option-Down) and Chat Shelf shows the next
account that has unread chats.
Acceptance:
- [self] With unread in accounts 1 and 3, the shortcut goes 1, 3, 1.
Status: todo

### S-032 Reply from the notification
As the owner, I click Reply on a Chat Shelf notification, type, and it goes into that chat's message
box (not sent until I press send in the window, the same rule as the agent door).
Acceptance:
- [self] A reply action fills the right account and chat's box, using the agent door's draft path.
- [manual] The banner shows a Reply button.
Status: todo

### S-031 Bring Chat Shelf forward from anywhere
As the owner, I press a global shortcut I chose and the Chat Shelf window comes to the front.
Acceptance:
- [manual] Works while another app is in front; the shortcut can be changed or turned off.
Status: todo

## M5 System

### S-040 Start Chat Shelf at login
As the owner, I turn on Open at Login and Chat Shelf starts hidden when I log in, so notifications
work without opening it.
Acceptance:
- [manual] After a log-out and log-in, the Dock badge shows without the window opening.
- [self] The setting reads back what macOS reports (SMAppService), not a saved guess.
Status: todo

### S-041 Unread count in the menu bar
As the owner, I turn on a menu bar item that shows the total unread and lists accounts; choosing
one opens it.
Acceptance:
- [snap] Menu bar item in light and dark, with and without unread.
- [self] Choosing an account in its menu selects it.
Status: todo

### S-042 Agent: list, read, draft, settings, show, reload
Acceptance: see the `agent ...` lines in the self-test. There is no command that sends.
Status: done

### S-043 Agent: wait for new messages instead of polling
As an agent, I run `chatshelf chats watch` (or an MCP notification) and get a line each time an
account's unread count rises, so I do not poll every minute.
Acceptance:
- [self] A fake page's title change produces one event with account and new count.
- [self] Quiet does not affect agent events.
Status: todo

### S-044 Agent: show the owner what the agent did
As the owner, I see a small log in the app (or a notification) each time an agent typed a draft, with
account and chat, so a draft never sits unnoticed.
Acceptance:
- [self] Each `reply draft` adds one entry with time, account, chat, and agent name.
- [snap] The log in light and dark.
Status: todo

### S-047 Drafts page: agent replies wait for the owner, never in WhatsApp's box
As the owner, I see every reply the helper drafted on one Drafts page (sidebar button with a count, under
the accounts), with the message it answers, English under Spanish, any note on what to do first, and a red
warning when they wrote again after the draft. I press Send, Edit or Discard. `reply draft` adds to this page
(with --english, --their-text, --their-english, --note, --note-link) and no longer types into WhatsApp.
Mockup approved 2026-12-07 (docs/DRAFTS.md).
Acceptance:
- [self] `reply draft` adds a saved draft and types and sends nothing; a newer draft for a chat replaces the older one.
- [self] Send types the reply in its chat and presses send; it refuses when they wrote again (then Send Anyway sends);
  it never touches a box that already has text. John's own message is not taken for theirs.
- [self] Edit, Discard, drafts kept across a restart, one notification per draft (held back during Quiet).
- [snap] drafts, drafts-empty in light and dark.
- [manual] One real draft on the installed app lands on the Drafts page, then is discarded (never sent).
Status: done

### S-045 Agent: turn the agent door off
As the owner, I switch the agent door off in Settings and every agent command is refused until I
turn it back on.
Acceptance:
- [self] With the door off, `chatshelf status` exits with a clear "turned off in Chat Shelf" error.
Status: todo

### S-046 Let idle accounts sleep to save memory
As the owner, I turn on Sleep Idle Accounts so an account I have not opened for a while unloads,
while its unread count still updates (or the tile says "asleep" if it cannot).
Acceptance:
- [manual] Memory with 3 accounts, measured before and after.
- [self] Notifications from a sleeping account still arrive, or the setting says plainly they won't.
Note: measure first; skip if memory is already fine (research decision 5).
Status: todo

## M6 Polish

### S-050 Settings window
As the owner, I open Chat Shelf > Settings (Command-Comma) and find Notifications, Sound, Quiet,
Appearance, Open at Login, Menu bar item and Agent door in one place.
Depends: S-040, S-041, S-045 (whichever ship)
Acceptance:
- [snap] Settings in light and dark.
Status: todo

### S-051 Empty state and failed-load state
Screens: empty, load-failed
Status: done

### S-052 App icon in Icon Composer format
As the owner, I see the icon follow the Mac's Dark, Tinted and Clear icon looks.
Acceptance:
- [manual] The contact sheet from `ictool` shows the bubble in Default, Dark, Tinted, Clear and at 16 pt.
Note: see `docs/research/app-icon-review.md`.
Status: todo

## Dropped
- Sending from the agent door: the owner always presses send himself.
- Other messengers: WhatsApp only.
- Sync between Macs, sharing, teams, a Chat Shelf account: one owner, one Mac.
- Unofficial WhatsApp libraries or bridges: ban risk; only WhatsApp's own web page is used.
- AI inside the app: agents come in through the door instead.

## Not built yet, by value

Ranked by how much each fixes a complaint the research found, then by how often the owner hits it.

1. S-020 Attach a file with the paperclip (likely broken today: test first)
2. S-021 Download a photo, video or document (likely broken today: test first)
3. S-015 See that an account is signed out, and link it again
4. S-013 Mute one account
5. S-040 Start Chat Shelf at login
6. S-044 Agent: show the owner what the agent did
7. S-012 Reorder accounts by dragging tiles (half built)
8. S-032 Reply from the notification
9. S-030 Jump to the next account with unread chats
10. S-016 Privacy blur
11. S-043 Agent: wait for new messages instead of polling
12. S-045 Agent: turn the agent door off
13. S-022 Page zoom
14. S-041 Menu bar item
15. S-050 Settings window (once 3 or more new settings exist)
16. S-052 Icon Composer icon
17. S-014 Account colors
18. S-031 Global shortcut
19. S-046 Sleep idle accounts (only if memory measures badly)
20. S-023 Drag a file in (test only; likely already works)

UX notes (`ux-design`) were not written: the M1 stories are already built. Run `ux-design` on each
story above just before it is built.
