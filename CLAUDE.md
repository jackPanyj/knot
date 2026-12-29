# Knot

macOS 原生菜单栏工具：启动器 + 小组件、截图、录屏、翻译、双语字幕、格式转换、剪贴板历史、钉图、两步验证码、番茄钟、问 AI。Swift 6（AppKit + SwiftUI），不依赖第三方库，最低 macOS 14。面向用户的说明见 `README.md` / `README.zh-CN.md`，更新历史见 `CHANGELOG.md`。

## 目录

| 目录 | 内容 |
|---|---|
| `Knot/App` | 入口、`AppDelegate`（各功能接线、快捷键分发）、菜单栏、检查更新、反馈、更新内容窗口 |
| `Knot/Core` | 设置（`AppSettings`，UserDefaults）、快捷键、钥匙串、浮窗基类 `FloatingPanel`、日志 `AppLog`、AI 服务配置、内存诊断 |
| `Knot/Launcher` | 启动器：App 索引与拼音搜索、计算、汇率、单位换算、文件搜索、问 AI、Knot 命令、结束进程（`kill`） |
| `Knot/Scripting` | 脚本 `~/.config/knot/init.js`（JavaScriptCore）：快捷键、打开 App、用辅助功能接口摆窗口 |
| `Knot/Widgets` | 首页小组件（内置 + 脚本插件）、钉到桌面 |
| `Knot/Plugins` | 小组件脚本插件：发现、运行、输出解析 |
| `Knot/Capture` | 截图、标注、长截图、美化、钉图、取色 |
| `Knot/Record` | 录屏、倒计时、控制条、摄像头小窗、剪头尾 |
| `Knot/Translate` | 翻译窗口与各引擎（系统翻译 / AI） |
| `Knot/Clipboard` | 剪贴板历史（SQLite + 硬盘上的图片文件）、贴到屏幕 |
| `Knot/TwoFactor` | TOTP、二维码识别、谷歌验证器导入 |
| `Knot/Settings` | 设置窗口各页 |
| `Knot/OCR` | 文字识别 |
| `Knot/Convert` | 格式转换：图片（ImageIO）、视频转 MP4 / 压缩 / GIF（AVFoundation），读访达选中的文件；视频转字幕的入口也在这里（识别和断句在 `Knot/Captions/SubtitleMaker.swift`、`Subtitles.swift`，AI 改错字和翻译在 `SubtitleAI.swift`） |
| `Knot/CLI` | 命令行 `knot`（同一个可执行文件带命令参数时不开界面）、`knot://` 网址、安装命令行脚本和 AI 技能（`skill/SKILL.md`） |
| `Knot/Pomodoro` | 番茄钟：计时（专注、短 / 长休息，今天完成几个）、小组件卡、到点通知 |
| `Knot/Captions` | 双语字幕：抓系统声音、离线语音识别（macOS 26 的 SpeechTranscriber）、停顿处断句、说完一句再系统翻译、底部字幕条 |
| `KnotTests` | Swift Testing 单元测试 |
| `examples/widgets` | 小组件插件示例 |

## 命令

```bash
scripts/build.sh test     # 生成工程 + 跑全部测试，日志在 build/last-test.log
scripts/build.sh build    # 只编译 Debug
scripts/run.sh            # 重新编译并重启 Debug 版
scripts/package-dmg.sh    # Release 版（只有 Apple 芯片）→ dist/Knot-<版本>.dmg
scripts/release.sh 0.3.0  # 发版（见下）
```

- Xcode 工程由 XcodeGen 从 `project.yml` 生成，不入库；改了文件结构直接跑 `scripts/build.sh` 即可。
- 测试宿主就是 Knot.app 本身：跑测试会执行 App 的启动代码，测试里别读写用户真实数据（设置、钥匙串、日志都要用注入的临时实例，参考 `TwoFactorStore`、`AppLog` 的测试写法）。
- 跑单个测试：`xcodebuild -project Knot.xcodeproj -scheme Knot -derivedDataPath build test '-only-testing:KnotTests/<Suite>/<test>()'`。

## 开发规矩

