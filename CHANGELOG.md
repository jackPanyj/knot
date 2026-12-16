# 更新记录 · Changelog

每条写成「中文 · English」，只写用户能感知到的变化。新改动加在「未发布」下面；`scripts/release.sh` 发版时会把它改成版本号，并用作 GitHub Release 的说明和 App 里的「更新内容」。

Each entry reads "中文 · English" and only covers changes users can notice. Add new entries under Unreleased; `scripts/release.sh` turns it into the version heading and uses it for the GitHub Release and the in-app "What's New".

## 未发布 · Unreleased

### 新功能 · New

- 会议字幕：在启动器里搜「会议字幕」，电脑里播放的英文（比如会议里对方说话）实时变成中英双语字幕，浮在屏幕下方；本机离线识别和翻译，需要 macOS 26 · Meeting captions: search `captions` in the launcher and English playing on your Mac, such as the other side of a call, shows up as live English and Chinese captions at the bottom of the screen. Recognition and translation run offline (macOS 26)

### 改进 · Improved

- 会议字幕能区分「我」和「对方」：点字幕条上的「翻译我说的」，你说的话也会出字幕和翻译；字幕像对话记录一样，换人说话时标一次「我」或「对方」，你的话用蓝色；默认关闭，建议戴耳机 · Meeting captions can tell you apart from the other side: click “Translate me” and your own words get captions and translations too; captions read like a transcript, with “Me” or “Them” shown when the speaker changes and your lines in blue; off by default, headphones recommended
- 会议字幕可以用 AI 纠错：打开字幕条上的「AI 纠错」，用你配好的 AI 按上下文改掉认错的字（多是专业词、人名，比如「无线扩」改成「无限扩」），并换上更好的译文，改过的句子标 ✦；系统翻译照常先出，AI 的结果晚一些替换上去 · Meeting captions can use AI correction: turn on “AI 纠错” and your configured AI fixes misheard words from context (mostly technical terms and names) and gives a better translation, marked ✦; the system translation still shows first and the AI result replaces it a bit later
- 「翻译我说的」更好用：戴蓝牙耳机时改用 Mac 自带的麦克风，耳机音质不会变差；外放时麦克风收进来的对方声音会按内容认出来去掉，不再当成你说的；插拔耳机后自动重新打开麦克风；不再压低其他声音 · “Translate me” works better: with Bluetooth headphones it uses the Mac’s built-in microphone so they keep full audio quality, the other side’s voice picked up through speakers is recognized and dropped, the microphone reopens when you plug or unplug headphones, and other audio is no longer ducked
- 会议字幕出得更快、断句更自然：第一个词约 1 秒就出来（原来要 4 秒左右），正在说的字像打字一样一个个出现；连着说时会在停顿处主动断句，中文也会带上标点 · Meeting captions are faster and break more naturally: the first word shows in about a second instead of four, words type out as they are heard, and long stretches of speech are split at pauses, with punctuation in Chinese too
- 会议字幕像 YouTube 的 CC 一样实时出原文：正在说的那句用大字一个词一个词地出，说完这句再在下面给出译文，译文不再来回跳动 · Meeting captions show the original live like YouTube CC: the sentence in progress appears word by word in large type, and its translation follows once the sentence ends, without jumping around
- 会议字幕支持中译英：点字幕条上的「EN → 中」切换方向，Knot 会记住上次选的 · Meeting captions can now go Chinese → English: click the “EN → 中” tag to switch, and Knot remembers your choice
- 会议字幕的字幕条更大：默认显示更多句，旧的不会马上消失，可以往上滚动回看；拖边缘或四个角能调大小，鼠标移到边上会变成调大小的光标，右下角有拖动角标，位置和大小会记住 · The meeting captions bar is bigger: more lines on screen, older lines stay and can be scrolled back, and you can drag its edges or corners to resize it, with a resize cursor at the edges and a grip in the corner; position and size are remembered
- 会议字幕换了新样子：毛玻璃深色字幕条，顶部有录制红点和「EN → 中」标签，最新一句放大加粗、旧的变淡，正在说的半句单独一行 · Meeting captions got a new look: a frosted dark bar with a live dot and an “EN → 中” tag, the latest line larger and brighter, older lines faded, and the sentence in progress on its own line
### 修复 · Fixed

