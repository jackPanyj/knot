import Foundation

struct LoadState<T: Sendable>: Sendable {
    var value: T?
    var error: String?
    var loading = false
    var updated: Date?
}

struct SystemSnapshot: Equatable, Sendable {
    var diskFree: Int64
    var diskTotal: Int64
    var memory: MemoryInfo
    var cpu: Double?
    var cpuWindowSec: Int
    var cpuHistory: [Double] = []
    var battery: BatteryInfo?
    var net: NetRate?
    var topCPU: [AppUsage] = []
    var topMemory: [AppUsage] = []
    var uptime: TimeInterval = 0
}

/// 一张卡片的状态（插件脚本，或天气 / 日历这类内置卡）
struct PluginState: Identifiable, Sendable {
    var id: String
    var name: String
    var file: PluginFile?
    var builtin: BuiltinWidget?
    var output: PluginOutput?
    var error: String?
    var loading = false
    var updated: Date?
    /// 加载时用的配置（如天气城市）；配置变了就重新加载
    var configKey = ""

    init(file: PluginFile) { id = file.id; name = file.name; self.file = file }
    init(builtin: BuiltinWidget) { id = builtin.id; name = builtin.title; self.builtin = builtin }
}

/// 小组件数据：只在启动器打开时刷新，按插件文件名里的间隔决定要不要重新跑
@MainActor
final class WidgetDataStore: ObservableObject {
    typealias Runner = @Sendable (PluginFile) async throws -> PluginOutput

    @Published private(set) var system: SystemSnapshot?
    @Published private(set) var plugins: [PluginState] = []
    /// 已启用的内置卡（系统卡除外，它是实时读的）
    @Published private(set) var builtins: [PluginState] = []
    /// 首页显示顺序（内置卡 id 或插件文件名）
    @Published private(set) var layout: [String] = []
    /// 设置（启用哪些卡、顺序、天气城市）；测试里不给就是「系统卡 + 全部插件」
    weak var settings: AppSettings?
    typealias BuiltinLoader = @Sendable (BuiltinWidget, String) async throws -> PluginOutput
    private let builtinLoader: BuiltinLoader

    let folder: URL
    private let runner: Runner
    private var sampler = CPUSampler()
    private var cpuTimer: Timer?
    private var liveTimer: Timer?
    /// 上次每个插件的输出：重开 App 后先显示它，后台再刷新
    private let cacheURL: URL?

    static let defaultCacheURL = AppPaths.support.appendingPathComponent("widget-cache.json")
    /// 装了 Claude Code／Codex 时自动把「AI 额度」放上首页（App 里按本机情况设；测试里默认不加，免得读真实环境）
    var autoAddAIQuota = false

