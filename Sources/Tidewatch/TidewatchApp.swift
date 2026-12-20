import AppKit
import SwiftUI
import UserNotifications

@main
enum Entry {
    @MainActor
    static func main() {
        let args = CommandLine.arguments.dropFirst()
        if let i = args.firstIndex(of: "--open") {
            let next = args.index(after: i)
            guard args.indices.contains(next), !args[next].hasPrefix("-") else {
                fputs("Usage: Tidewatch --open <threadId>\n", stderr)
                exit(EXIT_FAILURE)
            }
            let threads = readThreads()
            guard let thread = threads.first(where: { $0.id == args[next] }) else {
                fputs("Thread not found: \(args[next])\nAvailable IDs:\n", stderr)
                for id in threads.map(\.id).sorted() { fputs("  \(id)\n", stderr) }
                exit(EXIT_FAILURE)
            }
            openAgentApp(thread) { error in
                if let error {
                    fputs("Couldn't open \(thread.id): \(error.localizedDescription)\n", stderr)
                    exit(EXIT_FAILURE)
                }
                exit(EXIT_SUCCESS)
            }
            // Launch Services completes asynchronously. Keep the command alive for its callback.
            dispatchMain()
        } else if args.contains("--list-ids") {
            for thread in readThreads().sorted(by: { $0.id < $1.id }) {
                let title = thread.title.split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ")
                print("\(thread.id)\t\(thread.agent.name)\t\(title)\t\(thread.link?.absoluteString ?? "-")")
            }
        } else if args.contains("--dump") {
            Dump.run()
        } else if let i = args.firstIndex(of: "--logo") {
            let path = args.indices.contains(i + 1) ? args[i + 1] : "docs/images/logo.png"
            Snapshot.logo(to: path)
        } else if let i = args.firstIndex(of: "--snapshot") {
            let dir = args.indices.contains(i + 1) ? args[i + 1] : "docs/images"
            Snapshot.useAppIcons = args.contains("--app-icons")
            if let j = args.firstIndex(of: "--lang"), args.indices.contains(j + 1) {
                L.use(lproj: "Resources/\(args[j + 1]).lproj")
            }
            Snapshot.run(outputDir: dir)
        } else {
            TidewatchApp.main()
        }
    }

    private static func readThreads() -> [AgentThread] {
        ClaudeThreads.read() + CodexThreads.read() + AntigravityThreads.read()
    }
}

/// `Tidewatch --dump` prints what the readers see, for checking without the UI.
enum Dump {
    static func run() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for t in ClaudeThreads.read() + CodexThreads.read() + AntigravityThreads.read() {
                print("[\(t.agent.mono)] \(t.status.label)  \(t.title)  —  \(t.activity)  (\(Fmt.short(Date().timeIntervalSince(t.since))))")
            }
            async let c = ClaudeQuota.fetch()
            async let x = CodexQuota.fetch()
            async let a = AntigravityQuota.fetch()
            async let g = AgentKind.hasGrok ? GrokQuota.fetch() : nil
            for q in await [c, x, a, g].compactMap({ $0 }) {
                print("\n\(q.agent.name) quota\(q.error.map { "  error: " + $0 } ?? "")")
                for g in q.groups {
                    func w(_ w: QuotaWindow?) -> String {
                        guard let w else { return "—" }
                        return w.unused ? L.t("Unused") : "\(Int(w.remaining * 100))% left, \(Fmt.reset(w.resetsAt))"
                    }
                    print("  \(g.subtitle)  5h: \(w(g.fiveHour))  weekly: \(w(g.weekly))")
                }
            }
            QuotaHistory.shared.backfillCodex()
            let history = QuotaHistory.shared.all
            print("\nHistory (\(QuotaHistory.path))")
            for g in QuotaHistory.groups(history) {
                let five = QuotaHistory.stats(history, agent: g.agent, group: g.group, window: "5h", days: 7)
                let avg = five.averageUsed.map { "\(Int($0 * 100))%" } ?? "—"
                print("  \(g.agent.name) \(g.label)  5h windows (7 days): \(five.finished.count) finished, avg \(avg), \(five.maxedCount) maxed")
            }
            let start = Date()
            let tokens = TokenScanner.shared.scan()
            print("\nTokens (scanned in \(String(format: "%.1f", Date().timeIntervalSince(start)))s)")
            for agent in AgentKind.allCases where agent.countsTokens {
                let days = tokens.series(agent, count: 14).map { Fmt.tokens($0.tally.total) }.joined(separator: " ")
                print("  \(agent.name)  7 days \(Fmt.tokens(tokens.week(agent).total))  previous 7 \(Fmt.tokens(tokens.week(agent, weeksBack: 1).total))")
                print("    \(days)")
            }
            let again = Date(); _ = TokenScanner.shared.scan()
            print("  rescan \(String(format: "%.2f", Date().timeIntervalSince(again)))s")
            done.signal()
        }
        done.wait()
    }
}

