import Foundation

/// 系统会在 applicationDidFinishLaunching 之前就把 knot:// 网址送来（`knot capture` 把 Knot 启动起来时），
/// 那时各功能还没接好：先存着，接好了再处理
struct URLInbox {
    private var ready = false
    private var waiting: [URL] = []

    /// 返回现在就该处理的
    mutating func receive(_ urls: [URL]) -> [URL] {
        if ready { return urls }
        waiting += urls
        return []
    }

    /// 各功能接好了：返回之前存下的
    mutating func open() -> [URL] {
        ready = true
        defer { waiting = [] }
        return waiting
    }
}
