#!/bin/bash
# 生成 README 的介绍视频：离屏渲染 Knot 的真实界面（示例数据）→ scripts/demo/render.swift 做成动画
# → ffmpeg 编码成 docs/media/demo.mp4 和 demo.gif
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/knot-demo"
WORK="$OUT/video"
FFMPEG="$(command -v ffmpeg || echo "$HOME/.local/bin/ffmpeg")"
xcodegen generate --quiet
TEST_RUNNER_KNOT_DEMO=1 TEST_RUNNER_KNOT_DEMO_OUT="$OUT" xcodebuild -project Knot.xcodeproj -scheme Knot -derivedDataPath build test \
  -testLanguage zh-Hans '-only-testing:KnotTests/DemoVideoTests/renderDemo()' > build/demo.log 2>&1 || { tail -20 build/demo.log; exit 1; }
rm -rf "$WORK" && mkdir -p "$WORK/frames" "$WORK/cache" docs/media
cp "$OUT"/f*.png "$WORK/frames/"
cp docs/brand/knot-1024.png "$WORK/"
swiftc -module-cache-path "$WORK/cache" -O scripts/demo/render.swift -o "$WORK/render"
(cd "$WORK" && ./render) | "$FFMPEG" -v error -y -f rawvideo -pix_fmt rgba -s 1920x1080 -r 30 -i - -an \
  -c:v libx264 -preset slow -crf 24 -pix_fmt yuv420p -movflags +faststart "$WORK/demo.mp4"
cp "$WORK/demo.mp4" docs/media/demo.mp4
"$FFMPEG" -v error -y -i "$WORK/demo.mp4" -vf "fps=8,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" \
  docs/media/demo.gif
ls -lh docs/media/demo.mp4 docs/media/demo.gif
