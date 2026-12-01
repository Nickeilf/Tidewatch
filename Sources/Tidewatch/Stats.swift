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
                    Text(L.t("5-hour windows · last 14 days"))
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
        let five = QuotaHistory.stats(store.history, agent: agent, group: group, window: "5h", days: WindowBars.days)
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

            FiveHourColumn(cycles: five.cycles, color: agent.color, caption: fiveHourCaption(five))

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

/// The line under a chart. While a bar is hovered it shows that bar's details instead of the summary. It keeps one
/// full line's height either way: shrinking a long line to fit must not make the row (and the popover) shorter.
struct ChartCaption: View {
    let summary: String
    let hovered: String?

    var body: some View {
        ZStack(alignment: .leading) {
            Text(verbatim: "Ag").hidden()
            Text(hovered ?? summary)
                .foregroundStyle(hovered == nil ? Theme.textSecondary : Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .font(.system(size: 11).monospacedDigit())
    }
}

/// The 5-hour chart and its caption. Hovering a bar shows that window's time and peak use in the caption line.
struct FiveHourColumn: View {
    let cycles: [WindowRecord]
    let color: Color
    let caption: String
    @State private var hovered: WindowRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WindowBars(cycles: cycles, color: color, hovered: $hovered)
                .frame(height: 28)
            ChartCaption(summary: caption, hovered: hovered.map { WindowBars.describe($0) })
        }
    }
}

/// 5-hour windows on a timeline of the last 14 days (like the token chart), now at the right edge. Each bar sits where
/// its window started, as wide as a token bar, so idle time shows as gaps and bars move left as time passes.
/// Height is the peak share used. The running window is dimmed.
struct WindowBars: View {
    let cycles: [WindowRecord]
    let color: Color
    var hovered: Binding<WindowRecord?> = .constant(nil)
    static let days: Double = 14
    /// How many bars the token chart fits; it reuses `barWidth` so both Stats views look alike.
    static let maxBars = 36

    static func barWidth(_ chartWidth: CGFloat, spacing: CGFloat = 2) -> CGFloat {
        min(10, max(3, (chartWidth - spacing * CGFloat(maxBars - 1)) / CGFloat(maxBars)))
    }

    /// Where each window sits, as fractions of the chart width (0 = 14 days ago, 1 = now).
    struct Span: Equatable {
        var record: WindowRecord
        var from: Double
        var to: Double
    }

    static func spans(_ cycles: [WindowRecord], now: Date, days: Double = days) -> [Span] {
        let length = days * 86400
        let origin = now.addingTimeInterval(-length)
        return cycles.compactMap { c in
            let from = max(0, c.start.timeIntervalSince(origin) / length)
            let to = min(1, c.resetsAt.timeIntervalSince(origin) / length)
            return to > from ? Span(record: c, from: from, to: to) : nil
        }
    }

    /// The bars as drawn: each starts where its window started and is `barWidth` wide, kept inside the chart.
    /// Back-to-back windows would touch, so a bar that would come within `spacing` of the next one moves left,
    /// leaving the same gap as between token bars.
    static func drawn(_ spans: [Span], chartWidth: CGFloat, spacing: CGFloat = DayBars.spacing) -> [Span] {
        guard chartWidth > 0 else { return [] }
        let width = Double(barWidth(chartWidth, spacing: spacing) / chartWidth)
        let gap = Double(spacing / chartWidth)
        var limit = 1.0   // where the next (newer) bar starts
        var out: [Span] = []
        for s in spans.sorted(by: { $0.from < $1.from }).reversed() {
            let from = min(s.from, limit - width - (out.isEmpty ? 0 : gap))
            out.append(Span(record: s.record, from: from, to: from + width))
            limit = from
        }
        return out.reversed()
    }

