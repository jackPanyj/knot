import Foundation
import Carbon.HIToolbox
import Combine

/// 所有设置项，存 UserDefaults（API key 除外，见 Keychain）
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings(defaults: .standard)

    static let defaultHotkeys: [HotkeyAction: KeyCombo] = [
        .capture: KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | cmdKey)),
        .record: KeyCombo(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | cmdKey)),
        .selectionTranslate: KeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(optionKey)),
        .captureTranslate: KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(optionKey)),
        .inputTranslate: KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(optionKey)),
        .clipboard: KeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(optionKey)),
        // 默认 ⌥Space：⌘Space 一般被 Spotlight 占着（和 Raycast、Alfred 一样）。老用户没改过的保留 ⌘Space，见 init
        .launcher: KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)),
        .pinClipboard: KeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | cmdKey)),
        .togglePins: KeyCombo(keyCode: UInt32(kVK_ANSI_H), modifiers: UInt32(controlKey | cmdKey)),
    ]

    static let defaultExcludedBundleIDs = [
        "com.apple.keychainaccess", "com.apple.Passwords",
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
    ]

    private let defaults: UserDefaults

    @Published var hotkeys: [HotkeyAction: KeyCombo] { didSet { save(hotkeys, "hotkeys") } }
    @Published var saveDirectory: URL { didSet { defaults.set(saveDirectory.path, forKey: "saveDirectory") } }
    @Published var captureWindowShadow: Bool { didSet { defaults.set(captureWindowShadow, forKey: "captureWindowShadow") } }
    /// 框选区域的截图加阴影（复制 / 保存时）
    @Published var captureRegionShadow: Bool { didSet { defaults.set(captureRegionShadow, forKey: "captureRegionShadow") } }
    @Published var captureCorner: CaptureCorner { didSet { defaults.set(captureCorner.rawValue, forKey: "captureCorner") } }
    @Published var captureBackground: CaptureBackground { didSet { defaults.set(captureBackground.rawValue, forKey: "captureBackground") } }
    /// 取色复制的格式，⇧ 切换，记住上次用的
    @Published var colorFormat: ColorFormat { didSet { defaults.set(colorFormat.rawValue, forKey: "colorFormat") } }
    @Published var beautifyPreset: BeautifyPreset { didSet { defaults.set(beautifyPreset.rawValue, forKey: "beautifyPreset") } }
    /// 钉到桌面的小组件（位置、在不在最上层）
    @Published var pinnedWidgets: [PinnedWidget] { didSet { save(pinnedWidgets, "pinnedWidgets") } }
    /// 每天自动去 GitHub 看有没有新版本
    @Published var autoCheckUpdates: Bool { didSet { defaults.set(autoCheckUpdates, forKey: "autoCheckUpdates") } }
    @Published var skippedUpdateVersion: String? { didSet { defaults.set(skippedUpdateVersion, forKey: "skippedUpdateVersion") } }
    /// 已经看过（提示过）的最新一份崩溃报告的时间
    /// 「更新内容」看到哪个版本了
    var lastSeenVersion: String? {
        get { defaults.string(forKey: "lastSeenVersion") }
        set { defaults.set(newValue, forKey: "lastSeenVersion") }
    }
    /// 之前用过 Knot（不是第一次打开）：有这些记录之一就算
    var hasUsedBefore: Bool {
        ["lastCrashSeen", "hotkeys", "widgetLayout", "lastSeenVersion"].contains { defaults.object(forKey: $0) != nil }
    }

    var lastCrashSeen: Date? {
        get { defaults.object(forKey: "lastCrashSeen") as? Date }
        set { defaults.set(newValue, forKey: "lastCrashSeen") }
    }
    var lastUpdateCheck: Date? {
        get { defaults.object(forKey: "lastUpdateCheck") as? Date }
        set { defaults.set(newValue, forKey: "lastUpdateCheck") }
    }
    @Published var clipboardMaxItems: Int { didSet { defaults.set(clipboardMaxItems, forKey: "clipboardMaxItems") } }
    @Published var clipboardMaxDays: Int { didSet { defaults.set(clipboardMaxDays, forKey: "clipboardMaxDays") } }
    @Published var clipboardExcludedBundleIDs: [String] { didSet { defaults.set(clipboardExcludedBundleIDs, forKey: "clipboardExcludedBundleIDs") } }
    @Published var clipboardPaused: Bool { didSet { defaults.set(clipboardPaused, forKey: "clipboardPaused") } }
    @Published var translationServices: [TranslationServiceConfig] { didSet { save(translationServices, "translationServices") } }
    @Published var aiProviders: [AIProvider] { didSet { save(aiProviders, "aiProviders") } }
    /// 启动器里问 AI 用的模型
    @Published var quickAIModel: AIModelRef? { didSet { save(quickAIModel, "quickAIModel") } }
    /// 问 AI 的自定义规则（类似 Raycast 的 Custom Instructions），只用于问 AI，不影响翻译
    @Published var aiInstructions: String { didSet { defaults.set(aiInstructions, forKey: "aiInstructions") } }
    /// 问 AI 时附带 ~/.claude/CLAUDE.md（大，默认关）
    @Published var aiIncludeClaudeMD: Bool { didSet { defaults.set(aiIncludeClaudeMD, forKey: "aiIncludeClaudeMD") } }
    @Published var recordSystemAudio: Bool { didSet { defaults.set(recordSystemAudio, forKey: "recordSystemAudio") } }
    @Published var recordMicrophone: Bool { didSet { defaults.set(recordMicrophone, forKey: "recordMicrophone") } }
    /// 启动器首页的卡片顺序（nil = 还没设过，按默认）
    @Published var widgetLayout: [String]? { didSet { defaults.set(widgetLayout, forKey: "widgetLayout") } }
    /// 见过的插件脚本（移除过的不会自动回来）
    @Published var knownPlugins: [String] { didSet { defaults.set(knownPlugins, forKey: "knownPlugins") } }
    /// 每张小组件选的尺寸（小 / 中 / 大），没设过的用默认
    @Published var widgetSizes: [String: String] { didSet { defaults.set(widgetSizes, forKey: "widgetSizes") } }
    /// 按 id 改一个 AI 服务；已经删掉的就不管（网络请求回来时可能已经不在了）
    func updateProvider(_ id: UUID, _ change: (inout AIProvider) -> Void) {
        guard let i = aiProviders.firstIndex(where: { $0.id == id }) else { return }
        change(&aiProviders[i])
    }
    func widgetSize(_ id: String) -> WidgetSize { widgetSizes[id].flatMap(WidgetSize.init(rawValue:)) ?? WidgetSize.defaultSize(for: id) }
    func setWidgetSize(_ s: WidgetSize, for id: String) { widgetSizes[id] = s.rawValue }
    /// 天气卡的城市（中英文都行）
    @Published var weatherCity: String { didSet { defaults.set(weatherCity, forKey: "weatherCity") } }
    /// Retina 屏录出来缩到 1 倍像素（文件小很多，看着几乎没区别）
    @Published var recordDownscale: Bool { didSet { defaults.set(recordDownscale, forKey: "recordDownscale") } }
    /// 录屏时在录制区域右下角放摄像头小窗
    @Published var recordWebcam: Bool { didSet { defaults.set(recordWebcam, forKey: "recordWebcam") } }
    @Published var captionDirection: CaptionDirection { didSet { defaults.set(captionDirection.rawValue, forKey: "captionDirection") } }
    @Published var launcherSize: LauncherSize { didSet { defaults.set(launcherSize.rawValue, forKey: "launcherSize") } }
    @Published var appLanguage: AppLanguage {
        didSet {
            defaults.set(appLanguage.rawValue, forKey: "appLanguage")
            if let code = appLanguage.code { defaults.set([code], forKey: "AppleLanguages") } else { defaults.removeObject(forKey: "AppleLanguages") }
        }
    }
    /// 录屏时在点击处画圈
    @Published var recordShowClicks: Bool { didSet { defaults.set(recordShowClicks, forKey: "recordShowClicks") } }
    /// 允许 `knot capture --full`、`knot record --full` 不用人点就截、录整个屏幕。默认关
    @Published var allowCLICapture: Bool { didSet { defaults.set(allowCLICapture, forKey: "allowCLICapture") } }
    /// 录屏前倒计时秒数，0 = 不倒计时
    @Published var recordCountdown: Int { didSet { defaults.set(recordCountdown, forKey: "recordCountdown") } }
    /// 手动指定的目标语言（BCP-47，如 "en"），nil 表示自动
    @Published var targetLanguageOverride: String? { didSet { defaults.set(targetLanguageOverride, forKey: "targetLanguageOverride") } }
    @Published var launchAtLogin: Bool { didSet { defaults.set(launchAtLogin, forKey: "launchAtLogin") } }

    init(defaults: UserDefaults, timeZone: TimeZone = .current) {
        self.defaults = defaults
        let decoded = Self.loadHotkeys(defaults)
        var h = Self.defaultHotkeys.merging(decoded ?? [:]) { _, stored in stored }
        // 启动器默认从 ⌘Space 改成 ⌥Space 之前就在用的人：没改过快捷键的保留 ⌘Space，并存下来
        // 新用户第一次启动时记下来，免得以后有了使用记录被当成老用户
        let startedOnOptionSpace = defaults.bool(forKey: "launcherStartedOnOptionSpace")
        let keepCommandSpace = decoded == nil && !startedOnOptionSpace
            && (defaults.bool(forKey: LegacyMigration.copiedKey) || defaults.object(forKey: "launcherUsage") != nil)
        if decoded == nil, !keepCommandSpace { defaults.set(true, forKey: "launcherStartedOnOptionSpace") }
        if keepCommandSpace { h[.launcher] = KeyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(cmdKey)) }
        hotkeys = h
        saveDirectory = defaults.string(forKey: "saveDirectory").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        captureWindowShadow = defaults.bool(forKey: "captureWindowShadow")
        captureRegionShadow = defaults.bool(forKey: "captureRegionShadow")
        captureCorner = CaptureCorner(rawValue: defaults.string(forKey: "captureCorner") ?? "") ?? .none
        captureBackground = CaptureBackground(rawValue: defaults.string(forKey: "captureBackground") ?? "") ?? .transparent
        colorFormat = ColorFormat(rawValue: defaults.string(forKey: "colorFormat") ?? "") ?? .hex
        beautifyPreset = BeautifyPreset(rawValue: defaults.string(forKey: "beautifyPreset") ?? "") ?? .mist
        // 天气卡已经并进日历卡，钉住的天气卡不再显示
        pinnedWidgets = (Self.load(defaults, "pinnedWidgets") ?? []).filter { $0.id != BuiltinWidget.weather.id }
        autoCheckUpdates = defaults.object(forKey: "autoCheckUpdates") as? Bool ?? true
        skippedUpdateVersion = defaults.string(forKey: "skippedUpdateVersion")
        clipboardMaxItems = defaults.object(forKey: "clipboardMaxItems") as? Int ?? 1000
        clipboardMaxDays = defaults.object(forKey: "clipboardMaxDays") as? Int ?? 30
        clipboardExcludedBundleIDs = defaults.stringArray(forKey: "clipboardExcludedBundleIDs") ?? Self.defaultExcludedBundleIDs
        clipboardPaused = defaults.bool(forKey: "clipboardPaused")
        var services: [TranslationServiceConfig] = Self.load(defaults, "translationServices") ?? TranslationServiceConfig.defaults
        // 不再提供 Google 翻译（网页版接口，不稳定）：老设置里的去掉
        services.removeAll { $0.kind == .google }
        var providers: [AIProvider] = Self.load(defaults, "aiProviders") ?? []
        var quick: AIModelRef? = Self.load(defaults, "quickAIModel")
        if !defaults.bool(forKey: "migratedAIProviders") {
            (services, providers) = Self.migrateToProviders(services, providers)
            if quick == nil {
                let claude = providers.first { $0.kind == .claudeSubscription }
                quick = claude.map { AIModelRef(providerID: $0.id, model: "sonnet") }
                    ?? providers.first.flatMap { p in p.models.first.map { AIModelRef(providerID: p.id, model: $0) } }
            }
            defaults.set(true, forKey: "migratedAIProviders")
        }
        aiInstructions = defaults.string(forKey: "aiInstructions") ?? String(localized: "始终使用中文回复。")
        aiIncludeClaudeMD = defaults.bool(forKey: "aiIncludeClaudeMD")
        recordSystemAudio = defaults.bool(forKey: "recordSystemAudio")
        recordMicrophone = defaults.bool(forKey: "recordMicrophone")
        recordCountdown = defaults.object(forKey: "recordCountdown") as? Int ?? 3
        recordShowClicks = defaults.object(forKey: "recordShowClicks") as? Bool ?? true
        allowCLICapture = defaults.bool(forKey: "allowCLICapture")
        recordDownscale = defaults.object(forKey: "recordDownscale") as? Bool ?? true
        widgetLayout = defaults.stringArray(forKey: "widgetLayout")
        knownPlugins = defaults.stringArray(forKey: "knownPlugins") ?? []
        widgetSizes = defaults.dictionary(forKey: "widgetSizes") as? [String: String] ?? [:]
        // 留空 = 自动定位。以前按时区猜出来存下的（比如中国大陆都成了 Shanghai）当作没填，改回自动定位
        let savedCity = defaults.string(forKey: "weatherCity") ?? ""
        weatherCity = savedCity == WeatherWidget.oldGuess(timeZone) ? "" : savedCity
        recordWebcam = defaults.bool(forKey: "recordWebcam")
        launcherSize = LauncherSize(rawValue: defaults.string(forKey: "launcherSize") ?? "") ?? .large
        captionDirection = CaptionDirection(rawValue: defaults.string(forKey: "captionDirection") ?? "") ?? .enToZh
        appLanguage = AppLanguage(rawValue: defaults.string(forKey: "appLanguage") ?? "") ?? .system
        translationServices = services
        aiProviders = providers
        quickAIModel = quick
        targetLanguageOverride = defaults.string(forKey: "targetLanguageOverride")
        launchAtLogin = defaults.object(forKey: "launchAtLogin") as? Bool ?? true
        // 迁移结果落盘（didSet 在 init 里不触发）
        save(translationServices, "translationServices")
        save(aiProviders, "aiProviders")
        save(quickAIModel, "quickAIModel")
        if keepCommandSpace { save(hotkeys, "hotkeys") }
    }

    /// 2026-12-14：老的翻译服务各自带 key / 地址，迁成「AI 服务 + AI 翻译」；沿用 UUID，钥匙串里的 key 不用搬
    static func migrateToProviders(_ services: [TranslationServiceConfig], _ existing: [AIProvider]) -> ([TranslationServiceConfig], [AIProvider]) {
        var providers = existing
        let migrated: [TranslationServiceConfig] = services.map { s in
            let kind: AIProvider.Kind
            switch s.kind {
            case .claudeCLI: kind = .claudeSubscription
            case .openAICompatible: kind = .openAICompatible
            case .anthropic: kind = .anthropic
            default: return s
            }
            if !providers.contains(where: { $0.id == s.id }) {
                providers.append(AIProvider(id: s.id, kind: kind, name: s.name, baseURL: s.baseURL ?? kind.defaultBaseURL,
                                            binaryPath: kind == .claudeSubscription ? (s.binaryPath ?? AIProvider.defaultClaudePath) : nil,
                                            models: migratedModels(kind, s.model)))
            }
            var t = TranslationServiceConfig(kind: .ai, name: s.name, model: s.model ?? kind.defaultModels.first, providerID: s.id)
            t.id = s.id
            t.enabled = s.enabled
            return t
        }
        // 新装（或老设置里没有 Claude 订阅）：补一个，问 AI 默认用它
        if !providers.contains(where: { $0.kind == .claudeSubscription }) {
            providers.insert(AIProvider.defaultClaude, at: 0)
        }
        return (migrated, providers)
    }

    /// Claude 订阅保留 haiku / sonnet / opus 再加上原来用的；其他只留原来用的那个
    private static func migratedModels(_ kind: AIProvider.Kind, _ model: String?) -> [String] {
        guard let model, !model.isEmpty else { return kind.defaultModels }
        if kind == .claudeSubscription { return kind.defaultModels.contains(model) ? kind.defaultModels : kind.defaultModels + [model] }
        return [model]
    }

    func provider(_ id: UUID?) -> AIProvider? { aiProviders.first { $0.id == id } }

    /// 所有开着的服务的所有模型，选模型的下拉用
    var modelChoices: [AIModelRef] {
        aiProviders.filter(\.enabled).flatMap { p in p.models.map { AIModelRef(providerID: p.id, model: $0) } }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    /// 快捷键存成 [动作, 组合, 动作, 组合…]（键是枚举的字典，JSONEncoder 就这么写）。
    /// 逐条读，跳过不认识的动作：去掉一个功能后整份解码会失败，用户自己设的快捷键就全变回默认了
    private static func loadHotkeys(_ defaults: UserDefaults) -> [HotkeyAction: KeyCombo]? {
        enum Entry: Decodable {
            case name(String), combo(KeyCombo)
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let s = try? c.decode(String.self) { self = .name(s) } else { self = .combo(try c.decode(KeyCombo.self)) }
            }
        }
        guard let list: [Entry] = load(defaults, "hotkeys") else { return nil }
        var result: [HotkeyAction: KeyCombo] = [:]
        for i in stride(from: 0, to: list.count - 1, by: 2) {
            guard case .name(let name) = list[i], case .combo(let combo) = list[i + 1] else { return nil }
            if let action = HotkeyAction(rawValue: name) { result[action] = combo }
        }
        return result
    }

    private static func load<T: Decodable>(_ defaults: UserDefaults, _ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
