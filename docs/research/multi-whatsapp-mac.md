# Multiple WhatsApp accounts on the Mac

<!-- Belongs at /Users/johnhesch/Projects/ChatShelf/docs/research/multi-whatsapp-mac.md -->

Research for ChatShelf. Done 2026-12-06.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

Question: what do the best Mac apps for several WhatsApp accounts do, and what do people love and
hate about them? Decision it informs: which stories Chat Shelf builds next, and where it stands out.
Reddit, Capterra, G2 and the Mac App Store pages refused direct reads; their points come from search
excerpts or other sources.

## Findings
- Official WhatsApp for Mac has one account only. WhatsApp's help page says multiple accounts work on
  phones, not linked devices [V](https://faq.whatsapp.com/492167569769444/). iPhone got "Add account"
  (2 accounts, a third in testing) in 2026 [V](https://9to5mac.com/2026/06/11/whatsapp-rolling-out-multi-account-support-more-widely-on-ios/).
  Mac will likely follow [U], so "two accounts side by side" alone is a closing gap.
- The native WhatsApp app is praised for being native and fast, and it has calls; it is criticized for
  notifications that vanish, surprise sign-outs, and missing Mac behaviors
  [V](https://daringfireball.net/2025/11/meta_whatsapp_windows_shitty_web_app),
  [V](https://www.applevis.com/forum/macos-mac-apps/whatsapp-macos-repeatedly-signing-out-headless-m4-mac-mini).
- Web wrappers (Ferdium, Rambox, Wavebox, Shift) are criticized above all for memory and CPU use and
  for subscriptions and popups [V](https://linuxjunkies.org/guides/use-ferdium-or-rambox),
  [V](https://uk.trustpilot.com/review/wavebox.io?page=2), [V](https://rambox.app/pricing).
- ChatMate's 2026 reviews are mostly negative: disconnects, accounts re-added, the Dock count
  disappearing [V](https://setapp.com/apps/chatmate-for-whatsapp/customer-reviews). Its loved extras:
  privacy blur, app lock, reply from the notification [V](https://setapp.com/apps/chatmate-for-whatsapp).
- Agent access: Beeper's MCP has 19 tools including `send_message`
  [V](https://developers.beeper.com/desktop-api/mcp); lharries/whatsapp-mcp (7k stars) can send, uses
  an unofficial WhatsApp library, and is unmaintained since July 2025 [V](https://github.com/lharries/whatsapp-mcp).
  Its documented prompt-injection leak is the main fear [V](https://invariantlabs.ai/blog/whatsapp-mcp-exploited).
  Franz Max ($120/yr) advertises MCP and AI replies; what its MCP does is not stated [V](https://meetfranz.com/pricing).
- No competitor found offers a draft-only agent door that runs on WhatsApp's own web page [V] from the
  sources above; [U] that none exists.

## Likes and dislikes
| App | People like | People dislike | Sources |
| --- | --- | --- | --- |
| WhatsApp for Mac | Native and fast; calls; 4.7 stars from 124K | One account only; notifications vanish; signs itself out; no chat in its own window | apps.apple.com/us/app/id310633997, faq.whatsapp.com, applevis.com |
| ChatMate | Several accounts; privacy blur; app lock; reply from notification | Disconnects daily; accounts must be re-added; "WhatsApp blocks it"; Dock count vanishes; dated look | setapp.com reviews |
| Ferdium / Franz | Free and open source; workspaces; idle accounts sleep | 150-250 MB per service; badges and sounds break; Franz crippled until paid | alternativeto.net, linuxjunkies.org, HN 31018904 |
| Rambox | All apps in one place; free tier; lifetime plan | Memory and CPU, freezes; slow to wake; popups on paid plans; no menu bar | producthunt.com, capterra.com (excerpt) |
| Wavebox | Each account sealed; no sign-out on switch; focus mode | Memory on M1; subscription up to $199/yr; feels like a browser, not a chat app | trustpilot, getmailbird.com |
| Shift | Many accounts; one place for notifications | Heavy, freezes; WhatsApp signs out after idle; expensive | capterra.com (excerpt) |
| Beeper | One inbox; 2 WhatsApps; on-device mode | Connections drop; no calls; cloud bridge privacy; access can be cut off | apps.apple.com/gb/app/id6499013100, rubdos.be |
| whatsapp-mcp | Local; summaries of busy groups | Prompt injection leaks; ban risk; open port, no login; abandoned | invariantlabs.ai, GitHub issues 164, 215, 241 |

Patterns. Must have (liked everywhere): each account sealed with its own login, a correct per-account
count, dependable notifications, a mute. Our chance (disliked everywhere): memory and CPU, surprise
sign-outs nobody notices, badges that lie, subscriptions, and agents that can send.

## Feature matrix
| Feature | WA Mac | ChatMate | Ferdium | Rambox | Wavebox | Beeper | Chat Shelf now | Version one? |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Several WhatsApp accounts | no | yes | yes | 2 free | yes | 3 | yes | yes (done) |
| Per-account unread + Dock total | 1 acct | flaky | flaky | yes | yes | yes | yes | yes (done) |
| Notifications name the account | n/a | yes | yes | yes | yes | yes | yes | yes (done) |
| Mute all (Quiet / focus) | no | ? | yes | yes | yes | ? | yes | yes (done) |
| Mute one account | n/a | ? | yes | yes | yes | yes | no | yes (S-013) |
| Signed-out account shown plainly | no | no | no | no | no | partly | agent only | yes (S-015) |
| Attach files / download files | yes | yes | yes | yes | yes | yes | untested | yes (S-020, S-021) |
| Privacy blur / app lock | no | yes | no | lock | no | no | no | later (S-016) |
| Reply from the notification | yes | yes | no | no | no | yes | no | later (S-032) |
| Sleep idle accounts to save memory | n/a | no | yes | yes | yes | n/a | no | later (S-046) |
| Menu bar item | no | ? | no | no | yes | no | no | later (S-041) |
| Open at login | yes | yes | yes | yes | yes | yes | no | yes (S-040) |
| Calls | yes | no | no | no | no | no | no | no: WhatsApp Web has none [K] |
| AI agent can read | no | no | no | no | no | yes | yes | yes (done) |
| AI agent can send | no | no | no | no | no | yes | no, on purpose | no |

## Decisions
1. Keep the agent door draft-only, local-only (a Unix socket in the app's own container, checked in
   `AgentSocket.swift`), and treat chat text as untrusted, because the sending tools are exactly what
   people fear [V](https://invariantlabs.ai/blog/whatsapp-mcp-exploited). Add a visible log of drafts (S-044).
2. Show a signed-out or disconnected account plainly in the sidebar with one-click Link Again (S-015),
   because surprise sign-outs top the complaints for ChatMate, Shift and WhatsApp itself [V] (setapp, capterra, applevis).
   The agent door already detects the QR page (`ChatReader.swift`); reuse that check.
3. Fix the basics inside WhatsApp Web before new features: attaching and downloading files (S-020,
   S-021). No open-panel or download handler exists in `AccountPage.swift` [K from code].
   Planned test: in a test build, click the paperclip and a Download in a real account; add fake-page
   self-test steps for a file input and a download link.
4. Add per-account mute (S-013): every wrapper has it and Quiet is all-or-nothing [V] (rambox, wavebox).
5. Stay free of subscriptions, accounts and popups, and stay native WebKit: memory and price are the
   top complaints about every wrapper [V]. Planned test: measure memory with 3 accounts open against
   Ferdium's 150-250 MB per service [U].
6. Accepted gaps: calls (WhatsApp Web has none [K]); other messengers (brief: WhatsApp only).

## Open questions
- [U] Does the paperclip open a file panel in Chat Shelf today? Test in a test copy, not the live app.
- [U] Does Download save a file, or do blob downloads get dropped? Same test.
- [U] Will WhatsApp bring multiple accounts to Mac soon? Watch WABetaInfo; it changes the pitch, not the app.
- [U] Memory per account in Chat Shelf: measure with `footprint` or Activity Monitor on a test copy.
- [U] Do WhatsApp Web sign-outs happen less in a WebKit page with a Safari user agent than in wrappers?
