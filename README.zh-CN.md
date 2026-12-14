# Knot

[English](README.md) · **简体中文**

一个常驻菜单栏的原生 macOS 小工具，一个顶五个：带小组件的启动器、截图、录屏、翻译、剪贴板历史，再加上问 AI。用 Swift（AppKit + SwiftUI）写成，不依赖第三方库，安装包约 11 MB。

![Knot 演示](docs/media/demo.gif)

[看 MP4 版演示](docs/media/demo.mp4)

## 下载

到 [Releases](https://github.com/jackPanyj/knot/releases/latest) 下载最新的 `Knot-x.y.z.dmg`，打开后把 Knot 拖进「应用程序」。

- 需要 **macOS 14（Sonoma）** 或更新的系统。系统自带翻译要 macOS 26；录屏时录麦克风、显示鼠标点击要 macOS 15。
- 安装包还没经过苹果公证，第一次打开会被系统拦下：到 系统设置 → 隐私与安全性，在页面底部点「仍要打开」；或者在终端运行 `xattr -dr com.apple.quarantine /Applications/Knot.app`。
- Knot 每天去 GitHub Releases 检查一次新版本，有就提示下载。也可以在菜单栏点「检查更新…」，或者在 设置 → 通用 里关掉自动检查。

## 功能

| | |
|---|---|
| **启动器** | 搜 App（英文名、中文名、拼音全拼和首字母都行）、按文件名搜文件（Spotlight）、搜 Knot 的命令（显示快捷键）、算式（`12*3+4`）、货币换算（`100 usd to jpy`、`100美元换成港币`）、单位换算（`10 km to mi`、`30°C`、`5 斤`、`10 公里换成英里`，支持长度、重量、温度、面积、体积、速度、数据大小）。输入 `/` 或 `~` 开头的路径直接打开：Tab 补全，⌘↩ 在 Finder 中显示，⌘C 复制路径。 |
| **小组件** | 启动器首页 4 列 × 2 排的格子：系统（CPU 走势、内存压力、磁盘、电池、网速、最占资源的 App）、天气、日历，以及自己写的脚本插件。每张卡可选小、中、大，也能单独钉到桌面。 |
| **问 AI** | 输入问题按 **Tab**，回答在启动器里流式显示，可以连续追问。支持 Claude 订阅（本机 Claude Code）、Anthropic、OpenAI、DeepSeek、OpenRouter、Ollama 和任意 OpenAI 兼容接口。 |
| **翻译** | 划词、截图、输入三种翻译方式，系统翻译（离线）、Google、AI 多个服务并排对照；单个词附带词典释义。 |
| **截图** | 框选区域或单击选窗口。标注（形状、箭头、文字、马赛克、荧光笔、序号）、识别文字、翻译、长截图、渐变背景美化、钉在屏幕上。 |
| **录屏** | 录区域、窗口或整块屏幕，存成 MP4：倒计时、暂停 / 继续、重录、显示鼠标点击，可选录系统声音、麦克风和摄像头小窗。录完可以剪头尾、导出 GIF。 |
| **剪贴板** | 文字、富文本、图片、文件的历史记录，可搜索；↩ 或 ⌘1～9 粘贴，可置顶，任意一条都能贴到屏幕。 |
| **贴到屏幕** | 像 Snipaste 的 F3，把剪贴板钉在屏幕上：图片原样贴、文字渲染成卡片、颜色值显示成色块。钉图可以旋转、翻转、鼠标穿透，也能一键全部隐藏。 |

界面支持简体中文和英文，默认跟随系统语言，可以在 设置 → 通用 → 语言 里单独切换。

## 默认快捷键

都可以在 设置 → 快捷键 里修改。和其他 App（Spotlight、Raycast、Alfred、Xnip 等）冲突时，Knot 会提示。

| 功能 | 快捷键 |
|---|---|
| 启动器 | ⌥Space |
| 截图 | ⌃⌘A |
| 录屏 | ⌃⌘R |
| 划词翻译 | ⌥D |
| 截图翻译 | ⌥S |
| 输入翻译 | ⌥A |
| 剪贴板历史 | ⌥V |
| 剪贴板贴到屏幕 | ⌃⌘V |
| 隐藏 / 显示全部钉图 | ⌃⌘H |

截图时：拖动框选、单击选窗口，↩ 或双击复制，⌘S 保存，⌘P 钉住，⌘Z / ⇧⌘Z 撤销、重做，esc 取消。

## 权限

| 权限 | 用在哪 |
|---|---|
| 屏幕与系统录音 | 截图、截图翻译、录屏、长截图 |
| 辅助功能 | 划词取字、剪贴板历史回车直接粘贴、长截图自动滚动 |
| 日历 | 日历小组件（加了这张卡才会请求） |
| 摄像头 / 麦克风 | 录屏的摄像头小窗和麦克风（打开对应开关才会请求） |

## 两步验证码

Knot 能在本机生成谷歌验证器那种 6 位验证码。在「设置 → 两步验证」里添加账号：用摄像头扫二维码（包括谷歌验证器「导出账号」的二维码，可以一次搬多个账号）、扫屏幕上的二维码、从图片导入，或者粘贴 `otpauth://` 链接、密钥。之后在启动器里输入 `2fa` 列出全部验证码，后面加空格再输入名字筛选（比如 `2fa github`），回车就复制当前验证码。密钥只存在这台 Mac 的钥匙串里。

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
scripts/package-dmg.sh    # Release 通用版 → dist/Knot-<版本>.dmg
scripts/make-demo.sh      # 重新生成 docs/media/demo.mp4 和 demo.gif
scripts/release.sh 0.3.0 "更新说明"   # 改版本号、跑测试、打 tag、打 DMG、发布 GitHub Release
```

`project.yml` 里写了签名证书指纹和团队 ID，换成你自己的才能编译。

翻译在 `Knot/Localizable.xcstrings`（源语言简体中文）。加了新文字后先跑 `scripts/build.sh`，再跑 `python3 scripts/sync-strings.py [补充翻译.json]`；有漏翻时 `LocalizationCoverageTests` 会失败。

数据位置：设置在 `~/Library/Preferences/com.jack.knot.plist`；剪贴板历史和小组件缓存在 `~/Library/Application Support/Knot/`；API key 存在钥匙串（服务名 `com.jack.knot`）。

## 许可证

还没有选定开源许可证，目前保留所有权利。
