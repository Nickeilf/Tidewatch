import AppKit
import SwiftUI

// Layout follows the design canvas: one 16pt content edge, a 16pt icon column with text starting at 40pt,
// a 4pt spacing rhythm, and type at 11 / 12 / 13 / 14.

enum Tab { case activity, quota, stats }

struct PopoverView: View {
    @EnvironmentObject var store: Store
    @Environment(\.isSnapshot) private var isSnapshot
    @AppStorage(AppearanceMode.key) private var appearance = AppearanceMode.system
    @State private var tab: Tab

    init(initialTab: Tab = .activity) {
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            Header(tab: $tab)
            switch tab {
            case .activity:
                QuotaStrip()
                ActivityList()
            case .quota:
                QuotaTable()
            case .stats:
                StatsView()
            }
            Footer(tab: tab)
        }
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .background { if !isSnapshot { WindowFitter(appearance: appearance.nsAppearance) } }
        // Pinned to the top: while the window catches up with a new tab's height, the content stays put
        // instead of being centred in the old height, which made tab switches jump.
        .frame(maxHeight: isSnapshot ? nil : .infinity, alignment: .top)
        .background(Theme.surface)
        .foregroundStyle(Theme.text)
        .modifier(SchemeOverride(scheme: isSnapshot ? nil : appearance.colorScheme))
    }
}

/// MenuBarExtra's window grows with its content but never shrinks back, so switching from the
/// taller quota tab to the activity tab left a too-tall window. This measures the content and
/// sets the window to exactly that height, keeping its top edge under the menu bar.
struct WindowFitter: NSViewRepresentable {
    /// nil follows the system; otherwise the popover window is forced light or dark.
    var appearance: NSAppearance?

    func makeNSView(context: Context) -> FitterView { FitterView() }
    func updateNSView(_ view: FitterView, context: Context) {
        view.appearanceSetting = appearance
        view.fit()
    }

    final class FitterView: NSView {
        var appearanceSetting: NSAppearance?

        private var resizing = false

        override func layout() {
            super.layout()
            // Resize in the same pass as the new content's layout, so no frame shows the old height.
            resize()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            fit()
        }

        func fit() {
            DispatchQueue.main.async { [weak self] in self?.resize() }
        }

        private func resize() {
            // This view sits behind the content with the content's exact size.
            guard !resizing, let window else { return }
            // Even mid-resize, any uncovered area shows the popover color instead of see-through.
            if window.appearance != appearanceSetting { window.appearance = appearanceSetting }
            window.backgroundColor = Theme.surfaceNS
            let target = bounds.height
            guard target > 0, abs(window.contentLayoutRect.height - target) > 0.5 else { return }
            resizing = true
            defer { resizing = false }
            var frame = window.frame
            let newFrame = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: frame.width, height: target))
            frame.origin.y += frame.height - newFrame.height   // keep the top edge under the menu bar
            frame.size.height = newFrame.height
            window.setFrame(frame, display: true, animate: false)
        }
    }
}

// MARK: - Shared pieces

/// The agent's app icon when its app is installed, otherwise a coloured box with its initials.
/// README images (snapshot mode) always use the box, so the repo contains no third-party logos.
struct Monogram: View {
    let agent: AgentKind
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        if !isSnapshot || Snapshot.useAppIcons, let icon = agent.appIcon {
            // macOS icons keep a transparent margin, so draw slightly larger than the 16 pt slot.
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 19, height: 19)
                .frame(width: 16, height: 16)
                .accessibilityLabel(agent.name)
        } else {
            box
        }
    }

    private var box: some View {
        Text(agent.mono)
            .font(.system(size: 8, weight: .bold))
            // Codex's box is black in light mode, so its letters take the background colour instead.
            .foregroundStyle(agent == .codex ? Theme.surface : Color(hex: 0x141416))
            .frame(width: 16, height: 16)
            .background(agent.color, in: RoundedRectangle(cornerRadius: 4))
    }
}

struct Hairline: View {
    var body: some View { Theme.hairline.frame(height: 1) }
}

private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

// MARK: - Header

