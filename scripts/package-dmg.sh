#!/bin/bash
# 打包成 DMG（不上 App Store）：Release 编译（只有 Apple 芯片，见 project.yml 的 ARCHS）→ 拖拽安装的 DMG，放在 dist/。
# 用法：scripts/package-dmg.sh
# 签名用 project.yml 里的证书。现在是 Apple Development，别的 Mac 第一次打开会被系统拦一次，
# 换成 Developer ID Application 证书并公证后就不会了（见 README「分发」）。
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(grep -E '^\s+MARKETING_VERSION:' project.yml | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
OUT=dist
DD=build/release
mkdir -p "$OUT"
xcodegen generate --quiet
xcodebuild -project Knot.xcodeproj -scheme Knot -configuration Release -derivedDataPath "$DD" \
  ONLY_ACTIVE_ARCH=NO build > "$OUT/build.log" 2>&1 || { tail -30 "$OUT/build.log"; exit 1; }
APP="$DD/Build/Products/Release/Knot.app"
codesign --verify --deep --strict "$APP"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Knot.app"
ln -s /Applications "$STAGE/Applications"
# 没有 Developer ID 公证，第一次打开会被系统拦下：放一份打开说明
cat > "$STAGE/打开说明 How to open.txt" <<'TXT'
1. 把 Knot 拖进「应用程序」（Applications）。
2. 第一次打开时系统会提示「无法验证开发者」，点「完成」。
   然后打开 系统设置 → 隐私与安全性，拉到最下面，点 Knot 旁边的「仍要打开」，输入密码。
   （或者在终端运行：xattr -dr com.apple.quarantine /Applications/Knot.app）
3. Knot 在菜单栏右上角。按 ⌥Space 打开启动器，⌃⌘A 截图，⌃⌘R 录屏，⌥A 翻译。
   截图、录屏第一次用时，按提示在「屏幕与系统录音」里允许 Knot，然后退出 Knot 再打开。
需要 Apple 芯片（M1 或更新）的 Mac，macOS 14（Sonoma）或更新版本。Intel Mac 请用 0.6.0。

1. Drag Knot into Applications.
2. The first launch is blocked ("can't verify the developer"). Click Done,
   then open System Settings → Privacy & Security, scroll down and click "Open Anyway" next to Knot.
   (Or run in Terminal: xattr -dr com.apple.quarantine /Applications/Knot.app)
3. Knot lives in the menu bar. ⌥Space opens the launcher, ⌃⌘A takes a screenshot,
   ⌃⌘R records the screen, ⌥A translates. Allow Knot under "Screen & System Audio Recording"
   when asked, then quit and reopen Knot.
Requires a Mac with Apple silicon (M1 or later) and macOS 14 (Sonoma) or later. On an Intel Mac, use 0.6.0.
TXT
DMG="$OUT/Knot-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Knot $VERSION" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$DMG" > /dev/null
echo "$DMG  $(du -h "$DMG" | cut -f1)"