- 会议字幕听中文时，一口气说很久会变成一大段：现在边说边出，说完一句或攒够约 30 个字就先显示、先翻译，不再等整段说完；正在说的那行最多两行 · Chinese meeting captions no longer pile up into one huge block when someone talks without pausing: each sentence, or every 30 or so characters, shows up and gets translated as it is spoken, and the line in progress is capped at two lines
- 会议字幕断句后不再有以逗号开头的行 · Meeting captions no longer start a line with a stray comma after a break
- 系统翻译成简体中文时偶尔夹着几个繁体字，现在统一转成简体 · System translation into Simplified Chinese no longer mixes in a few Traditional characters
## 0.4.1 · 2026-12-15

### 修复 · Fixed

- 截图、录屏选完区域后，不再把整块屏的定格画面留在内存里：截完内存回落得更快，钉图也只占选区大小 · After a screenshot or recording selection, Knot no longer keeps the whole frozen screen in memory: memory drops back sooner, and pinned images only take up their own size

## 0.4.0 · 2026-12-15

### 新功能 · New

- 保持唤醒：不让 Mac 休眠、熄屏，从 Knot 菜单选时长（一直到 5 小时，到点自动关），也能在启动器里搜 `保持唤醒` 开关 · Keep Awake: stop your Mac from sleeping or dimming the screen. Pick a duration in the Knot menu (indefinitely up to 5 hours, then it turns off), or search `keep awake` in the launcher to turn it on or off

### 改进 · Improved

- 不再提供 Google 翻译（用的是不稳定的网页版接口，会被限流）：翻译只用系统翻译和你自己的 AI，已有的 Google 翻译升级后自动去掉 · Google Translate is gone (it relied on an unofficial web endpoint that gets rate-limited). Translation now uses System Translation and your own AI, and an existing Google Translate entry is removed on update
- 设置 → 翻译也改成一整页：服务列表带图标和开关，系统翻译可以直接下载中英语言包或打开系统设置管理 · Settings → Translation is one page too: services with icons and switches, and System Translation can download the Chinese–English language or open System Settings to manage languages
- 设置 → AI 重新排版：问 AI 的设置、服务列表、选中服务的详情排成一整页，不再挤在左右两栏里 · Settings → AI has a new layout: launcher AI options, the service list and the selected service’s details on one page instead of two cramped columns
- 系统翻译的图标从苹果 logo 换成翻译图标 · System Translation now uses a translate icon instead of the Apple logo
- 快捷键和别的 App 撞了时，菜单栏图标不再变成警告三角，改为在 Knot 菜单最上面提示，点一下直接到快捷键设置 · When a shortcut clashes with another app, the menu bar icon no longer turns into a warning triangle. A line at the top of the Knot menu says so and opens the shortcut settings
- 系统翻译缺语言包时，结果卡片上多了「下载语言包」按钮，点了弹出系统的下载框，下完自动重新翻译 · When System Translation is missing a language, the result card has a Download Language button that opens the system download prompt and translates again once it finishes

### 修复 · Fixed

- 录屏时选中的窗口找不到了，改录同一块区域，不再弹「录屏没开始」 · If the picked window can no longer be found when recording starts, Knot records the same area instead of failing

## 0.3.0 · 2026-12-15

### 新功能 · New

- 收起菜单栏图标（移植自 Ice）：‹ 左边的图标收起来，支持常隐藏区、快捷键、启动器命令和自动收回，用过 Ice 的布局会直接带过来；在 设置 → 菜单栏 里打开 · Hide menu bar icons (ported from Ice): icons left of ‹ are tucked away, with an always-hidden section, a hotkey, a launcher command and auto-rehide; an existing Ice layout carries over. Turn it on in Settings → Menu Bar
- Caps Lock 当 Hyper 键（⌘⌥⌃⇧），不用再装 Karabiner；在 设置 → 脚本 里打开，默认关 · Use Caps Lock as a Hyper key (⌘⌥⌃⇧) without installing Karabiner; turn it on in Settings → Script (off by default)
- 脚本（类似 Hammerspoon）：在 `~/.config/knot/init.js` 里用 JavaScript 给任意 App 设快捷键、打开时把窗口摆到主屏的指定位置，或者摆放当前窗口；保存后自动重新加载，出错时在 设置 → 脚本 里显示行号 · Scripting (like Hammerspoon): in `~/.config/knot/init.js`, use JavaScript to give any app a hotkey, place its window on the main display when it opens, or move the current window; saving reloads it, and errors show with line numbers in Settings → Script

### 改进 · Improved

- Knot 改用 GPL-3.0 开源协议 · Knot is now licensed under GPL-3.0
- 设置按功能分页：截图、录屏、菜单栏、脚本各有一页，「默认翻译成」挪到翻译页，「通用」只留启动、更新、语言和启动器 · Settings are split by feature: Screenshot, Recording, Menu Bar and Script get their own pages, "Translate into" moves to Translation, and General keeps only startup, updates, language and the launcher
- 反馈文件里带上 Knot 当时的内存；内存峰值明显上涨时日志会记下最近做过的操作，方便定位（每 5 秒检查一次，只列峰值前 30 秒内的操作） · Feedback files include Knot's memory use, and the log notes recent actions when memory jumps (checked every 5 s, only actions within 30 s of the peak)

