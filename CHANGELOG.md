# 更新记录 · Changelog

每条写成「中文 · English」，只写用户能感知到的变化。新改动加在「未发布」下面；`scripts/release.sh` 发版时会把它改成版本号，并用作 GitHub Release 的说明和 App 里的「更新内容」。

Each entry reads "中文 · English" and only covers changes users can notice. Add new entries under Unreleased; `scripts/release.sh` turns it into the version heading and uses it for the GitHub Release and the in-app "What's New".

## 未发布 · Unreleased

### 新功能 · New

### 改进 · Improved

### 修复 · Fixed

## 0.9.13 · 2026-12-29

### 新功能 · New

- 格式转换可以给视频出字幕文件（SRT）：听出视频里说的中文或英文，按停顿断句、带好时间，可选中英双语、只要原文或只要译文，存在视频旁边，双击就能看，也能直接拖进剪辑软件。识别和翻译都在本机完成，不联网；需要 macOS 26 · Convert can now make a subtitle file (SRT) from a video: it transcribes spoken Chinese or English, splits lines at pauses with accurate timing, and saves Chinese + English, the original only, or the translation only next to the video. Double-click to read it, or drop it into your editor. Transcription and translation run on your Mac, offline; needs macOS 26
- 出字幕文件时可以用系统自带的 AI 改听错的字、翻译得更自然，会参考文件名里的写法；在本机运行，不联网，长视频会慢一些。需要打开 Apple 智能，不想用可以取消勾选 · Subtitle files can use the Mac's built-in AI to fix misheard words and translate more naturally, taking hints from the file name. It runs on your Mac, offline, and takes longer on long videos. Needs Apple Intelligence; untick it to turn it off
- 命令行可以不用框选，直接截、录整个屏幕：`knot capture --full`、`knot record --full --duration 10`，适合远程操作和 AI。默认关闭，在 设置 → 通用 打开「允许命令行截屏和录屏」后能用 · The command line can capture or record the whole screen without selecting anything: `knot capture --full` and `knot record --full --duration 10`, handy for remote control and AI tools. Off by default; turn on “Let the command line capture and record the screen” in Settings → General

### 改进 · Improved

- 双语字幕英译中更通顺：打开了 Apple 智能的 Mac（macOS 26.4 以上）会用系统的高质量翻译 · Live captions translate English to Chinese more naturally on Macs with Apple Intelligence (macOS 26.4 or later), using the system's high-quality translation
- 去掉收起菜单栏图标：macOS 27 改了菜单栏，这个做法失效了。放不下的图标系统会自己收进 `«`，不想看到的可以在 系统设置 → 菜单栏 里关掉 · Removed hiding menu bar icons: macOS 27 changed how the menu bar works and it no longer had any effect. macOS now tucks icons that don't fit behind `«`, and you can turn off ones you don't want in System Settings → Menu Bar
- 去掉「把 Caps Lock 当 Hyper 键」：在 macOS 27 上关掉后 Caps Lock 还原不了。以前开过的，更新后会自动还原；脚本里的 `"hyper"` 照常能用，想用 Caps Lock 触发可以装 Karabiner · Removed "Use Caps Lock as a Hyper key": on macOS 27, turning it off didn't give Caps Lock back. If you had it on, updating restores Caps Lock; `"hyper"` in scripts still works, and Karabiner can map Caps Lock to it

### 修复 · Fixed

- 格式转换窗口按住空白处就能拖动，触控板三指拖移也行 · The Convert window can be dragged by any empty area, including with a three-finger drag
- 录屏的颜色不再发淡，和屏幕上看到的一致 · Screen recordings no longer look washed out; colors match what's on screen
- macOS 27.3 把「辅助功能」权限改名叫「系统与App保护覆盖」，设置和提示里跟着用新名字 · macOS 27.3 renamed the Accessibility permission to "System & App Protection Override"; settings and messages now use the new name
- 翻译窗口的目标语言菜单：macOS 27 上选中的语言前面会显示勾 · Translation window: the target language menu shows a checkmark next to the current language on macOS 27

## 0.9.12 · 2026-12-26

### 改进 · Improved

- 「AI 额度」查不到最新的 Codex 额度时，会标明显示的是几点的数据 · When the latest Codex quota can't be fetched, the AI quota card says when its numbers are from

