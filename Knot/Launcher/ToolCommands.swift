import Foundation

/// 启动器里能搜到的 Knot 自己的功能
struct ToolCommand: Equatable, Hashable, Sendable {
    /// 对应 HotkeyAction 的 rawValue，或 "settings"
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let keys: [String]

    init(id: String, title: String, subtitle: String, icon: String, aliases: [String]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.keys = AppEntry.keys(name: title, fileName: title) + aliases.flatMap { AppEntry.keys(name: $0, fileName: $0) }
    }
}

enum ToolCommands {
    static let capture = ToolCommand(id: "capture", title: String(localized: "截图"), subtitle: String(localized: "框选区域或窗口，标注、钉图、识别文字"), icon: "scissors",
                                     aliases: ["截屏", "screenshot", "capture", "snip"])
    static let record = ToolCommand(id: "record", title: String(localized: "录屏"), subtitle: String(localized: "录区域、窗口或整块屏，可导出 GIF"), icon: "record.circle",
                                    aliases: ["录制屏幕", "屏幕录制", "录像", "record", "screen record", "video", "gif"])
    static let captureTranslate = ToolCommand(id: "captureTranslate", title: String(localized: "截图翻译"), subtitle: String(localized: "框选屏幕上的文字直接翻译"), icon: "text.viewfinder",
                                              aliases: ["ocr 翻译", "screenshot translate"])
    static let inputTranslate = ToolCommand(id: "inputTranslate", title: String(localized: "输入翻译"), subtitle: String(localized: "打开翻译窗口"), icon: "character.bubble",
                                            aliases: ["翻译", "translate"])
    static let clipboard = ToolCommand(id: "clipboard", title: String(localized: "剪贴板历史"), subtitle: String(localized: "复制过的文字、图片、文件"), icon: "doc.on.clipboard",
                                       aliases: ["剪切板", "clipboard", "paste history"])
    static let settings = ToolCommand(id: "settings", title: String(localized: "Knot 设置"), subtitle: String(localized: "快捷键、AI 服务、翻译、剪贴板"), icon: "gearshape",
                                      aliases: ["设置", "偏好设置", "settings", "preferences", "jack tools"])

    static let twoFactor = ToolCommand(id: "twoFactor", title: String(localized: "两步验证码"), subtitle: String(localized: "输入 2fa 列出全部，2fa 加空格再输入名字筛选"), icon: "lock.rotation",
                                       aliases: ["两步验证", "验证码", "动态码", "谷歌验证器", "two factor", "authenticator", "2fa", "otp"])

    static let menuBarItems = ToolCommand(id: "toggleMenuBarItems", title: String(localized: "显示 / 收起菜单栏图标"), subtitle: String(localized: "把不常用的菜单栏图标收起来，类似 Ice、Bartender"), icon: "menubar.rectangle",
                                          aliases: ["隐藏图标", "隐藏菜单栏图标", "菜单栏图标", "menu bar", "menubar", "hide icons", "ice", "bartender"])

    static let keepAwake = ToolCommand(id: "keepAwake", title: String(localized: "保持唤醒"), subtitle: String(localized: "不让 Mac 休眠、熄屏；开着时再选一次就关"), icon: "cup.and.saucer",
                                       aliases: ["防休眠", "不休眠", "不锁屏", "防止休眠", "咖啡因", "caffeinate", "awake", "keep awake", "amphetamine", "no sleep"])

    static let pomodoro = ToolCommand(id: "pomodoro", title: String(localized: "番茄钟"), subtitle: String(localized: "专注 25 分钟、休息 5 分钟；停着时开始，在跑时暂停，暂停时继续"), icon: "timer",
                                      aliases: ["番茄", "番茄工作法", "专注", "专注模式", "计时", "倒计时",
                                                "pomodoro", "tomato", "focus", "timer"])

    static let meetingCaptions = ToolCommand(id: "meetingCaptions", title: String(localized: "双语字幕"), subtitle: String(localized: "把电脑里播放的英文或中文实时转成中英字幕；开着时再选一次就关"), icon: "captions.bubble",
                                             aliases: ["会议字幕", "字幕", "实时字幕", "会议翻译", "视频翻译", "同传", "同声传译", "captions", "bilingual", "live captions", "subtitles", "meeting"])

    static let convert = ToolCommand(id: "convert", title: String(localized: "格式转换"), subtitle: String(localized: "图片转 JPG / PNG / HEIC、压缩缩小；视频转 MP4、压缩、转 GIF；会带上访达里选中的文件"), icon: "arrow.triangle.2.circlepath",
                                     aliases: ["转换格式", "压缩图片", "压缩视频", "图片压缩", "视频压缩", "图片转换", "视频转换", "转 jpg", "转 mp4", "heic", "heic 转 jpg", "mov 转 mp4",
                                               "convert", "converter", "compress", "resize", "image convert", "video convert", "permute"])

    static let scanQR = ToolCommand(id: "scanQR", title: String(localized: "扫二维码"), subtitle: String(localized: "框选屏幕上的二维码，打开链接或复制内容"), icon: "qrcode.viewfinder",
                                    aliases: ["扫码", "识别二维码", "二维码识别", "扫一扫", "条形码", "qr", "qrcode", "qr code", "scan", "barcode", "saoma"])

    static let pickColor = ToolCommand(id: "pickColor", title: String(localized: "取色"), subtitle: String(localized: "点一下复制屏幕上的颜色，⇧ 换 HEX、RGB、HSL、OKLCH"), icon: "eyedropper",
                                       aliases: ["颜色", "取色器", "拾色器", "吸管", "屏幕取色", "色值", "color", "colour", "color picker", "pick color", "eyedropper", "hex", "rgb", "hsl", "oklch"])

    static let kill = ToolCommand(id: "kill", title: String(localized: "结束进程"), subtitle: String(localized: "输入 kill 加名字或端口号，比如 kill 3000"), icon: "xmark.octagon",
                                  aliases: ["kill", "强制退出", "强制结束", "退出应用", "杀进程", "端口", "force quit", "quit app", "process", "port"])

    /// 这些命令打开的是 Knot 设置窗口（两步验证码没有账号时也是去设置页）
    static let opensSettingsWindow: Set<String> = [settings.id, twoFactor.id]

    static let all = [capture, record, captureTranslate, pickColor, scanQR, inputTranslate, clipboard, twoFactor, meetingCaptions, convert, keepAwake, pomodoro, kill, menuBarItems, settings]
}
