#!/bin/bash
# 生成 README 的介绍视频：离屏渲染 Knot 的真实界面（示例数据）→ ffmpeg 拼成 docs/media/demo.mp4 和 demo.gif
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/knot-demo"
FFMPEG="$(command -v ffmpeg || echo "$HOME/.local/bin/ffmpeg")"
xcodegen generate --quiet
TEST_RUNNER_KNOT_DEMO=1 TEST_RUNNER_KNOT_DEMO_OUT="$OUT" xcodebuild -project Knot.xcodeproj -scheme Knot -derivedDataPath build test \
  -testLanguage zh-Hans '-only-testing:KnotTests/DemoVideoTests/renderDemo()' > build/demo.log 2>&1 || { tail -20 build/demo.log; exit 1; }
mkdir -p docs/media
cd "$OUT"
"$FFMPEG" -v error -y -f concat -safe 0 -i frames.txt -vf "scale=1280:-2:flags=lanczos,fps=30,format=yuv420p" \
  -c:v libx264 -crf 22 -movflags +faststart "$OLDPWD/docs/media/demo.mp4"
"$FFMPEG" -v error -y -f concat -safe 0 -i frames.txt -vf "fps=10,scale=860:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160[p];[b][p]paletteuse=dither=sierra2_4a" \
  "$OLDPWD/docs/media/demo.gif"
cd "$OLDPWD"
ls -lh docs/media/demo.mp4 docs/media/demo.gif