### 修复 · Fixed

- Codex 额度提前重置后，「AI 额度」还显示重置前的数，要用一次 codex 才更新；现在直接向 OpenAI 查，用的是本机 Codex 已有的登录，只读 · After an early Codex reset, the AI quota card kept showing the old numbers until you used codex again; Knot now asks OpenAI directly, read-only, using your existing Codex sign-in

## 0.9.11 · 2026-12-25

### 改进 · Improved

- `kill` 也能按脚本名和目录找：`kill vite` 找到跑 vite 的 node，`kill node my-project` 只列那个目录里的。按目录找到好几个时，第一行要再按一次回车才结束 · `kill` also finds processes by script name and folder: `kill vite` finds the node running vite, `kill node my-project` lists only the ones in that folder. When a folder matches several, the first row needs a second Return
- 退得慢的应用会显示「还在退出…」，不挡着你结束别的，退掉后自动从列表里消失 · Apps that take a while to quit show "Still quitting…" without blocking you, and drop off the list once they're gone
- 输入的数字没有对上端口、只是碰巧和某个进程的 PID 一样时，要再按一次确认 · If the number you type matches a process ID rather than a port, Knot asks you to press Return again

### 修复 · Fixed

- `kill python` 把所有 Python 程序合成一行，看不出哪个是哪个；现在能展开，显示各自的脚本、目录和端口 · `kill python` lumped every Python program into one row; it now expands to show each one's script, folder and ports
- 应用没退出时，不管什么原因都提示「可能在等你保存」；现在只在它真的弹出窗口时才这么说 · Apps that didn't quit were always described as waiting for you to save; Knot now says so only when the app has actually opened a window
- 访达、程序坞这类系统进程开着，`kill` 却说「没有正在运行」；现在会说明它们不能在这里结束 · `kill` said Finder, the Dock and other system processes weren't running; it now explains they can't be ended here

## 0.9.10 · 2026-12-25

### 新功能 · New

- 屏幕取色：在启动器里搜「取色」（也可以在设置里给它设快捷键），放大镜跟着鼠标显示色值，点一下就复制；⇧ 换 HEX、RGB、HSL、OKLCH，方向键一次挪一个像素 · Color picker: search "Pick Color" in the launcher (or give it a hotkey in Settings); a magnifier shows the color under the pointer, click to copy it, ⇧ switches HEX, RGB, HSL and OKLCH, arrow keys move one pixel
- 一次取多个颜色：取色时按住 ⌥ 连续点，松开后一起复制，每行一个 · Pick several colors at once: hold ⌥ and click each one, then release ⌥ to copy them all, one per line
- 取完颜色弹出小卡片，列出四种格式，点一下就改复制那一种，几秒后自己消失 · After picking, a small card lists all four formats; click one to copy it instead. It goes away after a few seconds
- 启动器里输入颜色值（比如 `#FF3B30`、`rgb(255, 59, 48)`），直接列出其他格式，回车复制 · Type a color value such as `#FF3B30` or `rgb(255, 59, 48)` in the launcher to see the other formats and copy one with Return
- 截图还没选区域时按 C，直接复制放大镜里的颜色 · Press C in a screenshot before selecting an area to copy the color in the magnifier
- 启动器里输入 `kill` 结束进程：列出正在运行的应用和命令行程序，占内存多的在前；`kill chrome` 按名字找，`kill 3000` 找占用 3000 端口的。回车正常退出，⌘↩ 强制结束（要再按一次确认）· End processes from the launcher: type `kill` to list running apps and command-line programs, largest memory first; `kill chrome` finds by name, `kill 3000` finds what's using port 3000. Return quits normally, ⌘↩ force quits (press twice to confirm)
- 命令行 `knot color` 打开取色 · `knot color` opens the color picker from the command line

### 改进 · Improved

- 剪贴板历史里的颜色值显示成色块；贴到屏幕时也认 HSL 和 OKLCH · Color values in clipboard history show a swatch, and pinning them to the screen now understands HSL and OKLCH too
- 截图放大镜：中心像素的框在红色上也看得清，靠近屏幕底边时不再挡住鼠标 · Screenshot magnifier: the center pixel is visible on red too, and it no longer covers the pointer near the bottom edge

