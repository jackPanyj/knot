# Knot

一个常驻菜单栏的原生 macOS 小工具（Swift / AppKit + SwiftUI），用来替代 Raycast（启动器、小组件）、Xnip（截图）和 Bob（翻译），另带录屏、剪贴板历史和问 AI。第一期范围见 `docs/superpowers/specs/2026-12-13-jack-tools-design.md`。

## 构建和运行

需要 Xcode 26、XcodeGen（`brew install xcodegen`）。工程文件由 `project.yml` 生成，不入库。

```bash
scripts/build.sh build   # 生成工程并编译 Debug
scripts/build.sh test    # 跑全部单元测试
scripts/run.sh           # 结束旧进程，启动 build/Build/Products/Debug/Knot.app
```

签名用本机钥匙串里的 Apple Development 证书（`project.yml` 里写死了证书指纹）。固定签名的目的是：重新编译后，系统授予的屏幕录制、辅助功能权限不会失效。

开机自启（默认开，设置里可关）登记的是**当前这个 .app 所在的位置**，也就是 `build/Build/Products/Debug/`。清理 `build/` 之后要重新编译、启动一次。

## 权限

| 权限 | 用在哪 | 没给时 |
|---|---|---|
| 屏幕录制 | 截图、截图翻译 | 按快捷键时弹出系统提示并打开系统设置 |
| 辅助功能 | 划词取字、剪贴板历史按回车直接粘贴 | 划词打开输入翻译窗口；剪贴板回车只复制 |

设置 → 权限 页会显示当前授权状态。授权后如果还不生效，退出再打开一次。

## 快捷键（设置里可改）

| 功能 | 默认 | 备注 |
|---|---|---|
| 截图 | ⌃⌘A | 和 Xnip 相同；Xnip 开着时两个都会触发，菜单栏图标会提示冲突 |
| 划词翻译 | ⌥D | 和 Bob 相同 |
| 截图翻译 | ⌥S | 和 Bob 相同 |
| 输入翻译 | ⌥A | 和 Bob 相同 |
| 剪贴板历史 | ⌥V | |
| 启动器 | ⌘Space | 和 Raycast 默认快捷键相同，Raycast 开着会冲突（菜单栏图标会提示）；系统 Spotlight 的 ⌘Space 要在系统设置里关掉 |

截图中：拖动框选、单击选中窗口；↩ 或双击复制，⌘S 保存，⌘Z / ⇧⌘Z 撤销重做，⌫ 删除选中的标注，esc 取消，右键取消。

钉图：截图后按 ⌘P（或点工具条上的图钉）把截图钉在屏幕最上层，可以拖动；滚轮或双指捏合缩放，⌘0 还原；⌘C 复制、⌘S 保存。取消钉住：鼠标移上去点右上角的 ×，或者双击、按 esc。右键菜单还能切换半透明、一次关闭全部钉图。

剪贴板面板：↑↓ 选择，↩ 粘贴，⌘C 只复制，⌘1～⌘9 快速粘贴，⌘P 钉住，⌘⌫ 删除，esc 关闭。

翻译窗口：↩ 翻译，⇧↩ 换行，⌘↩ 重新翻译，📌 钉住后点别处不关闭。

## 启动器和小组件

