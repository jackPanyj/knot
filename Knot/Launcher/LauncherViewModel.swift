import Foundation

enum LauncherItem: Equatable, Identifiable {
    case app(AppEntry)
    /// Knot 自己的功能（截图、录屏…）
    case command(ToolCommand)
    case calc(String)
    case currency(CurrencyResult)
    case unit(UnitResult)
    case otp(OTPAccount)
    /// 搜名字时的提示：这个账号有两步验证码，回车改成「2fa 名字」
    case otpHint(title: String, query: String)
    case translate(String)
    case askAI(String)
    /// 接着上一段对话问
    case continueAI(String)
    /// 文件或文件夹（输入路径，或按文件名搜到的）
    case file(FileHit)
    /// 输入「qr 内容」「二维码 内容」：生成二维码
    case qr(String)
    /// 输入颜色值：换成另一种写法
    case color(ColorFormat, RGBA)
    /// 输入「kill」：结束 App 或命令行程序
    case kill(KillTarget)
    /// kill 模式里的一句说明，按回车没反应
    case killNote(String)

    var id: String {
        switch self {
        case .app(let a): "app:" + a.id
        case .command(let c): "cmd:" + c.id
        case .calc(let v): "calc:" + v
        case .currency(let c): "cur:\(c.amountText)\(c.from)\(c.to)"
        case .unit(let u): "unit:\(u.amountText)\(u.fromSymbol)\(u.toSymbol)"
        case .otp(let a): "otp:\(a.id)"
        case .otpHint(_, let q): "otphint:\(q)"
        case .translate(let t): "tr:" + t
        case .askAI(let t): "ai:" + t
        case .continueAI(let t): "aic:" + t
        case .file(let f): "file:" + f.url.path
        case .qr(let t): "qr:" + t
        case .color(let f, _): "color:" + f.rawValue
        case .kill(let t): "kill:" + t.id
        case .killNote: "killnote"
        }
    }
}