## 0.9.9 · 2026-12-25

### 改进 · Improved

- 锁屏后，如果 Knot 占用的内存超过 150 MB，会自动在后台重启一次把内存降下来；正在录屏、开字幕、番茄钟计时、有钉图或窗口开着时不会重启，保持唤醒会接着保持 · When the screen is locked and Knot is using more than 150 MB, it quietly restarts once to free memory; it won't while you're recording, showing captions, running a Pomodoro, or have pinned images or windows open, and Keep Awake carries on

## 0.9.8 · 2026-12-23

### 新功能 · New

- 剪贴板历史里的文字可以直接改：双击一条或选中后按 ⌘E，改完按 ⌘↩ 粘贴，或按 ⌘S 只保存 · Edit text right in clipboard history: double-click an item or press ⌘E, then ⌘↩ to paste it or ⌘S to just save

### 改进 · Improved

- 剪贴板历史里有特别长的文字时，打开面板少占约 50 MB 内存 · Opening clipboard history with a very long text item uses about 50 MB less memory
- 截图标注画完后能改大小：点一下选中，方框、椭圆、马赛克拖四个角，箭头、直线拖两头 · Resize annotations after drawing: click one to select it, then drag a corner (rectangles, ellipses, mosaic) or either end (arrows, lines)

## 0.9.7 · 2026-12-22

### 修复 · Fixed

- 复制截图、从剪贴板历史粘贴图片后，内存不再越用越多（以前每张 4K 截图会多占约 32 MB） · Copying screenshots or pasting images from clipboard history no longer keeps piling up memory (each 4K screenshot used to hold on to about 32 MB)

## 0.9.6 · 2026-12-22

### 新功能 · New

- 剪贴板历史可以按类型过滤：全部、文字、链接、图片、文件，点一下或按 Tab 切换，能和搜索一起用 · Clipboard history can be filtered by type: all, text, links, images or files. Click or press Tab to switch; works together with search

## 0.9.5 · 2026-12-22