- 搜 App：支持英文名、中文名、拼音全拼和首字母（「备忘录」可用 bwl 搜到），常用的排前面；↑↓ 选择、↩ 打开、⌘1～⌘9 直接打开、esc 清空或关闭。
- 输入算式（`12*3+4`、`(1+2)^3`、`15%`）第一行显示结果，↩ 复制结果。
- 货币换算：`100 usd`、`100 usd to jpy`、`100美元换成港币`、`3万日元转人民币`、`$25`、`¥1,000`；没写目标货币时，人民币换美元，其他换人民币；↩ 复制结果。汇率来自 open.er-api.com（免 key，每天更新），缓存在 `~/Library/Application Support/Knot/rates.json`，超过 6 小时打开启动器时再取。
- 最后一行「翻译 "…"」，↩ 打开翻译窗口。
- 搜索框为空时显示小组件，顺序和开关在 **设置 → 小组件**（首页右上角「自定义」直接打开）。首页是 4 列 × 2 排的格子，每张卡可选 小（1 格）/ 中（横 2 格）/ 大（2×2），按设置里的顺序往里放，放不下的不显示；只用到 1 排或几列时铺满；卡片内容按实际大小自适应（默认：系统、插件 = 中，天气、日历 = 小）。内置三张：**系统**（CPU 及近 10 分钟走势、内存和压力、磁盘、电池、网速、最占 CPU 的 App；点开看 CPU / 内存占用排行，按 App 合并，含 WindowServer 等系统进程）、**天气**（Open-Meteo，城市在设置里填，默认按时区猜）、**日历**（系统日历，第一次显示时要日历权限）。新用户默认就是这三张；之前已经有插件的，第一次保持「系统 + 插件」。
- 卡片数据存盘（`~/Library/Application Support/Knot/widget-cache.json`），打开启动器先显示上次的，后台刷新；插件同时跑，App 启动时先取一次。
- **插件**：`~/.config/knot/widgets/` 里每个脚本就是一张卡（任何语言，输出一段 JSON），加卡片放脚本、删卡片删脚本，不用重新编译。格式说明在那个文件夹的 `README.md`（源文件 `Knot/Resources/DefaultWidgets/README.md`）。设置 → 小组件 里有「打开插件文件夹」。
  - 三个通用示例在仓库 `examples/widgets/`（`10-hello.1m.sh` 现在几点、`20-time-progress.1h.py` 时间进度条、`30-btc.10m.py` BTC 价格折线 + 详情页），不随 App 安装；App 第一次启动只在插件文件夹放一份 README。放进文件夹的新脚本会自动加到首页最后，在设置里移除的不会再回来。
  - 多页的卡片可以上下翻页（不会自动翻）：鼠标放在卡上用触控板或滚轮上下滑，一次翻一页；或点右边的小圆点。会记住上次看的那页。插件超过 2 个时卡片横向滚动。
  - 鼠标停在折线上能看到那个点的数；点卡片进插件给的详情页（↑↓ 切换、esc 返回），没有详情页的就打开插件给的网址。
  - 只在启动器打开时按文件名里的间隔（`5m`、`30m`）检查要不要重新跑，一个一个跑，25 秒超时；跑失败卡片显示 stderr 最后一行，旧数据继续显示，一分钟后再试。

## 录屏

- 选好区域后先倒计时（默认 3 秒，设置 → 通用里可改成不倒计时或 5 秒）：↩ / 空格 / 点一下立即开始，esc 或再按 ⌃⌘R 取消。
- 控制条：暂停 / 继续（暂停的那段不进视频）、重录（丢掉这段，同一块区域重新倒计时）、停止、丢弃。
- 默认缩到 1 倍分辨率录（Retina 屏文件小很多，设置 → 通用可关）；摄像头小窗默认关，打开后放在录制区域右下角并录进视频（录单个窗口时不放）。
- 录区域时区域外的屏幕轻微压暗、边上一圈白色虚线（不录进去）；录制时区域正下方有个控制条（计时、停止、丢弃），可以拖走，不会录进去；下面放不下就放上面，全屏时放在屏幕底部。
- 默认在视频里显示鼠标点击（每次点击一个圈，设置 → 通用可关）。
- 录完在鼠标所在屏右下角弹出预览（✂️ 可以剪掉头尾：系统播放器的剪辑条，剪完覆盖原文件并重新复制），静音循环播放；点视频用 QuickTime 打开，按住可拖进其他 App。

- **⌃⌘R** 开始：跟截图一样拖一块区域、单击选一个窗口，或者直接按 ↩ 录鼠标所在的整块屏。
- 录制中菜单栏图标变成红点 + 计时；点它或再按 ⌃⌘R 停止。录区域时选区外有一圈红框（不会录进去）。
- 停止后 mp4 存到截图保存目录（「录屏 日期 时间.mp4」），文件同时复制到剪贴板；右下角提示里可以打开、在 Finder 中显示、导出 GIF（需要 ffmpeg，存同目录并复制到剪贴板）。
- 设置 → 通用 里可以打开「录系统声音」「录麦克风」（默认都关）。
- 屏幕静止时系统不送新画面，停止时会把最后一帧补到按停止的那一刻，结尾静止的部分不会被截掉。

## AI 服务与问 AI

