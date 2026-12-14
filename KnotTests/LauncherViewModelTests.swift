import Testing
import Foundation
@testable import Knot

@MainActor
struct LauncherViewModelTests {
    private func app(_ name: String, _ file: String? = nil) -> AppEntry {
        let file = file ?? name
        return AppEntry(name: name, url: URL(fileURLWithPath: "/Applications/\(file).app"), bundleID: "test.\(file)",
                        keys: AppEntry.keys(name: name, fileName: file))
    }
    private func usage() -> UsageStore { UsageStore(defaults: UserDefaults(suiteName: "jt-lvm-\(UUID().uuidString)")!) }

    @Test func emptyQueryHasNoItems() {
        let vm = LauncherViewModel(apps: [app("Safari")], usage: usage())
        vm.query = "   "
        #expect(vm.items.isEmpty)
    }

    @Test func calcRowComesFirstAndTranslateIsLast() {
        let vm = LauncherViewModel(apps: [app("Calculator")], usage: usage())
        vm.query = "2*3"
        #expect(vm.items.first == .calc("6"))
        #expect(vm.items.last == .translate("2*3"))
    }

    @Test func appsMatchAndTranslateIsLast() {
        let vm = LauncherViewModel(apps: [app("Safari"), app("备忘录", "Notes"), app("Slack")], usage: usage())
        vm.query = "bwl"
        #expect(vm.items.first == .app(app("备忘录", "Notes")))
        #expect(vm.items.last == .translate("bwl"))
        #expect(vm.selection == 0)
    }

    @Test func usageBreaksTies() {
        var u = usage()
        u.record("/Applications/Slack.app", at: Date())
        let vm = LauncherViewModel(apps: [app("Slides"), app("Slack")], usage: u)
        vm.query = "sl"
        #expect(vm.items.first == .app(app("Slack")))
    }

    @Test func atMostNineApps() {
        let apps = (0..<20).map { app("App\($0)") }
        let vm = LauncherViewModel(apps: apps, usage: usage())
        vm.query = "app"
        #expect(vm.items.filter { if case .app = $0 { true } else { false } }.count == 9)
    }

    @Test func moveSelectionClamps() {
        let vm = LauncherViewModel(apps: [app("Safari")], usage: usage())
        vm.query = "saf"
        vm.move(-1)
        #expect(vm.selection == 0)
        vm.move(5)
        #expect(vm.selection == vm.items.count - 1)
    }
}
