import Testing
@testable import Knot

/// 启动器、翻译窗口的深色毛玻璃：背后是白色网页时也要够暗，白字才看得清
struct FrostedBackgroundTests {
    /// 实测深色 hudWindow 毛玻璃压在白底上约 0.63 灰；叠上一层深色后要压到 0.35 以下，压在深色桌面上也别黑成一块（不低于 0.08）
    @Test func darkEnoughOverWhite() {
        func mix(_ under: Double) -> Double { FrostedBackground.tintWhite * FrostedBackground.tintOpacity + under * (1 - FrostedBackground.tintOpacity) }
        #expect(mix(0.63) <= 0.35)
        #expect(mix(0.15) >= 0.08)
    }
}