### 修复 · Fixed
- 录屏更不容易丢：录着的时候退出 Knot 会先存好再退；Knot 意外退出时，已录的部分也能打开；硬盘满、显示器断开导致录屏中断会提示并保存已录部分；5K、6K 屏幕也能录 · Recordings are safer: quitting while recording saves the file first, a crash no longer makes the file unplayable, interruptions (full disk, display unplugged) are reported and what was recorded is kept, and 5K/6K screens can be recorded
- 压缩录屏不再丢掉麦克风的声音（同时录了系统声音和麦克风时） · Compressing a recording keeps the microphone when both system audio and mic were recorded
- 暂停录屏期间画面变了，继续后会显示新画面 · Screen changes made while a recording is paused now show up after resuming
- 钥匙串暂时读不了时，两步验证账号和已保存的 AI key 不再丢失 · Two-factor accounts and saved AI keys are no longer lost when the keychain is temporarily unavailable
- 有问题的两步验证二维码不再让 Knot 崩溃 · Malformed two-factor QR codes no longer crash Knot
- 格式转换时把还在排队的文件移出列表不再崩溃 · Removing a queued file during conversion no longer crashes
- 长截图：刚开始就按 Esc 不再在后台继续截；占用的内存少了很多，滚动时更流畅 · Scrolling capture: pressing Esc right at the start really stops it, and it uses far less memory and stays smoother
- 双语字幕还在准备时就关掉，不会再在关掉之后开始听声音；声音采集中断后会自动重开 · Closing bilingual captions while they are still preparing no longer starts listening afterwards, and captions restart by themselves if audio capture is interrupted
- 新安装的 Knot，启动器快捷键是 ⌥空格，不再占用聚焦搜索的 ⌘空格 · Fresh installs use ⌥Space for the launcher instead of taking Spotlight's ⌘Space
- Knot 没打开时，`knot capture`、`knot record` 等命令会先启动 Knot 再执行 · `knot capture`, `knot record` and similar commands now work when Knot isn't running yet
- AI 用量的金额按 Opus 5.6、Sonnet 5.6 的价格算（之前套了老型号的价，偏高），最近 7 天会自动重算 · AI usage cost now uses Opus 5.6 and Sonnet 5.6 prices instead of an older model's; the last 7 days are recalculated
- 启动器：`yinyue` 能搜到「音乐」、`chongqi` 能搜到「重启」；`$100 to cny`、`100 krw` 能换算了；往下选好以后，选中项不会再跳回第一行 · Launcher: Chinese names with multi-reading characters can be found by either pinyin, `$100 to cny` and `100 krw` convert, and your selection no longer jumps back to the first row
- 钉在桌面的卡片：重启后大小正确，改尺寸马上生效；番茄钟点一下开始 / 暂停，右键可跳过、停止；拔掉显示器后卡片会回到看得见的地方 · Pinned cards: correct size after a restart, size changes apply at once, clicking the pomodoro starts or pauses it (right-click to skip or stop), and cards return on screen when a display is unplugged
- 视频转 GIF 时画面不再提前出现；压缩动图会保留全部帧 · Video to GIF no longer shows frames too early, and compressing an animated GIF keeps every frame
- 截图带窗口阴影时，窗口不再被缩小、变糊 · Window screenshots with a shadow are no longer shrunk
- 用脚本打开 App、摆窗口时，对方 App 没反应也不会卡住 Knot · Opening apps and placing windows from scripts no longer freezes Knot when the other app is slow
- 点展开的菜单栏图标时，点到菜单栏最上沿或靠下的位置不会再被收回去 · Clicking revealed menu bar icons near the top or bottom edge no longer hides them
- 双语字幕不再偶尔多出半个英文单词 · Bilingual captions no longer show stray half words
- 提示窗口开着时，录屏、字幕、番茄钟照常进行 · Recording, captions and the pomodoro keep running while an alert is open
- AI 额度卡片不再因为排行榜连不上而等很久 · The AI quota card no longer waits when the leaderboard is slow
- 剪视频的窗口直接关掉后，视频不会在后台继续播放 · Closing the trim window stops the video
- 复制的验证码会标成「别记录」，其他剪贴板工具也不会存下来；扫到两步验证二维码时不再显示密钥 · Copied 2FA codes are marked as concealed so clipboard managers skip them, and scanning a 2FA QR code no longer shows its secret
- 计算器支持 `1,234*2`、`2^-2`，`-2^2` 得 -4，很小的结果不再显示成 0 · The calculator accepts `1,234*2` and `2^-2`, `-2^2` gives -4, and tiny results no longer show as 0
- 同样的文字换了格式再复制，粘贴出来是新格式；复制大图时不再卡顿 · Re-copying the same text with new formatting pastes the new formatting, and copying large images no longer stutters
- 划词翻译遇到复制慢的 App，不再丢掉原来的剪贴板 · Translating a selection in slow apps no longer loses your clipboard
- 命令行：`-o` 覆盖文件失败时保留原文件；安装 `knot` 不会覆盖别的软件的同名命令；识别失败会返回错误码 · CLI: a failed `-o` overwrite keeps the original file, installing `knot` won't replace another program's command, and OCR failures return an error code
- 截图：放大镜在屏幕左边、下边不再错位；改已有文字时不再重影 · Screenshots: the magnifier is aligned at the left and bottom edges, and editing existing text no longer shows it doubled
- 同一软件的两个版本都能搜到；从问 AI 返回不再是空白页 · Two versions of the same app are both searchable, and going back from Ask AI no longer shows a blank page
- 英文界面的大数字用 K / M / B；有负数的走势图能正常显示；钉在桌面的日历会更新节假日 · Large numbers use K / M / B in English, charts handle negative values, and a pinned calendar keeps its holidays up to date
- 过了零点完成的番茄不再提示「第 0 个」 · A pomodoro finished after midnight no longer says "0"
- 更新包下载失败时不再当成安装包打开；切换语言后的「重启生效」不再消失 · A failed update download is no longer opened as an installer, and the restart hint after changing language stays
- 统计 AI 用量时少占约 120 MB 内存，读完不再一直居高不下 · Counting AI usage takes about 120 MB less memory, and memory no longer stays high afterwards
- 双语字幕关掉后、番茄钟计时期间，Knot 不再在后台一直占用约 20% 的 CPU；录屏时的红点也更省电 · Knot no longer uses about 20% CPU in the background after closing bilingual captions or while a pomodoro is running; the recording indicator is lighter too
- Caps Lock 当 Hyper 键更稳：按键监听改到单独的线程，Knot 忙着挪窗口时连按 Hyper 组合不再没反应、响一声；唤醒后改键丢了会自动补上 · Caps Lock Hyper key is more reliable: the key listener runs on its own thread, so quick Hyper combos no longer fail with a beep while Knot is busy placing windows, and the Caps Lock mapping is restored after wake

