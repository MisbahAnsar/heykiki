import SwiftUI
import NudgeCore

struct NoticeView: View {
    let notice: IslandNotice
    let layout: IslandLayout
    let attached: Bool
    let actions: IslandActions

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                icon
                VStack(alignment: .leading, spacing: 1) {
                    Text(notice.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white)
                        .truncationMode(.middle)
                    if !notice.subtitle.isEmpty {
                        Text(notice.subtitle).font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.55))
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                if let start = notice.countdownTo {
                    // Live countdown (meetings). Ticks once a second only while this notice is on screen.
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(MeetingLinks.countdown(to: start, now: ctx.date))
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(start.timeIntervalSince(ctx.date) <= 60 ? Color.orange : Color.white.opacity(0.85))
                            .contentTransition(.numericText(countsDown: true))
                    }
                    .fixedSize()
                } else if !notice.accessory.isEmpty {
                    Text(notice.accessory)
                        .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(tint == .white ? Color.white.opacity(0.85) : tint)
                        .fixedSize()
                }
                if let title = notice.buttonTitle, notice.action != nil {
                    Button(title) { actions.noticeAction(notice) }
                        .buttonStyle(NoticeButtonStyle())
                        .fixedSize()
                }
            }
            if let progress = notice.progress {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule().fill(Color.white.opacity(0.9))
                            .frame(width: max(4, g.size.width * min(1, max(0, progress))))
                    }
                }
                .frame(height: 4)
                .padding(.leading, 34)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, attached ? layout.notchInset + 2 : 0)
        .padding(.bottom, notice.progress != nil ? 8 : 0)
        .frame(height: layout.size.height)
    }

    @ViewBuilder private var icon: some View {
        if let path = notice.iconPath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .interpolation(.high)
                .frame(width: 26, height: 26)
        } else {
            Image(systemName: notice.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Circle().fill(tint.opacity(0.16)))
        }
    }

    private var tint: Color {
        switch notice.tone {
        case .positive: return .green
        case .warning: return .orange
        case .neutral: return .white
        }
    }
}

private struct NoticeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .frame(height: 24)
            .background(Capsule().fill(Color.green.opacity(configuration.isPressed ? 0.55 : 0.8)))
            .contentShape(Capsule())
    }
}
