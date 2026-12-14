import Testing
import AppKit
import SwiftUI
@testable import Knot

@MainActor
struct LauncherSizeTests {
    /// 标准 = Raycast 默认 750×474；大、特大整体等比放大（窗口 + 字号）
    @Test func sizesScaleFromRaycastDefault() {
        #expect(LauncherSize.standard.scale == 1.0)
        #expect(LauncherSize.standard.panelSize == CGSize(width: 750, height: 474))
        #expect(LauncherSize.large.scale == 1.15)
        #expect(LauncherSize.large.panelSize == CGSize(width: 862, height: 545))
        #expect(LauncherSize.xlarge.scale == 1.3)
        #expect(LauncherSize.xlarge.panelSize == CGSize(width: 975, height: 616))
    }

    @Test func defaultIsLargeAndPersists() {
        let d = UserDefaults(suiteName: "launcher-size-\(UUID())")!
        #expect(AppSettings(defaults: d).launcherSize == .large)
        AppSettings(defaults: d).launcherSize = .xlarge
        #expect(AppSettings(defaults: d).launcherSize == .xlarge)
    }

    @Test func scaledValuesFollowFactor() {
        let old = UIScale.factor
        defer { UIScale.factor = old }
        UIScale.factor = 1.3
        #expect(UIScale.s(10) == 13)
    }
}

@MainActor
struct LauncherPanelSizeTests {
    @Test func panelUsesConfiguredSize() {
        let old = UIScale.factor
        defer { UIScale.factor = old }
        let c = LauncherController(home: { EmptyView() }, detail: { _, _ in EmptyView() })
        c.size = .xlarge
        c.show()
        #expect(c.panelFrame?.size == CGSize(width: 975, height: 616))
        c.size = .standard     // 换尺寸后下次打开按新尺寸
        c.close()
        c.show()
        #expect(c.panelFrame?.size == CGSize(width: 750, height: 474))
        c.close()
    }
}
