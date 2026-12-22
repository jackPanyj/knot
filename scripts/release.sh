#!/bin/bash
# 发一个新版本：改版本号、把 CHANGELOG.md 的「未发布」改成这个版本 → 跑测试 → 打 DMG → 提交、打 tag → 推到 GitHub → 创建 Release 并上传 DMG。
# 测试或打包没过会撤回改动，什么都没提交；推送会自动重试，还是不行就打印剩下要跑的命令。
# 用法：scripts/release.sh 0.2.4
# 更新说明来自 CHANGELOG.md 的「未发布」（平时做完一个改动就往里加一行）；那里是空的就不让发。
# 装了 Knot 的人会在一天内收到更新提示（设置里关了自动检查的除外）。
set -euo pipefail
cd "$(dirname "$0")/.."
NEW="${1:?用法：scripts/release.sh <版本号>}"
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
NOTES="$(python3 scripts/changelog.py notes)"

sed -i '' -E "s/(MARKETING_VERSION: )\"${OLD}\"/\1\"${NEW}\"/; s/(CURRENT_PROJECT_VERSION: )\"${BUILD}\"/\1\"$((BUILD + 1))\"/" project.yml
python3 scripts/changelog.py release "${NEW}" "$(date +%Y-%m-%d)"
echo "▸ 版本 ${OLD} → ${NEW}（build $((BUILD + 1))），跑测试…"
scripts/build.sh test > /dev/null 2>&1 || { git checkout project.yml CHANGELOG.md; echo "测试没过，已撤回版本号和 CHANGELOG，看 build/last-test.log"; exit 1; }
echo "▸ 打 DMG…"
DMG="dist/Knot-${NEW}.dmg"
scripts/package-dmg.sh && [ -f "${DMG}" ] || { git checkout project.yml CHANGELOG.md; echo "打包没成功，已撤回版本号和 CHANGELOG，看 dist/build.log"; exit 1; }
NOTES_FILE="dist/notes-${NEW}.md"
printf '%s\n' "${NOTES}" > "${NOTES_FILE}"
git commit -q -am "chore: release v${NEW}"
git tag "v${NEW}"
echo "▸ 推到 GitHub…"
PUSH=(git push -q --atomic origin main "v${NEW}")
RELEASE=(gh release create "v${NEW}" "${DMG}" --title "Knot ${NEW}" --notes-file "${NOTES_FILE}")
# 网络偶尔会断（SSL_ERROR_SYSCALL），隔一会儿再试
retry() { local n; for n in 1 2 3 4; do "$@" && return 0; [ "$n" = 4 ] || { echo "  没成功，15 秒后再试（$n/3）"; sleep 15; }; done; return 1; }
quoted() { printf '%q ' "$@"; echo; }
retry "${PUSH[@]}" || { echo "✗ 推送没成功。提交和 tag 都在本地，网络好了依次运行："; quoted "${PUSH[@]}"; quoted "${RELEASE[@]}"; exit 1; }
retry "${RELEASE[@]}" || { echo "✗ 代码推上去了，Release 没建成。运行："; quoted "${RELEASE[@]}"; exit 1; }
echo "✓ 已发布 v${NEW}"