## 0.9.4 · 2026-12-20

### 新功能 · New

- 命令行新增三个给 AI 和脚本用的命令：`knot ocr` 不给图片就识别剪贴板里的图（`knot scan --clipboard` 读剪贴板图片上的二维码），`knot info` 看图片和视频的尺寸、时长、帧率、编码，`knot notify` 发一条系统通知（比如 AI 任务跑完了）；AI 技能说明同步更新 · Three new commands for AI tools and scripts: `knot ocr` with no image reads the image on the clipboard (`knot scan --clipboard` reads its QR codes), `knot info` shows the size, duration, frame rate and codec of images and videos, and `knot notify` posts a system notification (say, when an AI task is done); the AI skill covers them too

### 改进 · Improved

- 剪贴板历史换成和启动器一样的深色圆角样子：每条显示来源 App 和多久前，图片有缩略图、网址有链接图标，底栏用按键提示 · Clipboard history now matches the launcher: a dark rounded panel where each item shows its source app and age, images get thumbnails, links get a link icon, and the bottom bar shows key hints

## 0.9.3 · 2026-12-20

### 新功能 · New

- 扫二维码：截图工具条上点「识别二维码」，或在启动器里搜「扫二维码」（或「扫码」）框选屏幕上的二维码，直接打开链接或复制内容；两步验证的二维码可以一键添加 · Scan QR codes: click Scan QR Code on the screenshot toolbar, or search "Scan QR Code" in the launcher and select a QR code on screen, then open its link or copy its contents; two-factor QR codes can be added in one click
- 截图识别文字时找出文字里的链接，结果窗口里可以直接打开、复制 · Screenshot OCR picks out links in the text, which you can open or copy right from the result window
- 命令行支持二维码：`knot qr <内容>` 生成二维码图片（也能 `pbpaste | knot qr`），`knot scan <图片>` 读出图片里的二维码，`knot scan` 不带图片就框选屏幕上的二维码；AI 技能说明同步更新 · QR codes on the command line: `knot qr <text>` makes a QR code image (`pbpaste | knot qr` works too), `knot scan <image>` reads the codes in an image, and `knot scan` with no image lets you select one on screen; the AI skill covers them too
- 生成二维码：启动器里输入 `qr 内容` 或 `二维码 内容`，回车把二维码钉到屏幕上，用手机扫；钉图上右键可以复制、保存 · Make QR codes: type `qr <text>` in the launcher and press Return to pin the code on screen for your phone to scan; right-click the pin to copy or save it

## 0.9.2 · 2026-12-20

### 改进 · Improved

- 装了 Claude Code 或 Codex 时，Knot 每小时在后台记一次新增的 AI 用量（只读本机记录、不联网），记录文件被删之前就先记下来 · With Claude Code or Codex installed, Knot records new AI usage in the background every hour (local logs only, no network), so usage is counted before log files get deleted
- AI 用量按天存下统计结果：启动和换天时只读新增的记录，不再把 7 天的记录重读一遍；启动时内存峰值从 110～140 MB 降到 30 多 MB，记录文件被删了已经算过的数也不会变少 · AI usage is now saved per day: on launch and at midnight Knot reads only new log lines instead of rereading 7 days of logs, so launch memory peaks at about 35 MB instead of 110–140 MB, and counted days no longer shrink when old log files are deleted
- 启动器底栏用一个内存图标加数字显示 Knot 自己占用的内存（和活动监视器同一个数） · The launcher's bottom bar shows how much memory Knot itself is using, next to a memory icon (the same number as Activity Monitor)

### 修复 · Fixed

- 截图省内存：截图时 Knot 的内存从约 220 MB 降到约 50 MB，截完也不再留下约 45 MB 的整屏缓冲（以前还会越截越多） · Screenshots use far less memory: about 50 MB instead of about 220 MB while capturing, and no 45 MB full-screen buffer is left behind afterwards (it used to grow with every capture)

