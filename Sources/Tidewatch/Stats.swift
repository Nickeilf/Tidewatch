import SwiftUI

/// Stats tab: how much of each 5-hour window and each week was actually used.
struct StatsView: View {
    @EnvironmentObject var store: Store
    private let columns = [GridItem(.fixed(150), spacing: 16), GridItem(.flexible(), spacing: 16), GridItem(.fixed(132))]

    var body: some View {
        let groups = QuotaHistory.groups(store.history)
        VStack(spacing: 8) {
            if groups.isEmpty {
                Text(L.t("No history yet. Tidewatch saves every quota window as it runs, so the first bars appear within a few minutes."))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            } else {
                LazyVGrid(columns: columns, alignment: .leading) {
                    Color.clear.frame(height: 1)
                    Text(L.t("5-hour windows · last 7 days"))
                    Text(L.t("Weekly"))
                }
                .font(.system(size: 11))
                .foregroundStyle(Theme.textMuted)
                .padding(.horizontal, 12)

                ForEach(groups, id: \.group) { g in
                    row(agent: g.agent, group: g.group, label: g.label)
                        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    private func row(agent: AgentKind, group: String, label: String) -> some View {
        let five = QuotaHistory.stats(store.history, agent: agent, group: group, window: "5h", days: 7)
        let week = QuotaHistory.stats(store.history, agent: agent, group: group, window: "weekly", days: 21)
        return LazyVGrid(columns: columns, alignment: .leading) {
            HStack(spacing: 8) {
                Monogram(agent: agent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(agent.name).font(.system(size: 12, weight: .bold))
                    if !label.isEmpty {
                        Text(label).font(.system(size: 11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                WindowBars(cycles: five.cycles, color: agent.color)
                    .frame(height: 28)
                Text(fiveHourCaption(five))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            VStack(alignment: .leading, spacing: 4) {
                if let current = week.cycles.last(where: \.isCurrent) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(Int((current.peakUsed * 100).rounded()))%")
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                        Text(L.t("used this week")).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                    }
                } else {
                    Text("—").font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(Theme.textMuted)
                }
                Text(week.finished.last.map { L.f("Last week %d%%", Int(($0.peakUsed * 100).rounded())) } ?? L.t("No full week yet"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(12)
    }

    private func fiveHourCaption(_ s: WindowStats) -> String {
        guard let avg = s.averageUsed else {
            return s.cycles.isEmpty ? L.t("No windows yet") : L.t("First window still running")
        }
        let base = L.f("%1$d windows · avg %2$d%%", s.finished.count, Int((avg * 100).rounded()))
        return s.maxedCount > 0 ? base + L.f(" · %d maxed", s.maxedCount) : base
    }
}

/// One bar per window, newest on the right; height is the peak share used. The running window is dimmed.
struct WindowBars: View {
    let cycles: [WindowRecord]
    let color: Color
    private let maxBars = 36

    var body: some View {
        GeometryReader { geo in
            let shown = Array(cycles.suffix(maxBars))
            let spacing: CGFloat = 2
            let width = min(10, max(3, (geo.size.width - spacing * CGFloat(maxBars - 1)) / CGFloat(maxBars)))
            ZStack(alignment: .bottomTrailing) {
                // Faint baseline and 100% line give the bars a scale.
                VStack(spacing: 0) {
                    Rectangle().fill(Theme.track.opacity(0.6)).frame(height: 1)
                    Spacer(minLength: 0)
                    Rectangle().fill(Theme.track).frame(height: 1)
                }
                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, c in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(color.opacity(c.isCurrent ? 0.45 : 1))
                            .frame(width: width, height: max(2, geo.size.height * CGFloat(min(1, c.peakUsed))))
                            .help(Self.tooltip(c))
                    }
                }
            }
        }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter(); f.locale = L.locale; f.setLocalizedDateFormatFromTemplate("MMMdHHmm"); return f
    }()

    static func tooltip(_ c: WindowRecord) -> String {
        "\(formatter.string(from: c.start)) – \(formatter.string(from: c.resetsAt)): \(Int((c.peakUsed * 100).rounded()))%"
    }
}