struct Header: View {
    @EnvironmentObject var store: Store
    @Binding var tab: Tab

    var body: some View {
        HStack(spacing: 8) {
            Text("Tidewatch").font(.system(size: 14, weight: .bold))
            summary.font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                tabButton(L.t("Activity"), .activity)
                tabButton(L.t("Quota"), .quota)
                tabButton(L.t("Stats"), .stats)
            }
            .padding(2)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 8))
            SettingsMenu()
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    @ViewBuilder private var summary: some View {
        if tab == .quota, let t = store.tightest, t.window.isLow {
            let group = t.group.subtitle.replacingOccurrences(of: L.t(" models"), with: "")
            let name = t.agent == .antigravity ? "\(t.agent.name) · \(group)" : t.agent.name
            Text(L.f("%1$@ %2$@ running low", name, t.label)).foregroundStyle(Theme.redText)
        } else if store.activeCount == 0 {
            Text(L.t("Nothing running")).foregroundStyle(Theme.textSecondary)
        } else {
            let waiting = store.waitingCount > 0 ? L.f(" · %d waiting for you", store.waitingCount) : ""
            Text(L.f("%d running", store.activeCount) + waiting).foregroundStyle(Theme.textSecondary)
        }
    }

    private func tabButton(_ title: String, _ value: Tab) -> some View {
        let on = tab == value
        return Button { tab = value } label: {
            Text(title)
                .font(.system(size: 12, weight: on ? .semibold : .medium))
                .foregroundStyle(on ? Theme.text : Theme.textTab)
                .frame(width: 58, height: 24)
                .background(on ? Theme.controlOn : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Applies the user's light/dark choice; nil leaves the system's.
struct SchemeOverride: ViewModifier {
    let scheme: ColorScheme?
    func body(content: Content) -> some View {
        if let scheme { content.environment(\.colorScheme, scheme) } else { content }
    }
}

struct SettingsMenu: View {
    @EnvironmentObject var store: Store
    @AppStorage(AppearanceMode.key) private var appearance = AppearanceMode.system
    @AppStorage(TerminalOpenMode.key) private var terminalOpenMode = TerminalOpenMode.app
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        if isSnapshot { icon } else { menu }
    }

    private var icon: some View {
        Image(systemName: "gearshape")
            .font(.system(size: 13))
            .foregroundStyle(Theme.textLabel)
            .frame(width: 28, height: 28)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 8))
    }

    private var menu: some View {
        Menu {
            Button(L.t("Refresh now")) {
                store.refreshThreads()
                Task { await store.refreshQuotas() }
            }
            Divider()
            Toggle(L.t("Notify when an agent is waiting for you"), isOn: $store.notifyWaiting)
            Toggle(L.t("Notify when a quota drops below 20%"), isOn: $store.notifyLowQuota)
            Divider()
            Picker(L.t("Open terminal sessions in"), selection: $terminalOpenMode) {
                ForEach(TerminalOpenMode.allCases) { Text($0.label).tag($0) }
            }
            Picker(L.t("Appearance"), selection: $appearance) {
                ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
            }
            Divider()
            Button(L.t("Quit Tidewatch")) { NSApp.terminate(nil) }
        } label: {
            icon
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(L.t("Settings"))
    }
}

// MARK: - Activity tab

struct QuotaStrip: View {
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(store.agents) { agent in
                cell(agent).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Hairline() }
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func cell(_ agent: AgentKind) -> some View {
        let group = store.quotas[agent]?.tightestGroup
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Monogram(agent: agent)
                Text(agent.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textLabel)
            }
            .frame(height: 16)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                if let group {
                    if agent.hasFiveHourWindow { value("5h", group.fiveHour) }
                    value(L.t("wk"), group.weekly)
                } else {
                    // The Quota tab has room for the whole reason; this cell doesn't.
                    let q = store.quotas[agent]
                    Text(q?.signedOut == true ? L.t("Signed out") : q?.error != nil ? L.t("No data") : L.t("Loading…"))
                        .font(.system(size: 11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                }
            }
            .frame(height: 16)
            // Four agents leave too little room to line the numbers up with the name.
            .padding(.leading, store.agents.count > 3 ? 0 : 24)
        }
    }

    private func value(_ label: String, _ w: QuotaWindow?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
            Text(w.map { percent($0.remaining) } ?? "—")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(w?.isLow == true ? Theme.redText : Theme.text)
        }
    }
}

