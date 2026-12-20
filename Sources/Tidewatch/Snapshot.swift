import AppKit
import SwiftUI

/// `Tidewatch --snapshot <dir> [--lang zh-Hans]` renders the popover with built-in sample data to PNG files.
/// Used for the README screenshots, so they never contain anyone's real sessions.
enum Snapshot {
    /// `--app-icons`: draw the installed apps' icons instead of the boxes (for local previews only; README images keep the boxes).
    static var useAppIcons = false

    @MainActor
    static func run(outputDir: String) {
        let store = Store(sample: ())
        try? FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

        // Dark images keep their plain names; light ones get a "-light" suffix. The README picks one by the reader's theme.
        for scheme in [ColorScheme.dark, .light] {
            let suffix = scheme == .dark ? "" : "-light"
            let backdrop = scheme == .dark ? Color(hex: 0x0F1115) : Color(hex: 0xE4E6EB)
            let pair = HStack(alignment: .top, spacing: 32) {
                framed(PopoverView(initialTab: .activity), scheme)
                framed(PopoverView(initialTab: .quota), scheme)
            }
            .padding(40)
            .background(backdrop)

            write(pair, store: store, scheme: scheme, to: outputDir + "/screenshot\(suffix).png")
            for (tab, name) in [(Tab.activity, "activity"), (.quota, "quota"), (.stats, "stats")] {
                write(framed(PopoverView(initialTab: tab), scheme).padding(32).background(backdrop),
                      store: store, scheme: scheme, to: outputDir + "/\(name)\(suffix).png")
            }
            write(framed(PopoverView(initialTab: .stats).environment(\.statsModeOverride, .tokens), scheme)
                    .padding(32).background(backdrop),
                  store: store, scheme: scheme, to: outputDir + "/tokens\(suffix).png")
        }
        menuBar(to: outputDir + "/menubar.png")
    }

    /// The menu bar icon in its states, on a light and a dark menu bar, for the README.
    @MainActor
    static func menuBar(to path: String) {
        let states: [([Int], Int, Bool)] = [([0, 0, 0], 0, false), ([0, 1, 0], 1, false), ([2, 1, 1], 4, false), ([2, 1, 2], 5, true)]
        let cellW: CGFloat = 70, rowH: CGFloat = 28, scale: CGFloat = 4
        let rows = [false, true]   // dark?
        let size = NSSize(width: cellW * CGFloat(states.count), height: rowH * CGFloat(rows.count))
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, dark) in rows.enumerated() {
            let y = size.height - rowH * CGFloat(row + 1)
            (dark ? NSColor(srgbRed: 0.14, green: 0.15, blue: 0.17, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            NSRect(x: 0, y: y, width: size.width, height: rowH).fill()
            for (i, s) in states.enumerated() {
                let img = MenuBarIcon.image(heights: s.0, count: s.1, waiting: s.2, dark: dark)
                img.draw(in: NSRect(x: CGFloat(i) * cellW + (cellW - img.size.width) / 2, y: y + (rowH - 16) / 2,
                                    width: img.size.width, height: 16))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("Wrote \(path)")
    }

    /// The app icon / README logo at 1024 × 1024: three bars in the agents' colours on the popover surface,
    /// inside the standard macOS icon margin.
    @MainActor
    static func logo(to path: String) {
        let bars: [(AgentKind, CGFloat)] = [(.claude, 0.58), (.codex, 0.86), (.antigravity, 0.42)]
        let icon = ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x2A2A30), Color(hex: 0x16161A)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 4))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
            HStack(alignment: .bottom, spacing: 64) {
                ForEach(bars, id: \.0) { agent, h in
                    Capsule().fill(agent.color).frame(width: 120, height: 440 * h)
                }
            }
            .frame(height: 440, alignment: .bottom)
        }
        .frame(width: 1024, height: 1024)

        let renderer = ImageRenderer(content: icon)
        renderer.scale = 1
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
        print("Wrote \(path)")
    }

    private static func framed<V: View>(_ v: V, _ scheme: ColorScheme) -> some View {
        v.clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: scheme == .dark ? 0x34343A : 0xD2D2D8)))
            .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.16), radius: 24, y: 12)
    }

    @MainActor
    private static func write<V: View>(_ view: V, store: Store, scheme: ColorScheme, to path: String) {
        let renderer = ImageRenderer(content: view.environmentObject(store).environment(\.isSnapshot, true)
            .environment(\.colorScheme, scheme))
        renderer.scale = 2
        // Theme colours are AppKit dynamic colours, resolved with the current drawing appearance.
        var image: NSImage?
        NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { image = renderer.nsImage }
        guard let image, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("Could not render \(path)"); return
        }
        try? png.write(to: URL(fileURLWithPath: path))
        print("Wrote \(path)")
    }
}

