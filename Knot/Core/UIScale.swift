import SwiftUI

/// 启动器窗口大小：标准 = Raycast 默认 750×474；大、特大把窗口和字号一起等比放大
enum LauncherSize: String, CaseIterable, Identifiable {
    case standard, large, xlarge
    var id: String { rawValue }

    var scale: CGFloat {
        switch self {
        case .standard: 1.0
        case .large: 1.15
        case .xlarge: 1.3
        }
    }

    var panelSize: CGSize {
        CGSize(width: (750 * scale).rounded(), height: (474 * scale).rounded())
    }

    var title: String {
        switch self {
        case .standard: String(localized: "标准")
        case .large: String(localized: "大")
        case .xlarge: String(localized: "特大")
        }
    }
}

/// 启动器（含小组件、详情页、问 AI）里的字号和固定尺寸都乘这个系数。
/// 只在主线程改（重建启动器窗口前），视图渲染时读。
enum UIScale {
    nonisolated(unsafe) static var factor: CGFloat = 1
    static func s(_ v: CGFloat) -> CGFloat { v * factor }
}

extension Font {
    /// 跟着启动器大小缩放的 .system(size:)
    static func ks(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: size * UIScale.factor, weight: weight, design: design)
    }
}

/// 界面语言：跟随系统 / 简体中文 / English。改了要重启 Knot 才生效（写的是本 App 的 AppleLanguages）
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, chinese, english
    var id: String { rawValue }

    /// 这次启动用的语言。第一次读到就定下来，所以启动时要先读一次
    static let atLaunch = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .system

    var code: String? {
        switch self {
        case .system: nil
        case .chinese: "zh-Hans"
        case .english: "en"
        }
    }
}
