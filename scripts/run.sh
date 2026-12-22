#!/bin/bash
# 重新编译 Debug 版，结束旧进程，启动新的
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh build
pkill -x "Knot" 2>/dev/null || true
sleep 0.5
open "build/Build/Products/Debug/Knot.app"