- **先写测试再写代码**：先看到测试失败，再实现。修 bug 也先写能复现的测试。改完跑全量 `scripts/build.sh test`，全部通过才提交。
- **界面验证不碰屏幕**：在测试里把 SwiftUI 视图放进 `NSHostingView`，`cacheDisplay(in:to:)` 截成 PNG 看效果（`ImageRenderer` 画不出 AppKit 控件）。临时探针测试用完删掉。不要模拟键盘鼠标、不要弹窗口抢焦点。
- **多语言**：源语言是简体中文，`Knot/Localizable.xcstrings` 里每条都要有英文。加了界面文字后：先 `scripts/build.sh`，再 `python3 scripts/sync-strings.py [补充翻译.json]`（JSON 是 `{"中文": "English"}`，带插值的 key 写成 `%@` / `%lld`）。英文单复数在 xcstrings 里手工配 variations，脚本会保留。`LocalizationCoverageTests` 会检查漏翻。
- **CHANGELOG**：每做完一个用户能感知到的改动，就往 `CHANGELOG.md` 的「未发布」里加一行，写成「中文 · English」，按「新功能 / 改进 / 修复」分类。只写用户看得到的变化。
- **提交**：英文 Conventional Commits（`feat:` / `fix:` / `docs:` / `chore:` …），不加 AI 署名尾注。直接在 `main` 上提交推送。
- **发版**：只在维护者明确说要发时才跑 `scripts/release.sh <版本>`。脚本用 CHANGELOG「未发布」当 Release 说明，这一节为空会拒绝发版；它会改版本号、跑测试、打 tag、打 DMG、推送、创建 GitHub Release。装了 Knot 的用户一天内会收到更新提示。
- **只支持 Apple 芯片**：只编 arm64（`project.yml` 的 `ARCHS`）。
- **兼容 macOS 14**：用到 macOS 15 / 26 才有的 API 要加 `#available` 并给出降级方案（参考系统翻译、录麦克风、斜向缩放光标的处理）。
- **隐私**：仓库公开，代码、文档、示例里不放个人信息、本机路径和密钥。API key 和两步验证密钥只存钥匙串（service `com.jack.knot`）；日志里不记剪贴板内容和用户输入的文字。

## 内存规矩

Knot 整天开着，内存用完要能降回来。参考值：Debug 版刚启动 40～60 MB，平时 100 MB 以内；用完一个功能、关掉窗口一分钟后，应回到用之前的水平（多出不超过 20 MB）。

写代码时：

- **大文件分块读，全程复用一块缓冲区**，直接在字节上处理，只拷贝要用的那一小段（照 `LogReader` 写）。别整个读进内存，也别给每行、每帧新建大小不一的 `String` / `Data`：释放以后，系统分配器会按大小各留一块备用，`malloc_zone_pressure_relief` 也收不回来。读 2.4 GB 记录时，这一条就差 120 MB。
- **循环里处理图片、音视频帧、JSON，每轮套 `autoreleasepool`**，否则临时对象要等整个循环结束才释放。
- **缓存都要有上限**：用 `NSCache` 并设 `countLimit` / `totalCostLimit`，不要用只加不删的字典或数组。历史、日志、去重表要按数量或天数清理。
- **图片按显示大小解码**：列表和缩略图用 ImageIO 的缩略图接口，不留原图；整屏画面用完马上放手，长截图这类只留需要的那一条。
- **功能关掉时，把它占的都放掉**：停掉定时器、音视频流、识别器、播放器和 Task，清空缓冲区，撤掉窗口内容（窗口只是藏起来，见下面两条坑）。闭包和 Task 里用 `[weak self]`。

改完要量（凡是动了读文件、图片、音视频、缓存、窗口、定时任务的）：

- 用 `footprint -p <pid>` 记下「用之前、用的时候、关掉一分钟后」三个数，关掉后回不来就是没做完，不能提交。不要只看峰值，也不要拿「系统紧张时会回收」当理由。
- 降不下来时：`heap -s <pid>` 的总数是真正在用的。它也很高，说明有东西没放手，用 `leaks --trace=<地址>` 查谁引用着；它不高但 `footprint` 里 `MALLOC_LARGE` 很大，就是上面说的大小不一的内存块。`heap`、`leaks` 会让 Knot 暂停几秒，期间快捷键会失灵一下。
- 测试用的假数据要像真的（文件多、行长长短不一）：整齐的假数据测不出这类问题。

## 踩过的坑