    /// The window under a point on the chart; the newest one wins where bars overlap.
    static func record(at x: Double, in spans: [Span]) -> WindowRecord? {
        spans.last { x >= $0.from && x <= $0.to }?.record
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            GeometryReader { geo in
                let w = geo.size.width
                let spans = Self.drawn(Self.spans(cycles, now: context.date), chartWidth: w)
                ZStack(alignment: .bottomLeading) {
                    // Faint 100% line and baseline give the bars a scale; ticks mark midnight.
                    VStack(spacing: 0) {
                        Rectangle().fill(Theme.track.opacity(0.6)).frame(height: 1)
                        Spacer(minLength: 0)
                        Rectangle().fill(Theme.track).frame(height: 1)
                    }
                    ForEach(Self.midnights(now: context.date), id: \.self) { x in
                        Rectangle().fill(Theme.track.opacity(0.6))
                            .frame(width: 1, height: geo.size.height)
                            .offset(x: w * x)
                    }
                    ForEach(spans, id: \.record.resetsAt) { span in
                        let isHovered = hovered.wrappedValue == span.record
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(color.opacity(span.record.isCurrent ? 0.45 : 1))
                            .opacity(hovered.wrappedValue == nil || isHovered ? 1 : 0.45)
                            .frame(width: w * (span.to - span.from),
                                   height: max(2, geo.size.height * CGFloat(min(1, span.record.peakUsed))))
                            .offset(x: w * span.from)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): hovered.wrappedValue = Self.record(at: p.x / max(1, w), in: spans)
                    case .ended: hovered.wrappedValue = nil
                    }
                }
            }
        }
    }

    /// Midnights in the last 14 days, as fractions of the chart width.
    static func midnights(now: Date, days: Double = days) -> [Double] {
        let length = days * 86400
        let origin = now.addingTimeInterval(-length)
        var out: [Double] = []
        var day = Calendar.current.startOfDay(for: now)
        while day > origin {
            out.append(day.timeIntervalSince(origin) / length)
            day = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? origin
        }
        return out.reversed()
    }

    private static let day: DateFormatter = {
        let f = DateFormatter(); f.locale = L.locale; f.setLocalizedDateFormatFromTemplate("MMMd"); return f
    }()
    private static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = L.locale; f.setLocalizedDateFormatFromTemplate("HHmm"); return f
    }()

    /// "Nov 30 08:59–13:59 · 92%". The end is only a time: a window lasts 5 hours.
    static func describe(_ c: WindowRecord) -> String {
        let used = Int((c.peakUsed * 100).rounded())
        let range = "\(day.string(from: c.start)) \(time.string(from: c.start))–\(time.string(from: c.resetsAt))"
        return c.isCurrent ? L.f("%1$@ · %2$d%% so far", range, used) : "\(range) · \(used)%"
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

            DayColumn(series: series, color: agent.color, caption: Self.caption(week))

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

/// The token chart and its caption. Hovering a day shows its tokens and cache hit in the caption line.
struct DayColumn: View {
    let series: [(day: Date, tally: TokenTally)]
    let color: Color
    let caption: String
    @State private var hovered: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DayBars(series: series, color: color, hovered: $hovered)
                .frame(height: 28)
            ChartCaption(summary: caption, hovered: hovered.flatMap { i in
                series.indices.contains(i) ? DayBars.describe(series[i].day, series[i].tally) : nil
            })
        }
    }
}

/// One bar per day, newest on the right, sized like the quota bars. The faded bar is the day's total; the solid part
/// inside it is cache reads, so a 99% cache hit fills almost the whole bar.
struct DayBars: View {
    let series: [(day: Date, tally: TokenTally)]
    let color: Color
    var hovered: Binding<Int?> = .constant(nil)
    static let spacing: CGFloat = 2

    /// The day under a point: bars are right-aligned, `barWidth` wide with `spacing` between them.
    static func index(at x: CGFloat, chartWidth: CGFloat, count: Int, barWidth: CGFloat, spacing: CGFloat = spacing) -> Int? {
        guard count > 0, x <= chartWidth else { return nil }
        let left = chartWidth - (CGFloat(count) * barWidth + CGFloat(count - 1) * spacing)
        let i = Int(((x - left) / (barWidth + spacing)).rounded(.down))
        return (0..<count).contains(i) ? i : nil
    }

    var body: some View {
        GeometryReader { geo in
            let spacing = Self.spacing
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
                    ForEach(Array(series.enumerated()), id: \.offset) { i, d in
                        bar(d.tally, width: width, scale: scale)
                            .opacity(hovered.wrappedValue == nil || hovered.wrappedValue == i ? 1 : 0.45)
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    hovered.wrappedValue = Self.index(at: p.x, chartWidth: geo.size.width, count: series.count, barWidth: width)
                case .ended: hovered.wrappedValue = nil
                }
            }
        }
    }

    @ViewBuilder
    private func bar(_ t: TokenTally, width: CGFloat, scale: CGFloat) -> some View {
        if t.total == 0 {
            RoundedRectangle(cornerRadius: 1.5).fill(Theme.track).frame(width: width, height: 2)
        } else {
            let total = max(2, CGFloat(t.total) * scale)
            let cached = min(total, CGFloat(t.cacheRead) * scale)
            ZStack(alignment: .bottom) {
                color.opacity(0.35)
                color.frame(height: cached)
            }
            .frame(width: width, height: total)
            .clipShape(RoundedRectangle(cornerRadius: 1.5))
        }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter(); f.locale = L.locale; f.setLocalizedDateFormatFromTemplate("MMMd"); return f
    }()

    /// "Nov 30 · 39.2M · cache hit 92%": short enough to fit the column without being cut.
    static func describe(_ day: Date, _ t: TokenTally) -> String {
        let hit = t.cacheHitRate.map { L.f(" · cache hit %d%%", Int(($0 * 100).rounded())) } ?? ""
        return "\(formatter.string(from: day)) · \(Fmt.tokens(t.total))" + hit
    }
}
