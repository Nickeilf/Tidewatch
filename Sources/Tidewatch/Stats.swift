import SwiftUI

enum StatsMode: String, CaseIterable {
    case windows, tokens
    static let key = "statsMode"
    var label: String { self == .windows ? L.t("Quota use") : L.t("Tokens") }
}

/// Stats tab: quota windows used (Windows) or tokens used per day (Tokens).
struct StatsView: View {
    @AppStorage(StatsMode.key) private var mode = StatsMode.windows
    @Environment(\.statsModeOverride) private var override

    var body: some View {
        let current = override ?? mode
        // The switch sits in the empty first cell of the column headings.
        let picker = AnyView(ModePicker(mode: $mode, current: current))
        switch current {
        case .windows: WindowStatsView(picker: picker)
        case .tokens: TokenStatsView(picker: picker)
        }
    }
}

/// Small two-way switch under the tabs, styled like them but smaller.
struct ModePicker: View {
    @Binding var mode: StatsMode
    let current: StatsMode

    var body: some View {
        HStack(spacing: 2) {
            ForEach(StatsMode.allCases, id: \.self) { m in
                let on = m == current
                Button { mode = m } label: {
                    Text(m.label)
                        .font(.system(size: 11, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Theme.text : Theme.textTab)
                        .padding(.horizontal, 10)
                        .frame(height: 20)
                        .background(on ? Theme.controlOn : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Theme.control, in: RoundedRectangle(cornerRadius: 7))
    }
}

private struct StatsModeOverrideKey: EnvironmentKey { static let defaultValue: StatsMode? = nil }

extension EnvironmentValues {
    /// Forces a Stats mode, for README images.
    var statsModeOverride: StatsMode? {
        get { self[StatsModeOverrideKey.self] }
        set { self[StatsModeOverrideKey.self] = newValue }
    }
}

/// How much of each 5-hour window and each week was actually used.
struct WindowStatsView: View {
    @EnvironmentObject var store: Store
    let picker: AnyView
    private let columns = [GridItem(.fixed(150), spacing: 16), GridItem(.flexible(), spacing: 16), GridItem(.fixed(132))]

    var body: some View {
        let groups = QuotaHistory.groups(store.history)
        VStack(spacing: 8) {
            if groups.isEmpty {
                picker.frame(maxWidth: .infinity, alignment: .leading)
                Text(L.t("No history yet. Tidewatch saves every quota window as it runs, so the first bars appear within a few minutes."))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            } else {
                LazyVGrid(columns: columns, alignment: .leading) {
                    picker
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
    static let maxBars = 36
    private var maxBars: Int { Self.maxBars }

    /// Bar width for a chart this wide. The token bars use it too, so both Stats views look alike.
    static func barWidth(_ chartWidth: CGFloat, spacing: CGFloat = 2) -> CGFloat {
        min(10, max(3, (chartWidth - spacing * CGFloat(maxBars - 1)) / CGFloat(maxBars)))
    }

    var body: some View {
        GeometryReader { geo in
            let shown = Array(cycles.suffix(maxBars))
            let spacing: CGFloat = 2
            let width = Self.barWidth(geo.size.width)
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

/// Tokens used per day over the last two weeks, from each agent's local logs.
struct TokenStatsView: View {
    @EnvironmentObject var store: Store
    let picker: AnyView
    private let columns = [GridItem(.fixed(150), spacing: 16), GridItem(.flexible(), spacing: 16), GridItem(.fixed(132))]

    var body: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: columns, alignment: .leading) {
                picker
                Text(L.t("Tokens per day · last 14 days"))
                Text(L.t("Last 7 days"))
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 12)

            ForEach(AgentKind.allCases) { agent in
                row(agent)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    /// Same shape as the quota rows (28 pt bars plus a caption line), so switching views never resizes the popover.
    private func row(_ agent: AgentKind) -> some View {
        let series = store.tokens.series(agent, count: 14)
        let week = store.tokens.week(agent)
        let previous = store.tokens.week(agent, weeksBack: 1)
        return LazyVGrid(columns: columns, alignment: .leading) {
            HStack(spacing: 8) {
                Monogram(agent: agent)
                Text(agent.name).font(.system(size: 12, weight: .bold))
            }

            VStack(alignment: .leading, spacing: 6) {
                DayBars(series: series, color: agent.color)
                    .frame(height: 28)
                Text(Self.caption(week))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.tokens(week.total))
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundStyle(week.total == 0 ? Theme.textMuted : Theme.text)
                    Text(L.t("tokens")).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                }
                Text(Self.comparison(week.total, previous.total))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .help(L.f("%1$@ cached · %2$@ input · %3$@ output",
                      Fmt.tokens(week.cached), Fmt.tokens(week.input), Fmt.tokens(week.output)))
        }
        .padding(12)
    }

    /// "Cache hit 92% · avg 39M/day" over the last 7 days.
    static func caption(_ week: TokenTally) -> String {
        guard week.total > 0 else { return L.t("No tokens in the last 7 days") }
        let base = L.f("Avg %@/day", Fmt.tokens(week.total / 7))
        guard let hit = week.cacheHitRate else { return base }
        return L.f("Cache hit %d%%", Int((hit * 100).rounded())) + " · " + base
    }

    /// "Prev 7d 72.8M · +12%"
    static func comparison(_ now: Int, _ before: Int) -> String {
        let base = L.f("Prev 7d %@", Fmt.tokens(before))
        guard before > 0, now > 0 else { return base }
        let change = Int((Double(now - before) / Double(before) * 100).rounded())
        return base + " · " + (change >= 0 ? "+\(change)%" : "\(change)%")
    }
}

/// One bar per day, newest on the right, sized like the quota bars. The solid part is fresh tokens
/// (input, cache writes, output); the faded part on top is cache reads, so the share of faded shows the cache hit rate.
struct DayBars: View {
    let series: [(day: Date, tally: TokenTally)]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 2
            let width = WindowBars.barWidth(geo.size.width, spacing: spacing)
            let top = max(1, series.map(\.tally.total).max() ?? 1)
            let scale = geo.size.height / CGFloat(top)
            ZStack(alignment: .bottomTrailing) {
                VStack(spacing: 0) {
                    Rectangle().fill(Theme.track.opacity(0.6)).frame(height: 1)
                    Spacer(minLength: 0)
                    Rectangle().fill(Theme.track).frame(height: 1)
                }
                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(Array(series.enumerated()), id: \.offset) { _, d in
                        bar(d.tally, width: width, scale: scale)
                            .help(Self.tooltip(d.day, d.tally))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bar(_ t: TokenTally, width: CGFloat, scale: CGFloat) -> some View {
        if t.total == 0 {
            RoundedRectangle(cornerRadius: 1.5).fill(Theme.track).frame(width: width, height: 2)
        } else {
            let fresh = CGFloat(t.total - t.cacheRead) * scale
            let cached = CGFloat(t.cacheRead) * scale
            VStack(spacing: 0) {
                color.opacity(0.35).frame(height: cached)
                color.frame(height: fresh)
            }
            .frame(width: width, height: max(2, fresh + cached))
            .clipShape(RoundedRectangle(cornerRadius: 1.5))
        }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter(); f.locale = L.locale; f.setLocalizedDateFormatFromTemplate("EEEMMMd"); return f
    }()

    static func tooltip(_ day: Date, _ t: TokenTally) -> String {
        let hit = t.cacheHitRate.map { L.f(" · cache hit %d%%", Int(($0 * 100).rounded())) } ?? ""
        return L.f("%1$@: %2$@ tokens (%3$@ cache reads)", formatter.string(from: day), Fmt.tokens(t.total), Fmt.tokens(t.cacheRead)) + hit
    }
}
