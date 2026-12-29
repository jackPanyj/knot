---
name: knot
description: Use the `knot` command (from the Knot macOS menu bar app) to compress or convert images and videos, turn videos into GIFs, inspect an image or video (size, duration, codec), read text out of images or the image on the clipboard (OCR), make a QR code image or read QR codes / barcodes, post a macOS notification, or start a screenshot / screen recording / color picker / QR scan on the user's Mac. Use it when the user asks to shrink, compress, resize or convert a photo, screenshot, screen recording or video (HEIC/PNG/JPG/MOV/MP4/GIF), make a GIF, check a media file's resolution or length, extract text from an image or "the screenshot I just copied", turn a link or text into a QR code, decode a QR code / barcode, or be notified when a task finishes, and `knot` is installed.
---

# Knot command line

[Knot](https://github.com/jackPanyj/knot) is a native macOS menu bar app. Its `knot` command does the work offline with built-in macOS frameworks (hardware video encoding, ImageIO, Vision), so no ffmpeg or upload is needed.

Check it is available first: `knot --version`. If it is missing, tell the user to install it in Knot → Settings → General → Command line tool (requires Knot from https://github.com/jackPanyj/knot/releases).

## Commands

Results are written **next to the original file** (`name.jpg`, `name 2.mp4`, …) and never overwrite the original. Add `--json` to get machine-readable output; prefer it so you can read the output path and sizes.

```sh
knot compress <files…> [--size 1080|720] [--quality 1-100] [--max <px>] [--force] [--json]
knot convert <files…> --to jpg|png|heic|mp4|gif [--quality 1-100] [--max <px>] [--fps N] [--size <px>] [--json]
knot gif <videos…> [--fps 10] [--size 720] [--json]
knot ocr [<images…>] [--json]
knot info <files…> [--json]
knot qr <text> [-o <path>] [--size <px>] [--json]
knot scan <images…> | --clipboard [--json]
knot notify <message> [--title <title>]
knot capture | record | color | captions | launcher | scan
knot capture --full [-o <path>] [--json]
knot record --full --duration <seconds> [-o <path>] [--json]
```

- `knot compress`
  - **Videos:** re-encodes to HEVC MP4 with the hardware encoder. Screen recordings usually shrink by about 80% with no visible loss.
    - `--size 1080` or `--size 720` also downscales.
    - `--quality` defaults to 50.
  - **Images:** keeps the same format; `--quality` defaults to 80 and `--max` limits the longest edge. PNG is lossless, so without `--max` it usually can't get smaller and is reported as `skipped`; to really shrink a PNG, add `--max` or use `knot convert --to jpg` / `--to heic`.
  - If the result is not at least 5% smaller, it is deleted and reported as `skipped` (exit code 0). `--force` keeps it anyway.
- `knot convert --to …`: images to jpg / png / heic; videos to mp4 (container change only, no re-encode) or gif.
- `knot gif`: `--fps` 1–50 (default 10), `--size` is the longest edge in pixels (default 720). GIFs get large quickly, so keep clips short.
- `knot ocr`: prints the recognized text (Chinese, English, Japanese, Korean). With several files each block starts with `==> path <==`. **With no file it reads the image on the clipboard** — use this when the user says they just took or copied a screenshot. If the clipboard holds no image it fails with exit code 1.
- `knot info <files…>`: images → `width`, `height`, `format`, `bytes` (and `frames` for animated images); videos → `width`, `height`, `duration` (seconds), `fps`, `codec` (`h264`, `hevc`, `prores`, …), `audio` (true/false), `bytes`. Check this before deciding how to compress or convert.
- `knot qr <text>`: writes a black-and-white QR code PNG. Several arguments are joined with spaces; with no text it reads standard input (`pbpaste | knot qr`). Saved as `qr.png` in the current folder (`qr 2.png` … if taken) unless `-o` gives a file or folder. `--size` is the minimum edge in pixels (default 512). Prints the output path. Text longer than a QR code can hold (about 2,000 bytes) fails with exit code 1.
- `knot scan <images…>`: prints the content of every QR code / barcode found, one per line; prints a notice (exit code 0) when there is none. With several files each block starts with `==> path <==`. `knot scan --clipboard` reads the image on the clipboard instead.
- `knot notify <message> [--title <title>]`: shows a macOS notification with a sound through the running Knot app (title defaults to "Knot"). Use it at the end of a long task the user is waiting on, or from a Claude Code hook. If notifications are not allowed, Knot shows a small on-screen message instead.
- `-o <path>` (only with a single input file): put the result at that file path (an existing file there is replaced), or inside that folder under the original name (numbered if the name is taken).
- `capture`, `record`, `color`, `captions`, `launcher` and `scan` (without files) ask the running Knot app to start a screenshot, a screen recording, the color picker, live bilingual captions, open its launcher, or scan a QR code on screen. The user finishes these interactively.
  - `color` puts the picked value on the clipboard, not on stdout: the command returns right away, before the user has clicked. Read it with `pbpaste` after the user says they picked one. If they picked several (⌥-click), there is one value per line.
  - `capture`, `record`, `color` and `scan` freeze the screen until the user finishes or presses Esc. Running them again does not cancel.
  - `captions` and `launcher` toggle: run them again to close.
- `knot capture --full` and `knot record --full --duration <1-3600>` need nobody at the screen: they capture or record the whole main screen (the one with the menu bar) and print the output path. Use these over SSH, in scripts, or when you need to look at the screen yourself.
  - The result goes to `-o` (a file, replaced if it exists, or a folder), or the current folder. Recordings have no sound; the command returns when the recording is done.
  - Off by default. If it fails saying it isn't allowed, ask the user to turn on "Let the command line capture and record the screen" in Knot → Settings → General; don't change that setting yourself.
  - The screen must be awake and unlocked. If it is only off, wake it first: `caffeinate -u -t 5 &`, then wait 2 seconds. If it is locked, ask the user to unlock it.
  - The image shows everything on screen, so only take one when the task needs it, and delete it when done.

## JSON output

`--json` prints one array, one object per input:

```json
[{"input": "/path/a.mov", "output": "/path/a.mp4", "status": "done", "before": 5697647, "after": 1061557}]
```

`status` is `done`, `skipped` (already small, no file written) or `failed` (see `message`). For `ocr`, each object has `text`; for `scan`, each object has `codes` (an empty array when none was found). Results read from the clipboard have `"input": "clipboard"`. `info` objects carry the fields listed above plus `kind` (`image`, `video` or `other`).

`knot qr --json` prints a single object instead: `{"output": "/path/qr.png", "text": "…", "size": 512}`.

Exit codes: `0` success (skipped counts as success), `1` some files failed, `2` usage error.

`knot capture --full --json` and `knot record --full --json` print a single object: `{"status": "done", "output": "/path/screen.png"}`, or `{"status": "failed", "message": "…"}` with exit code 1.

## Examples

```sh
knot compress ~/Desktop/录屏.mov --json                 # shrink a screen recording
knot compress *.png --max 1920 --quality 75             # shrink screenshots for a web page
knot convert IMG_2041.HEIC --to jpg                      # iPhone photo to JPG
knot gif demo.mov --fps 12 --size 960 -o docs/demo.gif   # GIF for a README
knot ocr screenshot.png                                  # text from an image
knot qr "https://example.com/signup" -o ~/Desktop/signup.png   # QR code for a link
pbpaste | knot qr                                        # QR code for whatever is copied
knot scan ~/Downloads/poster.jpg --json                  # read the QR code in an image
knot ocr                                                 # text in the screenshot the user just copied
knot info ~/Desktop/录屏.mov --json                       # resolution, duration and codec before compressing
knot notify "Done: 12 files converted" --title "Claude Code"   # tell the user a long task finished
```

Notes: Knot never reads 2FA codes or clipboard history from the command line. EXIF metadata (including location) is not kept when images are converted.