## 0.9.1 · 2026-12-19

### 新功能 · New

- AI 额度加了 tokscale 周榜名次：宽卡片标题旁显示「周榜第 N」，点它打开网页上的周榜，详情里的「近 7 天」写着 Claude 和 Codex 一共用了多少 token、排第几、进下一档还差多少；只读榜单，不上传你的数据 · The AI quota card shows your tokscale weekly rank: wide cards put "Weekly #N" next to the title (click it to open the leaderboard), and "Last 7 days" in the details shows how many tokens Claude and Codex used together, where that ranks and how far it is to the next tier. Knot only reads the leaderboard and never uploads your data

## 0.9.0 · 2026-12-19

### 新功能 · New

- 番茄钟：专注 25 分钟、休息 5 分钟，每 4 个长休息一次；启动器搜「番茄钟」或从 Knot 菜单开始，菜单栏用单色图标显示还剩几分钟，到点发通知；小组件里可以加一张番茄钟卡，卡片上直接开始、暂停、跳过 · Pomodoro timer: focus for 25 minutes, break for 5, with a long break after every 4. Start it from the launcher or the Knot menu, watch the countdown in the menu bar, and get notified when time's up; add a Pomodoro card to your widgets to start, pause and skip right there

### 改进 · Improved

- 日历小组件改成「日历 + 天气 + 节假日」：显示今天几号、农历和节气、现在的天气，下一个假期还有几天、放几天，最近的调休上班日；大卡片带两周日历条和每天的天气，放假标「休」、调休标「班」。不给日历权限也能用，给了再显示日程。点开详情能看 7 天的天气和日程。单独的天气卡已经并进来，不再提供，放在首页或钉在桌面上的天气卡会自动去掉 · The Calendar widget now shows today's date, the Chinese lunar date and solar terms, the current weather, days until the next public holiday and how long it lasts, and upcoming make-up workdays; the large card adds a two-week strip with daily weather, marking days off and workdays. It works without calendar access and adds your events when allowed. Open it for 7 days of weather and events. The separate Weather card has been folded in and is gone, including from home pages and the desktop

### 修复 · Fixed

- 天气不再把中国大陆的人都当成在上海：城市留空时自动定位（只用约一公里精度的大概位置），也可以在 设置 → 小组件 里填城市 · The weather no longer assumes everyone in mainland China is in Shanghai: leave the city empty to use your approximate location (to about a kilometer), or type a city in Settings → Widgets
- AI 额度的 Claude 偶尔显示「暂时读不到」：网络断一下或接口限流时，先显示 30 分钟内上次读到的额度，连接失败会自动再试一次 · Claude in AI Limits no longer flips to "temporarily unavailable" on a brief network drop or rate limit: it keeps showing the last reading from the past 30 minutes and retries a failed connection once

## 0.8.3 · 2026-12-19

### 修复 · Fixed

- 接了外接显示器时，设置窗口会开在鼠标所在的屏幕上，不再开到另一块屏上；设置窗口不再被正在用的 App 盖住（打开设置期间 Dock 里会出现 Knot 图标，关掉就消失）。 · With more than one display, Settings now opens on the screen under the mouse, and it no longer opens behind the app you are using (Knot shows a Dock icon while Settings is open).

## 0.8.2 · 2026-12-18

### 修复 · Fixed

- 截图工具条的按钮整块都能点了，以前只有图标笔画能点中，点偏一点「复制」等按钮就没反应 · Screenshot toolbar buttons now respond anywhere inside the button, not just on the icon itself, so a slightly-off click on Copy and the others no longer does nothing

## 0.8.1 · 2026-12-18

### 新功能 · New

- 录屏结束后的预览窗口多了「删除」按钮：拖给别人之后这段录屏用不着了，点一下移到废纸篓；剪贴板里还是它的话一并清掉 · The preview that pops up after a recording has a Delete button: once you've dragged it to someone, one click moves the file to the Trash, and clears the clipboard if it still holds that recording

## 0.8.0 · 2026-12-18

### 新功能 · New