/// Running and waiting threads grouped by agent; finished ones fold into a "Done" section at the bottom.
struct ActivityList: View {
    @EnvironmentObject var store: Store
    @Environment(\.isSnapshot) private var isSnapshot
    /// Remembered between openings: expand once and it stays expanded.
    @AppStorage("showDone") private var showDone = false

    var body: some View {
        if isSnapshot {
            content // ImageRenderer does not draw ScrollView contents
        } else {
            ScrollView { content }
                .scrollIndicators(.never)
                .frame(maxHeight: 400)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var content: some View {
        let active = AgentKind.allCases.map { agent in (agent, store.threads(for: agent).filter { $0.status != .done }) }
            .filter { !$0.1.isEmpty }
        let done = store.threads.filter { $0.status == .done }.sorted { $0.since > $1.since }
        return VStack(spacing: 0) {
            if active.isEmpty {
                Text(L.t("No agents are working right now. New tasks will show up here."))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
            } else {
                ForEach(active, id: \.0) { agent, threads in
                    AgentSection(agent: agent, threads: threads)
                }
            }
            if !done.isEmpty {
                DoneSection(threads: done, expanded: $showDone)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

/// A collapsed "Done (n)" row that expands into finished threads from every agent, newest first.
struct DoneSection: View {
    let threads: [AgentThread]
    @Binding var expanded: Bool

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 16, height: 16)
                    Text(L.t("Done")).font(.system(size: 12, weight: .semibold))
                    Text("\(threads.count)").font(.system(size: 11))
                    Spacer()
                    if !expanded {
                        Text(L.t("last 30 min")).font(.system(size: 11))
                    }
                }
                .foregroundStyle(Theme.textMuted)
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
                .frame(height: 32, alignment: .bottom)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.f(expanded ? "Hide %d finished threads" : "Show %d finished threads", threads.count))

            if expanded {
                ForEach(threads) { ThreadRow(thread: $0, showsAgent: true) }
            }
        }
    }
}

struct AgentSection: View {
    let agent: AgentKind
    let threads: [AgentThread]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Monogram(agent: agent)
                Text(agent.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textLabel)
                Text("\(threads.count)").font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 4)
            .frame(height: 32, alignment: .bottom)
            ForEach(threads) { ThreadRow(thread: $0) }
        }
    }
}

