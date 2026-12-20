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
        let five = QuotaHistory.stats(store.history, agent: agent, group: group, window: "5h", days: DayAxis.span())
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

            if agent.hasFiveHourWindow {
                FiveHourColumn(cycles: five.cycles, color: agent.color, caption: fiveHourCaption(five))
            } else {
                Text(L.t("No 5-hour limit")).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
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

/// The x-axis both Stats charts share, so a day sits in the same place in each: the last 14 calendar days, today
/// included, from midnight 13 days ago to tonight's midnight. Faint lines mark each midnight.
enum DayAxis {
    static let days = 14

    static func bounds(now: Date) -> (from: Date, to: Date) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        return (cal.date(byAdding: .day, value: -(days - 1), to: today)!, cal.date(byAdding: .day, value: 1, to: today)!)
    }

    /// Where a moment falls, as a fraction of the chart width (0 = left edge, 1 = tonight's midnight).
    static func position(_ date: Date, now: Date) -> Double {
        let b = bounds(now: now)
        return date.timeIntervalSince(b.from) / b.to.timeIntervalSince(b.from)
    }

    /// The midnights between the days.
    static func midnights(now: Date) -> [Double] {
        let from = bounds(now: now).from
        return (1..<days).map { position(Calendar.current.date(byAdding: .day, value: $0, to: from)!, now: now) }
    }

    /// The gap kept between neighbouring bars, in points.
    static let spacing: CGFloat = 2

    /// Where thin bars of `width` go so that none touches the next: each starts at its own position (fractions of
    /// the chart, in any order), and a bar that would come within `gap` of a newer one moves left. The newest bar
    /// stays put, but never past the right edge. Returns the positions in the order given.
    static func pack(_ froms: [Double], width: Double, gap: Double) -> [Double] {
        var out = froms
        var limit = 1.0
        for (n, i) in froms.indices.sorted(by: { froms[$0] < froms[$1] }).reversed().enumerated() {
            out[i] = min(froms[i], limit - width - (n == 0 ? 0 : gap))
            limit = out[i]
        }
        return out
    }

    /// How far back the charts reach, in days, for the numbers under them.
    static func span(now: Date = Date()) -> Double { now.timeIntervalSince(bounds(now: now).from) / 86400 }

    /// The faint 100% line, baseline and midnight lines behind both charts.
    struct Grid: View {
        let now: Date
        var body: some View {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    VStack(spacing: 0) {
                        Rectangle().fill(Theme.track.opacity(0.6)).frame(height: 1)
                        Spacer(minLength: 0)
                        Rectangle().fill(Theme.track).frame(height: 1)
                    }
                    ForEach(DayAxis.midnights(now: now), id: \.self) { x in
                        Rectangle().fill(Theme.track.opacity(0.6))
                            .frame(width: 1, height: geo.size.height)
                            .offset(x: geo.size.width * x)
                    }
                }
            }
        }
    }
}

/// 5-hour windows on the shared 14-day axis. Each bar sits where its window started, so idle time shows as gaps and
/// bars move left day by day. Height is the peak share used. The running window is dimmed.
struct WindowBars: View {
    let cycles: [WindowRecord]
    let color: Color
    var hovered: Binding<WindowRecord?> = .constant(nil)
    /// 5-hour bars are 1/36 of the chart wide: about 3 pt in the popover.
    static let maxBars = 36

    static func barWidth(_ chartWidth: CGFloat, spacing: CGFloat = 2) -> CGFloat {
        min(10, max(3, (chartWidth - spacing * CGFloat(maxBars - 1)) / CGFloat(maxBars)))
    }

    /// Where each window sits, as fractions of the chart width (see `DayAxis`).
    struct Span: Equatable {
        var record: WindowRecord
        var from: Double
        var to: Double
    }

    static func spans(_ cycles: [WindowRecord], now: Date) -> [Span] {
        cycles.compactMap { c in
            let from = max(0, DayAxis.position(c.start, now: now))
            let to = min(1, DayAxis.position(c.resetsAt, now: now))
            return to > from ? Span(record: c, from: from, to: to) : nil
        }
    }

    /// The bars as drawn: each starts where its window started and is `barWidth` wide, kept inside the chart.
    /// Back-to-back windows would touch, so a bar that would come within `spacing` of the next one moves left,
    /// leaving a small gap.
    static func drawn(_ spans: [Span], chartWidth: CGFloat, spacing: CGFloat = DayAxis.spacing) -> [Span] {
        guard chartWidth > 0 else { return [] }
        let width = Double(barWidth(chartWidth, spacing: spacing) / chartWidth)
        let froms = DayAxis.pack(spans.map(\.from), width: width, gap: Double(spacing / chartWidth))
        return zip(spans, froms).map { Span(record: $0.record, from: $1, to: $1 + width) }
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
                    DayAxis.Grid(now: context.date)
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

    private static let day: DateFormatter = {
        let f = DateFormatter(); f.locale = L.locale; f.setLocalizedDateFormatFromTemplate("Md"); return f
    }()
    private static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = L.locale; f.setLocalizedDateFormatFromTemplate("HHmm"); return f
    }()

    /// "11/30 08:59": a short day and time, without the "at" some locales put between them.
    static func startText(_ date: Date) -> String { "\(day.string(from: date)) \(time.string(from: date))" }

    /// "11/30 08:59–13:59 · 92%". The end is only a time: a window lasts 5 hours.
    static func describe(_ c: WindowRecord) -> String {
        let used = Int((c.peakUsed * 100).rounded())
        let range = "\(startText(c.start))–\(time.string(from: c.resetsAt))"
        return c.isCurrent ? L.f("%1$@ · %2$d%% so far", range, used) : "\(range) · \(used)%"
    }
}

