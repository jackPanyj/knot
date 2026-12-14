import Testing
import Foundation
@testable import Knot

struct ProcessTopTests {
    @Test func parsesPS() {
        let text = """
          398  30.3 107376 /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer
         1201  45.0 300000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
         1202  12.5 200000 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)
         1300   0.0   1000 /usr/sbin/cfprefsd
        """
        let rows = ProcessTop.parse(text)
        #expect(rows.count == 4)
        #expect(rows[0].pid == 398 && rows[0].cpu == 30.3 && rows[0].rssKB == 107376)
        #expect(rows[2].path.hasSuffix("Google Chrome Helper (Renderer)"))
    }

    /// 按 App 合并：Chrome 的各种 Helper 都算到「Google Chrome」；不是 App 的用可执行文件名
    @Test func appNames() {
        #expect(ProcessTop.appName("/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper") == "Google Chrome")
        #expect(ProcessTop.appName("/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer") == "WindowServer")
        #expect(ProcessTop.appName("/Users/x/personal/knot/build/Build/Products/Debug/Knot.app/Contents/MacOS/Knot") == "Knot")
    }

    @Test func groupsAndRanks() {
        let rows = [ProcessTop.Row(pid: 1, cpu: 45, rssKB: 300_000, path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
                    ProcessTop.Row(pid: 2, cpu: 12.5, rssKB: 200_000, path: "/Applications/Google Chrome.app/Contents/Frameworks/H.app/Contents/MacOS/H"),
                    ProcessTop.Row(pid: 3, cpu: 30, rssKB: 100_000, path: "/usr/sbin/WindowServer"),
                    ProcessTop.Row(pid: 4, cpu: 0, rssKB: 9_000_000, path: "/Applications/Xcode.app/Contents/MacOS/Xcode")]
        // pid 4 读得到实际占用就用它，读不到用 RSS
        let apps = ProcessTop.group(rows, footprint: { $0 == 4 ? 2_000_000_000 : nil })
        let cpu = ProcessTop.top(apps, by: \.cpu, 2)
        #expect(cpu.map(\.name) == ["Google Chrome", "WindowServer"])
        #expect(cpu[0].cpu == 57.5)
        let mem = ProcessTop.top(apps, by: \.memoryDouble, 1)
        #expect(mem[0].name == "Xcode" && mem[0].memory == 2_000_000_000)
    }
}

struct SystemExtrasTests {
    @Test func batteryText() {
        #expect(BatteryInfo(percent: 100, charging: false, onAC: true, minutesLeft: 0).text == "已充满")
        #expect(BatteryInfo(percent: 86, charging: true, onAC: true, minutesLeft: 80).text == "充电中 · 还需 1:20")
        #expect(BatteryInfo(percent: 54, charging: false, onAC: false, minutesLeft: 190).text == "还能用 3:10")
        #expect(BatteryInfo(percent: 54, charging: false, onAC: false, minutesLeft: nil).text == "使用电池")
        #expect(BatteryInfo(percent: 80, charging: false, onAC: true, minutesLeft: nil).text == "接通电源，未充电")
    }

    @Test func netRateAndInterfaces() {
        var s = NetSampler()
        #expect(s.feed(rx: 1_000, tx: 500, at: Date(timeIntervalSince1970: 0)) == nil)
        let r = s.feed(rx: 2_001_000, tx: 100_500, at: Date(timeIntervalSince1970: 2))
        #expect(r?.down == 1_000_000 && r?.up == 50_000)
        #expect(NetSampler.counts("en0") && NetSampler.counts("en7"))
        #expect(!NetSampler.counts("utun4") && !NetSampler.counts("lo0") && !NetSampler.counts("awdl0") && !NetSampler.counts("bridge0"))
        #expect(Formatters.rate(1_000_000) == "1.0 MB/s")
        #expect(Formatters.rate(80_000) == "80 KB/s")
        #expect(Formatters.rate(300) == "0 KB/s")
    }

    @Test func uptimeText() {
        #expect(Formatters.uptime(3 * 86400 + 4 * 3600) == "已运行 3 天")
        #expect(Formatters.uptime(5 * 3600 + 20 * 60) == "已运行 5 小时")
        #expect(Formatters.uptime(40 * 60) == "已运行 40 分钟")
    }

    @Test func cpuHistoryKeepsLast40() {
        var h = CPUHistory()
        for i in 0..<50 { h.append(Double(i) / 100) }
        #expect(h.values.count == 40)
        #expect(h.values.first == 0.10 && h.values.last == 0.49)
    }

    /// 点系统卡进详情：CPU、内存、磁盘、电池、网络几项，各带排行或数字
    @Test func detailItems() {
        let snap = SystemSnapshot(diskFree: 109 << 30, diskTotal: 460 << 30,
                                  memory: MemoryInfo(used: 24 << 30, total: 32 << 30, pressure: 1, swapMB: 512),
                                  cpu: 0.23, cpuWindowSec: 30, cpuHistory: [0.1, 0.2], battery: BatteryInfo(percent: 86, charging: true, onAC: true, minutesLeft: 80),
                                  net: NetRate(down: 1_000_000, up: 80_000), topCPU: [.init(name: "Google Chrome", cpu: 57.5, memory: 500_000_000)],
                                  topMemory: [.init(name: "Xcode", cpu: 0, memory: 2_000_000_000)], uptime: 3600 * 5)
        let items = SystemDetail.items(snap)
        #expect(items.map(\.title) == ["CPU", "内存", "磁盘", "电池", "网络"])
        #expect(items[0].value == "23%")
        #expect(items[0].table?.rows.first == ["Google Chrome", "58%"])
        #expect(items[1].table?.rows.first == ["Xcode", "1.9 GB"])
        #expect(items[3].value == "86%")
    }
}
