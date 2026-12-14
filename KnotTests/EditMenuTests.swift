import Testing
import Foundation
import AppKit
@testable import Knot

@MainActor
struct EditMenuTests {
    /// 没有主菜单时 ⌘V / ⌘C / ⌘A / ⌘Z 在输入框里不生效
    @Test func editMenuHasStandardActions() {
        let menu = MainMenu.make()
        let actions = Set(menu.items.flatMap { $0.submenu?.items ?? [] }.compactMap(\.action).map(NSStringFromSelector))
        for a in ["cut:", "copy:", "paste:", "selectAll:", "undo:"] { #expect(actions.contains(a), "\(a)") }
    }
}

struct EditActionTests {
    @Test func mapsCommandKeys() {
        #expect(MainMenu.editAction(chars: "v", flags: .command) == #selector(NSText.paste(_:)))
        #expect(MainMenu.editAction(chars: "Z", flags: [.command, .shift]) == Selector(("redo:")))
        #expect(MainMenu.editAction(chars: "v", flags: [.command, .option]) == nil)
        #expect(MainMenu.editAction(chars: "1", flags: .command) == nil)
    }
}