    init(folder: URL = PluginFile.folder, runner: @escaping Runner = { try await PluginRunner.run($0) },
         cacheURL: URL? = nil, builtinLoader: @escaping BuiltinLoader = WidgetDataStore.loadBuiltin) {
        self.folder = folder
        self.runner = runner
        self.builtinLoader = builtinLoader
        self.cacheURL = cacheURL
        _ = sampler.read(now: Date(), ticks: SystemStats.cpuTicks())
        // CPU 平均值要有基准：每 15 秒记一次处理器计数（只读几个计数器，开销可以忽略）
        let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sampleCPU() }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        cpuTimer = t
    }

    private var cpu: (usage: Double?, windowSec: Int) = (nil, 0)
    private var history = CPUHistory()
    private var lastTicks: [CPUTicks]?
    private var netSampler = NetSampler()
    private var netRate: NetRate?
    private var topApps: (cpu: [AppUsage], memory: [AppUsage]) = ([], [])
    private var procRunning = false
    private var liveTick = 0
    /// 刚启动还没攒够 15 秒时，先用启动器打开后这几秒的读数
    private var liveBase: (at: Date, ticks: [CPUTicks])?

    /// 每 15 秒：CPU 平均值的基准 + 10 分钟走势 + 网速基准（只读几个计数器，开销可以忽略）
    private func sampleCPU() {
        let ticks = SystemStats.cpuTicks()
        cpu = sampler.read(now: Date(), ticks: ticks, minWindow: 15)
        if let lastTicks { history.append(CPUSampler.usage(from: lastTicks, to: ticks)) }
        lastTicks = ticks
        sampleNet()
    }

    private func sampleNet() {
        let b = NetSampler.bytes()
        if let r = netSampler.feed(rx: b.rx, tx: b.tx, at: Date()) { netRate = r }
    }

    /// 谁在占 CPU / 内存：后台跑一次 ps（约 20 毫秒），只在启动器开着时每 4 秒一次
    private func sampleProcesses() {
        guard !procRunning else { return }
        procRunning = true
        Task {
            let apps = await Task.detached(priority: .utility) { ProcessTop.sample() }.value
            topApps = (ProcessTop.top(apps, by: \.cpu, 8), ProcessTop.top(apps, by: \.memoryDouble, 8))
            procRunning = false
            refreshSystem()
        }
    }

    func refreshSystem() {
        let d = SystemStats.disk()
        var cpuNow = cpu
        if cpuNow.usage == nil, let base = liveBase, Date().timeIntervalSince(base.at) >= 1.5 {
            cpuNow = (CPUSampler.usage(from: base.ticks, to: SystemStats.cpuTicks()), Int(Date().timeIntervalSince(base.at).rounded()))
        }
        system = SystemSnapshot(diskFree: d.free, diskTotal: d.total, memory: SystemStats.memory(), cpu: cpuNow.usage, cpuWindowSec: cpuNow.windowSec,
                                cpuHistory: history.values, battery: BatteryInfo.read(), net: netRate,
                                topCPU: topApps.cpu, topMemory: topApps.memory, uptime: SystemStats.uptime())
    }

    /// 系统卡的详情页（CPU、内存排行等），跟着实时数据变
    private var systemState: PluginState? {
        guard let system else { return nil }
        var s = PluginState(builtin: .system)
        s.output = PluginOutput(title: String(localized: "系统"), pages: [], detail: .init(items: SystemDetail.items(system)))
        s.updated = Date()
        return s
    }

    /// 启动器打开时调用
    /// 钉到桌面的卡：就算不在首页也要刷新；有钉住的卡时启动器关着也继续实时更新
    var pinnedIDs: [String] = [] {
        didSet {
            guard pinnedIDs != oldValue else { return }
            updateLive()
            refreshPlugins()
        }
    }
    private var launcherOpen = false
    /// 要刷新的卡：首页上的 + 钉住的
    private var activeIDs: [String] { visibleIDs + pinnedIDs.filter { !visibleIDs.contains($0) } }

    private func updateLive() {
        if launcherOpen || !pinnedIDs.isEmpty {
            if liveTimer == nil { startLive() }
        } else {
            liveTimer?.invalidate()
            liveTimer = nil
        }
    }

    func appear() {
        launcherOpen = true
        liveTimer?.invalidate()
        liveTimer = nil
        startLive()
        refreshPlugins()
    }

    private func startLive() {
        refreshSystem()
        sampleNet()
        sampleProcesses()
        liveBase = (Date(), SystemStats.cpuTicks())
        let live = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sampleNet()
                self.liveTick += 1
                // 进程排行：启动器开着 4 秒一次；只有钉住的卡时 8 秒一次
                if self.liveTick % (self.launcherOpen ? 2 : 4) == 0 { self.sampleProcesses() }
                self.refreshSystem()
                // 启动器关着、只有钉住的卡：每分钟看一次插件有没有过期
                if !self.launcherOpen, self.liveTick % 30 == 0 { self.refreshPlugins() }
            }
        }
        RunLoop.main.add(live, forMode: .common)
        liveTimer = live
    }

    func disappear() {
        launcherOpen = false
        updateLive()
    }

    func plugin(_ id: String) -> PluginState? {
        if id == BuiltinWidget.system.id { return systemState }
        if id == BuiltinWidget.calendar.id, var s = builtins.first(where: { $0.id == id }) {
            // 日历的详情里每天带上天气
            s.output = s.output.map { CalendarWidget.withWeather($0, weather: builtins.first { $0.id == BuiltinWidget.weather.id }?.output) }
            return s
        }
        return plugins.first { $0.id == id } ?? builtins.first { $0.id == id }
    }

    /// 首页显示的卡：按顺序往 4×2 格子里放，放得下的（插件文件被删了就跳过）
    @Published private(set) var visibleIDs: [String] = []
    /// 首页格子的摆放结果
    @Published private(set) var grid = WidgetGrid()

    nonisolated static func loadBuiltin(_ kind: BuiltinWidget, config: String) async throws -> PluginOutput {
        switch kind {
        case .weather: try await WeatherWidget.load(city: config)
        case .calendar: try await CalendarWidget.load()
        case .aiQuota: try await AIQuota.load()
        case .system, .pomodoro: throw WidgetError.message(String(localized: "系统卡不走这里"))
        }
    }

    private func config(for kind: BuiltinWidget) -> String {
        kind == .weather ? (settings?.weatherCity ?? "") : ""
    }

    /// 重新看一遍文件夹（加了、删了插件都能跟上），过期的按文件名顺序一个一个跑
    func refreshPlugins(force: Bool = false, now: Date = Date()) {
        let files = PluginFile.discover(in: folder)
        let old = Dictionary(uniqueKeysWithValues: plugins.map { ($0.id, $0) })
        let cached = old.isEmpty && builtins.isEmpty ? loadCache() : [:]
        // 启用了哪些卡、什么顺序
        let ids = files.map(\.id)
        if let settings {
            let r = WidgetLayout.resolve(saved: settings.widgetLayout, known: settings.knownPlugins, plugins: ids,
                                         autoAdd: autoAddAIQuota ? [BuiltinWidget.aiQuota.id] : [])
            if settings.widgetLayout != r.layout { settings.widgetLayout = r.layout }
            if settings.knownPlugins != r.known { settings.knownPlugins = r.known }
            layout = r.layout
        } else {
            layout = [BuiltinWidget.system.id] + ids
        }
        let fileIDs = Set(ids)
        let present = layout.filter { BuiltinWidget(id: $0) != nil || fileIDs.contains($0) }
        let st = settings
        grid = WidgetGrid.pack(present) { st?.widgetSize($0) ?? WidgetSize.defaultSize(for: $0) }
        visibleIDs = grid.placements.map(\.id)
        refreshBuiltins(force: force, now: now, cached: cached)
        plugins = files.map { f in
            var s = old[f.id] ?? PluginState(file: f)
            s.file = f
            if s.output == nil, let c = cached[f.id] { s.output = c }   // 先显示上次的，updated 为空所以马上重跑
            return s
        }
        // 只跑首页上显示的插件
        let active = activeIDs
        for i in plugins.indices where active.contains(plugins[i].id) && !plugins[i].loading
            && (force || Self.isStale(updated: plugins[i].updated, interval: plugins[i].file?.interval ?? 300, now: now)) {
            plugins[i].loading = true
        }
        runQueue(now: now)
    }

    /// 要刷新的插件同时跑（每个插件一个进程，各自有超时），谁先好谁先显示
    private func runQueue(now: Date) {
        for p in plugins where p.loading && !running.contains(p.id) {
            guard let file = p.file else { continue }
            running.insert(file.id)
            Task {
                let result: Result<PluginOutput, Error>
                do { result = .success(try await runner(file)) } catch { result = .failure(error) }
                running.remove(file.id)
                guard let i = plugins.firstIndex(where: { $0.id == file.id }) else { return }
                plugins[i].loading = false
                switch result {
                case .success(let out):
                    plugins[i].output = out
                    plugins[i].error = nil
                    plugins[i].updated = now
                    saveCache()
                case .failure(let e):
                    plugins[i].error = e.localizedDescription
                    // 失败一分钟后再试，旧数据继续显示
                    plugins[i].updated = now.addingTimeInterval(-file.interval + 60)
                }
            }
        }
    }

    private var running: Set<String> = []

    /// 天气、日历：过了间隔或配置变了就重新取，各自独立跑
    private func refreshBuiltins(force: Bool, now: Date, cached: [String: PluginOutput]) {
        var kinds = activeIDs.compactMap(BuiltinWidget.init(id:)).filter { $0 != .system && $0 != .pomodoro }
        // 日历卡里显示天气：没单独放天气卡时也要取天气
        if kinds.contains(.calendar), !kinds.contains(.weather) { kinds.append(.weather) }
        let old = Dictionary(uniqueKeysWithValues: builtins.map { ($0.id, $0) })
        builtins = kinds.map { k in
            var s = old[k.id] ?? PluginState(builtin: k)
            if s.output == nil, let c = cached[k.id] { s.output = c }
            return s
        }
        for i in builtins.indices {
            guard let kind = builtins[i].builtin, !builtins[i].loading else { continue }
            let cfg = config(for: kind)
            guard force || builtins[i].configKey != cfg || Self.isStale(updated: builtins[i].updated, interval: kind.interval, now: now)
            else { continue }
            builtins[i].loading = true
            if builtins[i].configKey != cfg, builtins[i].updated != nil { builtins[i].output = nil }  // 换了城市，旧的别显示
            let loader = builtinLoader
            Task {
                let result: Result<PluginOutput, Error>
                do { result = .success(try await loader(kind, cfg)) } catch { result = .failure(error) }
                guard let j = builtins.firstIndex(where: { $0.id == kind.id }) else { return }
                builtins[j].loading = false
                builtins[j].configKey = cfg
                switch result {
                case .success(let out):
                    builtins[j].output = out
                    builtins[j].error = nil
                    builtins[j].updated = now
                    saveCache()
                case .failure(let e):
                    builtins[j].error = e.localizedDescription
                    builtins[j].updated = now.addingTimeInterval(-kind.interval + 60)
                }
            }
        }
    }

    private func loadCache() -> [String: PluginOutput] {
        guard let cacheURL, let data = try? Data(contentsOf: cacheURL) else { return [:] }
        return (try? JSONDecoder().decode([String: PluginOutput].self, from: data)) ?? [:]
    }

    private func saveCache() {
        guard let cacheURL else { return }
        var all: [String: PluginOutput] = [:]
        for p in plugins + builtins { if let o = p.output { all[p.id] = o } }
        guard let data = try? JSONEncoder().encode(all) else { return }
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: cacheURL, options: .atomic)
    }

    /// 过了间隔，或者跨过了零点（按天统计的数据要换天）
    nonisolated static func isStale(updated: Date?, interval: TimeInterval, now: Date) -> Bool {
        guard let updated else { return true }
        if now.timeIntervalSince(updated) >= interval { return true }
        return !Calendar.current.isDate(updated, inSameDayAs: now)
    }
}