## 0.2.4 · 2026-12-14

### 新功能 · New

- 「两步验证码」命令：搜 `两步`、`验证` 或 `authenticator` 能找到，回车进入 2fa 模式 · Two-Factor Codes command: search `两步`, `验证` or `authenticator` and press ↩ to enter 2fa mode
- 更新后菜单栏图标会出现小红点，点开能看这一版更新了什么 · After an update, a dot on the menu bar icon leads to what's new in this version

### 改进 · Improved

- 两步验证码只在 2fa 模式里显示：输入 `2fa` 列出全部，`2fa 名字` 筛选；单独搜名字不再冒出验证码 · Two-factor codes only appear in 2fa mode: `2fa` lists all, `2fa name` filters; plain searches no longer show codes
- 搜名字时如果有同名的两步验证账号，会多一行提示，回车直接切到 `2fa 名字` · When a plain search matches a two-factor account, a hint row switches to `2fa name` with ↩
- 英文界面的账号数量单复数正确（1 Account / 3 Accounts）· Correct singular and plural account counts in English

## 0.2.3 · 2026-12-14

### 修复 · Fixed

- 设置页等窗口有时滚不动（小组件卡片的滚轮翻页会吞掉别处的滚动）· Scrolling sometimes stopped working in Settings and other windows (widget scroll paging swallowed it)
- 启动器输入 2fa 只显示 8 个账号，现在全部显示 · The launcher showed only 8 two-factor accounts; it now lists them all
- 启动器里按 ⌘, 有时打不开设置：设置窗口现在会在当前桌面、最前面打开 · ⌘, in the launcher sometimes didn't open Settings; it now opens in front on the current desktop
- 崩溃检测不再把测试进程的崩溃误报成 Knot 崩溃 · Crash detection no longer flags test-run crashes

## 0.2.2 · 2026-12-14

### 新功能 · New

- 支持 macOS 14 Sonoma 及以上（系统自带翻译仍需 macOS 26；录屏录麦克风、显示鼠标点击需 macOS 15）· Now runs on macOS 14 Sonoma and later (Apple Translation still needs macOS 26; recording the microphone and highlighting clicks need macOS 15)
- 两步验证码：本机生成谷歌验证器那种 6 位码，支持摄像头扫谷歌验证器导出二维码一次搬多个账号 · Two-factor codes: generate Google Authenticator-style codes locally and import many accounts by scanning Google Authenticator's export QR code
- 启动器单位换算：10 km、30°C、5 斤、1 GB to MB 等 · Unit conversion in the launcher

## 0.2.1 · 2026-12-14

### 新功能 · New

- 启动器搜文件（Spotlight）；输入 / 或 ~ 开头的路径直接打开，Tab 补全，⌘↩ 在 Finder 中显示，⌘C 复制路径 · Search files and open paths from the launcher
- 菜单栏「反馈问题…」：一键生成反馈文件（描述、日志、崩溃报告），崩溃后下次启动会提示 · Report a Problem: one-click feedback bundle, prompted after a crash
- 截图工具条悬停显示按钮名称和快捷键 · Hover labels on the screenshot toolbar

### 改进 · Improved

- 走势图改成平滑曲线，价格这类窄幅波动自动放大纵轴 · Smooth curves; narrow-range charts zoom in automatically

## 0.2.0 · 2026-12-14

第一个公开版本 · First public release

### 新功能 · New

- 长截图（自己滚或自动滚动）· Scrolling screenshots (manual or auto-scroll)
- 截图阴影、圆角、渐变背景美化 · Screenshot shadow, rounded corners and gradient beautify
- 剪贴板贴到屏幕（⌃⌘V）；钉图旋转、翻转、鼠标穿透、一键隐藏（⌃⌘H）· Pin clipboard to screen; pins rotate, flip, click-through, hide all
- 录屏：暂停 / 重录、显示鼠标点击、剪头尾、摄像头小窗 · Recording: pause/restart, click highlights, trimming, webcam bubble
- 小组件 4×2 格子、可选尺寸、钉到桌面；内置系统 / 天气 / 日历 · Widget grid with sizes and desktop pinning; built-in System, Weather, Calendar
- 中英文界面 · English and Simplified Chinese
- 自动检查更新 · Automatic update checks
