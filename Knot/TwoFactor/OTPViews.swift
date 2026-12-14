import SwiftUI

/// 剩余时间的小圆环：最后 5 秒变红
struct OTPCountdown: View {
    let remaining: Int
    let period: Int
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 2)
            Circle().trim(from: 0, to: CGFloat(remaining) / CGFloat(period))
                .stroke(remaining <= 5 ? Color.red : Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .help(String(localized: "\(remaining) 秒后更新"))
    }
}

/// 启动器里的一行：发行方 + 账号 · 大号验证码 · 倒计时，每秒刷新
struct OTPRow: View {
    let account: OTPAccount
    let selected: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = TOTP.remaining(at: ctx.date, period: account.period)
            HStack(spacing: 10) {
                Image(systemName: "lock.rotation").font(.ks(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: UIScale.s(22), height: UIScale.s(22)).background(RoundedRectangle(cornerRadius: 5).fill(Color.green.gradient))
                Text(account.title).font(.ks(size: 13.5))
                Text(account.subtitle).font(.ks(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text(TOTP.grouped(account.code(at: ctx.date)))
                    .font(.system(size: UIScale.s(17), weight: .semibold, design: .monospaced))
                    .foregroundStyle(left <= 5 ? Color.red : Color.primary)
                OTPCountdown(remaining: left, period: account.period)
            }
            .padding(.horizontal, 10).frame(height: UIScale.s(42))
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary.opacity(0.1) : .clear))
        }
    }
}
