import SwiftUI

/// 番茄钟卡：圆环倒计时 + 这一段是什么 + 今天完成了几个；卡片上直接开始 / 暂停、跳过、停止
struct PomodoroCard: View {
    @ObservedObject var pomodoro: Pomodoro
    /// 钉在桌面上时点哪都是开始 / 暂停，跳过和停止在右键菜单里
    @Environment(\.isPinnedCard) private var pinned
    @Environment(\.widgetFit) private var fit

    var body: some View {
        // 在跑的时候每秒刷新一次；停着不刷
        TimelineView(.periodic(from: .now, by: pomodoro.isRunning ? 1 : 3600)) { ctx in
            let now = ctx.date
            Card(title: BuiltinWidget.pomodoro.title, icon: BuiltinWidget.pomodoro.icon, tint: .red,
                 trailing: String(localized: "今天 \(pomodoro.completedToday(now: now)) 个")) {
                let layout = fit.wide ? AnyLayout(HStackLayout(spacing: 18)) : AnyLayout(VStackLayout(spacing: 10))
                layout {
                    ring(now)
                    controls
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var color: Color { pomodoro.phase == .focus ? .red : .green }

    private func ring(_ now: Date) -> some View {
        let size = UIScale.s(fit.tall ? 120 : 76)
        let line = UIScale.s(fit.tall ? 9 : 7)
        return ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: line)
            if pomodoro.state != .idle {
                // 剩下的部分：越走越短
                Circle().trim(from: 0, to: max(0.001, 1 - pomodoro.progress(now: now)))
                    .stroke(color.gradient, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))   // 不加补间动画：每秒只走零点几度看不出来，加了会每帧重画（启动器关着也不停）
            }
            VStack(spacing: 1) {
                Text(Pomodoro.clock(pomodoro.remaining(now: now)))
                    .font(.ks(size: fit.tall ? 26 : 17, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(pomodoro.state == .idle ? .secondary : .primary)
                Text(Pomodoro.phaseTitle(pomodoro.phase) + (pomodoro.state == .idle ? "" : pomodoro.isRunning ? "" : String(localized: " · 暂停")))
                    .font(.ks(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(width: size, height: size)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            CardButton(icon: pomodoro.isRunning ? "pause.fill" : "play.fill",
                       help: pomodoro.isRunning ? String(localized: "暂停") : pomodoro.state == .idle ? String(localized: "开始") : String(localized: "继续"),
                       prominent: true, tint: color) { pomodoro.toggle() }
            if pomodoro.state != .idle, !pinned {
                CardButton(icon: "forward.end.fill", help: pomodoro.phase == .focus ? String(localized: "跳过，直接休息") : String(localized: "跳过休息"),
                           prominent: false, tint: color) { pomodoro.skip() }
                CardButton(icon: "stop.fill", help: String(localized: "停止"), prominent: false, tint: color) { pomodoro.stop() }
            }
        }
    }
}

/// 卡片上的圆形小按钮（不会触发整张卡的点击）
private struct CardButton: View {
    let icon: String
    let help: String
    let prominent: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.ks(size: prominent ? 13 : 11, weight: .semibold))
                .foregroundStyle(prominent ? Color.white : Color.primary)
                .frame(width: UIScale.s(prominent ? 34 : 28), height: UIScale.s(prominent ? 34 : 28))
                .background(Circle().fill(prominent ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.primary.opacity(0.1))))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
