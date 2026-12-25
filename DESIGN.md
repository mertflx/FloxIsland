<p align="right"><b>English</b> · <a href="DESIGN.tr.md">Türkçe</a></p>

# Flox Island design

## DynamicNotch reference

This section was drawn from the images and SwiftUI code of DynamicNotch at revision `731df6920d86b2e802256fdef2b2ae31a5529b46`. [Closed notch](https://github.com/jackson-storm/DynamicNotch/blob/731df6920d86b2e802256fdef2b2ae31a5529b46/assets/DynamicNotch/NotchCompactNowPlaying.png) · [Open notch](https://github.com/jackson-storm/DynamicNotch/blob/731df6920d86b2e802256fdef2b2ae31a5529b46/assets/DynamicNotch/NotchNowPlaying.png) · [Player layout](https://github.com/jackson-storm/DynamicNotch/tree/731df6920d86b2e802256fdef2b2ae31a5529b46/DynamicNotch/Features/NowPlaying)

| Part | DynamicNotch measurements and layout |
| --- | --- |
| Surface | Pure black `NotchShape` attached to the top edge. Upper shoulders that curve outward, rounded bottom corners. A floating black capsule on displays without a physical notch. |
| Compact player | 38 pt on each side of the notch plus 6 pt shoulders. Square cover on the left, small sound bars on the right. Nothing is drawn over the camera area. |
| Open player | Base width + 180 pt, base height + 160 pt. Upper shoulder radius 34 pt, bottom corner radius 44 pt. Without a notch, 250 pt and 150 pt are added to the width and height. |
| Cover and track | 55 × 55 pt cover, 10 pt radius, 15 pt gap to the title. Title in 16 pt medium white. Artist in 14 pt light, 50% white. |
| Time and playback | Times at both ends of a thin gray progress bar. Previous, play/pause and next in the center. Icons 22/32/22 pt, targets 42 pt, gaps 25 pt. |
| Color | A single black shell, white primary content and lower-opacity shades of white. |

## Flox Island implementation

- On a display with a physical notch the panel stays attached to the top edge. It sits one layer above the menu bar and covers the icons it reaches, so when there is nothing to show the island is only as wide as the physical notch. Music, timers and notices open equally on both sides of the notch. Alerts, headphone names and lyrics appear in the lower row of the same surface. When music pauses, the island narrows after 4 seconds.
- The window size is fixed. Only the island's shape and content change, with a spring animation. The opening spring is 0.42 s / 0.76, closing 0.36 s / 0.90, live content 0.46 s / 0.72. The cover slides and grows from the closed island into the player. With Reduce Motion on, the island changes instantly. The window area outside the island passes clicks to the app behind it. The tab buttons of the open panel sit right below the menu bar.
- The player is the default open content. A short row of icons on both sides of the physical notch opens the Music, System, Usage, Timer, Notes, Clipboard, Shelf and Display views. The cover and sound bars beside the notch are on by default and can be turned off in Settings. The player, lyrics and helper screens share the same black surface.
- The panel opens without delay when the pointer reaches the top screen edge at the center of the physical notch. The system pointer position is read directly, so dragging to the top edge with the mouse button held also opens it. It closes after a short wait when the pointer leaves the panel area. Choosing a tab or opening the panel manually keeps it open while editing. Escape, clicking again or clicking outside closes it.
- The note body uses the macOS system font at 16 pt regular. A plain dark paper surface, one body field starting at the top left and no separate title field give it the writing feel of Apple Notes. History and new note actions are in the small toolbar above the body.
- Two lines of synced lyrics appear below the compact notch or in the player. The word being sung is white; the other words have lower opacity. No color coding is used.

## Panel motion and controls

- The top edge and horizontal center stay fixed during motion. Tab changes use a 0.38 s / 0.86 spring. With Reduce Motion on in macOS, the size is applied directly.
- In views other than Music, content is inset 26 pt from the inner edge of the notch shoulder and 32 pt from the bottom edge. The inner radius of the note editor is concentric with the outer curve. With a physical notch, the outer radius is 44 pt, the inner radius 20 pt and the bottom gap 24 pt. Text size, font and line spacing can be changed in Settings.
- The clipboard album shows two images per row. When the pointer rests on a preview for about 620 ms, its pixel dimensions, file size and copy time appear.
- Buttons, the closed faces of pickers and search fields use a shared borderless capsule surface. It lightens on hover and springs smaller when pressed. Groups are 8% white cards with 14 pt corners.
- Color in controls carries meaning only: green for on or charging, orange for timers or warnings, red for critical levels, blue for sharing. The sound bars take their tint from the cover art and are white when there is no cover.
- Pages blur as they swap. The circle of the selected tab slides to the new tab. Numbers roll digit by digit. The music bars move in Core Animation layers without running the app on every frame.

## Extended icon area

- With a physical notch, the music panel adds 330 pt to the base width. The icon groups start 48 pt inside the outer shoulders, with 4 pt between icons.
- The horizontal pointer position enlarges the nearest icon by up to 32%. Neighbors grow less with distance, and the motion follows with a damped animation. With Reduce Motion on, icons are not enlarged.
- The lyrics area is added when synced or plain lyrics are found. Searching, instrumental and not-found states appear in the lyrics menu.