- 脚本新增 `knot.onModifier`（单独按一下右 ⌘、fn 等修饰键时回调）、`knot.onClipboardChange`、`knot.paste`、`knot.keystroke`（模拟任意组合键）、`knot.frontApp`；README 附了一段让 Claude quick write 在终端里也能直接输入的例子 · Scripts gain `knot.onModifier` (called when a modifier such as Right ⌘ or fn is pressed on its own), `knot.onClipboardChange`, `knot.paste`, `knot.keystroke` (presses any key combination) and `knot.frontApp`; the README includes a recipe that makes Claude's quick write type into terminals too

### 修复 · Fixed

- 启动器和翻译窗口开在白色网页上时整块发灰、字看不清：毛玻璃上加了一层深色 · The launcher and translation window no longer turn washed-out gray over white pages: the frosted background now has a dark tint

## 0.7.0 · 2026-12-17

### 新功能 · New

- AI 额度算出今天的用量相当于 API 多少钱：按 Anthropic、OpenAI 官方标价，读写缓存分档计价，卡片右上角显示总数，详情里按模型分 · AI Limits now estimates what today's usage would cost on the API, at Anthropic's and OpenAI's list prices with cache reads and writes priced separately; the card shows the total and the detail view breaks it down by model

### 改进 · Improved

- AI 额度卡片重新设计：每家一组圆环，宽卡片左右并排、高卡片上下叠；超过一页的上下滚动翻页 · Redesigned the AI Limits card: each provider gets a set of rings, side by side on wide cards and stacked on tall ones; scroll up or down when they don't fit on one page
- AI 额度改成和 claude.ai 一样显示「已用多少」，用到 75% 变橙、90% 变红；Fable 这类按模型单独算的每周额度用过后也会列出来 · AI Limits now shows how much you've used, the same way claude.ai does, turning orange at 75% and red at 90%; per-model weekly limits such as Fable appear once you use them

### 修复 · Fixed

- Codex 的额度过了重置时间还显示旧的用量 · Codex limits kept showing old usage after their reset time had passed

## 0.6.1 · 2026-12-17

### 改进 · Improved

- 安装包小了一半：只为 Apple 芯片的 Mac 编译 · The download is half the size: Knot is now built for Apple silicon Macs only

## 0.6.0 · 2026-12-17

### 新功能 · New

- 格式转换：图片转 JPG / PNG / HEIC、压缩、缩小尺寸；视频压缩（用芯片的硬件编码，录屏通常能小八成、画质看不出差别，可选 1080p、720p）、转 MP4、转 GIF（可选帧率和尺寸）。在访达里右键选中的文件 →「服务」→「用 Knot 转换格式」，或在启动器里搜「格式转换」「压缩视频」「heic」打开，也能直接把文件拖进窗口；结果存在原文件旁边，转完显示体积变化，压缩省不下空间时不另存。只用系统自带能力，不需要 ffmpeg · New Convert window: turn images into JPG / PNG / HEIC, compress or resize them; compress videos with the hardware encoder (screen recordings usually shrink by about 80% with no visible loss, optionally to 1080p or 720p), turn them into MP4, or make a GIF with your choice of frame rate and size. Right-click files in Finder → Services → “Convert with Knot”, search “convert”, “compress” or “heic” in the launcher, or drop files onto the window. Results land next to the originals with the size change shown, and nothing is saved when compressing wouldn’t help. Uses only what’s built into macOS, no ffmpeg needed
- 命令行工具 `knot`：在终端里压缩视频和图片、转格式、转 GIF、识别图片文字，或让 Knot 截图、录屏；加 `--json` 方便脚本和 AI 调用。在 设置 → 通用 里安装，同一处还能把 AI 技能装到 Claude Code，之后直接让它帮你压视频、识别文字。另外支持 `knot://capture` 这类网址触发截图、录屏等 · New `knot` command line tool: compress videos and images, convert formats, make GIFs, read text from images, or ask Knot to take a screenshot or recording, with `--json` for scripts and AI tools. Install it in Settings → General, where you can also add the AI skill to Claude Code so it can do these for you. URLs like `knot://capture` trigger screenshots, recordings and more

### 改进 · Improved