/// Tokens used per 5-hour window over the last two weeks, from each agent's local logs.
struct TokenStatsView: View {
    @EnvironmentObject var store: Store
    let picker: AnyView
    private let columns = [GridItem(.fixed(150), spacing: 16), GridItem(.flexible(), spacing: 16), GridItem(.fixed(132))]

    var body: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: columns, alignment: .leading) {
                picker
                Text(L.t("Tokens per 5 hours · last 14 days"))
                Text(L.t("Last 7 days"))
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 12)

            ForEach(store.agents) { agent in
                Group { if agent.countsTokens { row(agent) } else { uncountedRow(agent) } }
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    /// As tall as the same agent's row in Quota use, which has no chart either.
    private func uncountedRow(_ agent: AgentKind) -> some View {
        LazyVGrid(columns: columns, alignment: .leading) {
            HStack(spacing: 8) {
                Monogram(agent: agent)
                Text(agent.name).font(.system(size: 12, weight: .bold))
            }
            Text(L.t("No token counts in its logs")).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
            VStack(alignment: .leading, spacing: 4) {
                Text("—").font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(Theme.textMuted)
                Text(verbatim: " ").font(.system(size: 11))
            }
        }
        .padding(12)
    }

    /// Same shape as the quota rows (28 pt bars plus a caption line), so switching views never resizes the popover.
    private func row(_ agent: AgentKind) -> some View {
        let week = store.tokens.week(agent)
        let previous = store.tokens.week(agent, weeksBack: 1)
        return LazyVGrid(columns: columns, alignment: .leading) {
            HStack(spacing: 8) {
                Monogram(agent: agent)
                Text(agent.name).font(.system(size: 12, weight: .bold))
            }

            TokenColumn(windows: store.tokens.windows[agent] ?? [], color: agent.color, caption: Self.caption(week))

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

/// The token chart and its caption. Hovering a bar shows that window's tokens and cache hit in the caption line.
struct TokenColumn: View {
    let windows: [TokenWindow]
    let color: Color
    let caption: String
    @State private var hovered: TokenWindow?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TokenBars(windows: windows, color: color, hovered: $hovered)
                .frame(height: 28)
            ChartCaption(summary: caption, hovered: hovered.map(TokenBars.describe))
        }
    }
}

/// Tokens per 5-hour window on the shared 14-day axis, drawn like the quota bars: each sits where its window
/// started, as thin as a quota bar. The faded bar is the window's total; the solid part inside it is cache
/// reads, so a 99% cache hit fills almost the whole bar.
struct TokenBars: View {
    let windows: [TokenWindow]
    let color: Color
    var hovered: Binding<TokenWindow?> = .constant(nil)

    struct Placed: Equatable {
        var window: TokenWindow
        var from: Double
        var to: Double
    }

    /// The windows on the chart, as fractions of its width, with a gap between neighbours.
    static func placed(_ windows: [TokenWindow], now: Date, chartWidth: CGFloat) -> [Placed] {
        guard chartWidth > 0 else { return [] }
        let shown = windows.filter { DayAxis.position($0.end, now: now) > 0 && DayAxis.position($0.start, now: now) < 1 }
        let width = Double(WindowBars.barWidth(chartWidth) / chartWidth)
        let froms = DayAxis.pack(shown.map { max(0, DayAxis.position($0.start, now: now)) },
                                 width: width, gap: Double(DayAxis.spacing / chartWidth))
        return zip(shown, froms).map { Placed(window: $0, from: $1, to: $1 + width) }
    }

    /// The window under a point on the chart.
    static func window(at x: Double, in placed: [Placed]) -> TokenWindow? {
        placed.last { x >= $0.from && x <= $0.to }?.window
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            GeometryReader { geo in
                let w = geo.size.width
                let placed = Self.placed(windows, now: context.date, chartWidth: w)
                let top = max(1, placed.map(\.window.tally.total).max() ?? 1)
                let scale = geo.size.height / CGFloat(top)
                ZStack(alignment: .bottomLeading) {
                    DayAxis.Grid(now: context.date)
                    ForEach(placed, id: \.window.start) { p in
                        bar(p.window.tally, width: w * (p.to - p.from), scale: scale)
                            .opacity(hovered.wrappedValue == nil || hovered.wrappedValue == p.window ? 1 : 0.45)
                            .offset(x: w * p.from)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt): hovered.wrappedValue = Self.window(at: pt.x / max(1, w), in: placed)
                    case .ended: hovered.wrappedValue = nil
                    }
                }
            }
        }
    }

    private func bar(_ t: TokenTally, width: CGFloat, scale: CGFloat) -> some View {
        let total = max(2, CGFloat(t.total) * scale)
        let cached = min(total, CGFloat(t.cacheRead) * scale)
        return ZStack(alignment: .bottom) {
            color.opacity(0.35)
            color.frame(height: cached)
        }
        .frame(width: width, height: total)
        .clipShape(RoundedRectangle(cornerRadius: 1.5))
    }

    /// "11/30 08:59 · 39.2M · 92% cached": when the window started (as the quota hover says it), its
    /// tokens and cache hit.
    static func describe(_ w: TokenWindow) -> String {
        let hit = w.tally.cacheHitRate.map { L.f(" · %d%% cached", Int(($0 * 100).rounded())) } ?? ""
        return "\(WindowBars.startText(w.start)) · \(Fmt.tokens(w.tally.total))" + hit
    }
}
