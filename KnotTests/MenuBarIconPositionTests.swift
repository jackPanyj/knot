import Foundation
import Testing
@testable import Knot

@MainActor
struct MenuBarIconPositionTests {
    /// Knot 图标以前没起名（系统叫它 Item-0），改名时把用户拖好的位置带过去，只带一次
    @Test func migratesUnnamedPosition() {
        let name = "knot.menubar.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        d.set(334, forKey: "NSStatusItem Preferred Position Item-0")
        MenuBarController.migrateIconPosition(d)
        #expect(d.double(forKey: "NSStatusItem Preferred Position Knot") == 334)
        d.set(10, forKey: "NSStatusItem Preferred Position Item-0")
        MenuBarController.migrateIconPosition(d)
        #expect(d.double(forKey: "NSStatusItem Preferred Position Knot") == 334)
    }
}
