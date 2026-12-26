# Knot

**English** · [简体中文](README.zh-CN.md)

[![Downloads](https://img.shields.io/github/downloads/jackPanyj/knot/total?label=downloads)](https://github.com/jackPanyj/knot/releases)

A small native macOS menu bar app that replaces a handful of tools: a launcher with widgets, screenshots, screen recording, translation, live bilingual captions, file conversion, clipboard history and two-factor codes, plus Ask AI. Written in Swift (AppKit + SwiftUI) with no third-party libraries: about 9 MB installed, a 3 MB download.

![Knot demo](docs/media/demo.gif)

[Watch the demo as MP4](docs/media/demo.mp4)

## Download

Get the latest `Knot-x.y.z.dmg` from [Releases](https://github.com/jackPanyj/knot/releases/latest), open it and drag Knot into Applications.

- Requires a **Mac with Apple silicon (M1 or later)** and **macOS 14 (Sonoma)** or later. Apple Translation needs macOS 26 (earlier systems translate with AI only); recording the microphone and highlighting clicks need macOS 15.
- The app isn't notarized yet, so macOS blocks the first launch. Go to System Settings → Privacy & Security and click **Open Anyway** at the bottom, or run `xattr -dr com.apple.quarantine /Applications/Knot.app`.
- Knot checks GitHub Releases once a day and offers to download new versions. You can also use **Check for Updates…** in the menu bar, or turn automatic checks off in Settings → General. After an update, a red dot on the menu bar icon leads to **What's New…**, which shows what changed. The full history is in [CHANGELOG.md](CHANGELOG.md).

## Features

| | |
|---|---|
| **Launcher** | Search apps (English, Chinese, pinyin and initials), files by name (Spotlight), Knot commands with their hotkeys, math (`12*3+4`), currency conversion (`100 usd to jpy`) and unit conversion (`10 km to mi`, `30°C`, `1 GB to MB`; length, weight, temperature, area, volume, speed and data size, Chinese units included), and QR codes (`qr <link or text>`; Return pins it on screen for your phone to scan). Type a path starting with `/` or `~` to open it: Tab completes, ⌘↩ shows it in Finder, ⌘C copies the path. |
| **Kill process** | Type `kill` in the launcher to list running apps and command-line programs, largest memory first. `kill chrome` finds by name, `kill 3000` finds what's using port 3000, and PIDs work too. Command-line programs can also be found by script name or folder, such as `kill vite` or `kill node my-project`. Return quits normally, so apps can still ask you to save; ⌘↩ force quits after a second press. Command-line programs with the same name share a row: press Tab to expand it and end just one, told apart by folder and port. System processes are never listed, and no admin password is needed. |
| **Widgets** | A 4×2 grid on the launcher home: System (CPU trend, memory pressure, disk, battery, network, top apps), Calendar (today's date, the Chinese lunar date, the weather, days until the next public holiday and make-up workdays, a two-week strip with daily weather on the large card, and your events if you allow calendar access; open it for 7 days of weather and events; leave the weather city empty to use your approximate location), AI Quota (how much of your Claude Code and Codex 5-hour and weekly limits you've used, and what today's usage would cost on the API; limits are checked with the sign-in already on your Mac, usage is read from local records, nothing is uploaded), Pomodoro, plus your own script plugins. Cards come in small, medium and large, and any card can be pinned to the desktop. |
| **Ask AI** | Type a question and press **Tab**. Answers stream in the launcher and you can ask follow-ups. Works with your Claude subscription (local Claude Code), Anthropic, OpenAI, DeepSeek, OpenRouter, Ollama or any OpenAI-compatible API. |
| **Translation** | Translate selected text, a screenshot area or typed text. Compare Apple Translation (offline, free) and your own AI (such as a Claude subscription) side by side. Apple Translation needs each language downloaded once; the result card and Settings → Translation have a download button. Single words get dictionary entries. |
| **Bilingual captions** | Turns English played on your Mac, in a call or a video, into live English and Chinese captions at the bottom of the screen. Click the direction tag to switch between English → Chinese and Chinese → English. The sentence in progress shows up live like YouTube CC and its translation follows when it ends; the bar can be moved, resized and scrolled back. Turn it on or off from the Knot menu or by searching `captions` in the launcher. Recognition and translation run offline on your Mac (macOS 26). |
| **Screenshots** | Select an area or click a window. Annotate (shapes, arrows, text, mosaic, highlighter, numbered steps), OCR (links in the text can be opened or copied), translate, scrolling capture, background beautify with gradients, pin to screen. Click Scan QR Code on the toolbar, or search "Scan QR Code" in the launcher and select a QR code on screen, to open or copy what it holds. |
| **Color picker** | Search "Pick Color" in the launcher: a magnifier follows the pointer and shows the color value. Click to copy it, ⇧ switches HEX / RGB / HSL / OKLCH, arrow keys move one pixel. Hold ⌥ and click to pick several; release ⌥ to copy them all, one per line. A small card then lets you copy another format instead. Typing a color value such as `#FF3B30` in the launcher lists the other formats too. In a screenshot, press C before selecting an area to copy the color. Color values in clipboard history show a swatch. |
| **Recording** | Record an area, a window or a screen to MP4 with countdown, pause/resume, restart, click highlights, optional system audio, microphone and webcam bubble. Trim the ends afterwards, compress it in one click, or export a GIF. |
| **Convert** | Turn images into JPG, PNG or HEIC, compress or resize them; compress videos with the hardware encoder (screen recordings usually shrink by about 80%, optionally to 1080p or 720p), turn them into MP4, or make a GIF with your choice of frame rate and size. Right-click files in Finder → Services → “Convert with Knot”, or select them and search `convert`, `compress` or `heic` in the launcher, or drop files onto the window. Results are saved next to the originals and never overwrite them. Uses only what's built into macOS, no ffmpeg needed. |
| **Clipboard** | Searchable history of text, rich text, images and files, with type filters (Tab to switch). Paste with ↩ or ⌘1–9, double-click or press ⌘E to edit text before pasting, keep items on top, or pin any item on screen. |
| **Two-factor codes** | Google Authenticator-style 6-digit codes generated locally. Import accounts by scanning Google Authenticator's export QR code with the camera; type `2fa` in the launcher to copy a code. See [below](#two-factor-codes). |
| **Pin to screen** | Pin the clipboard on screen like Snipaste's F3: images as-is, text as a card, color values as swatches. Pins can rotate, flip, go click-through and hide all at once. |
| **Scripting** | Write a small JavaScript file, like Hammerspoon: give any app a hotkey, place its window on the main display when it opens, or move the current window. See [below](#scripting). |
| **Keep awake** | Stop your Mac from sleeping or dimming the screen, instead of Amphetamine or `caffeinate`. Pick a duration in the Knot menu (indefinitely, 30 min, 1, 2 or 5 hours) and it turns off on its own; or search `keep awake`, `caffeinate` or `awake` in the launcher and press ↩ to turn it on or off. It ends when Knot quits. |
| **Pomodoro** | Focus for 25 minutes, break for 5, with a long break after every 4; change the lengths in Settings → General. Search `pomodoro` in the launcher and press ↩ to start or pause, or start it from the Knot menu. While it runs, the menu bar shows a small monochrome icon and the minutes left (like `24'`, with seconds in the last minute), and you get a notification and a sound when time's up. For a card, add Pomodoro under Customize on the widgets page; you can start, pause and skip right on the card. |
| **Menu bar icons** | Tuck away menu bar icons you rarely use, like Ice or Bartender: icons left of the ‹ divider are hidden, with an optional always-hidden section (Option to show). Show them from the Knot menu, a hotkey or the launcher; they hide again when you click elsewhere or after a delay. If you used Ice, your layout carries over. Off by default; see [below](#menu-bar-icons). |

The interface is available in English and Simplified Chinese and follows the system language. You can change it in Settings → General → Language.

## Default hotkeys

All of them can be changed in Settings → Hotkeys. Knot warns you when another app (Spotlight, Raycast, Alfred, Xnip…) already uses one.

| Action | Hotkey |
|---|---|
| Launcher | ⌥Space |
| Screenshot | ⌃⌘A |
| Record screen | ⌃⌘R |
| Pick color | Not set |
| Translate selection | ⌥D |
| Translate screenshot | ⌥S |
| Translate input | ⌥A |
| Clipboard history | ⌥V |
| Pin clipboard to screen | ⌃⌘V |
| Hide / show all pins | ⌃⌘H |
| Show / hide menu bar icons | Not set |

Hotkeys registered with `knot.hotkey` in your script aren't listed here; see [Scripting](#scripting).

While taking a screenshot: drag to select, click to pick a window, ↩ or double-click to copy, ⌘S to save, ⌘P to pin, ⌘Z / ⇧⌘Z to undo or redo, esc to cancel. Before you select an area: C copies the color in the magnifier, ⇧ switches the color format, and arrow keys move one pixel.

## Permissions

| Permission | Used for |
|---|---|
| Screen & System Audio Recording | Screenshots, color picker, screenshot translation, recording, scrolling capture |
| Accessibility | Caps Lock as Hyper key, placing windows from scripts, reading selected text, pasting from clipboard history, auto-scroll in scrolling capture |
| Calendar | The Calendar widget (only when you add it) |
| Camera | Scanning two-factor QR codes, and the webcam bubble in recordings (only when you use them) |
| Microphone | Recording your voice (only when you turn it on) |

## Two-factor codes

Knot generates Google Authenticator-style 6-digit codes locally.

**Adding accounts** (Settings → Two-Factor → Add Account):
- **Scan with Camera**: point it at Google Authenticator's *Transfer accounts → Export accounts* QR code to move many accounts at once (several codes are scanned one after another).
- **Scan QR Code on Screen**: for the QR code a website shows when you turn on two-factor.
- **Import from Image**, **Import from Clipboard** (an `otpauth://` link or a QR image), or **Enter Secret Key** by hand.

**Using codes in the launcher**:
- `2fa` lists every code; `2fa github` (keyword, space, name) filters by issuer or account. ↩ copies the current code.
- Other keywords work too: `otp`, `totp`, `mfa`, `验证码`, `两步验证`, `动态码`, `yzm`, `lbyz`.
- A plain search such as `slack` never shows codes. If an account matches, a hint row says "Slack has a two-factor code"; ↩ on it switches to `2fa slack`.
- Searching `authenticator` or `two factor` finds the **Two-Factor Codes** command, which does the same.

Secret keys stay in this Mac's Keychain; only issuer and account names are in the settings file.

## Menu bar icons

When the menu bar has too many icons, or the notch hides some of them, Knot can tuck away the ones you rarely use, the same way Ice or Bartender does. It is off by default: turn on **Hide rarely used menu bar icons** in Settings → Menu Bar.

**Choosing which icons to hide**:
1. Choose **Show Hidden Icons** at the top of the Knot menu. A ‹ divider appears to the left of the Knot icon.
2. Hold ⌘ and drag menu bar icons: icons left of ‹ get hidden, icons to its right stay visible. macOS remembers the positions across restarts. The Knot icon has to stay right of ‹; if they get swapped, Knot moves ‹ back to its left before hiding (and at the next launch), so it never hides itself.
3. For a deeper level, turn on **Always-hidden section**. A smaller ‹ appears; icons left of it only show up when you hold ⌥ while showing.

**Showing and hiding**:
- Show: **Show Hidden Icons** in the Knot menu (hold ⌥ for **Show All Hidden Icons**, which includes the always-hidden section), a hotkey (Settings → Hotkeys, unassigned by default), or search the launcher for `menu bar`, `hide icons` or `ice`.
- Hide: click ‹, or press the hotkey again.
- Auto-rehide, three choices: when you click outside the menu bar (default), after the pointer has been away from the menu bar for a while, or never.

**Coming from Ice**: the first time you turn it on, if Ice was used on this Mac, Knot reuses Ice's layout (icons Ice hid stay hidden, and the Knot icon takes the Ice icon's place) and its auto-rehide settings. Running both at once makes them fight over the menu bar, so quit Ice first.

It works like Ice: hiding stretches the ‹ divider so wide that the icons to its left are pushed off screen. It only uses public APIs and needs no extra permissions.

## Scripting

Same idea as Hammerspoon's `init.lua`: Knot runs `~/.config/knot/init.js` at launch, and hotkeys registered there with `knot.hotkey` call your function when pressed. Saving the file reloads it. It runs in the JavaScript engine built into macOS and can only use the calls below, with no file or network access. Without the file nothing happens.

Settings → Script has a **New Script** button that writes a template with notes, and shows the line number when the script has an error.

```js
// Hyper = Caps Lock (turn on "Use Caps Lock as a Hyper key" in Settings → Script, or map it to ⌘⌥⌃⇧ with Karabiner)
const hyper = "hyper"

knot.hotkey(hyper, "L", () => knot.openApp("Telegram", { at: "topRight", width: 0.5, height: 0.5 }))
knot.hotkey(hyper, "K", () => knot.openApp("com.tinyspeck.slackmacgap", { at: "top", width: 1, height: 0.8 }))
knot.hotkey(["ctrl", "alt"], "left", () => knot.moveWindow({ at: "left" }))
```

| Call | What it does |
|---|---|
| `knot.hotkey(modifiers, key, function)` | Registers a global hotkey. Modifiers are `"cmd"` `"alt"` `"ctrl"` `"shift"`, as an array or `"cmd+alt"`; `"hyper"` means all four. Keys are `"L"`, `"1"`, `"space"`, `"return"`, `"left"`, `"f5"` and so on. At least one of ⌘ ⌥ ⌃ is required (except F keys), and combos Knot already uses are not registered. |
| `knot.openApp(app, { at, width, height })` | Opens or switches to an app (by name or bundle ID) and places its window once it appears; without the second argument it only opens the app. |
| `knot.moveWindow({ at, width, height })` | Places the frontmost window. |
| `knot.alert("text")` | Shows a short message on screen. |
| `knot.log("text")` | Writes to Knot's log. |
| `knot.onModifier(key, fn)` | Calls you back when a modifier key is pressed and released on its own. Name the side: `"rightCmd"` `"rightOption"` `"rightCtrl"` `"rightShift"` `"leftCmd"` and so on, plus `"fn"` (the 🌐 key), which has no sides. The function gets `{ key, held, alone }`: `held` is how many seconds it was held, `alone` means no other key or mouse click happened meanwhile. Needs Accessibility access. |
| `knot.onClipboardChange(fn)` | Calls you back when the clipboard changes. The function gets `{ app }`, the bundle ID of the frontmost app at that moment. The clipboard contents are not passed to the script. |
| `knot.paste()` | Presses ⌘V to paste the clipboard into the current field. Needs Accessibility access. |
| `knot.keystroke(modifiers, key)` | Presses a key combination once, such as `knot.keystroke("cmd+shift", "t")`. Modifiers are written as in `knot.hotkey` and can be left out: a single key is just `knot.keystroke("return")`. Needs Accessibility access. |
| `knot.frontApp()` | Returns the bundle ID of the frontmost app. |

`at` is one of `topLeft`, `topRight`, `top` (top center), `center`, `left`, `right` (against the edge, vertically centered). `width` / `height` are shares of the main display's usable area (0.1–1); `left` / `right` default to full height and everything else to 50%. Windows always go to the main display (the one with the menu bar). Placing windows needs Accessibility permission. If the window is on another desktop, Knot switches to that desktop and places it there rather than bringing it over.

**Voice input in a terminal**: quick write in the Claude desktop app (hold Right ⌘ by default, or fn, and talk) doesn't type into terminals; it only puts the text on the clipboard. This makes Knot paste it for you: after Right ⌘ is held on its own for more than 0.3 seconds and released, if the clipboard changes within 8 seconds while a terminal is frontmost, Knot pastes once. It only fills the field and never presses Return.

```js
const terminals = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty"]
let armedUntil = 0
knot.onModifier("rightCmd", e => { if (e.alone && e.held > 0.3) armedUntil = Date.now() + 8000 })
knot.onClipboardChange(c => {
  if (Date.now() > armedUntil) return
  armedUntil = 0
  if (terminals.includes(c.app)) knot.paste()
})
```

A complete version, with setup steps, the key options and bundle IDs for common terminals, is in [`examples/scripts/claude-quick-write-terminal.js`](examples/scripts/claude-quick-write-terminal.js): copy it into `init.js` and set `KEY`.

**Hyper key**: Settings → Script has a "Use Caps Lock as a Hyper key" switch (off by default). With it on, holding Caps Lock while pressing another key acts like holding ⌘⌥⌃⇧, and Caps Lock alone no longer toggles capitals. It uses the built-in `hidutil` to turn Caps Lock into F18, then adds the four modifiers to other keys while F18 is held: no driver, but it needs Accessibility permission. Knot restores Caps Lock when it quits. Don't use it together with a Karabiner rule for Caps Lock.

**What `knot.*` is**: these functions come from Knot, not from JavaScript, and only exist while Knot runs `init.js` (in a browser or Node you'd get `knot is not defined`). Before running the script Knot puts a `knot` object into it, backed by Knot's Swift code: `knot.hotkey` registers through the system's global hotkey API (the same one Knot's screenshot and launcher hotkeys use, no Accessibility permission needed) and calls your function when pressed; `knot.openApp` / `knot.moveWindow` move windows through the Accessibility API; `knot.onModifier` watches keys with Accessibility permission (read only, every event passes through unchanged), and `knot.paste` / `knot.keystroke` press keys.

**Coming from Hammerspoon**: same idea, in JavaScript instead of Lua, with far fewer calls.

| Hammerspoon | Knot |
|---|---|
| `~/.hammerspoon/init.lua` | `~/.config/knot/init.js` |
| `hs.hotkey.bind({"cmd","alt","ctrl","shift"}, "L", fn)` | `knot.hotkey("hyper", "L", fn)` |
| `hs.application.launchOrFocusByBundleID(id)` | `knot.openApp(id)` |
| Your own function: open the app + `win:setFrame(...)` | `knot.openApp(id, { at: "topRight", width: 0.5, height: 0.5 })` |
| `hs.window.focusedWindow():setFrame(...)` | `knot.moveWindow({ at: "left" })` |
| `hs.alert.show("…")` | `knot.alert("…")` |
| `hs.eventtap` watching a lone modifier | `knot.onModifier("rightCmd", fn)` |
| Polling `hs.pasteboard.changeCount()` | `knot.onClipboardChange(fn)` |
| `hs.eventtap.keyStroke({"cmd"}, "v")` | `knot.keystroke("cmd", "v")` (or `knot.paste()`) |
| `hs.application.frontmostApplication():bundleID()` | `knot.frontApp()` |
| `print("…")` | `knot.log("…")` (see `~/Library/Logs/Knot/knot.log`) |
| `hs.pathwatcher` + `hs.reload` | Nothing to write: saving reloads it |

Everything else Hammerspoon can do (running commands, network requests, managing desktops, watching Wi‑Fi and so on) is not available in Knot scripts.

## Command line and AI

Click Install in Settings → General → Command line tool to get a `knot` command in Terminal (it goes into `/opt/homebrew/bin` or `/usr/local/bin`, asking for an admin password if needed). Results are saved next to the originals and never overwrite them; add `--json` for output that scripts and AI tools can read.

```sh
knot compress recording.mov               # compress a video (hardware HEVC); screen recordings usually shrink ~80%
knot compress *.png --max 1920            # compress and shrink images, keeping their format
knot convert IMG_2041.HEIC --to jpg       # convert: jpg / png / heic / mp4 / gif
knot gif demo.mov --fps 12 --size 960     # make a GIF
knot ocr screenshot.png                   # print the text in an image
knot qr https://example.com               # make a QR code as qr.png (pbpaste | knot qr works too)
knot scan image.png                       # read the QR codes in an image; with no image, select one on screen
knot ocr                                  # with no image: read the text in the image on the clipboard
knot info recording.mov                   # size, duration, frame rate, codec and file size of images and videos
knot notify "Task finished" --title "Claude Code"   # post a system notification
knot capture                              # ask the running Knot to take a screenshot (also record, color, captions, launcher)
knot help                                 # every command and option
```

**AI skill**: click Install for Claude Code in Settings (or run `knot skill install`) to put [`skill/SKILL.md`](skill/SKILL.md) in `~/.claude/skills/knot`. Then just tell Claude Code “compress this recording” or “read the text in this image” or “turn this link into a QR code”. Other AI tools can use the same file.

Screenshots, recordings and more can also be triggered by URL: `open "knot://capture"` (also `record`, `pick-color`, `capture-translate`, `translate`, `launcher`, `captions`, `scan-qr`, `convert?file=<path>`). Two-factor codes and clipboard history are never exposed.

## Reporting problems

Use **Report a Problem…** in the menu bar. Knot creates a zip on your Desktop with your description, system info, its own log (`~/Library/Logs/Knot/knot.log`) and the latest crash reports, and copies the file so you can paste it into a chat. Your username in paths is replaced with `~`, and the log never contains clipboard contents or text you typed. If Knot crashed, it asks on the next launch whether to create this file.

## Widget plugins

Every executable script in `~/.config/knot/widgets/` becomes a widget card. Use any language: the script prints JSON. The refresh interval comes from the file name (`btc.10m.py` runs every 10 minutes). The format is documented in the README inside that folder, and Settings → Widgets has a button that opens it.

Examples are in [`examples/widgets/`](examples/widgets):

- `10-hello.1m.sh`: the smallest possible plugin
- `20-time-progress.1h.py`: progress bars for the day, week, month and year
- `30-btc.10m.py`: BTC price with a 14-day chart, several pages and a detail view

Plugins run with your user permissions, the same as running them in Terminal. Only add scripts you trust.

## Building from source

You need Xcode 26 and XcodeGen (`brew install xcodegen`). The Xcode project is generated from `project.yml` and isn't checked in.

```bash
scripts/build.sh build    # generate the project and build Debug
scripts/build.sh test     # run all tests
scripts/run.sh            # relaunch the Debug app
scripts/package-dmg.sh    # Release build (Apple silicon) → dist/Knot-<version>.dmg
scripts/make-demo.sh      # re-render docs/media/demo.mp4 and demo.gif
scripts/release.sh 0.3.0          # bump version, test, tag, build the DMG, publish a GitHub Release
```

Release notes come from the **Unreleased** section of [CHANGELOG.md](CHANGELOG.md): add a line there ("中文 · English") whenever you finish a user-visible change. `release.sh` refuses to run if that section is empty, renames it to the new version, and uses it for the GitHub Release and the in-app What's New window.

`project.yml` pins a signing certificate fingerprint and team ID. Replace them with your own to build.

Translations live in `Knot/Localizable.xcstrings` (source language: Simplified Chinese). After adding strings, run `scripts/build.sh` and then `python3 scripts/sync-strings.py [extra.json]`; `LocalizationCoverageTests` fails if any string is missing English. Plural forms (e.g. "1 Account / 3 Accounts") are set by hand as variations in the catalog, and the script keeps them.

Data locations: settings in `~/Library/Preferences/com.jack.knot.plist`; clipboard history and widget cache in `~/Library/Application Support/Knot/`; log in `~/Library/Logs/Knot/`; your script in `~/.config/knot/init.js` and widget plugins in `~/.config/knot/widgets/`; API keys and two-factor secrets in the Keychain (service `com.jack.knot`).

## License

Knot is free software under the [GNU General Public License v3.0](LICENSE). You may use, modify and redistribute it; distributed modified versions must also be released under GPL-3.0 with source code.

Menu bar icon hiding is based on [Ice](https://github.com/jordanbaird/Ice) by Jordan Baird (GPL-3.0).
