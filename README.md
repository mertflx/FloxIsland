<p align="right"><b>English</b> · <a href="README.tr.md">Türkçe</a></p>

<div align="center">

# Flox Island

**Use your Mac's notch for music, notes, clipboard, timers and system info.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![License GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue)

<img src="docs/images/hero.png" alt="Music player opening from the notch" width="780">

</div>

Move the pointer to the notch or press <kbd>⌥</kbd><kbd>Space</kbd> to open the panel. While music plays, the cover sits to the left of the notch and the sound bars to the right. Charging, volume, headphones and timers open in the same island. When there is nothing to show, the island is only as wide as the physical notch and doesn't cover your menu bar icons.

<img src="docs/images/closed.png" alt="Closed island showing music, charging, volume and headphone notices">

*The interface is in Turkish.*

## Features

| | |
| --- | --- |
| 🎵 **Music** | Shows and controls what's playing in Spotify, Apple Music and the browser. Briefly introduces each new song in the notch. Can fetch synced lyrics from LRCLIB. |
| 📝 **Notes** | Saves as you type. Older notes can be searched, pinned and deleted. |
| 📋 **Clipboard** | Keeps the last 100 texts and 10 images. Pinned items don't count toward the limit. |
| ⏱️ **Timer** | Countdown and 25/5 Pomodoro. The time left also shows in the closed notch. |
| 📥 **Shelf** | Drop files on the notch, then drag them elsewhere or send them with AirDrop. Shrink images, convert them to JPEG or PDF, and compress files. |
| ⬇️ **Downloads** | Shows progress as a ring in the notch, for apps that download to the Downloads folder and report progress to macOS (Safari, Chrome). |
| ✳️ **Claude Code** | Tells you when a task finishes or needs your answer. Turn it on in Settings. |
| 🔔 **Notices** | Charging, low battery, headphone connection with left, right and case battery, Claude/Codex limit warnings and an unlock animation. |
| 🔊 **Volume and brightness** | Shows the level in the notch. Can replace the macOS indicator. |
| 📊 **System and usage** | CPU, memory, temperature and battery, plus Claude Code and Codex limits. If a limit will run out before it resets at the current pace, it tells you when. |
| 🖥️ **Display** | Resolution, brightness, color profile, HDR, and DDC on external monitors. |

<img src="docs/images/notes-clipboard.png" alt="Notes and clipboard views">
<img src="docs/images/timer-shelf.png" alt="Timer and file shelf">
<img src="docs/images/system-display.png" alt="System and display views">

<sub>The track, notes, clipboard items and files in the images are samples.</sub>

## Install

There is no prebuilt download yet, so you build the app yourself. You need macOS 14 or later and Apple Command Line Tools with Swift 6. The app was designed for a MacBook Air M2 with a notch. On a display without a notch it appears as a floating capsule at the top center.

```sh
git clone https://github.com/mertflx/FloxIsland.git
cd FloxIsland
./Scripts/build-app.sh
open "dist/Flox Island.app"
```

The app is ad hoc signed; it is not notarized by Apple.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| <kbd>⌥</kbd><kbd>Space</kbd> | Opens or closes the panel |
| <kbd>⌥</kbd><kbd>V</kbd> | Opens the clipboard |
| <kbd>Esc</kbd> | Closes the panel |
| <kbd>Space</kbd> | Opens a large preview while the pointer is over a clipboard image |

Swiping sideways with two fingers changes the track on the closed island and the tab in the open panel.

In **Settings** (Ayarlar) you can switch the first two to <kbd>⌃</kbd><kbd>⌥</kbd> or turn them off. Open Settings from the capsule icon in the menu bar or the gear in Notes.

## Privacy and permissions

- Notes, clipboard history and the shelf list are stored only in `~/Library/Application Support/Flox Island/`, unencrypted. Content that password managers mark as concealed is not saved.
- The shelf only remembers where a file is. Removing an item from the shelf doesn't delete the file.
- Lyrics search is off by default. If you turn it on, the track name, artist, album and duration are sent to [LRCLIB](https://lrclib.net).
- Usage limits are read with the `claude` and `codex` tools on your computer. While limit warnings are on, these tools run every 15 minutes.
- Claude Code notices are off by default. If you turn them on, two hooks are added to `~/.claude/settings.json`, and the original file is kept as `settings.json.flox-backup`. The hooks pass on only the event type and the folder name, never your prompts or the replies.
- Shelf actions write the new file next to the original and leave the original unchanged.
- The **Accessibility** permission is needed only if you want to replace the macOS volume and brightness indicator. The app listens only for media keys and doesn't read what you type.
- The **Screen Recording** permission is needed only for the display preview.

## Development

```sh
./Scripts/test.sh
```

Interface measurements and behavior are described in [DESIGN.md](DESIGN.md).

## License

[GPL-3.0](LICENSE). See [NOTICE.md](NOTICE.md) for the projects used and credits.
