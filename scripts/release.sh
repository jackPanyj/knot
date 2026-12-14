#!/bin/bash
# 发一个新版本：改版本号 → 跑测试 → 提交、打 tag → 打 DMG → 推到 GitHub → 创建 Release 并上传 DMG。
# 用法：scripts/release.sh 0.2.0 "这一版的更新说明（可以多行，留空就用 GitHub 自动生成）"
# 装了 Knot 的人会在一天内收到更新提示（设置里关了自动检查的除外）。
set -euo pipefail
cd "$(dirname "$0")/.."
NEW="${1:?用法：scripts/release.sh <版本号> [更新说明]}"
NOTES="${2:-}"
[[ "${NEW}" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "版本号要像 0.2.0"; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "有没提交的改动，先提交"; exit 1; }
[ "$(git branch --show-current)" = main ] || { echo "要在 main 上发版"; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "gh 没登录"; exit 1; }
OLD=$(grep -E '^\s+MARKETING_VERSION:' project.yml | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
BUILD=$(grep -E '^\s+CURRENT_PROJECT_VERSION:' project.yml | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
python3 - "${OLD}" "${NEW}" <<'PY'
import sys
def p(v): return [int(x) for x in v.split('.')] + [0] * (3 - len(v.split('.')))
old, new = sys.argv[1], sys.argv[2]
if p(new) <= p(old): sys.exit(f"新版本 {new} 要比现在的 {old} 大")
PY
git rev-parse "v${NEW}" >/dev/null 2>&1 && { echo "tag v${NEW} 已存在"; exit 1; }

sed -i '' -E "s/(MARKETING_VERSION: )\"${OLD}\"/\1\"${NEW}\"/; s/(CURRENT_PROJECT_VERSION: )\"${BUILD}\"/\1\"$((BUILD + 1))\"/" project.yml
echo "▸ 版本 ${OLD} → ${NEW}（build $((BUILD + 1))），跑测试…"
scripts/build.sh test > /dev/null 2>&1 || { git checkout project.yml; echo "测试没过，已撤回版本号，看 build/last-test.log"; exit 1; }
git commit -q -am "chore: release v${NEW}"
git tag "v${NEW}"
echo "▸ 打 DMG…"
scripts/package-dmg.sh
DMG="dist/Knot-${NEW}.dmg"
echo "▸ 推到 GitHub…"
git push -q origin main "v${NEW}"
if [ -n "${NOTES}" ]; then
  gh release create "v${NEW}" "${DMG}" --title "Knot ${NEW}" --notes "${NOTES}"
else
  gh release create "v${NEW}" "${DMG}" --title "Knot ${NEW}" --generate-notes
fi
echo "✓ 已发布 v${NEW}"
