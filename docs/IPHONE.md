# Chat Shelf for iPhone: job notes

## John's yes
- 2026-12-06 12:15 CST: John APPROVED all 7 iPhone screens and the choices in the Workbench artifact
  "Chat Shelf for iPhone" (https://claude.ai/artifact/GpqCFFAzmjZntFEd5QYbRp). This yes covers the
  whole job: build, test, review, and installing it on his iPhone. Do not ask again.

- 2026-12-06 13:54 CST: John APPROVED the 9 WhatsApp-style screens (page "New: like the WhatsApp app" in the same canvas): "Approved, build it". Covers build, test, review, install on his iPhone. Do not ask again.

- 2026-12-13 08:05 CST: John APPROVED the Translate button design ("New: Translate button" row, same canvas): Translate under the other person's non-English messages, Transcribe and translate on voice notes, Apple's on-device translator. "Ok, approved." Covers build, test, review, install on his iPhone. Do not ask again. If voice notes can't be pulled from WhatsApp's page, ship written messages and come back to him.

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

## Status 2026-12-06 13:40 CST
- John: sign-in stuck at "Logging in" after typing the code in WhatsApp; code boxes ran off the right edge.
- Fix (commit 42a8898): while an account is signing in, leaving the app asks iPhone for ~30 s grace time so the page can finish linking; WhatsApp's page is forced to computer width.
- Cloud run 47690842785 passed (Mac and iPhone self-test 0 failed). Installed on John's iPhone.
- Not proven yet: whether iPhone keeps WhatsApp's page connected during the grace time. Needs John's real sign-in.

## Status 2026-12-06 13:36 CST
- Sign-in now works on John's phone (13:28 screenshot shows his chats).
- John: chats far too small at computer width ("How do you expect me to read the chats"). The approved "computer width, shrunk to fit" is replaced: computer width only on the sign-in page, phone width once signed in (commit after 42a8898). Cloud run 47691933556 passed. Installed.
- John: must not have to sign in again after updates. Install over the top keeps the login store (checked on the phone after install: store 23922b84 still there).
- Not checked yet: how WhatsApp's page looks at phone width once signed in. Needs John's screenshot.
- John's rule: no Chrome or Playwright, ever. Web pages are read with scrapling.

## Status 2026-12-06 13:55 CST
- John's 13:37 screenshots: once signed in, WhatsApp's page still shows two cut-off columns. He called it a mess and wants mockups of every screen before any more work. Guide: the WhatsApp iPhone app.
- New page "New: like the WhatsApp app" in the same Workbench canvas, 9 screens: one-column chat list, full-screen open chat with back button, accounts as a bottom bar, ••• left, Quiet and New chat right. The first version stays on its own page.
- Waiting for John's OK. No code changes until then. Not proven: whether WhatsApp's web page can be rearranged to one column on the phone.

## Status 2026-12-06 14:20 CST
- WhatsApp-style screens built (commits 5e03930, de1d5aa), both reviews run and fixed. Cloud run 47695962559 passed: Mac 47 tests, iPhone self-test 0 failed. Installed on John's iPhone; login store 23922b84 kept.
- Not proven yet (needs John's real WhatsApp on the phone): that the page becomes one column, and that Back closes the chat.
- Open for John: WhatsApp's own Status, Channels, Communities, Settings, Starred, Select chats and Log out sat in the top bar that is now hidden; Chat Shelf's menu does not have them yet.
- Nit, not done: past about 6 accounts the bottom bar's slots get narrow.

## Status 2026-12-06 15:10 CST
- Found on John's phone: the 25% bigger text (pageZoom 1.25) laid WhatsApp out 440 wide with 352 on screen, so the right side was cut off. Fixed: once signed in, text size is the page's own scale (viewport initial-scale, locked), capped at 2x; Bigger stops at the cap. Accounts off screen go one column before they are shown.
- Cloud run 47701252511 passed (Mac 47 tests, iPhone self-test 0 failed, incl. "page fits the screen"). Installed on John's iPhone.
- Still to measure on the phone: layout report with the new build (phone was locked), and the open-chat screen (layout-report-chat.txt).
- Phone-number chats (Mac agent): fixed (fix/agent-open-chat), and new numbers can start a chat (feat/new-chat-by-number).

## Status 2026-12-06 15:36 CST
- John: small text flashed first on open, a chat took two taps, a chat did not open at the newest or first unread message.
- Fixed (commits 4d9832e, bd93442 and the Back fix after them): the page starts at the account's text size and stays blank, not tiny, while WhatsApp's columns are found; a short tap on a chat row is passed on as a click at once (a tap that stops a scrolling list opens nothing); the side not shown keeps its size, invisible, so WhatsApp can scroll a chat to its newest message while it opens; Back right after a tap no longer reopens the chat. Both reviews run, findings fixed.
- Cloud run 47704276826 passed (Mac green, iPhone self-test 0 failed, incl. "tapping a chat once opens it full screen" with a finger tap). Installed on John's iPhone; login store 23922b84 kept.
- Still to confirm on the phone: one tap opens a chat, it opens at the newest or first unread message, GIFs play, the font looks right. The two-tap cause (first tap spent as a hover) is not proven: the tap record was empty.

## Status 2026-12-06 16:10 CST
- Phone confirmed: one tap opens a chat at the newest message; photos and GIFs fit the screen width (commit 9e08056). A GIF's still picture loads but no video plays (shows white): cause not found yet.
- The chat's name was missing from the top bar: measured, the four buttons took 216 of 292 points. Fixed (277e946, review fix cd1b992): the name takes the room left, Search is hidden in the chat's top bar (each button sits in its own box, so only Search goes), buttons closer. Layout report now also records what covers each picture, the last two messages' boxes and the top bar's icon names (sizes and names only).
- Cloud run 47707791805 passed (Mac green, iPhone self-test 0 failed). Installed on John's iPhone.
- Still open: name shows on the real phone (John to check), GIF plays, the wide empty strip beside messages.

## Status 2026-12-06 16:20 CST
- John confirmed: the chat's name shows in the top bar.
- Measured in a one-to-one chat: each message row had WhatsApp's computer gutters (62 left, 57 right, 233 of 352 left) and the GIF box was 336 wide, so it ran off the right. Fixed (ccce489, review fixes 53acbbc): gutters 14 each side; a box holding a photo, GIF or video is never wider than its row, in CSS (the old one-time check missed a box that grew later). Self-test now builds the GIF like a real row and checks a box that grows later.
- Cloud run 47708892113 passed (Mac green, iPhone 0 failed, the three new checks pass). Installed on John's iPhone.
- Still open: GIF shows white (still picture loaded, visible, full opacity; the report now records each picture's top edge, position, clipping and five boxes around it). Group chats not checked with the 14-point gutter (WhatsApp may put sender photos there).

## Status 2026-12-07 06:45 CST
- GitHub stopped the private project's cloud runs (minutes used up). John said make it public: the email in the install script and a contact's name in these notes were removed first (both remain in old history); no passwords or keys anywhere. Public projects run the standard macOS machines free.
- From John's WhatsApp app screenshot: a message, GIFs included, is at most 76% of the screen wide. Done (64a90fc).
- GIF white: measured, it is a silent video WhatsApp Web leaves paused until tapped. GIFs now play by themselves and loop (6e468ab, review fixes acf9c71, f8264d1): a video with sound is left alone, a video note turned up stops repeating, a GIF the user tapped is not restarted.
- Cloud run 47820615129 passed (iPhone 0 failed with the six new checks; Mac failed once on "remove deletes its data store", green on rerun with no Mac code changed: watch for it). Installed on John's iPhone (the launch failed, likely locked phone; John opens it himself).
- Still open: John to check sizes and GIF on the phone; group chats not checked (sender photos in the gutter).
- John: switching between the list and a chat was "very sharp". Built (commits e9afc0b, fae85ff): the chat slides in from the right over the list (which moves a little left), Back slides it off again, a slide turned around mid-way runs back; WhatsApp's close is sent after the slide. Review run, its four findings fixed. Cloud run 47827968385 passed (Mac green, iPhone 0 failed, incl. the three slide checks). Installed on John's iPhone (launch failed again, likely locked phone). Not seen yet on the real WhatsApp: needs John's look.
- John's 7:52 screenshot: empty strip right, chat cut off left. Measured: the open chat sat 64 points left (its row scrolled sideways). Fixed (row clipped, commits 50aae99, 12c491b) and the chat top bar restyled like the WhatsApp app (round glass Back, 32 photo, bold name, video and call in one glass pill, menu out of sight; bar kept above the messages). Review run, its findings fixed. Cloud run 47836429397 passed (iPhone job rerun after it never got a machine). Installed; measured on John's real chat: chat at x0, full 352 width, photo x56, name x96, pill x234-336. Waiting for John's screenshot and whether switching still feels jerky.
- 2026-12-07 John: Playa Pages (new account) opened on WhatsApp's "Download WhatsApp" page on iPhone, not sign-in. Chat Shelf now taps "Continue to WhatsApp Web" itself, at most once per app run (commits after 21e9279, self-test check added). Not yet seen on the real WhatsApp page.
- 2026-12-07 John (Mac, 9:51 screenshot): a message's menu ran off the window bottom, Delete out of reach. Window and page sizes measured consistent at every text size, so the cause is not known; menus (role=application with li items, or role=menu) that run off the bottom are now moved up into the window (af94902). Cloud run 47860551846 passed (Mac and iPhone 0 failed). Installed on Mac (old app in Backups) and iPhone. Not yet seen on the real WhatsApp menu.

## Status 2026-12-08 13:35 CST
- John's 11:13 screenshot: Archived still drew half wide (yesterday's fix only stretched the drawer's first box). Now every box down to the list that holds the chat rows is stretched; never a row itself. The slide is held at its first frame until the next screen has been drawn (two frames), then played, and a chat is closed only once its slide has ended. Review run, its three findings fixed.
- Cloud run 48138979251: iPhone self-test 0 failed (new Archived fixture: a deeper half-width box and a bigger row-less sibling). Marked failed only for the missing real-page copy (kept out of the public project) and the Mac's known on-off "remove deletes its data store" test (no Mac code changed).
- John: no more Mac changes, iPhone only. He said yes to this install ("You can try"). Installed on his iPhone (commit 0661048) and launched.
- Not seen yet on his real WhatsApp: Archived full width, smoother switching.
- 13:30 John: Archived looks great; loading messages into a chat still choppy. Now an opened chat waits off screen until its message rows are in and unchanged for 3 frames (400 ms limit, on a timer too), other slides wait 2 frames, and Back's close gives up waiting after 750 ms. Review rounds run, findings fixed. Cloud run 48143494205: iPhone self-test 0 failed (marked failed only for the missing real-page copy), Mac green. Installed on John's iPhone (commit 9991c83), launched.
- Not seen yet on his real WhatsApp: whether messages now arrive before the slide. A chat with no message rows waits the full 400 ms. Pictures may still draw during the slide.
- 2026-12-09 John: the "instant open" picture idea was built, then dropped at his word ("I'll just live with the loading message"); reverted. Diary showed the slow opens were iPhone closing the app overnight (fresh start) or ending its pages in the background.
- 2026-12-09 John: hide the small "Get WhatsApp for Mac" pop-out at the bottom. Hidden by its wording ("for Mac" / "para Mac") only outside chats, the list, drawers and side panels; stops at the offer's own button; a reused box shows again. Two review rounds, findings fixed. Cloud run 48301202047: iPhone self-test 0 failed (marked failed only for the missing real-page copy), Mac green. Installed on John's iPhone (commit 806a98b), launched. Not yet seen on his real WhatsApp.
- 2026-12-09 John: the words were gone but a blank space still popped up and pushed the screen up. Now the offer's blank frame goes too (only a frame holding nothing else), and it is hidden in the page watcher itself, before the page is drawn, not 60 ms later. Typing no longer re-measures the page. Review round run, findings fixed. Cloud run 48305896339: iPhone self-test 0 failed (marked failed only for the missing real-page copy), Mac green. Installed on John's iPhone (commit 9bb183a), launched. Not yet seen on his real WhatsApp.
- 2026-12-09: opening a chat no longer jumps the screen. Chat Shelf's title and account bar float over WhatsApp's list (which leaves room for them), so the page keeps its size; WhatsApp's notices (Chat archived, Undo) show above the bar; a page that falls back to computer width keeps the title and bar clear of it. Two review rounds, findings fixed. Cloud run 48315888108: iPhone self-test 0 failed (marked failed only for the missing real-page copy), Mac green. Installed on John's iPhone (commit bb5c45c), launched. Not yet seen on his real WhatsApp: notices inside an open chat may briefly cover the message box, menus near the bottom may slip under the bar, VoiceOver order unchecked.
- 2026-12-09 09:00 John: "That worked" (no-jump chat opening confirmed on his phone).
- 2026-12-09 09:07 John: no TestFlight for now. The phone copy is signed with his paid team (profile to 2027-12-06, development certificate to 2027-10-23), so it lasts until 2027-10-23, not 7 days.

## 2026-12-12 Mac exception: invite drafts keep the number (branch fix/draft-keeps-number)
- John said yes (09:12) to this one Mac change, tested in the cloud, then installed on his Mac with the live copy backed up first.
- Cause: a first invite to a number WhatsApp shows by a business name (Pet It Be) was saved under that name with "number unknown"; a chat with no messages is not in the chat list, so Send couldn't find it.
- Fix: a chat Chat Shelf opened by number keeps that number; Send and Open Chat fall back to the number when the name isn't listed.
- Review found a listed business chat would be stuck (fixed: a chat opened by name that shows no number goes by the draft's number). The fake page now opens a known number's existing chat like WhatsApp. Cloud run 48992448430: Mac green, iPhone self-test 0 failed (marked failed only for the missing real-page copy). Installed on John's Mac (commit 8fa0805; old app in ~/Backups/ChatShelf/Chat Shelf-20261212-094802.app). Pet It Be draft redone: now carries +506 6155 4517. Branch not merged to main yet.

## 2026-12-13 Translate button (branch feat/translate)
- Built per the 08:05 approval: Translate under the other person's messages in another language, Apple's on-device translator (iPhone software 18+). Written messages only; voice notes not started (the audio's place on WhatsApp's page not yet checked: no voice note in the open chat, and the chat tool opens nothing).
- Two review rounds (ponytail-review, code-review), findings fixed (commits e91e319, aeca6b3). Left for the real page: whether WhatsApp's own updates (an edit, a reaction) clash with the box added under a message.
- The earlier "notice off the side" failure did not come back: cloud run 49121791189 iPhone self-test 0 failed (marked failed only for the missing real-page copy), Mac green, both Translate checks pass.
- Installed on John's iPhone (commit aeca6b3); launch failed, phone locked. Not yet seen on his real WhatsApp.

## 2026-12-13 08:45 John ended the iPhone-only rule; Translate on the Mac too
- John: "I don't know who set that rule but get rid of it" (the 2026-12-08 iPhone-only rule). Removed from CLAUDE.md, the guard and memory. Mac changes are allowed again; a Mac install still needs his yes for that build.
- John, 08:45: "Yes, I want it on the Mac too" (Translate on the Mac, after being told it means a Mac build and install with the live copy backed up first). That yes covers this Translate build's cloud check and install on his Mac.

## 2026-12-13 Voice notes: Transcribe and translate
- Translate review fixes (commit ff277f8): cloud run 49124204539 Mac green, iPhone self-test 0 failed (marked failed only for the missing real-page copy). Mac installed from that run; iPhone still on aeca6b3.
- John, 12:15: his voice notes are in Spanish ("Spanish"). Speech-to-text uses Spanish (es) only; no language guessing.
- John, 12:35: "OMG just do it already" — his yes to install the voice-note build on the Mac (live copy backed up first) and the iPhone once the cloud check passes. Do not ask again.
- Cloud run 49147576642 (commit 4026ba4): iPhone self-test 0 failed, both voice-note checks pass (marked failed only for the missing real-page copy). Mac green on the second rerun (the known on-off "remove deletes its data store" failed twice; it runs before any voice-note code). Installed on John's iPhone (launch failed, phone locked) and his Mac (old app in ~/Backups/ChatShelf/Chat Shelf-20261213-130612.app). Not yet seen on a real voice note.

## 2026-12-14 Send failed on a reply with "- " lines (branch fix/draft-bullets, from feat/translate)
- Bug: Send on the Drafts page said the reply "did not appear in the message box". WhatsApp Web turns a line typed as "- " into a "•" bullet, and the typed-in check compared the text exactly. Nothing was sent.
- Red first: the fake page now makes "- " lines into "• " like WhatsApp; new Mac self-test check "Send accepts a reply whose "- " lines WhatsApp turns into bullets" failed with John's exact error (cloud run 49322673568, after two runs that got no Mac machine).
- Fix (9a1fd8f): the check leaves out list marks at the start of a line (-, *, •, 1., also a doubled mark) on both sides. Only "-" to "•" is seen on the real page; "*" and numbered lines are handled without being verified.
- Reviews: ponytail-review clean; code-review found 2, one fixed (doubled mark). Left open: if WhatsApp carries a bullet onto a following plain line, that line would go out with a bullet and the check would not notice.
- Cloud run 49333533567: Mac green, iPhone self-test 0 failed (marked failed only for the missing real-page copy).
- John, 2026-12-14 12:04: "yes" (answering "Install it on your Mac now?" for this build). Installed on his Mac from run 49333533567 (commit 9a1fd8f); old app in ~/Backups/ChatShelf/Chat Shelf-20261214-120537.app. Branch not merged to main.