- **别再做收起菜单栏图标**：macOS 27 的菜单栏由系统进程 `MenuBarAgent` 统一画，把分隔符拉宽挤走图标（Ice 的做法）失效，图标窗口报的坐标也不是真实位置。剩下的私有接口在 27.4 beta 上要系统权限才能用。这个功能 0.9.12 之后去掉了。
- **去掉快捷键动作**：直接从 `HotkeyAction` 删就行，存着的旧动作名读取时会跳过（`loadHotkeys`）。
- **关掉的窗口不一定会被释放**：装了读屏幕的辅助功能工具时，显示过的窗口关掉后系统会继续引用它。所以「关窗就销毁、下次新建」会让内存越用越多；设置、剪贴板、翻译等窗口保持复用。峰值异常时看日志里的 `memory peak` 行（带最近的操作）。
- **界面组件第一次用到时占的内存，关窗口、清空内容都不还**：设置窗口第一次打开多占约 37 MB（系统加载的控件代码信息、图标、字体缓存），把 `contentView` 清掉只省 1 MB，再开也不会继续涨，不是泄漏。靠 `LockedRestart` 在锁屏后内存超过 150 MB 时自动重启降回来；新功能如果有「重启会打断或丢东西」的状态，要加进 `AppDelegate.busyReason`（开着的窗口会自动算上）。
- **截图冻结的屏幕画面在显卡内存里**，基本不计入 Knot 的内存。
- **取颜色要让系统直接按 sRGB 截**（`freezeAll(sRGB: true)`）：先按屏幕自己的色彩空间存成 8 位再换算，实测 10 个颜色有 3～4 个差 1 级。截图保留屏幕的广色域，所以截图时按 C 取的颜色可能有这点误差。
- **往剪贴板放图只放 PNG，别放 TIFF**：TIFF 没压缩，放进去后一直占着 Knot 的内存，还会累加（一张 4K 截图 32 MB），而且 `heap` 里看不到（不在 malloc 里）。别的 App 要 TIFF 时系统会自己从 PNG 转，尺寸也对。
- **双语字幕的识别**：`SpeechTranscriber` 不认 `AnalysisContext.contextualStrings`（专业词提示只对 `DictationTranscriber` 有效，苹果论坛确认过），加词表没用。中文模型听英文能出字但拼错多，英文模型听中文是乱码，所以方向要用户选。识别器自己要等明显停顿才定句，连着说就一直攒，靠 `CutPolicy` 在停顿处调 `finalize(through:)` 主动断句；`.fastResults` 加 `prepareToAnalyze` 让第一个词约 1 秒出来。
- **视频转字幕的断句**：`SpeechTranscriber` 开 `.audioTimeRange` 后中文每个字都带起止时间，但几乎不给标点；停顿算在后一个字的时长里（正常约 0.18 秒，停顿处 0.6 秒以上），所以断句看「这个字比平时长多少」，不能只看两个字之间的空隙。声音按需一块块喂（`AudioFeed`），51 分钟的录音识别加翻译约 1 分钟，内存几乎不涨。
- **苹果自带的 AI 模型（FoundationModels）**：改错字很靠标题，不给标题几乎改不出来，标题带着「上传版」「加长版」也会失灵，所以先把这类词去掉（`SubtitleAI.title`）。模型会丢字、换说法、在句尾加空格，改动只认同音字，译文语言不对就退回系统翻译。一批 20 行，每行改错约 0.15 秒、翻译约 0.2～0.6 秒；模型跑在系统进程里，不占 Knot 的内存。系统翻译的 `.highFidelity` 只给英译中用：中译英会把网络用语直译；模型没就绪时它自己退回普通模式，译文一字不差，别当成没生效的 bug。
- **格式转换压视频别用导出预设**：`AVAssetExportSession` 的预设对录屏几乎压不动（实测 HEVC 只小 25%，「原画质」和「1080p」对 H.264 文件是原样拷贝）。压缩改成 `AVAssetReader` + `AVAssetWriter`，硬件 HEVC 用 `AVVideoQualityKey` 0.5 按质量编码（同 Clop 的 `hevc_videotoolbox -q:v`），录屏小八成、文字看不出差别；本来就压得很狠的视频会变大，所以没变小就丢掉结果。写文件中途删掉的话还要删同目录下的「名字.sb-xxxx」临时副本。
- **命令行 `knot` 和 App 是同一个可执行文件**：`main.swift` 里第一个参数不是 `-` 开头（或环境变量 `KNOT_CLI=1`）就走 `KnotCLI`，跑完 `exit`，不建 NSApplication；系统启动 App 只会带 `-NSxxx` 这类参数。装到 PATH 的是一个 `exec` 完整路径的小脚本，不是软链接：软链接启动时 `Bundle.main` 认不出 App，读不到资源和设置。命令行里别调界面类型的方法（SwiftUI View 默认在主线程上）。
- **经 claude 命令行调 AI 很慢**：haiku 做「按上下文改错字」这类活会先思考上千个 token，`--effort low`、提示里要求直接答都压不下来，一批 6～13 秒，所以双语字幕没做 AI 纠错。
- **锁屏或熄屏时点击类测试必定失败**：`ClipboardEditTests`、`ColorCardTests` 里模拟点击的几条收不到事件，解锁后再跑就过，不是代码坏了（`ioreg -n Root -d1 | grep IOConsoleLocked` 看是否锁着）。别改成 `NSApp.sendEvent`，按下鼠标后会一直等松开，整个测试卡死。
- **进程的路径和名字不能全信**：Chrome 的主进程跑在 `/private/var/folders/…/code_sign_clone/` 的副本里，App 开着时更新过路径会读不到，所以 App 以 `NSRunningApplication.bundleURL` 为准；有的命令行程序文件名是版本号（claude 是 `2.1.x`），名字要从启动参数取。Python 真正跑着的可执行文件在一个 `Python.app` 里，不能当成 App；没有窗口的 App 会被系统悄悄关掉，`NSWorkspace.runningApplications` 里却还在、`isTerminated` 也是 false，要看进程还在不在。
- **命令行直接截不了屏**：录屏权限算在启动它的程序头上，从 SSH 里跑的命令行拿不到，系统也不让它弹授权。所以 `knot capture --full` 是写一份请求文件（`~/Library/Application Support/Knot/unattended/`，只有本人能读写），再用 `knot://unattended?id=…` 叫正在运行的 Knot 去截（`UnattendedCapture`）。网址里只带编号，网页链接写不了请求文件，触发不了。
- **启动器是不激活 App 的浮窗**（像 Spotlight）：从浮窗里打开别的窗口要先打开再关浮窗，并 `orderFrontRegardless()`，否则新窗口可能开在别的 App 后面或别的桌面上。
- **App 级的 `NSEvent` 本地监听会影响所有窗口**：只该在某个视图里生效的监听（比如小组件的滚轮翻页）要自己判断鼠标位置，不在范围内就放行。
- **设置页别把窗口撑高**：设置页里的文字别用 `.fixedSize(horizontal: false, vertical: true)`，算窗口最小尺寸时会按极窄的宽度量，一页的最小高度能变成上千点，整个设置窗口被撑高、内容上下溢出。`SettingsPageFitTests` 会逐页检查。
- **录屏写文件**：`movieFragmentInterval` 让没收尾的 mp4 也能打开，但画面不变、帧很稀时收尾会失败（-16341），要同时关掉帧重排（`AVVideoAllowFrameReorderingKey: false`）。H.264 最大约 4096×2304，再大用 HEVC。
- **录屏的颜色要两头对上**：`SCStreamConfiguration.colorSpaceName` 不设就按屏幕自己的色彩空间送（MacBook 是 P3），`AVAssetWriter` 不写 `AVVideoColorPropertiesKey` 播放器就只能猜，两样都会让颜色发淡。现在统一按 sRGB 取、按 sRGB 标（`RecordingColorTests`）。
- **菜单里别用符号图标表示状态**：macOS 27 默认不显示菜单项的符号图标，勾选要用 `Toggle` / `Picker` 或 `NSMenuItem.state`。测试用 `NSHostingMenu` 能看到真正的菜单项。
- **Task 或主队列回调里别直接 `runModal()`**：会占住主队列，弹窗开着时其他 Task 全停。用 `ModalAlert.show`。
- **分几步的异步启动**（字幕、长截图）中途可能被关掉：每步之后用 `StartGate` 看一眼还要不要继续。
- **藏起来的窗口里 SwiftUI 照样重画**：重复动画、每秒刷新的 `TimelineView` 在关掉（其实是藏起来）的窗口里还会跑，占 20% 以上 CPU。窗口关掉时把内容撤掉，或用 `WindowVisibility` 停下。
- **价格表**：`TokenPricing` 加了新模型或调价，要把 `revision` 加 1，存档会自动按新价重算。
- **崩溃报告**：测试进程崩溃也会生成 `Knot-*.ips`，内容带 `XCTestCore`，崩溃提示要过滤掉。
- **启动器里 App 的中文名**：Knot 的 bundle 只带 en 时，`displayName` 会返回英文 App 名，需要 `CFBundleAllowMixedLocalizations`（写在 `Knot/Info.plist`）。

## 数据位置

- 设置：`~/Library/Preferences/com.jack.knot.plist`
- 剪贴板历史、小组件缓存、汇率：`~/Library/Application Support/Knot/`
- 日志：`~/Library/Logs/Knot/knot.log`（512 KB 滚动，测试时写临时目录）
- 脚本：`~/.config/knot/init.js`（改了自动重载）
- 小组件脚本插件：`~/.config/knot/widgets/`（文件名里的 `.1m.` / `.10m.` / `.1h.` 是刷新间隔）
