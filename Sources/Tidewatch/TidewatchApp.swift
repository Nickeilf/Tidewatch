import AppKit
import SwiftUI
import UserNotifications

@main
enum Entry {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--dump") {
            Dump.run()
        } else if let i = args.firstIndex(of: "--logo") {
            let path = args.indices.contains(i + 1) ? args[i + 1] : "docs/images/logo.png"
            MainActor.assumeIsolated { Snapshot.logo(to: path) }
        } else if let i = args.firstIndex(of: "--snapshot") {
            let dir = args.indices.contains(i + 1) ? args[i + 1] : "docs/images"
            Snapshot.useAppIcons = args.contains("--app-icons")
            if let j = args.firstIndex(of: "--lang"), args.indices.contains(j + 1) {
                L.use(lproj: "Resources/\(args[j + 1]).lproj")
            }
            MainActor.assumeIsolated { Snapshot.run(outputDir: dir) }
        } else {
            TidewatchApp.main()
        }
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
            for q in await [c, x, a] {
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
            done.signal()
        }
        done.wait()
    }
}

struct TidewatchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = Store()
    @ObservedObject private var menuBar = MenuBarAppearance.shared
    @AppStorage(MenuBarStyle.key) private var menuBarStyle = MenuBarStyle.colour

    var body: some Scene {
        MenuBarExtra {
            PopoverView()
                .environmentObject(store)
        } label: {
            Image(nsImage: MenuBarIcon.image(
                heights: AgentKind.allCases.map { store.activeCount($0) },
                count: store.activeCount,
                waiting: store.waitingCount > 0,
                style: menuBarStyle,
                dark: menuBar.isDark))
        }
        .menuBarExtraStyle(.window)
    }
}

/// Three rounded bars, one per agent in its own colour, whose height follows that agent's active thread count,
/// plus the total count and an amber dot when something waits for the user. Agents with nothing running stay grey.
/// In colour style the neutral parts are resolved for the menu bar's own appearance (`dark`), which follows the
/// wallpaper rather than the system setting. Monochrome style is a template image that macOS tints itself.
enum MenuBarIcon {
    static func image(heights counts: [Int], count: Int, waiting: Bool,
                      style: MenuBarStyle = .colour, dark: Bool = false) -> NSImage {
        let mono = style == .monochrome
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        let idle = count == 0
        let text = idle ? "" : "\(count)"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let textWidth = text.isEmpty ? 0 : (text as NSString).size(withAttributes: [.font: font]).width + 4
        let width = 16 + textWidth + (waiting ? 9 : 0)
        let size = NSSize(width: ceil(width), height: 16)

        let image = NSImage(size: size, flipped: false) { _ in
            func draw() {
                // Template images only use alpha: full for active parts, faded for idle ones.
                let ink = mono ? NSColor.black.withAlphaComponent(idle ? 0.5 : 1)
                               : (idle ? NSColor.secondaryLabelColor : NSColor.labelColor)
                for (i, n) in counts.prefix(3).enumerated() {
                    let h: CGFloat = n == 0 ? 4 : min(12, 6 + CGFloat(n) * 3)
                    let x = 2 + CGFloat(i) * 4.5
                    let color: NSColor = mono ? .black.withAlphaComponent(n == 0 ? 0.35 : 1)
                                              : (n == 0 ? .tertiaryLabelColor : AgentKind.allCases[i].menuBarColor)
                    color.setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: 2, width: 3, height: h), xRadius: 1.5, yRadius: 1.5).fill()
                }
                if !text.isEmpty {
                    (text as NSString).draw(at: NSPoint(x: 19, y: 1), withAttributes: [.font: font, .foregroundColor: ink])
                }
                if waiting {
                    (mono ? NSColor.black : NSColor(srgbRed: 0.96, green: 0.71, blue: 0.27, alpha: 1)).setFill()
                    NSBezierPath(ovalIn: NSRect(x: width - 7, y: 5, width: 6, height: 6)).fill()
                }
            }
            if mono { draw() } else { appearance.performAsCurrentDrawingAppearance(draw) }
            return true
        }
        image.isTemplate = mono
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
            openApp(agent)
        }
        completionHandler()
    }
}