- 录屏完成的预览里多了「压缩」按钮：一键压成小得多的 MP4 并复制到剪贴板，方便发给别人 · The recording preview has a new Compress button that shrinks the video to a much smaller MP4 and copies it, ready to send
- 录屏导出 GIF 不再需要装 ffmpeg：没装时用系统自带的方式转 · Exporting a recording as GIF no longer needs ffmpeg; without it Knot uses what’s built into macOS

## 0.5.2 · 2026-12-16

### 新功能 · New

- 内置小组件「AI 额度」：首页直接看 Claude Code、Codex 订阅的 5 小时和本周额度还剩多少、什么时候重置，快用完时变色；右上角是今天一共用了多少 token；只装了其中一个时显示成两个圆环；点开能看今日按模型的 token 和消息数。装了这两个工具的会自动出现，只读本机登录和记录，不上传 · New built-in widget “AI Quota”: see how much of your Claude Code and Codex 5-hour and weekly limits is left and when they reset, with a warning color when low, plus today’s total tokens in the corner; with only one tool it shows two rings, and the details list today’s tokens and messages by model. It appears automatically if you use either tool, reading only local sign-ins and logs

## 0.5.1 · 2026-12-16

### 改进 · Improved

- 「会议字幕」改名为「双语字幕」：它不只用于开会，看视频、听播客也行。启动器里搜旧名字照样能找到 · “Meeting Captions” is now “Bilingual Captions”, since it works for videos and podcasts too; searching the old name in the launcher still finds it
- Knot 菜单精简：拿掉了「剪贴板贴到屏幕」和「隐藏 / 显示全部钉图」两项，功能还在，用快捷键（默认 ⌃⌘V、⌃⌘H） · The Knot menu is shorter: “Pin Clipboard to Screen” and “Hide / Show All Pins” are gone from it, but both still work from their shortcuts (⌃⌘V, ⌃⌘H by default)
- Knot 菜单里加了「双语字幕」，和「保持唤醒」放在一起，点一下打开或关闭，开着时打勾 · The Knot menu now has “Bilingual Captions” next to Keep Awake: click to turn it on or off, with a checkmark while it runs
- 双语字幕正在说的那句不再贴着字幕条底边，下面留出一段空白，停在偏中间的位置，看起来不费眼 · The caption in progress no longer hugs the bottom edge of the bar; it rests nearer the middle with space below, easier on the eyes

### 修复 · Fixed

- Knot 菜单开着时按截图快捷键没反应，要等菜单关了才开始截图，截不到菜单：现在菜单开着时 Knot 的快捷键照样能用，菜单会留在截图里，也能正常框选 · Knot shortcuts did nothing while the Knot menu was open, so a screenshot only started after it closed and missed the menu: they now work with the menu open, the menu stays in the shot, and selection works
- 双语字幕缺翻译语言包时，不再每句下面挂一个「…」：字幕条上直接给「点这里下载」按钮，没下好之前只显示原文，下好后已经出来的句子自动补上翻译 · When the translation language is missing, bilingual captions no longer leave a “…” under every line: the bar offers a download button, shows the original meanwhile, and fills in translations once the download finishes
- 双语字幕的英文行开头不再出现「...」「....」（断句后识别器加的，翻译也跟着带上） · English bilingual captions no longer start with “...” left by the recognizer after a break, which also carried into the translation

## 0.5.0 · 2026-12-16

### 新功能 · New

- 会议字幕：开会、看视频时，把电脑里播放的英文（或中文）实时变成中英双语字幕，浮在屏幕下方。在启动器里搜「会议字幕」打开，再选一次关掉。正在说的那句像 YouTube 的 CC 一样一个词一个词地出，说完再给出译文；点「EN → 中」切换英译中、中译英。字幕条能拖动、拖边缘调大小、往上翻看前面的内容，位置和大小会记住。识别和翻译都在本机离线完成，需要 macOS 26 · Meeting captions: English (or Chinese) playing on your Mac, in a call or a video, becomes live bilingual captions at the bottom of the screen. Search `captions` in the launcher to turn it on or off. The sentence in progress appears word by word like YouTube CC and its translation follows when it ends; click “EN → 中” to switch between English → Chinese and Chinese → English. The bar can be moved, resized from its edges and scrolled back, and remembers its place. Recognition and translation run offline on your Mac (macOS 26)

### 修复 · Fixed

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