private struct SnapshotKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True while rendering README images: AppKit-backed controls are drawn as plain views.
    var isSnapshot: Bool {
        get { self[SnapshotKey.self] }
        set { self[SnapshotKey.self] = newValue }
    }
}

// MARK: - Sample data (fictional)

enum SampleData {
    /// Two weeks of daily tokens with a believable rhythm: quiet weekends, busy weekdays.
    static func tokens(now: Date = Date()) -> TokenUsage {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let millions: [AgentKind: [Double]] = [
            .claude: [18, 26, 31, 4, 0, 22, 35, 41, 28, 9, 2, 38, 47, 33],
            .codex: [6, 0, 9, 12, 3, 0, 4, 11, 14, 2, 0, 7, 9, 5],
            .antigravity: [0, 2, 0, 1, 0, 0, 3, 5, 0, 4, 1, 0, 6, 2],
        ]
        var usage = TokenUsage()
        let cacheShare: [AgentKind: Double] = [.claude: 0.9, .codex: 0.78, .antigravity: 0.64]
        for (agent, values) in millions {
            var days: [Date: TokenTally] = [:]
            for (i, m) in values.enumerated() where m > 0 {
                let day = cal.date(byAdding: .day, value: i - (values.count - 1), to: today)!
                let total = Double(m * 1_000_000)
                let read = total * (cacheShare[agent]! + Double(i % 3) * 0.02)
                let rest = total - read
                days[day] = TokenTally(input: Int(rest * 0.5), cacheWrite: Int(rest * 0.3), cacheRead: Int(read), output: Int(rest * 0.2))
            }
            usage.days[agent] = days
            // Split each day into one to three windows, at fixed times of day, that end before now.
            usage.windows[agent] = days.keys.sorted().flatMap { day -> [TokenWindow] in
                let starts = [9.0, 14.5, 20.0].prefix(1 + Calendar.current.component(.day, from: day) % 3)
                let weights = [0.5, 0.3, 0.2].prefix(starts.count)
                let sum = weights.reduce(0, +)
                return zip(starts, weights).compactMap { h, w in
                    let start = day.addingTimeInterval(h * 3600)
                    guard start < now else { return nil }
                    let t = days[day]!, f = w / sum
                    return TokenWindow(start: start, tally: TokenTally(input: Int(Double(t.input) * f), cacheWrite: Int(Double(t.cacheWrite) * f),
                                                                     cacheRead: Int(Double(t.cacheRead) * f), output: Int(Double(t.output) * f)))
                }
            }
        }
        return usage
    }

    /// A plausible week: a few 5-hour windows a day with varied use, and weekly cycles.
    static func history(now: Date = Date()) -> [WindowRecord] {
        var out: [WindowRecord] = []
        let profiles: [(AgentKind, String, String, [Double])] = [
            (.claude, "claude", "", [0.42, 0.88, 1.0, 0.35, 0.71, 0.96, 0.55, 0.62, 0.81, 1.0, 0.47, 0.66, 0.92, 0.38, 0.62]),
            (.codex, "codex", "", [0.21, 0.35, 0.18, 0.64, 0.40, 0.29, 0.55, 0.33, 0.44]),
            (.antigravity, "gemini", L.t("Gemini models"), [0.55, 0.93, 0.71, 1.0, 0.64, 0.88]),
            (.grok, "grok", "", []),
        ]
        for (agent, group, label, uses) in profiles {
            for (i, used) in uses.enumerated() {
                let reset = now.addingTimeInterval(-Double(uses.count - 1 - i) * 11 * 3600 + 2 * 3600)
                out.append(WindowRecord(agent: agent.rawValue, group: group, groupLabel: label, window: "5h",
                                        resetsAt: reset, length: 5 * 3600, peakUsed: used, lastSeen: min(now, reset)))
            }
            let weekly: [Double]
            switch agent {
            case .claude: weekly = [0.97, 0.41]
            case .codex: weekly = [0.52, 0.24]
            case .antigravity: weekly = [0.78, 0.40]
            case .grok: weekly = [0.35, 0.23]
            }
            for (i, used) in weekly.enumerated() {
                let reset = now.addingTimeInterval(Double(i) * 7 * 86400 + 3 * 86400 - 7 * 86400)
                out.append(WindowRecord(agent: agent.rawValue, group: group, groupLabel: label, window: "weekly",
                                        resetsAt: reset, length: 7 * 86400, peakUsed: used, lastSeen: min(now, reset)))
            }
        }
        return out
    }

