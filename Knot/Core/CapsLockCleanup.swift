import Foundation

/// 0.9.12 及以前有「把 Caps Lock 当 Hyper 键」的开关：用 hidutil 把 Caps Lock 改成 F18，退出时还原。
/// macOS 27 上还原不了（hidutil 的输出换了格式，读不出来），去掉功能后没人撤的话 Caps Lock 会一直没反应。
/// 所以升级后第一次启动清一次，以后不再管。
enum CapsLockCleanup {
    struct Mapping: Hashable, Sendable {
        var src: UInt64
        var dst: UInt64
    }

    static let settingKey = "capsLockHyper"
    /// HID 用法码：键盘页 0x07 的 Caps Lock → F18
    static let own = Mapping(src: 0x700000039, dst: 0x70000006D)

    /// 读 `hidutil property --get UserKeyMapping` 的输出。以前只有一份列表，macOS 27 是每个键盘设备一份，
    /// 所以不按整体格式解析，只认里面的 { … Dst = 数字; … Src = 数字; … }，重复的只留一个
    static func mappings(in output: String) -> [Mapping] {
        var result: [Mapping] = []
        for block in output.split(separator: "{").dropFirst() {
            let body = block.prefix { $0 != "}" }
            guard let src = number("HIDKeyboardModifierMappingSrc", in: body), let dst = number("HIDKeyboardModifierMappingDst", in: body) else { continue }
            let m = Mapping(src: src, dst: dst)
            if !result.contains(m) { result.append(m) }
        }
        return result
    }

    private static func number(_ key: String, in body: Substring) -> UInt64? {
        guard let r = body.range(of: key) else { return nil }
        return UInt64(body[r.upperBound...].drop { !$0.isNumber }.prefix { $0.isNumber })
    }

    static func json(_ mappings: [Mapping]) -> String {
        let items = mappings.map { #"{"HIDKeyboardModifierMappingSrc":\#($0.src),"HIDKeyboardModifierMappingDst":\#($0.dst)}"# }
        return #"{"UserKeyMapping":[\#(items.joined(separator: ","))]}"#
    }

    /// 只有碰过那个开关的人才有旧设置；没有就什么都不做。hidutil 没跑成时留着旧设置，下次启动再试
    static func runOnce(defaults: UserDefaults = .standard, hidutil: ([String]) -> String? = Self.hidutil) {
        guard defaults.object(forKey: settingKey) != nil else { return }
        guard let output = hidutil(["property", "--get", "UserKeyMapping"]) else { return }
        let current = mappings(in: output)
        if current.contains(own) {
            guard hidutil(["property", "--set", json(current.filter { $0 != own })]) != nil else {
                knotLog("caps lock cleanup failed, will retry next launch", level: "error")
                return
            }
            knotLog("caps lock mapping left by an older version removed")
        }
        defaults.removeObject(forKey: settingKey)
    }

    static func hidutil(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }
}
