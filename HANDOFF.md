# Handoff: Chat Shelf iPhone, Translate button

Project: Chat Shelf (`~/Projects/ChatShelf`), branch `feat/translate` (pushed, matches origin). No PR.
Read first: `CLAUDE.md` (house rules, guard hook), `docs/IPHONE.md` (every yes John gave).

## Goal
A Translate button under the other person's non-English WhatsApp messages on the iPhone app, translated on the phone by
Apple's Translation framework (iOS 18+). Voice notes ("Transcribe and translate") come after.

## Approved
- John approved the design 2026-12-13 08:05 ("Ok, approved"); recorded in `docs/IPHONE.md`. Covers build, test, review,
  install on his iPhone. Do not ask again.
- Design: "New: Translate button" row on the "New: like the WhatsApp app" page of
  https://claude.ai/artifact/GpqCFFAzmjZntFEd5QYbRp
- John dislikes Design canvas boards: future mockups are plain full-screen web page artifacts (in `~/Projects/CLAUDE.md`).

## Done (commits on feat/translate)
- `ChatShelfPhone/Translator.swift`: page script adds the button, language guess (NaturalLanguage), translation queue,
  `TranslationRunner` view running `.translationTask`.
- Wired in `ChatShelfPhone/PhoneModel.swift`, `ChatShelfPhone/ShelfScreen.swift`; self-checks in
  `ChatShelfPhone/PhoneSelfTest.swift` (~line 215). iPhone-only folder; Mac app untouched.
- Review fixes in commit e91e319. Mac build in the cloud passed.

## Not done
- Cloud run 49120112614 (head e91e319): iPhone self-test 1 failed: "a notice running off the side of the screen is
  narrowed and moved onto it" (`PhoneSelfTest.swift:124`). Not yet known whether Translate caused it or it was already
  failing. The Translate checks printed no FAIL.
- Second review (ponytail-review + code-review skill) not confirmed finished.
- Not installed on John's iPhone. Not seen working on the real WhatsApp page.
- Voice notes not started: unknown whether the recording can be pulled from WhatsApp's page.

## Next steps
1. Find out whether the notice check fails without Translate: compare with the last green run on
   `fix/draft-keeps-number` (`gh run list --branch fix/draft-keeps-number --limit 3`), then fix if Translate caused it.
2. Rerun via the `cloud-check` skill until the iPhone self-test shows 0 failed (the "missing real-page copy" note is known noise).
3. Run ponytail-review and code-review on `git diff 5374ee4 HEAD`; fix findings (at most two rounds).
4. Install on John's iPhone: `ChatShelfPhone`, Release, his phone as destination, then `devicectl device install app`
   (covered by his yes). Add a dated line to `docs/IPHONE.md`.
5. Voice notes: look at how a voice-note row holds its audio on the real page (structure only, no chat content).
   If it can't be extracted, tell John written messages shipped alone and ask about voice notes (needs user).

## Limits
- No compiling, Simulator, Chrome or Playwright on John's Mac; builds and tests run on GitHub.
- Never quit or reinstall the Chat Shelf he is using on the Mac. Never open an Apple sign-in page.
- Chat text never goes into notes, logs or commits. Nothing is ever sent automatically.

## Do not redo
- A separate "Translate" page on the board never showed for John; the screens sit on his main page instead.
- On-device Apple translator chosen over a cloud service (free, private).

## Admin icon (John approved 2026-12-15 06:18)
- Mockup: https://claude.ai/artifact/9LEPj33RfhnVgD8J7NS1pk. A 4th sidebar icon "Admin" under Drafts opens https://playapages.com/admin inside the window (own persistent data store, Reload button, sign in once, 30-day cookie). chatshelf:// links clicked on it switch to that chat in place. Icon shows the waiting count (same as the admin tab title "(n) Admin").
- His yes covers build, cloud test, reviews, and installing on his Mac (back up the live app first). Never test on his live Chat Shelf.
- Branch `feat/admin-icon` (from `fix/draft-bullets`, which is what is installed on his Mac). New `ChatShelf/AdminPage.swift`;
  Admin tile reuses `DraftsTile` (shield-with-check symbol); the admin web view sits in `WebViewHost` with the account pages
  so its title keeps updating; Reload sits beside the window title (and ⌘R reloads it while Admin is shown).
  chatshelf:// clicks go to `ShelfModel.openLinks`, which the app sets to `AppDelegate.application(_:open:)`.
  The page's "are you sure?" boxes (Revoke owner, Take off the site) show as a sheet.
- Self-test: own store, title count, Admin/Drafts/account switching, link routing, a clicked chatshelf:// link handed over and
  switching to the chat in place, the Admin page staying in the window, its throwaway store deleted. Screen picture `admin-*`.
- Reviews: ponytail-review (1 lean fix) and two code-review rounds, all findings fixed. Security fix asked by the coordinator:
  only https playapages.com (default port) shows in the pane; data:/blob: refused, about:blank only before the first page;
  "are you sure?" boxes only from Playa Pages' own page; the subtitle shows the real page's host. Also: Admin icon, leaving
  Admin and Reload go back to /admin from a listing page; the badge keeps its count off /admin; offline shows Try Again.
- Cloud run 49539932280 (commit 5986a40): iPhone 0 failed; Mac one failure, "test stores and file cleaned up" (the Admin
  test store was still held when deleted), fixed in e5346d0. Cloud run 49543486839 on e5346d0 started.