struct ThreadRow: View {
    let thread: AgentThread
    /// In the mixed Done section, the agent's box replaces the status dot.
    var showsAgent = false
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            if showsAgent {
                Monogram(agent: thread.agent).opacity(0.7)
            } else {
                Circle().fill(thread.status.color).frame(width: 7, height: 7).frame(width: 16, height: 16)
            }
            Text(thread.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(showsAgent ? Theme.textLabel : Theme.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 180, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            Text(thread.activity)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            if thread.status == .waiting {
                Button { openAgentApp(thread) } label: {
                    Text(L.t("Review"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.surface)
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Theme.amber, in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
            }
            Text(thread.status.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(thread.status == .waiting ? Theme.amberText : thread.status.color)
                .frame(width: 52, alignment: .trailing)
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                Text(elapsed)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textMuted)
            }
            .frame(width: 52, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(height: 32)
        .background(rowBackground)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { openAgentApp(thread) }
        .help([thread.title, thread.request?.summary ?? thread.activity, thread.request?.detail, thread.cwd].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    private var rowBackground: Color {
        if thread.status == .waiting { return Theme.amberRow }
        return hover ? Theme.hover : .clear
    }

    private var elapsed: String {
        let s = Fmt.short(Date().timeIntervalSince(thread.since))
        return thread.status == .done ? L.f("%@ ago", s) : s
    }
}

/// Opens the thread's own conversation. By default that is the agent's app: the conversation itself when the
/// app has a link for it, else the app. With "Open terminal sessions in: Terminal tab", a terminal session
/// selects its tab instead. A Codex CLI that holds the thread's writer lock takes priority over the app.
func openAgentApp(_ thread: AgentThread, completion: ((Error?) -> Void)? = nil) {
    openApp(thread.agent, link: thread.link, terminal: thread.terminal, completion: completion)
}

/// Brings the agent's desktop app forward, found by bundle identifier (the app name varies, e.g. Codex lives in ChatGPT.app).
/// Finding the terminal runs `lsof` and scripts that can wait on a permission prompt, so it runs off the main
/// thread; `completion` is called on the main thread.
func openApp(_ agent: AgentKind, link: URL? = nil, terminal: TerminalProcess? = nil,
             completion: ((Error?) -> Void)? = nil) {
    let url = agent.appURL
    let preferTerminal = TerminalOpenMode.current == .terminal || url == nil
    let mayFocusTerminal = (preferTerminal && terminal != nil) || (agent == .codex && link != nil)
    guard mayFocusTerminal else {
        openInApp(agent, url: url, link: link, completion: completion)
        return
    }
    DispatchQueue.global(qos: .userInitiated).async {
        var pids = preferTerminal ? (terminal?.pids ?? []) : []
        if agent == .codex, let link, let pid = CodexTerminal.writerPID(for: link) {
            pids = [pid]
        }
        let focused = TerminalFocus.focus(pids: pids)
        DispatchQueue.main.async {
            if focused { completion?(nil) } else { openInApp(agent, url: url, link: link, completion: completion) }
        }
    }
}

private func openInApp(_ agent: AgentKind, url: URL?, link: URL?, completion: ((Error?) -> Void)?) {
    guard let url else {
        completion?(CocoaError(.fileNoSuchFile, userInfo: [
            NSLocalizedDescriptionKey: "No installed app for \(agent.name) and no terminal tab could be focused."
        ]))
        return
    }
    let configuration = NSWorkspace.OpenConfiguration()
    if let link {
        NSWorkspace.shared.open([link], withApplicationAt: url, configuration: configuration) { _, error in
            completion?(error)
        }
    } else {
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            completion?(error)
        }
    }
}

// MARK: - Quota tab

struct QuotaTable: View {
    @EnvironmentObject var store: Store
    private let columns = [GridItem(.fixed(150), spacing: 16), GridItem(.flexible(), spacing: 16), GridItem(.flexible())]

    var body: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: columns, alignment: .leading) {
                Color.clear.frame(height: 1)
                Text(L.t("5-hour window"))
                Text(L.t("Weekly"))
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 12)

            ForEach(store.agents) { agent in
                card(agent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    private func card(_ agent: AgentKind) -> some View {
        let q = store.quotas[agent]
        let groups = q?.visibleGroups ?? []
        let low = groups.contains { [$0.fiveHour, $0.weekly].contains { $0?.isLow == true } }
        return VStack(spacing: 0) {
            if groups.isEmpty {
                row(agent: agent, showName: true, subtitle: q?.error ?? L.t("Loading…"), group: nil)
            } else {
                ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                    if i > 0 { Hairline() }
                    // No subtitles under names. When several groups show (Antigravity, once both are used),
                    // each number gets a short group tag instead.
                    row(agent: agent, showName: i == 0, subtitle: "", group: g, tag: groups.count > 1 ? g.tag : nil)
                }
            }
        }
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(low ? Theme.redBorder : Theme.hairline))
    }

    private func row(agent: AgentKind, showName: Bool, subtitle: String, group: QuotaGroup?, tag: String? = nil) -> some View {
        LazyVGrid(columns: columns, alignment: .leading) {
            HStack(spacing: 8) {
                if showName { Monogram(agent: agent) } else { Color.clear.frame(width: 16, height: 16) }
                VStack(alignment: .leading, spacing: 1) {
                    if showName { Text(agent.name).font(.system(size: 12, weight: .bold)).lineLimit(1).fixedSize() }
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(Theme.textMuted).lineLimit(1)
                    }
                }
                if let tag, !tag.isEmpty {
                    Spacer(minLength: 4)
                    GroupTag(text: tag)
                }
            }
            if let group {
                if agent.hasFiveHourWindow {
                    WindowCell(window: group.fiveHour, color: agent.color)
                } else {
                    Text(L.t("No 5-hour limit")).font(.system(size: 11)).foregroundStyle(Theme.textMuted)
                }
                WindowCell(window: group.weekly, color: agent.color)
            }
        }
        .padding(12)
    }
}

/// A limit group's short name ("Gemini", "Claude · GPT"), shown at the right of the name column when an agent
/// shows more than one group.
struct GroupTag: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 4))
    }
}