struct TidewatchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = Store()
    @ObservedObject private var menuBar = MenuBarAppearance.shared

    var body: some Scene {
        MenuBarExtra {
            PopoverView()
                .environmentObject(store)
        } label: {
            Image(nsImage: MenuBarIcon.image(
                heights: AgentKind.allCases.map { store.activeCount($0) },
                count: store.activeCount,
                waiting: store.waitingCount > 0,
                dark: menuBar.isDark))
        }
        .menuBarExtraStyle(.window)
    }
}

/// Three rounded bars, one per agent in its own colour, whose height follows that agent's active thread count,
/// plus the total count and an amber dot when something waits for the user.
/// Colours are resolved for the menu bar's own appearance (`dark`), which follows the wallpaper rather than the
/// system setting. An agent with nothing running is a short dot: whitish on a dark menu bar, grey on a light one.
/// It stays clearly fainter and shorter than an active Codex bar, which is full black or white.
enum MenuBarIcon {
    /// Idle dot colour: about half as strong as text, so it reads as "off" next to an active bar.
    static func idleColor(dark: Bool) -> NSColor {
        dark ? NSColor(white: 1, alpha: 0.5) : NSColor(white: 0, alpha: 0.28)
    }

    static func image(heights counts: [Int], count: Int, waiting: Bool, dark: Bool = false) -> NSImage {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        let idle = count == 0
        let text = idle ? "" : "\(count)"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let textWidth = text.isEmpty ? 0 : (text as NSString).size(withAttributes: [.font: font]).width + 4
        let width = 16 + textWidth + (waiting ? 9 : 0)
        let size = NSSize(width: ceil(width), height: 16)

        let image = NSImage(size: size, flipped: false) { _ in
            appearance.performAsCurrentDrawingAppearance {
                for (i, n) in counts.prefix(3).enumerated() {
                    let h: CGFloat = n == 0 ? 4 : min(12, 6 + CGFloat(n) * 3)
                    let x = 2 + CGFloat(i) * 4.5
                    (n == 0 ? idleColor(dark: dark) : AgentKind.allCases[i].menuBarColor).setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: 2, width: 3, height: h), xRadius: 1.5, yRadius: 1.5).fill()
                }
                if !text.isEmpty {
                    (text as NSString).draw(at: NSPoint(x: 19, y: 1), withAttributes: [.font: font, .foregroundColor: NSColor.labelColor])
                }
                if waiting {
                    NSColor(srgbRed: 0.96, green: 0.71, blue: 0.27, alpha: 1).setFill()
                    NSBezierPath(ovalIn: NSRect(x: width - 7, y: 5, width: 6, height: 6)).fill()
                }
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// Shows notifications even while the popover is open, and opens the agent's app when one is clicked.
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleIdentifier != nil { UNUserNotificationCenter.current().delegate = self }
        MenuBarAppearance.shared.start()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let raw = response.notification.request.content.userInfo["agent"] as? String, let agent = AgentKind(rawValue: raw) {
            let info = response.notification.request.content.userInfo
            let link = (info["link"] as? String).flatMap(URL.init(string:))
            openApp(agent, link: link, terminal: TerminalProcess(userInfo: info))
        }
        completionHandler()
    }
}
