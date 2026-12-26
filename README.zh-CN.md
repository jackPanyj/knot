# Knot

[English](README.md) · **简体中文**

[![Downloads](https://img.shields.io/github/downloads/jackPanyj/knot/total?label=downloads)](https://github.com/jackPanyj/knot/releases)

一个常驻菜单栏的原生 macOS 小工具，一个顶好几个：带小组件的启动器、截图、录屏、翻译、双语字幕、格式转换、剪贴板历史、两步验证码，再加上问 AI。用 Swift（AppKit + SwiftUI）写成，不依赖第三方库：装好约 9 MB，下载包约 3 MB。

![Knot 演示](docs/media/demo.gif)

[看 MP4 版演示](docs/media/demo.mp4)

## 下载

到 [Releases](https://github.com/jackPanyj/knot/releases/latest) 下载最新的 `Knot-x.y.z.dmg`，打开后把 Knot 拖进「应用程序」。

- 需要 **Apple 芯片（M1 或更新）的 Mac**，**macOS 14（Sonoma）** 或更新的系统。系统翻译要 macOS 26，更早的系统只能用 AI 翻译；录屏时录麦克风、显示鼠标点击要 macOS 15。
- 安装包还没经过苹果公证，第一次打开会被系统拦下：到 系统设置 → 隐私与安全性，在页面底部点「仍要打开」；或者在终端运行 `xattr -dr com.apple.quarantine /Applications/Knot.app`。
- Knot 每天去 GitHub Releases 检查一次新版本，有就提示下载。也可以在菜单栏点「检查更新…」，或者在 设置 → 通用 里关掉自动检查。更新后菜单栏图标会出现小红点，点开「更新内容…」能看这一版改了什么，完整历史见 [CHANGELOG.md](CHANGELOG.md)。

## 功能

| | |
|---|---|
| **启动器** | 搜 App（英文名、中文名、拼音全拼和首字母都行）、按文件名搜文件（Spotlight）、搜 Knot 的命令（显示快捷键）、算式（`12*3+4`）、货币换算（`100 usd to jpy`、`100美元换成港币`）、单位换算（`10 km to mi`、`30°C`、`5 斤`、`10 公里换成英里`，支持长度、重量、温度、面积、体积、速度、数据大小）、生成二维码（`qr 网址或文字`、`二维码 内容`，回车钉到屏幕，用手机扫）。输入 `/` 或 `~` 开头的路径直接打开：Tab 补全，⌘↩ 在 Finder 中显示，⌘C 复制路径。 |
| **结束进程** | 启动器里输入 `kill`，列出正在运行的应用和命令行程序，占内存多的在前；`kill 微信` 按名字找，`kill 3000` 找占用 3000 端口的进程，也认 PID；命令行程序还能按脚本名和目录找，比如 `kill vite`、`kill node my-project`。回车正常退出，应用照常提醒保存；⌘↩ 强制结束，要再按一次确认。同名的命令行程序合成一行，按 Tab 展开，看目录和端口单独结束其中一个。系统进程不会列出来，也不需要管理员密码。 |
| **小组件** | 启动器首页 4 列 × 2 排的格子：系统（CPU 走势、内存压力、磁盘、电池、网速、最占资源的 App）、日历（今天几号、农历、天气、下一个假期还有几天、调休上班日，大卡片带两周日历条和每天的天气，点开看 7 天的天气和日程；给了日历权限再显示日程；天气的城市留空就自动定位，只用约一公里精度的大概位置）、AI 额度（Claude Code、Codex 订阅的 5 小时和每周额度用了多少、今天的用量相当于 API 多少钱；额度用本机已有的登录向官方查，用量读本机记录，不上传）、番茄钟，以及自己写的脚本插件。每张卡可选小、中、大，也能单独钉到桌面。 |
| **问 AI** | 输入问题按 **Tab**，回答在启动器里流式显示，可以连续追问。支持 Claude 订阅（本机 Claude Code）、Anthropic、OpenAI、DeepSeek、OpenRouter、Ollama 和任意 OpenAI 兼容接口。 |
| **翻译** | 划词、截图、输入三种翻译方式，系统翻译（离线、免费）和本机的 AI（如 Claude 订阅）并排对照；单个词附带词典释义。系统翻译第一次用某对语言前要下载语言包，结果卡片和 设置 → 翻译 里都能一键下载。 |
| **双语字幕** | 开会、看视频时把电脑里播放的英文（或中文）实时转成中英双语字幕，浮在屏幕下方；点字幕条上的方向标签在英译中、中译英之间切换。正在说的那句原文像 YouTube 的 CC 一样实时出字，说完再给出译文；字幕条能拖动、调大小，可以往上翻看前面的内容。从 Knot 菜单里点「双语字幕」，或在启动器里搜「双语字幕」打开，再点一次关掉。识别和翻译都在本机离线完成，需要 macOS 26。 |
| **截图** | 框选区域或单击选窗口。标注（形状、箭头、文字、马赛克、荧光笔、序号）、识别文字（文字里的链接可以直接打开、复制）、翻译、长截图、渐变背景美化、钉在屏幕上。工具条上点「识别二维码」，或在启动器里搜「扫二维码」框选屏幕上的二维码，就能打开或复制里面的内容。 |
| **取色** | 在启动器里搜「取色」，放大镜跟着鼠标显示色值，点一下就复制，⇧ 换 HEX / RGB / HSL / OKLCH，方向键一次挪一个像素。按住 ⌥ 连续点可以取多个，松开后一起复制，每行一个。取完弹出小卡片，点一下换成别的格式。在启动器里直接输入颜色值（比如 `#FF3B30`），也会列出其他格式。截图还没选区域时按 C 也能复制颜色。剪贴板历史里的颜色值会显示色块。 |
| **录屏** | 录区域、窗口或整块屏幕，存成 MP4：倒计时、暂停 / 继续、重录、显示鼠标点击，可选录系统声音、麦克风和摄像头小窗。录完可以剪头尾、一键压缩、导出 GIF。 |
| **格式转换** | 图片转 JPG / PNG / HEIC、压缩、缩小尺寸；视频压缩（芯片硬件编码，录屏通常小八成，可选 1080p、720p）、转 MP4、转 GIF（可选帧率和尺寸）。在访达里右键文件 →「服务」→「用 Knot 转换格式」，或选中文件后在启动器里搜 `格式转换`、`压缩视频`、`heic`，也可以把文件拖进窗口。结果存在原文件旁边，不覆盖原文件。全部用系统自带能力，不需要 ffmpeg。 |
| **剪贴板** | 文字、富文本、图片、文件的历史记录，可搜索，也可按类型过滤（Tab 切换）；↩ 或 ⌘1～9 粘贴，双击或 ⌘E 改完文字再粘贴，可置顶，任意一条都能贴到屏幕。 |
| **两步验证码** | 在本机生成谷歌验证器那种 6 位验证码。用摄像头扫谷歌验证器的导出二维码就能把账号搬过来；启动器里输入 `2fa` 复制验证码。详见[下文](#两步验证码)。 |
| **贴到屏幕** | 像 Snipaste 的 F3，把剪贴板钉在屏幕上：图片原样贴、文字渲染成卡片、颜色值显示成色块。钉图可以旋转、翻转、鼠标穿透，也能一键全部隐藏。 |
| **脚本** | 像 Hammerspoon 那样写脚本（JavaScript）：给任意 App 设快捷键、打开时把窗口摆到主屏指定位置，或者摆放当前窗口。详见[下文](#脚本)。 |
| **保持唤醒** | 不让 Mac 休眠、熄屏，代替 Amphetamine / `caffeinate`。从 Knot 菜单选时长（一直、30 分钟、1 小时、2 小时、5 小时），到点自动关；或在启动器里搜 `保持唤醒`、`防休眠`、`caffeinate` 回车开 / 关。Knot 退出后自动失效。 |
| **番茄钟** | 专注 25 分钟、休息 5 分钟，每 4 个番茄长休息一次，时长在 设置 → 通用 里改。在启动器里搜 `番茄钟` 回车开始 / 暂停，也可以从 Knot 菜单开始；计时时菜单栏图标旁边显示一个单色小图标和还剩几分钟（如 `24'`，最后一分钟显示秒），到点发通知、响一声。想要卡片的话，在小组件「自定义」里加上「番茄钟」，卡片上直接开始、暂停、跳过。 |
| **菜单栏图标** | 像 Ice、Bartender 那样把不常用的菜单栏图标收起来：‹ 分隔符左边的图标会被收起，还可以开一个常隐藏区（按住 ⌥ 才显示）。从 Knot 菜单、快捷键或启动器显示，点别处或过一段时间自动收回。用过 Ice 的话布局会直接带过来。默认关，详见[下文](#菜单栏图标)。 |

界面支持简体中文和英文，默认跟随系统语言，可以在 设置 → 通用 → 语言 里单独切换。

## 默认快捷键

都可以在 设置 → 快捷键 里修改。和其他 App（Spotlight、Raycast、Alfred、Xnip 等）冲突时，Knot 会提示。

| 功能 | 快捷键 |
|---|---|
| 启动器 | ⌥Space |
| 截图 | ⌃⌘A |
| 录屏 | ⌃⌘R |
| 取色 | 默认不设 |
| 划词翻译 | ⌥D |
| 截图翻译 | ⌥S |
| 输入翻译 | ⌥A |
| 剪贴板历史 | ⌥V |
| 剪贴板贴到屏幕 | ⌃⌘V |
| 隐藏 / 显示全部钉图 | ⌃⌘H |
| 显示 / 收起菜单栏图标 | 默认不设 |

脚本里用 `knot.hotkey` 注册的快捷键不在这里，见[脚本](#脚本)。

截图时：拖动框选、单击选窗口，↩ 或双击复制，⌘S 保存，⌘P 钉住，⌘Z / ⇧⌘Z 撤销、重做，esc 取消。还没选区域时：C 复制放大镜里的颜色，⇧ 换颜色格式，方向键挪一个像素。

## 权限

| 权限 | 用在哪 |
|---|---|
| 屏幕与系统录音 | 截图、取色、截图翻译、录屏、长截图 |
| 辅助功能 | Caps Lock 当 Hyper 键、脚本摆放窗口、划词取字、剪贴板历史回车直接粘贴、长截图自动滚动 |
| 日历 | 日历小组件（加了这张卡才会请求） |
| 摄像头 | 扫描两步验证二维码、录屏的摄像头小窗（用到时才会请求） |
| 麦克风 | 录屏时录你的声音（打开开关才会请求） |

## 两步验证码

Knot 能在本机生成谷歌验证器那种 6 位验证码。

**添加账号**（设置 → 两步验证 → 添加账号）：
- **用摄像头扫码**：对准手机上谷歌验证器「转移账号 → 导出账号」的二维码，一次搬好几个账号（账号多时会分成几张，依次扫）。
- **扫描屏幕上的二维码**：网站开启两步验证时显示的那个二维码。
- **从图片导入**、**从剪贴板导入**（`otpauth://` 链接或二维码图片），或者**手动输入密钥**。

**在启动器里用**：
- 输入 `2fa` 列出全部验证码；`2fa github`（关键词 + 空格 + 名字）按发行方或账号筛选。回车复制当前验证码。
- 这些关键词也可以：`otp`、`totp`、`mfa`、`验证码`、`两步验证`、`动态码`、`yzm`、`lbyz`。
- 单独搜名字（比如 `slack`）不会显示验证码；有同名账号时会多一行提示「Slack 有两步验证码」，选中回车就变成 `2fa slack`。
- 搜 `两步`、`验证` 或 `authenticator` 能找到「两步验证码」这条命令，效果一样。

密钥只存在这台 Mac 的钥匙串里，设置文件里只有发行方和账号名。

## 菜单栏图标

菜单栏图标太多、或者被刘海挡住时，可以把不常用的收起来，效果和 Ice、Bartender 一样。默认关闭，在 设置 → 菜单栏 里打开「收起不常用的菜单栏图标」。

**选哪些图标收起**：
1. 点 Knot 菜单最上面的「显示隐藏的图标」，Knot 图标左边会出现一个 ‹ 分隔符。
2. 按住 ⌘ 拖动菜单栏图标：放到 ‹ 左边的会被收起，右边的一直显示。位置由系统记住，重启后不变。Knot 自己的图标要留在 ‹ 右边；不小心拖反了，Knot 会在收起前（以及下次启动时）把 ‹ 放回它左边，不会把自己藏起来。
3. 想要更深一层，打开「常隐藏区」，会再多一个小一点的 ‹，拖到它左边的图标只在按住 ⌥ 显示时才出来。

**显示和收起**：
- 显示：Knot 菜单里的「显示隐藏的图标」（按住 ⌥ 变成「显示全部隐藏的图标」，连常隐藏区一起显示）、快捷键（设置 → 快捷键，默认没有绑定），或在启动器里搜 `隐藏图标`、`菜单栏图标`、`ice`。
- 收起：点 ‹，或者再按一次快捷键。
- 自动收回，三种方式可选：在菜单栏以外的地方点一下就收回（默认）、鼠标离开菜单栏一段时间后收回、不自动收回。

**从 Ice 换过来**：第一次打开时，如果这台 Mac 上用过 Ice，Knot 会直接沿用 Ice 的布局（原来藏着的图标继续藏着，Knot 图标放在原来 Ice 图标的位置）和自动收回设置。两个一起开会互相干扰，请先退出 Ice。

原理和 Ice 一样：收起时把 ‹ 分隔符拉得很宽，把它左边的图标挤出屏幕，只用公开接口，不需要额外权限。

## 脚本

和 Hammerspoon 的 `init.lua` 一个思路：Knot 启动时执行 `~/.config/knot/init.js`，里面用 `knot.hotkey` 注册的快捷键按下时，就回调你写的函数。保存后自动重新加载。用的是 macOS 自带的 JavaScript 引擎，脚本只能用下面这几个接口，碰不到文件和网络。没有这个文件时什么都不做。

在 设置 → 脚本 里点「新建脚本」会生成一份带说明的模板；脚本出错时那里会显示错在第几行。

```js
// Hyper = Caps Lock（设置 → 脚本 里打开「把 Caps Lock 当 Hyper 键」，或者用 Karabiner 映射成 ⌘⌥⌃⇧）
const hyper = "hyper"

knot.hotkey(hyper, "L", () => knot.openApp("Telegram", { at: "topRight", width: 0.5, height: 0.5 }))
knot.hotkey(hyper, "K", () => knot.openApp("com.tinyspeck.slackmacgap", { at: "top", width: 1, height: 0.8 }))
knot.hotkey(["ctrl", "alt"], "left", () => knot.moveWindow({ at: "left" }))
```

| 接口 | 作用 |
|---|---|
| `knot.hotkey(修饰键, 键, 函数)` | 注册全局快捷键。修饰键 `"cmd"` `"alt"` `"ctrl"` `"shift"`，写成数组或 `"cmd+alt"` 都行，`"hyper"` 是四个一起；键是 `"L"`、`"1"`、`"space"`、`"return"`、`"left"`、`"f5"` 等。至少要带 ⌘ ⌥ ⌃ 之一（F 键除外）；和 Knot 自己的快捷键撞了不会注册。 |
| `knot.openApp(App, { at, width, height })` | 打开或切到 App（写名字、中文名或 bundle ID），等窗口出来后摆好；不写第二个参数就只打开。 |
| `knot.moveWindow({ at, width, height })` | 摆放当前最前面的窗口。 |
| `knot.alert("文字")` | 屏幕上弹个小提示。 |
| `knot.log("文字")` | 写进 Knot 的日志。 |
| `knot.onModifier(修饰键, 函数)` | 单独按一下某个修饰键，松开时回调。修饰键要分左右：`"rightCmd"` `"rightOption"` `"rightCtrl"` `"rightShift"` `"leftCmd"` 等，还有不分左右的 `"fn"`（🌐 键）；函数拿到 `{ key, held, alone }`，`held` 是按了几秒，`alone` 表示按住期间没按别的键、没点鼠标。需要辅助功能权限。 |
| `knot.onClipboardChange(函数)` | 剪贴板变了就回调，函数拿到 `{ app }`，是当时最前面 App 的 bundle ID。不把剪贴板内容交给脚本。 |
| `knot.paste()` | 模拟按 ⌘V，把剪贴板贴到当前输入框。需要辅助功能权限。 |
| `knot.keystroke(修饰键, 键)` | 模拟按一次组合键，比如 `knot.keystroke("cmd+shift", "t")`；修饰键写法同 `knot.hotkey`，可以不带，单个键直接写 `knot.keystroke("return")`。需要辅助功能权限。 |
| `knot.frontApp()` | 返回最前面 App 的 bundle ID。 |

`at` 可选 `topLeft`、`topRight`、`top`（贴顶居中）、`center`、`left`、`right`（贴边、纵向居中）；`width` / `height` 是占主屏可用区域的比例（0.1～1），`left` / `right` 默认高度占满，其他默认 50%。窗口一律摆到主屏（菜单栏所在那块）。摆放窗口需要辅助功能权限。窗口在别的桌面时，会切到那个桌面再摆好，不会把窗口搬到当前桌面。

**在终端里用语音输入**：Claude 桌面版的 quick write（默认按住右 ⌘ 说话，也能改成 fn）不往终端里打字，只把文字放进剪贴板。下面这段让 Knot 替它粘贴：单独按住右 ⌘ 超过 0.3 秒再松开，接下来 8 秒内剪贴板变了，并且最前面是终端，就贴一次。只贴进输入框，不按回车。

```js
const terminals = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty"]
let armedUntil = 0
knot.onModifier("rightCmd", e => { if (e.alone && e.held > 0.3) armedUntil = Date.now() + 8000 })
knot.onClipboardChange(c => {
  if (Date.now() > armedUntil) return
  armedUntil = 0
  if (terminals.includes(c.app)) knot.paste()
})
```

完整版（带设置步骤、可选按键、常见终端的 bundle ID）在 [`examples/scripts/claude-quick-write-terminal.js`](examples/scripts/claude-quick-write-terminal.js)，复制进 `init.js` 改一下 `KEY` 就能用。

**Hyper 键**：设置 → 脚本 里有个「把 Caps Lock 当 Hyper 键」开关（默认关）。打开后按住 Caps Lock 再按别的键，相当于同时按住 ⌘⌥⌃⇧，单独按 Caps Lock 不再切换大小写。原理是用系统自带的 `hidutil` 把 Caps Lock 改成 F18，再在按住 F18 时给其他键加上四个修饰键，不装驱动，需要辅助功能权限；Knot 退出时会把 Caps Lock 还原。和 Karabiner 改 Caps Lock 的规则不要同时开。

**`knot.*` 是什么**：这几个函数是 Knot 自己提供的，不是 JavaScript 自带的，只在 Knot 运行 `init.js` 时存在（拿到浏览器或 Node 里会报 `knot is not defined`）。Knot 执行脚本前往里面放一个 `knot` 对象，函数背后是 Knot 的 Swift 代码：`knot.hotkey` 用系统的全局快捷键接口注册（和截图、启动器的快捷键同一套，不需要辅助功能权限），按下时再调用你传进来的函数；`knot.openApp` / `knot.moveWindow` 用辅助功能接口挪窗口；`knot.onModifier` 用辅助功能权限监听按键（只看不改，事件原样放行），`knot.paste` / `knot.keystroke` 模拟按键。

**从 Hammerspoon 搬过来**：思路一样，只是语言从 Lua 换成 JavaScript，接口少得多。

| Hammerspoon | Knot |
|---|---|
| `~/.hammerspoon/init.lua` | `~/.config/knot/init.js` |
| `hs.hotkey.bind({"cmd","alt","ctrl","shift"}, "L", fn)` | `knot.hotkey("hyper", "L", fn)` |
| `hs.application.launchOrFocusByBundleID(id)` | `knot.openApp(id)` |
| 自己写函数：开 App + `win:setFrame(...)` | `knot.openApp(id, { at: "topRight", width: 0.5, height: 0.5 })` |
| `hs.window.focusedWindow():setFrame(...)` | `knot.moveWindow({ at: "left" })` |
| `hs.alert.show("…")` | `knot.alert("…")` |
| `hs.eventtap` 监听单独按修饰键 | `knot.onModifier("rightCmd", fn)` |
| `hs.pasteboard.changeCount()` 轮询 | `knot.onClipboardChange(fn)` |
| `hs.eventtap.keyStroke({"cmd"}, "v")` | `knot.keystroke("cmd", "v")`（或 `knot.paste()`） |
| `hs.application.frontmostApplication():bundleID()` | `knot.frontApp()` |
| `print("…")` | `knot.log("…")`（看 `~/Library/Logs/Knot/knot.log`） |
| `hs.pathwatcher` + `hs.reload` | 不用写，保存就自动重载 |

Hammerspoon 能做的其他事（执行命令、网络请求、管理桌面、监听 Wi‑Fi 等）Knot 脚本都没有。

## 命令行和 AI

在 设置 → 通用 → 命令行工具 点「安装」，终端里就有 `knot` 命令（装在 `/opt/homebrew/bin` 或 `/usr/local/bin`，需要时会请求管理员密码）。结果存在原文件旁边，不覆盖原文件；加 `--json` 输出 JSON，方便脚本和 AI 读取。

```sh
knot compress 录屏.mov                    # 压缩视频（硬件 HEVC），录屏通常小八成
knot compress *.png --max 1920            # 压缩、缩小图片，保持原格式
knot convert IMG_2041.HEIC --to jpg       # 转格式：jpg / png / heic / mp4 / gif
knot gif demo.mov --fps 12 --size 960     # 转 GIF
knot ocr 截图.png                          # 识别图片里的文字
knot qr https://example.com               # 生成二维码 qr.png（pbpaste | knot qr 也行）
knot scan 图片.png                         # 读出图片里的二维码；不给图片就框选屏幕上的二维码
knot ocr                                  # 不给图片：识别剪贴板里的图（截图复制后直接用）
knot info 录屏.mov                         # 看图片、视频的尺寸、时长、帧率、编码、大小
knot notify "任务跑完了" --title "Claude Code"   # 发一条系统通知
knot capture                              # 让正在运行的 Knot 截图（还有 record、color、captions、launcher）
knot help                                 # 全部命令和选项
```

**AI 技能**：设置里点「装到 Claude Code」（或运行 `knot skill install`），会把 [`skill/SKILL.md`](skill/SKILL.md) 装到 `~/.claude/skills/knot`，之后可以直接对 Claude Code 说「把这个录屏压一下」「识别这张图里的字」「把这个链接做成二维码」。其他 AI 工具也可以读这份说明。

截图、录屏等动作也能用网址触发：`open "knot://capture"`（还有 `record`、`pick-color`、`capture-translate`、`translate`、`launcher`、`captions`、`scan-qr`、`convert?file=<路径>`）。两步验证码和剪贴板历史不对外开放。

## 反馈问题

菜单栏点「反馈问题…」：Knot 会在桌面生成一个 zip，里面有你的描述、系统信息、Knot 自己的日志（`~/Library/Logs/Knot/knot.log`）和最近的崩溃报告，并复制到剪贴板，可以直接粘贴到聊天里发出去。路径里的用户名会换成 `~`，日志里没有剪贴板内容和你输入的文字。Knot 崩溃后，下次启动会问你要不要生成这个文件。

## 小组件插件

`~/.config/knot/widgets/` 里的每个可执行脚本就是一张卡片。任何语言都行，脚本输出一段 JSON 即可；刷新间隔写在文件名里（`btc.10m.py` 每 10 分钟跑一次）。格式说明在那个文件夹的 README 里，设置 → 小组件 里有按钮可以直接打开。

示例在 [`examples/widgets/`](examples/widgets)：

- `10-hello.1m.sh`：最简单的插件
- `20-time-progress.1h.py`：今天、本周、本月、今年的进度条
- `30-btc.10m.py`：BTC 价格，带 14 天折线、多页卡片和详情页

插件以你自己的身份运行，和在终端里跑它一样，只放你信得过的脚本。

## 从源码编译

需要 Xcode 26 和 XcodeGen（`brew install xcodegen`）。Xcode 工程由 `project.yml` 生成，不入库。

```bash
scripts/build.sh build    # 生成工程并编译 Debug
scripts/build.sh test     # 跑全部测试
scripts/run.sh            # 重启 Debug 版
scripts/package-dmg.sh    # Release 版（Apple 芯片）→ dist/Knot-<版本>.dmg
scripts/make-demo.sh      # 重新生成 docs/media/demo.mp4 和 demo.gif
scripts/release.sh 0.3.0          # 改版本号、跑测试、打 tag、打 DMG、发布 GitHub Release
```

更新说明来自 [CHANGELOG.md](CHANGELOG.md) 的「未发布」：每做完一个用户能感知到的改动，就往里加一行（「中文 · English」）。这一节是空的话 `release.sh` 不让发；发版时它会把这一节改成新版本号，并用作 GitHub Release 的说明和 App 里「更新内容」窗口的内容。

`project.yml` 里写了签名证书指纹和团队 ID，换成你自己的才能编译。

翻译在 `Knot/Localizable.xcstrings`（源语言简体中文）。加了新文字后先跑 `scripts/build.sh`，再跑 `python3 scripts/sync-strings.py [补充翻译.json]`；有漏翻时 `LocalizationCoverageTests` 会失败。英文的单复数（比如「1 Account / 3 Accounts」）是在字符串表里手工配的变体，脚本会原样保留。

数据位置：设置在 `~/Library/Preferences/com.jack.knot.plist`；剪贴板历史和小组件缓存在 `~/Library/Application Support/Knot/`；日志在 `~/Library/Logs/Knot/`；脚本在 `~/.config/knot/init.js`，小组件插件在 `~/.config/knot/widgets/`；API key 和两步验证密钥存在钥匙串（服务名 `com.jack.knot`）。

## 许可证

Knot 以 [GNU 通用公共许可证 v3.0（GPL-3.0）](LICENSE) 开源。可以自由使用、修改和再分发；分发修改后的版本时，也要以 GPL-3.0 公开源代码。

菜单栏图标收起功能参考并移植自 Jordan Baird 的 [Ice](https://github.com/jordanbaird/Ice)（GPL-3.0）。
