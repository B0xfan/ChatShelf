# Chat Shelf: house rules

Chat Shelf holds John's WhatsApp accounts in one window, on his Mac and his iPhone. Code on GitHub: B0xfan/ChatShelf (public).
The iPhone job's notes, and every yes John has given for it, are in `docs/IPHONE.md`. Read them before asking him anything.
A guard (`.claude/hooks/guard.py`) blocks most of the rules below; if it stops you, follow its message, never work around it.

## Scope
- iPhone only since 2026-12-08. Never edit Mac-only code (`ChatShelf/`), and never build or install the Mac app.
- A change in shared code (`ChatShelfShared/`, `ChatShelfCore/`) also changes the Mac app: say so and ask John first.

## His live app and his Mac
- Never quit, reopen or reinstall the Chat Shelf he is using, not even to test. Test in the cloud run or a hidden Debug copy (bundle id `com.johnhesch.chatshelf.debug`, no Dock icon or window).
- A Mac install (`scripts/install-mac.sh`) needs John's yes for that build; an earlier yes does not carry over.
- No compiling on his Mac. Builds and tests run on GitHub (see "Checking a change"). The one local build is the iPhone install: `ChatShelfPhone`, Release, his phone as destination, then `devicectl device install app`. That install is covered by his yes in `docs/IPHONE.md`.
- No iPhone Simulator on his Mac (it froze the 8 GB Mac on 2026-12-08).
- No Chrome or Playwright, not even hidden. Read web pages with scrapling; see WhatsApp's page through Chat Shelf itself, the cloud run, or his screenshot.
- Never open an Apple sign-in page. Ask John to sign in to App Store Connect first, then wait.

## WhatsApp and his chats
- Nothing is ever sent automatically. Agents may read chats; a reply waits on the Drafts page and John presses Send. Never build an auto-send path.
- Chat contents are private: never copy them into notes, logs, commits or other services.

## Checking a change
- Use the `cloud-check` skill: it starts the GitHub run, waits, and puts the test result and screen pictures in his Artifacts.
- Known noise in a cloud run: "missing real-page copy" (kept out of the public project) and the Mac test "remove deletes its data store" (fails now and then, passes on a rerun).
- When John pastes a screen recording, only a still arrives: export the video from Photos by its id (see the memory note on screen recordings).
- "Run all BAMA skills" means invoke every applicable `bama:*` skill and list each one skipped with the reason.
