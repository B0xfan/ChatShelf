# Chat Shelf parts
Belongs at: /Users/johnhesch/Projects/ChatShelf/design/KIT.md
Reference: Theme.swift says "approved mockup"; no mockup file was found in the repo or A4, so nothing was measured against it.

| Part | File | Real control? | States it has | Missing |
|---|---|---|---|---|
| Account tile | ShelfView.swift:81 | No: shape + onTapGesture (:56) | rest, selected, unread badge | hover, pressed, keyboard focus, inactive-window dimming, full-name tooltip |
| Add (+) button | ShelfView.swift:63 | Button, plain style | rest | hover, pressed |
| Quiet pill | Sheets.swift:165 | Button, plain style | off, on | hover, pressed; 4.5 pt from the window edge |
| Sheet top bar (Cancel / Add) | Sheets.swift:116 | Button, plain text | enabled, disabled | hover, pressed; iOS layout |
| Field label | Sheets.swift:151 | text | - | uppercase iOS style |
| Account header | ShelfView.swift:195 | text | unread / none | - |
| Centered message | ShelfView.swift:223 | system button | - | - |
