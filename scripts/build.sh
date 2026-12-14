#!/bin/bash
# 生成工程并编译 Debug 版。用法：scripts/build.sh [build|test]
set -euo pipefail
cd "$(dirname "$0")/.."
ACTION="${1:-build}"
mkdir -p build
xcodegen generate --quiet
xcodebuild -project Knot.xcodeproj -scheme Knot -configuration Debug \
  -derivedDataPath build "$ACTION" 2>&1 | tee build/last-$ACTION.log | grep -E '(error|warning: unre|\*\* (BUILD|TEST) |Test run|✘|passed|failed)' | tail -60
exit "${PIPESTATUS[0]}"
