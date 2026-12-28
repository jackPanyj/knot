import Foundation
import Testing
@testable import Knot

/// macOS 27.3 把「辅助功能」权限改名叫「系统与App保护覆盖」，另外的「无障碍」页只列读屏这类 App
struct PermissionNameTests {
    private func name(_ major: Int, _ minor: Int) -> String {
        Permissions.accessibilityName(on: OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0))
    }

    @Test func renamedIn27_3() {
        #expect(name(27, 3) == "系统与App保护覆盖")
        #expect(name(27, 4) == "系统与App保护覆盖")
        #expect(name(28, 0) == "系统与App保护覆盖")
    }

    @Test func oldNameBefore() {
        for v in [(14, 0), (15, 6), (26, 5), (27, 0), (27, 2)] { #expect(name(v.0, v.1) == "辅助功能", "\(v)") }
    }
}
