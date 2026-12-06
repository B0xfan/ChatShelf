# Chat Shelf design plan (review, 2026-12-06)
Belongs at: /Users/johnhesch/Projects/ChatShelf/docs/DESIGN.md

1. Archetype: one window, account rail on the left (one level), WhatsApp Web page on the right. Optional menu bar icon (off by default) and a Settings window.
2. Pages: one per account, in sidebar order. Empty shelf shows "Add your first WhatsApp account".
3. Command map
| Action | Menu | Shortcut | Also |
|---|---|---|---|
| Add Account… | Account | ⌘N | sidebar +, empty-state button |
| Next / Previous Unread Account | Account | ⌥⌘↓ / ⌥⌘↑ | |
| Rename… | Account | none | tile context menu |
| Mark as Business / Personal | Account | none | tile context menu |
| Remove… | Account | none | tile context menu |
| Show account 1-9 | Account | ⌘1-⌘9 | click tile |
| Reload Account | View | ⌘R | tile context menu ("Reload") |
| Hide Chats / Show Chats | View | ⇧⌘B | Show Chats button on the cover |
| Make Text Bigger, Smaller, Actual Size | View | ⌘+, ⌘−, ⌘0 | per account |
| Settings… | Chat Shelf | ⌘, | |
| Quiet | Chat Shelf | ⇧⌘D | toolbar pill |
| Notifications, Sound, Open at login, menu bar icon, shortcut from anywhere, agent access | Settings | none | |
| Appearance (System/Light/Dark) | View > Appearance | none | Settings › General |
| Reorder accounts | none | none | drag in the sidebar; tile context menu ("Move Up", "Move Down") |
4. Empty states: no accounts (done); page failed to load (done); signed out shows WhatsApp's own QR page.
5. Feeling: calm. Nothing moves; red only for unread.
