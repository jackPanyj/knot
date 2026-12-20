---
name: knot
description: Use the `knot` command (from the Knot macOS menu bar app) to compress or convert images and videos, turn videos into GIFs, read text out of images (OCR), make a QR code image or read the QR codes / barcodes in an image, or start a screenshot / screen recording / QR scan on the user's Mac. Use it when the user asks to shrink, compress, resize or convert a photo, screenshot, screen recording or video (HEIC/PNG/JPG/MOV/MP4/GIF), make a GIF, extract text from an image, turn a link or text into a QR code, or decode a QR code / barcode, and `knot` is installed.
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
knot ocr <images…> [--json]
knot qr <text> [-o <path>] [--size <px>] [--json]
knot scan <images…> [--json]
knot capture | record | captions | launcher | scan
```

- `knot compress`
  - **Videos:** re-encodes to HEVC MP4 with the hardware encoder. Screen recordings usually shrink by about 80% with no visible loss.
    - `--size 1080` or `--size 720` also downscales.
    - `--quality` defaults to 50.
  - **Images:** keeps the same format; `--quality` defaults to 80 and `--max` limits the longest edge. PNG is lossless, so without `--max` it usually can't get smaller and is reported as `skipped`; to really shrink a PNG, add `--max` or use `knot convert --to jpg` / `--to heic`.
  - If the result is not at least 5% smaller, it is deleted and reported as `skipped` (exit code 0). `--force` keeps it anyway.
- `knot convert --to …`: images to jpg / png / heic; videos to mp4 (container change only, no re-encode) or gif.
- `knot gif`: `--fps` 1–50 (default 10), `--size` is the longest edge in pixels (default 720). GIFs get large quickly, so keep clips short.
- `knot ocr`: prints the recognized text (Chinese, English, Japanese, Korean). With several files each block starts with `==> path <==`.
- `knot qr <text>`: writes a black-and-white QR code PNG. Several arguments are joined with spaces; with no text it reads standard input (`pbpaste | knot qr`). Saved as `qr.png` in the current folder (`qr 2.png` … if taken) unless `-o` gives a file or folder. `--size` is the minimum edge in pixels (default 512). Prints the output path. Text longer than a QR code can hold (about 2,000 bytes) fails with exit code 1.
- `knot scan <images…>`: prints the content of every QR code / barcode found, one per line; prints a notice (exit code 0) when there is none. With several files each block starts with `==> path <==`.
- `-o <path>` (only with a single input file): put the result at that file path (an existing file there is replaced), or inside that folder under the original name (numbered if the name is taken).
- `capture`, `record`, `captions`, `launcher` and `scan` (without files) ask the running Knot app to start a screenshot, a screen recording, live bilingual captions, open its launcher, or scan a QR code on screen. The user finishes these interactively.
  - `capture`, `record` and `scan` freeze the screen until the user selects an area or presses Esc. Running them again does not cancel.
  - `captions` and `launcher` toggle: run them again to close.

## JSON output

`--json` prints one array, one object per input:

```json
[{"input": "/path/a.mov", "output": "/path/a.mp4", "status": "done", "before": 5697647, "after": 1061557}]
```

`status` is `done`, `skipped` (already small, no file written) or `failed` (see `message`). For `ocr`, each object has `text`; for `scan`, each object has `codes` (an empty array when none was found).

`knot qr --json` prints a single object instead: `{"output": "/path/qr.png", "text": "…", "size": 512}`.

Exit codes: `0` success (skipped counts as success), `1` some files failed, `2` usage error.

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
```

Notes: Knot never reads 2FA codes or clipboard history from the command line. EXIF metadata (including location) is not kept when images are converted.
