import SwiftUI

/// 账号头像：彩色圆角方块 + 首字母，同一个名字永远同一个颜色
struct OTPAvatar: View {
    let account: OTPAccount
    var size: CGFloat = 28

    static let palette: [Color] = [
        Color(red: 0.35, green: 0.55, blue: 0.98), Color(red: 0.95, green: 0.45, blue: 0.35), Color(red: 0.30, green: 0.75, blue: 0.55),
        Color(red: 0.70, green: 0.45, blue: 0.95), Color(red: 0.98, green: 0.65, blue: 0.25), Color(red: 0.25, green: 0.72, blue: 0.85),
        Color(red: 0.92, green: 0.40, blue: 0.62), Color(red: 0.55, green: 0.60, blue: 0.70),
    ]

    static func letter(for name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "#"
    }

    static func colorIndex(for name: String) -> Int {
        // 简单稳定的哈希（Swift 的 hashValue 每次启动都不一样）
        let h = name.lowercased().unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        return Int(h % UInt32(palette.count))
    }

    var body: some View {
        let key = account.issuer.isEmpty ? account.name : account.issuer
        RoundedRectangle(cornerRadius: size * 0.28)
            .fill(Self.palette[Self.colorIndex(for: key)].gradient)
            .frame(width: size, height: size)
            .overlay(Text(Self.letter(for: key)).font(.system(size: size * 0.5, weight: .bold, design: .rounded)).foregroundStyle(.white))
    }
}

/// 剩余时间的小圆环：>10 秒绿色，6~10 秒橙色，≤5 秒红色
struct OTPCountdown: View {
    enum Level { case normal, soon, urgent }
    let remaining: Int
    let period: Int
    var size: CGFloat = 16

    static func level(remaining: Int) -> Level { remaining <= 5 ? .urgent : remaining <= 10 ? .soon : .normal }

    static func color(_ l: Level) -> Color {
        switch l {
        case .normal: .green
        case .soon: .orange
        case .urgent: .red
        }
    }

    var body: some View {
        let c = Self.color(Self.level(remaining: remaining))
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 2.2)
            Circle().trim(from: 0, to: CGFloat(remaining) / CGFloat(period))
                .stroke(c, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .help(String(localized: "\(remaining) 秒后更新"))
    }
}

/// 验证码文字：等宽数字、中间空一格，快过期时变红
struct OTPCodeText: View {
    let code: String
    let remaining: Int
    var size: CGFloat = 18

    var body: some View {
        Text(TOTP.grouped(code))
            .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
            .tracking(1)
            .foregroundStyle(OTPCountdown.level(remaining: remaining) == .urgent ? Color.red : Color.primary)
            .contentTransition(.numericText())
    }
}

/// 启动器里的一行：头像 + 发行方 / 账号 · 验证码 · 倒计时，每秒刷新
struct OTPRow: View {
    let account: OTPAccount
    let selected: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = TOTP.remaining(at: ctx.date, period: account.period)
            HStack(spacing: 10) {
                OTPAvatar(account: account, size: UIScale.s(22))
                Text(account.title).font(.ks(size: 13.5))
                Text(account.subtitle).font(.ks(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                OTPCodeText(code: account.code(at: ctx.date), remaining: left, size: UIScale.s(17))
                OTPCountdown(remaining: left, period: account.period)
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(40))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        }
    }
}