struct WindowCell: View {
    let window: QuotaWindow?
    /// The agent's colour, used for the remaining share.
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(window.map { $0.unused ? "100%" : percent($0.remaining) } ?? "—")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(numberColor)
                Spacer(minLength: 0)
                Text(note).font(.system(size: 11)).foregroundStyle(noteColor).lineLimit(1).minimumScaleFactor(0.75)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    // Fixed height: the taller pace marker must not stretch the bar.
                    Capsule().fill(Theme.track).frame(height: 5)
                    Capsule().fill(barColor).frame(width: geo.size.width * CGFloat(window?.remaining ?? 0), height: 5)
                    if let pace = window?.pace {
                        // Outlined in the panel colour so it stays visible on any fill; kept inside the bar's ends.
                        RoundedRectangle(cornerRadius: 1).fill(Theme.text)
                            .frame(width: 2, height: 11)
                            .padding(.horizontal, 1)
                            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 1.5))
                            .offset(x: min(geo.size.width - 4, max(0, geo.size.width * CGFloat(pace) - 2)))
                    }
                }
            }
            .frame(height: 5)
        }
    }

    private var note: String {
        guard let w = window else { return "" }
        if w.unused { return L.t("Unused") }
        var s = Fmt.reset(w.resetsAt)
        if w.isLow, let pace = w.pace, w.remaining < pace { s += L.t(" · runs out") }
        else if w.isFast { s += L.t(" · fast") }
        return s
    }
    private var numberColor: Color {
        guard let w = window else { return Theme.textMuted }
        return w.unused ? Theme.textSecondary : (w.isLow ? Theme.redText : Theme.text)
    }
    private var noteColor: Color {
        guard let w = window, !w.unused else { return Theme.textMuted }
        return w.isLow ? Theme.redText : (w.isFast ? Theme.amberText : Theme.textSecondary)
    }
    private var barColor: Color {
        guard let w = window else { return Theme.track }
        return w.unused ? Theme.trackUnused : (w.isLow ? Theme.red : color)
    }
}

// MARK: - Footer

struct Footer: View {
    @EnvironmentObject var store: Store
    @AppStorage(StatsMode.key) private var statsMode = StatsMode.windows
    @Environment(\.statsModeOverride) private var statsOverride
    let tab: Tab

    var body: some View {
        HStack(spacing: 8) {
            if tab == .activity {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(updated(store.threadsUpdatedAt))
                }
                Spacer()
            } else if tab == .stats, (statsOverride ?? statsMode) == .tokens {
                Text(L.t("Solid = cache reads · counted from this Mac's logs"))
                Spacer()
            } else if tab == .stats {
                Text(L.t("Peak use of each window · saved locally"))
                Spacer()
                Text("~/.tidewatch/history.json").font(.system(size: 11, design: .monospaced))
            } else {
                RoundedRectangle(cornerRadius: 1).fill(Theme.text).frame(width: 2, height: 10)
                Text(L.t("Line = where you'd be at an even pace"))
                Spacer()
                if store.loadingQuotas { Text(L.t("Refreshing…")) }
                else if let t = store.quotas.values.map(\.updatedAt).min() {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in Text(updated(t)) }
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.textMuted)
        .padding(.horizontal, 16)
        .frame(height: 32)
        .overlay(alignment: .top) { Hairline() }
    }

    private func updated(_ d: Date?) -> String {
        guard let d else { return L.t("Loading…") }
        let s = Int(Date().timeIntervalSince(d))
        return s < 60 ? L.f("Updated %ds ago", s) : L.f("Updated %dm ago", s / 60)
    }
}
