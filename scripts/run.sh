#!/bin/bash
# 结束旧进程，启动刚编译好的 App
set -euo pipefail
cd "$(dirname "$0")/.."
pkill -x "Knot" 2>/dev/null || true
sleep 0.5
open "build/Build/Products/Debug/Knot.app"
