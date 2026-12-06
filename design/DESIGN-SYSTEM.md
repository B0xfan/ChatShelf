# Chat Shelf design system (proposed, from the current code)
Belongs at: /Users/johnhesch/Projects/ChatShelf/design/DESIGN-SYSTEM.md

Colors (ChatShelf/Theme.swift)
- Brand: personal #1F8A5B, business #0F6B63, badge #E31B23. Keep.
- 15 hand-copied grays (primaryText, secondaryText, sidebar, header, line...) copy Apple's label and background values. Replace with semantic colors: .primary, .secondary, Color(nsColor: .separatorColor), .windowBackgroundColor, .controlBackgroundColor. They then follow Increase Contrast and future macOS releases.
- Accent: no AccentColor asset, so Color.accentColor is the Mac's accent (blue by default) next to green tiles and an indigo Quiet pill. Pick one: add an AccentColor asset set to the personal green, and tint Quiet with it.
- Fixed .white on brand fills is fine (W 4.3:1 at 15 pt bold, badge 4.7:1).

Radii in use: 6, 7, 8, 9, 10, 12, 16. Proposed: sm 8 (buttons, Quiet, + button), md 12 (account icon, tile, sheet card), lg 16 (empty-state art).
Spacing in use off the 4 pt grid: 3, 5, 6, 7, 10, 14, 18, 22 (30 lines, grid-lint). Proposed Space: 4, 8, 12, 16, 20, 24.
Type: tile kind label 9 pt (below the 10 pt floor); empty-state title 18 pt with -0.3 kerning (not a macOS style, use Title 2, 17 pt). Rest is 11-13 pt system, fine.
Motion: none. Keep it that way.
Sheets: 440 wide; use 480.
