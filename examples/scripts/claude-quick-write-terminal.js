// 让 Claude 桌面版的 quick write（语音输入）在终端里也能直接打字
// Make Claude's quick write (desktop voice dictation) type into terminals too
//
// 为什么需要：quick write 按住一个键说话、松开后把文字打到光标处，但它故意不往终端里打字，
// 只把文字放进剪贴板。这段脚本在你松开那个键之后，发现剪贴板变了、最前面是终端，就替你按一次 ⌘V。
// 只贴进输入框，不按回车，不会替你执行命令。
//
// Why: quick write types where your cursor is when you release its key, but it deliberately skips
// terminals and only puts the text on the clipboard. After you release the key, if the clipboard
// changes while a terminal is frontmost, this presses ⌘V once. It never presses Return.
//
// 用法 / Setup
//   1. Claude 桌面版：设置 → Desktop app → Quick write，打开 Dictate anywhere，记下 Key 选的是哪个键。
//   2. 把下面这段复制到 ~/.config/knot/init.js（没有就在 Knot 设置 → 脚本 里点「新建脚本」），保存即生效。
//   3. KEY 改成和 Claude 里一样的键；Knot 需要辅助功能权限（系统设置 → 隐私与安全性 → 辅助功能，macOS 27.3 起叫「系统与App保护覆盖」）。
//   1. In the Claude desktop app: Settings → Desktop app → Quick write, turn on Dictate anywhere and note the Key.
//   2. Copy this into ~/.config/knot/init.js (or click New Script in Knot Settings → Script). Saving reloads it.
//   3. Set KEY to the same key as in Claude. Knot needs Accessibility access.

// Claude 里的 Key：Right Command → "rightCmd"，Fn (Globe) → "fn"，Right Control → "rightCtrl"，Right Shift → "rightShift"
const KEY = "rightCmd"

// 要帮忙粘贴的终端（bundle ID）。没列到的终端，用 osascript -e 'id of app "名字"' 查到后加进来
// Terminals to paste into, by bundle ID. Find others with: osascript -e 'id of app "Name"'
const TERMINALS = [
  "com.apple.Terminal",        // 终端 / Terminal
  "com.googlecode.iterm2",     // iTerm2
  "com.mitchellh.ghostty",     // Ghostty
  "com.cmuxterm.app",          // cmux
  "dev.warp.Warp-Stable",      // Warp
  "net.kovidgoyal.kitty",      // kitty
  "com.github.wez.wezterm",    // WezTerm
  "org.alacritty",             // Alacritty
]

// 单独按住超过 0.3 秒才算说话（随手碰一下不算）；松开后 8 秒内等 Claude 把文字放进剪贴板
// A press counts as dictation only if the key was held alone for over 0.3 s; then wait up to 8 s for the text
let armedUntil = 0
knot.onModifier(KEY, e => {
  if (e.alone && e.held > 0.3) armedUntil = Date.now() + 8000
})
knot.onClipboardChange(c => {
  if (Date.now() > armedUntil) return
  armedUntil = 0                                  // 每次说话只贴一次 / paste once per dictation
  if (TERMINALS.includes(c.app)) knot.paste()
})