/// 启动器窗口里显示的是首页（小组件）还是某个详情页
enum LauncherRoute: Equatable {
    case home
    /// 某个插件的详情页
    case plugin(id: String, title: String)
    /// 问 AI 的回答页
    case ai(question: String)
    var title: String {
        switch self {
        case .home: "Knot"
        case .plugin(_, let title): title
        case .ai: String(localized: "问 AI")
        }
    }
}

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var query = "" {
        didSet {
            pendingKill = nil
            // 在详情页打字：回到首页显示搜索结果（回答页里打字是追问，不跳）
            if case .ai = route {} else if route != .home, !query.isEmpty { route = .home }
            recompute()
        }
    }
    /// 详情页里选中的那一行（0 = 最新一天）
    @Published var detailIndex = 0
    @Published private(set) var items: [LauncherItem] = []
    @Published var selection = 0
    @Published var route: LauncherRoute = .home {
        didSet {
            if case .ai = route { return }
            ai.cancel()
            if case .ai = oldValue { recompute() }   // 回答页里不算搜索结果，退回来要补上，不然是一页空白
        }
    }
    @Published var ai = QuickAIState()
    /// 底部临时提示（比如没配 AI 时按 Tab），几秒后自动消失
    @Published var notice: String?
    /// 各功能当前的快捷键（命令 id → 显示文字），每次打开启动器时刷新
    @Published var commandHotkeys: [String: String] = [:]
    var apps: [AppEntry] { didSet { refresh() } }
    var rates: CurrencyRates? { didSet { refresh() } }
    var usage: UsageStore
    private let now: () -> Date
    /// 按文件名搜文件（Spotlight）；结果晚到，回调里带上当时的查询
    var fileSearch: ((String, @escaping ([FileHit]) -> Void) -> Void)?
    /// 两步验证账号搜索（输入 2fa / 账号名）
    var otpSearch: (String) -> [OTPAccount] = { _ in [] }
    /// 按名字找两步验证账号（用来给提示行）
    var otpNameSearch: (String) -> [OTPAccount] = { _ in [] }

    /// 「两步验证码」命令：有账号就把输入框改成「2fa 」进入验证码模式；没有账号返回 false（调用方去打开设置页）
    func enterTwoFactorMode() -> Bool {
        guard !otpSearch("2fa").isEmpty else { return false }
        query = "2fa "
        return true
    }

    // MARK: 结束进程

    /// 读进程列表（后台线程读，读完回主线程）
    var loadProcesses: ((@escaping (ProcessSnapshot) -> Void) -> Void)?
    /// 只在 kill 模式里留着，离开就清掉
    private var processes: ProcessSnapshot?
    private var loadingProcesses = false

    struct PendingKill: Equatable { let id: String; let force: Bool }
    /// 已经按过一次、等着按第二次的那一行
    @Published var pendingKill: PendingKill? {
        didSet { if pendingKill == nil, oldValue != nil { notice = nil } }   // 「再按一次」的提示跟着走
    }
    /// 刚让它退出的那一行：这时候不接着结束别的
    @Published private(set) var endingID: String?
    /// 过了两秒还没退的：不挡着别的操作，退掉了那一行自己消失
    @Published private(set) var waitingIDs: Set<String> = []

    /// 结束它并等到有结果，然后刷新列表。show：没能结束时的提示
    func end(_ t: KillTarget, force: Bool, with killer: ProcessKiller, show: (String) -> Void) async {
        endingID = t.id
        var slow = false
        let outcome = await killer.end(t, force: force) { slow = true; endingID = nil; waitingIDs.insert(t.id) }
        if slow { waitingIDs.remove(t.id) } else { endingID = nil }
        knotLog("end process: app=\(t.isApp) count=\(t.processes.count) force=\(force) \(outcome)")
        // 等的时候已经去干别的了：不拿旧的结果打扰，也不盖掉「再按一次」的提示
        if let text = t.text(for: outcome), endingID == nil, pendingKill == nil, KillQuery.parse(query) != nil { show(text) }
        reloadProcesses()
    }

    /// 能不能动手。强制结束、一次结束一组、输入的数字只对上 PID，第一次返回 false，再来一次才行；
    /// 没往下选时的第一行，如果是只输入 kill、或按目录找到了好几个，也一样：免得顺手一个回车，把占内存最多的 App、正在干活的 claude 关了
    func confirmKill(_ t: KillTarget, force: Bool) -> Bool {
        let several = items.count { if case .kill = $0 { true } else { false } } > 1
        let untouched = selection == 0 && (KillQuery.parse(query) == "" || (t.byPlace && several))
        let p = PendingKill(id: t.id, force: force)
        if !(force || untouched || t.matchedPID != nil || (!t.isApp && t.processes.count > 1)) || pendingKill == p {
            pendingKill = nil
            return true
        }
        pendingKill = p
        return false
    }

    /// 一组同名的程序，还没展开
    func canExpand(_ t: KillTarget) -> Bool { t.isGroup && KillQuery.parse(query)?.lowercased() != t.title.lowercased() }

    /// 重新读一遍进程。选中的那一行没了，就停在原来的位置
    func reloadProcesses() {
        loadProcesses? { [weak self] snapshot in
            guard let self else { return }
            self.loadingProcesses = false
            guard self.route == .home, KillQuery.parse(self.query) != nil else { return }
            let place = self.processes == nil ? nil : (id: self.selected?.id, index: self.selection)
            self.processes = snapshot
            self.recompute()
            guard let place else { return }
            let last = self.items.lastIndex { if case .kill = $0 { true } else { false } } ?? 0
            self.selection = self.items.firstIndex { $0.id == place.id } ?? min(place.index, last)
        }
    }

    private var fileHits: [FileHit] = []
    private var fileHitsQuery = ""
    /// 后台列好的外接盘、网络盘目录
    private var pathHits: (query: String, hits: [FileHit]) = ("", [])
    /// 输入的是路径（/ 或 ~ 开头）
    var isPathQuery: Bool { PathQuery.isPath(query.trimmingCharacters(in: .whitespaces)) }

    init(apps: [AppEntry], usage: UsageStore, now: @escaping () -> Date = Date.init) {
        self.apps = apps
        self.usage = usage
        self.now = now
    }

    /// 数据晚到（汇率、App 列表）时重算：已经往下选了，就还停在那一项上
    private func refresh() {
        let keep = selection > 0 ? selected?.id : nil
        recompute()
        if let keep, let i = items.firstIndex(where: { $0.id == keep }) { selection = i }
    }

    private func recompute() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let killFilter = route == .home ? KillQuery.parse(q) : nil
        if killFilter == nil { processes = nil }
        else if processes == nil, !loadingProcesses, loadProcesses != nil {
            loadingProcesses = true
            reloadProcesses()
        }
        if case .ai = route { items = []; selection = 0; return }
        guard !q.isEmpty else { items = []; selection = 0; return }
        // 路径：只列文件
        if PathQuery.isPath(q) {
            selection = 0
            guard PathQuery.maySlow(q) else { items = PathQuery.hits(q).map { .file($0) }; return }
            // 外接盘、网络盘可能要等很久，放到后台列
            items = q == pathHits.query ? pathHits.hits.map { .file($0) } : []
            if q != pathHits.query {
                Task {
                    let hits = await Task.detached { PathQuery.hits(q) }.value
                    guard self.query.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
                    self.pathHits = (q, hits)
                    self.recompute()
                }
            }
            return
        }
        if q != fileHitsQuery { fileHits = [] }
        if q.count >= 2, killFilter == nil, q != fileHitsQuery, let search = fileSearch {
            search(q) { [weak self] hits in
                guard let self, self.query.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
                self.fileHitsQuery = q
                self.fileHits = hits
                let keep = self.selected?.id
                self.recompute()
                if let keep, let i = self.items.firstIndex(where: { $0.id == keep }) { self.selection = i }
            }
        }
        var out: [LauncherItem] = []
        if let killFilter, let processes {
            let list = KillList.make(killFilter, in: processes)
            out += list.targets.map { .kill($0) }
            if let note = list.note { out.append(.killNote(note)) }
        }
        if let content = QRQuery.parse(q) { out.append(.qr(content)) }
        if let c = ColorConversion.formats(for: q) { out += c.formats.map { .color($0, c.color) } }
        if let c = CurrencyQuery.parse(q) { out.append(.currency(CurrencyResult(query: c, rates: rates))) }
        else if let u = UnitConversion.convert(q) { out.append(.unit(u)) }
        if let v = Calculator.evaluate(q) { out.append(.calc(Calculator.format(v))) }
        // 两步验证码：只有输入 2fa 这类关键词（可以加空格再筛选）才出，排第一
        out += otpSearch(q).map { LauncherItem.otp($0) }
        let t = now()
        let ranked = apps.compactMap { app -> (AppEntry, Int)? in
            guard let s = AppEntry.bestScore(query: q, keys: app.keys) else { return nil }
            return (app, s + usage.boost(app.id, now: t))
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name.count < $1.0.name.count }
        // Knot 自己的命令：至少 2 个字，且匹配得不比最好的应用差，才排在应用前面（和分组显示顺序一致）
        if q.count >= 2 {
            let bestApp = ranked.first.map { AppEntry.bestScore(query: q, keys: $0.0.keys) ?? 0 } ?? Int.min
            let inTwoFactor = TwoFactorStore.isListAllQuery(q)
            let commands = ToolCommands.all.compactMap { c -> (ToolCommand, Int)? in
                if inTwoFactor, c.id == ToolCommands.twoFactor.id { return nil }
                if killFilter != nil, c.id == ToolCommands.kill.id { return nil }
                guard let s = AppEntry.bestScore(query: q, keys: c.keys), s >= bestApp else { return nil }
                return (c, s)
            }
            .sorted { $0.1 > $1.1 }
            out += commands.prefix(3).map { .command($0.0) }
        }
        out += ranked.prefix(9).map { .app($0.0) }
        if q == fileHitsQuery { out += fileHits.map { .file($0) } }
        if !TwoFactorStore.isListAllQuery(q) {
            let named = otpNameSearch(q)
            if let first = named.first {
                let title = named.count == 1 ? first.title : String(localized: "\(first.title) 等 \(named.count) 个账号")
                out.append(.otpHint(title: title, query: q))
            }
        }
        out.append(.askAI(q))
        if !ai.history.isEmpty { out.append(.continueAI(q)) }
        out.append(.translate(q))
        items = out
        selection = 0
    }

    func move(_ delta: Int) {
        guard !items.isEmpty else { return }
        pendingKill = nil
        selection = min(max(selection + delta, 0), items.count - 1)
    }

    func moveDetail(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        detailIndex = min(max(detailIndex + delta, 0), count - 1)
    }

    var selected: LauncherItem? { items.indices.contains(selection) ? items[selection] : nil }

    /// 第 n 个 App 结果（⌘1～⌘9）
    func app(at n: Int) -> AppEntry? {
        let apps = items.compactMap { if case .app(let a) = $0 { a } else { nil } }
        return apps.indices.contains(n - 1) ? apps[n - 1] : nil
    }

    func recordLaunch(_ app: AppEntry) { usage.record(app.id, at: now()) }

    /// 问 AI（新对话）：切到回答页，流式显示。modelTitle / stream 为空 = 没配模型
    func ask(_ question: String, modelTitle: String?, stream: AsyncThrowingStream<String, Error>?) {
        ai.cancel()
        ai = QuickAIState(turns: [], modelTitle: modelTitle ?? "")
        start(question, stream: stream)
    }

    /// 在回答页里追问
    func followUp(_ question: String, stream: AsyncThrowingStream<String, Error>?) {
        guard !ai.isLoading else { return }
        start(question, stream: stream)
    }

    /// 关掉再打开启动器后，接着上一段对话问
    func continueConversation(_ question: String, stream: AsyncThrowingStream<String, Error>?) {
        ai.cancel()
        start(question, stream: stream)
    }

    private func start(_ question: String, stream: AsyncThrowingStream<String, Error>?) {
        ai.turns.append(QuickAIState.Turn(question: question))
        let index = ai.turns.count - 1
        if route != .ai(question: ai.question) { route = .ai(question: ai.question) }
        query = ""
        guard let stream else {
            ai.state = .failed(String(localized: "还没有可用的 AI 模型，在设置 → AI 里添加服务并选默认模型"))
            return
        }
        ai.task = Task { [weak self] in
            do {
                for try await text in stream {
                    try Task.checkCancellation()
                    self?.ai.turns[index].answer = text
                }
                try Task.checkCancellation()
                self?.ai.turns[index].state = .done
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self?.ai.turns[index].state = .failed(error.localizedDescription)
            }
        }
    }
}

/// 「qr 内容」「qrcode 内容」「二维码 内容」：前缀后面的内容拿去生成二维码
enum QRQuery {
    static func parse(_ q: String) -> String? {
        for prefix in ["qr ", "qrcode ", "二维码 ", "二维码：", "二维码:"] where q.lowercased().hasPrefix(prefix) {
            let rest = q.dropFirst(prefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
            return rest.isEmpty ? nil : rest
        }
        return nil
    }
}