    static func threads(now: Date = Date()) -> [AgentThread] {
        func ago(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }
        guard L.isChinese else {
            return [
                AgentThread(id: "s1", agent: .claude, title: "Fix failing CI tests", activity: "Wants to: run npm test -- --ci",
                            status: .waiting, since: ago(5), cwd: nil),
                AgentThread(id: "s2", agent: .claude, title: "Refactor auth middleware",
                            activity: "Split token validation · Edit auth.ts", status: .running, since: ago(12), cwd: nil),
                AgentThread(id: "s3", agent: .codex, title: "Export orders as CSV",
                            activity: "Add export tests · Run export.spec.ts", status: .running, since: ago(18), cwd: nil),
                AgentThread(id: "s4", agent: .antigravity, title: "Landing page redesign",
                            activity: "Check the mobile layout · Use browser", status: .running, since: ago(31), cwd: nil),
                AgentThread(id: "s5", agent: .codex, title: "Review PR: cache layer", activity: "Left 6 suggestions",
                            status: .done, since: ago(2), cwd: nil),
                AgentThread(id: "s6", agent: .claude, title: "Update README badges", activity: "Badges now link to the release page",
                            status: .done, since: ago(9), cwd: nil),
            ]
        }
        return [
            AgentThread(id: "s1", agent: .claude, title: "修复 CI 测试失败", activity: "想要运行 npm test -- --ci",
                        status: .waiting, since: ago(5), cwd: nil),
            AgentThread(id: "s2", agent: .claude, title: "重构 auth 中间件",
                        activity: "拆分 token 校验逻辑 · 编辑 auth.ts", status: .running, since: ago(12), cwd: nil),
            AgentThread(id: "s3", agent: .codex, title: "实现订单导出 CSV",
                        activity: "补充导出测试 · 运行 export.spec.ts", status: .running, since: ago(18), cwd: nil),
            AgentThread(id: "s4", agent: .antigravity, title: "落地页改版",
                        activity: "检查移动端布局 · 操作浏览器", status: .running, since: ago(31), cwd: nil),
            AgentThread(id: "s5", agent: .codex, title: "审查 PR：缓存层改造", activity: "已输出 6 条建议",
                        status: .done, since: ago(2), cwd: nil),
            AgentThread(id: "s6", agent: .claude, title: "更新 README 徽章", activity: "徽章已链接到发布页",
                        status: .done, since: ago(9), cwd: nil),
        ]
    }

    static func quotas(now: Date = Date()) -> [AgentKind: AgentQuota] {
        func w(_ left: Double, resetIn hours: Double, window: Double) -> QuotaWindow {
            QuotaWindow(remaining: left, resetsAt: now.addingTimeInterval(hours * 3600), windowSeconds: window * 3600)
        }
        return [
            .claude: AgentQuota(agent: .claude, groups: [
                QuotaGroup(id: "claude", subtitle: "", fiveHour: w(0.38, resetIn: 3.2, window: 5), weekly: w(0.71, resetIn: 82, window: 168)),
            ], updatedAt: now),
            .codex: AgentQuota(agent: .codex, groups: [
                QuotaGroup(id: "codex", subtitle: "", fiveHour: w(0.44, resetIn: 1.7, window: 5), weekly: w(0.83, resetIn: 105, window: 168)),
            ], updatedAt: now),
            .antigravity: AgentQuota(agent: .antigravity, groups: [
                QuotaGroup(id: "gemini", subtitle: L.t("Gemini models"), fiveHour: w(0.12, resetIn: 0.7, window: 5), weekly: w(0.60, resetIn: 56, window: 168), tag: "Gemini"),
                QuotaGroup(id: "claude-gpt", subtitle: L.t("Claude and GPT models"),
                           fiveHour: QuotaWindow(remaining: 1, resetsAt: nil, windowSeconds: 5 * 3600, unused: true),
                           weekly: QuotaWindow(remaining: 1, resetsAt: nil, windowSeconds: 7 * 86400, unused: true), tag: "Claude · GPT"),
            ], updatedAt: now),
            .grok: AgentQuota(agent: .grok, groups: [
                QuotaGroup(id: "grok", subtitle: "", weekly: w(0.77, resetIn: 120, window: 168)),
            ], updatedAt: now),
        ]
    }
}