- **设置 → AI**：统一管理 AI 服务（类似 Raycast 的 Providers）：Claude 订阅（本机 Claude Code，不用 key）、Anthropic、OpenAI、DeepSeek、OpenRouter、Ollama、自定义 OpenAI 兼容接口。API key 存钥匙串。可以「获取模型」从服务拉模型列表，「测试」发一句话看能不能用。
- **启动器问 AI**：⌘Space 输入问题后按 **Tab**（或选「问 AI」那一行回车），在启动器里流式显示回答；↩ 复制回答，esc 停止并返回。用哪个模型在设置 → AI 底部选（默认 Claude 订阅 · sonnet）。回答页顶部输入框可以继续追问（前面的问答都带上）；输入框为空时 ↩ 复制最后一条回答；esc 先停止 / 清空，再返回。关掉启动器再打开后，⇧Tab（或「接着上次对话问」那一行）接着上一段对话问。对话只在内存里，退出 App 就没了。
- 翻译里的「AI 翻译」也是从这些服务里选模型。

## 翻译服务

- **Google 翻译**：免费、不用 key，约 0.7 秒出结果；单个词会附带按词性列出的词典。用的是 Google 翻译网页版的接口（`translate.googleapis.com`，不是官方开放接口），偶尔会限流或失效，出错只影响这一张卡。
- **系统翻译**：离线免费，第一次用某对语言时要在 系统设置 → 通用 → 语言与地区 → 翻译语言 里下载语言包。
- **Claude 订阅**：调用本机 `~/.local/bin/claude`（Claude Code 命令行），用的是 Claude 订阅额度，与 Claude Code 共用；每次约 2～3 秒开始出字，60 秒超时。
- **OpenAI 兼容接口**：OpenAI、DeepSeek、本机 Ollama（`http://localhost:11434/v1`）等。
- **Anthropic API**：自己的 API key，按用量计费。

API key 存在系统钥匙串（服务名 `com.jack.knot`），不写进设置文件。

## 数据位置

- 设置：`~/Library/Preferences/com.jack.knot.plist`
- 剪贴板历史：`~/Library/Application Support/Knot/clipboard/`（SQLite + 图片文件）

## 内存

2026-12-14 实测（刚启动、空闲 20 秒）：RSS 约 42 MB，phys_footprint 约 12 MB，CPU 0%。设计目标是用了一天后空闲时低于 150 MB；截图时会临时持有每块屏的整屏图，截完释放。

## 名字和图标

- 2026-12-14 由 Jack Tools 改名 **Knot**（绳结：把一堆零散工具系在一起）。图标是一根橙色渐变线打成的三叶结，菜单栏是同形的单色图标。图标源码 `docs/brand/knot-icon.swift`（`swiftc -O -o icon knot-icon.swift && ./icon 1024 out.png`，加第三个参数出菜单栏模板图）。
- 标识全部换新：bundle id `com.jack.knot`，钥匙串服务名 `com.jack.knot`，数据在 `~/Library/Application Support/Knot/`，插件在 `~/.config/knot/widgets/`，插件环境变量前缀 `KNOT_`，工程 / 模块名 Knot。
- 第一次启动时 `LegacyMigration` 会把旧的设置（`com.jack.tools`）、`Jack Tools` 数据目录、`~/.config/jack-tools` 搬过来，只做一次。换了 bundle id，系统权限（屏幕录制、辅助功能、麦克风）要重新授权。

## 多语言

- 界面支持简体中文和英文，默认跟随系统；设置 → 通用 → 语言 可以单独选，重启 Knot 生效。其他系统语言回落英文。
- 代码里写中文：`Text("…")`、`Button("…")` 这类直接写；传给 String 参数的用 `String(localized: "…")`。
- 翻译在 `Knot/Localizable.xcstrings`（源语言简体中文）。加了新字符串后：先 `scripts/build.sh`，再 `python3 scripts/sync-strings.py [补充翻译.json]`，它会列出缺英文的 key；测试 `LocalizationCoverageTests` 也会拦住漏翻的。
- 权限弹窗的说明文字在 `Knot/InfoPlist.xcstrings`。

## 分发（DMG，不上 App Store）

- `scripts/package-dmg.sh`：Release 编译（Intel + Apple 芯片通用）并打成拖拽安装的 DMG，输出 `dist/Knot-<版本>.dmg`。版本号改 `project.yml` 里的 `MARKETING_VERSION`。
- 只支持 macOS 26 及以上（部署目标是 26.0）。
- 现在用 Apple Development 证书签名：别的 Mac 第一次打开会被系统拦下。对方需要到 系统设置 → 隐私与安全性 → 底部「仍要打开」，或者在终端跑 `xattr -dr com.apple.quarantine /Applications/Knot.app`。
- 想让别人双击就能打开：需要 Apple 开发者账号（每年 99 美元）的 Developer ID Application 证书，签名后交给苹果公证（notarytool），再给 DMG 盖章（stapler）。

