# App icon review

<!-- Belongs at /Users/johnhesch/Projects/ChatShelf/docs/research/app-icon-review.md -->

Review only, 2026-12-06, of `ChatShelf/Assets.xcassets/AppIcon.appiconset` (10 PNGs, 16 to 1024 px,
added in commit de53302) against the bama:app-icon rules. Nothing was changed.

## What it is
One chat bubble with a tail, split down the middle: orange on the left, plum on the right, on a
peach-to-pink rounded square.

## Passes
- One idea: a chat bubble, and the split says "two accounts in one place". Good.
- No text, no letters, no UI screenshot.
- Own drawing, not an SF Symbol, and not WhatsApp's green or logo (keeps clear of their trademark).
- Glyph size about 55 percent of the canvas width (within the 45 to 55 percent rule).
- One background hue family (warm peach to pink).
- Distinct from its Dock neighbors (Messages green bubble, Slack, Phone): warm orange and plum stand out.
- 16 px: still reads as a split orange and plum disc; the tail is lost, which is normal.

## Fails
1. It is a flat picture with the look baked in: the rounded square, the glossy highlight, the drop
   shadow and the 3D bevel are drawn into the PNGs. The rule is to draw only the shapes and let macOS
   add glass, shadow and the mask.
2. No Icon Composer file (`AppIcon.icon`), so on macOS 26 the icon cannot follow the Dark, Tinted and
   Clear looks; it stays the same picture in every look and may sit inside a gray "jail" square in
   Tinted and Clear [K].
3. The body fills 918 of 1024 px (about 90 percent) instead of Apple's 824 px grid (80.5 percent), so
   in the Dock it looks a little larger than the apps next to it.
4. The tail is thin and nearly invisible below 32 px (minor).

## Recommended (not done, needs the owner's OK)
Rebuild as `AppIcon.icon` (Xcode compiles it itself; see the skill's "Xcode or XcodeGen app" case):
fill `automatic-gradient` in the peach tone; two glass layers, `left.svg` (orange half bubble with
the tail) and `right.svg` (plum half); bubble at about 50 percent of the canvas; fatter tail. Then
delete the appiconset so two AppIcons do not clash, and review with `ictool` in all four looks and
at 16 pt. Tracked as story S-052.
