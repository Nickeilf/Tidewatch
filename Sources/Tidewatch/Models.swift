import AppKit
import SwiftUI

enum AgentKind: String, CaseIterable, Identifiable {
    case claude, codex, antigravity, grok

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        case .grok: return "Grok"
        }
    }

    var mono: String {
        switch self {
        case .claude: return "CC"
        case .codex: return "CX"
        case .antigravity: return "AG"
        case .grok: return "GK"
        }
    }

    var color: Color {
        switch self {
        // Taken from each app's icon: Claude's orange, ChatGPT/Codex's monochrome (black on light, white on dark), Antigravity's blue.
        case .claude: return Color(hex: 0xE8744A)
        case .codex: return Color.adaptive(light: 0x2B2B30, dark: 0xE6E6EA)
        case .antigravity: return Color(hex: 0x5B9DF5)
        // Grok's own logo is black and white like Codex's, so it gets a colour of its own.
        case .grok: return Color(hex: 0xA58BF0)
        }
    }

    /// Colour for the menu bar bars. Codex follows the menu bar's text colour (black or white), like its monochrome logo,
    /// since a fixed white would disappear on a light menu bar.
    var menuBarColor: NSColor {
        switch self {
        case .claude: return NSColor(srgbRed: 0xE8 / 255, green: 0x74 / 255, blue: 0x4A / 255, alpha: 1)
        case .codex: return .labelColor
        case .antigravity: return NSColor(srgbRed: 0x5B / 255, green: 0x9D / 255, blue: 0xF5 / 255, alpha: 1)
        case .grok: return NSColor(srgbRed: 0xA5 / 255, green: 0x8B / 255, blue: 0xF0 / 255, alpha: 1)
        }
    }

    /// Bundle identifiers of the agent's desktop app, most specific first. Codex ships inside ChatGPT.app
    /// on some Macs, which registers `com.openai.codex` itself.
    var bundleIDs: [String] {
        switch self {
        case .claude: return ["com.anthropic.claudefordesktop"]
        case .codex: return ["com.openai.codex", "com.openai.chat"]
        case .antigravity: return ["com.google.antigravity"]
        // Grok Bot, then Grok Build, which kept Cursor's identifier.
        case .grok: return ["com.anysphere.sand", "com.todesktop.230313mzl4w4u92"]
        }
    }

    /// Grok has one weekly limit, shared by its apps and the `grok` command, and no 5-hour window.
    var hasFiveHourWindow: Bool { self != .grok }
    /// Agents whose tokens are counted from local logs. Grok Build and Grok Bot keep none there that we can read.
    var countsTokens: Bool { self != .grok }

    /// The agents to show. Grok only appears on Macs that have it: the `grok` command, or Grok Bot. Grok Build alone
    /// doesn't count, because an old Cursor has the same identifier.
    static func shown(hasGrok: Bool) -> [AgentKind] { allCases.filter { $0 != .grok || hasGrok } }
    static var hasGrok: Bool {
        Paths.executable("grok") != nil
            || NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anysphere.sand") != nil
    }

    /// Where the agent's desktop app is installed, if it is.
    var appURL: URL? {
        bundleIDs.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    /// The installed app's own icon, used in place of the coloured box. Cached; nil if the app isn't installed.
    var appIcon: NSImage? {
        if let cached = AgentKind.iconCache[self] { return cached }
        let icon = appURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
        AgentKind.iconCache[self] = icon
        return icon
    }

    private static var iconCache: [AgentKind: NSImage?] = [:]
}

enum ThreadStatus: Int, Comparable {
    case waiting = 0, running = 1, done = 2

    static func < (a: ThreadStatus, b: ThreadStatus) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .running: return L.t("Running")
        case .waiting: return L.t("Waiting")
        case .done: return L.t("Done")
        }
    }

    var color: Color {
        switch self {
        case .running: return Theme.green
        case .waiting: return Theme.amber
        case .done: return Theme.textMuted
        }
    }
}

/// What a waiting agent needs from you, for notifications and the row tooltip.
struct InputRequest: Equatable {
    enum Kind { case approval, question }
    var kind: Kind
    /// One line: the command, file or question, e.g. "Run: npm test -- --ci".
    var summary: String
    /// Extra context: the agent's own description of the command, or the answer options.
    var detail: String?
}

struct AgentThread: Identifiable, Equatable {
    let id: String
    let agent: AgentKind
    var title: String
    var activity: String
    var status: ThreadStatus
    /// For running/waiting: when the current turn started. For done: when it finished.
    var since: Date
    var cwd: String?
    /// Set while status is .waiting and the log says what is being asked.
    var request: InputRequest? = nil
    /// Opens this exact conversation in the agent's app, when the app has a link for it.
    var link: URL? = nil
    /// The terminal process running this conversation, for threads the agent's app can't open.
    var terminal: TerminalProcess? = nil
}

/// Where a click on a terminal session goes: the agent's app (the default) or the terminal tab running it.
enum TerminalOpenMode: String, CaseIterable, Identifiable {
    case app, terminal
    var id: String { rawValue }
    static let key = "openTerminalSessionsIn"

    static var current: TerminalOpenMode {
        UserDefaults.standard.string(forKey: key).flatMap(TerminalOpenMode.init(rawValue:)) ?? .app
    }

    var label: String {
        switch self {
        case .app: return L.t("Agent's app")
        case .terminal: return L.t("Terminal tab")
        }
    }
}

/// A conversation running in a terminal: clicking it can select that terminal tab.
enum TerminalProcess: Equatable {
    /// The agent's own process id (Claude Code's session file records it).
    case pid(Int32)
    /// Whichever process holds this lock file (agy's presence lock), looked up when clicked.
    case lockHolder(String)

    var pids: [Int32] {
        switch self {
        case .pid(let p): return [p]
        case .lockHolder(let path): return Liveness.holderPids(of: path)
        }
    }

    /// Round-trips through a notification's userInfo. A process id also records when that process started,
    /// because by the time the notification is clicked the id may belong to another process.
    func userInfo(startTime: (Int32) -> TimeInterval? = TerminalFocus.startTime) -> [String: String] {
        switch self {
        case .pid(let p):
            var info = ["terminalPid": String(p)]
            if let started = startTime(p) { info["terminalPidStart"] = String(started) }
            return info
        case .lockHolder(let path): return ["terminalLock": path]
        }
    }

    /// Nil when there is no terminal, or the recorded process has exited (its id may have been reused).
    init?(userInfo: [AnyHashable: Any], startTime: (Int32) -> TimeInterval? = TerminalFocus.startTime) {
        if let p = (userInfo["terminalPid"] as? String).flatMap(Int32.init) {
            let recorded = (userInfo["terminalPidStart"] as? String).flatMap(TimeInterval.init)
            guard let recorded, let current = startTime(p), current == recorded else { return nil }
            self = .pid(p)
        } else if let path = userInfo["terminalLock"] as? String {
            self = .lockHolder(path)
        } else {
            return nil
        }
    }
}

/// Links that open one conversation in an agent's desktop app.
enum ThreadLink {
    /// Claude desktop: `claude://code/continue?session=local_<id>`. Its own session id, which the
    /// running-session file records as `hostSessionId`; terminal sessions have none.
    static func claude(hostSessionId: String?) -> URL? {
        guard let id = hostSessionId, id.range(of: "^local_[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil
        else { return nil }
        return URL(string: "claude://code/continue?session=" + id)
    }

    /// Claude desktop: `claude://resume?session=<uuid>` imports a terminal session into the app and opens it.
    /// Opening it again goes to the session the first import made.
    static func claudeResume(sessionId: String) -> URL? {
        guard UUID(uuidString: sessionId) != nil else { return nil }
        return URL(string: "claude://resume?session=" + sessionId.lowercased())
    }

    /// Codex app: `codex://threads/<id>`. The app opens any local thread this way, including ones
    /// started with the `codex` CLI.
    static func codex(id: String) -> URL? {
        guard id.range(of: "^[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil else { return nil }
        return URL(string: "codex://threads/" + id)
    }
}

struct QuotaWindow: Equatable {
    /// 0...1, share of the window still available.
    var remaining: Double
    var resetsAt: Date?
    var windowSeconds: TimeInterval
    /// True when the window has not started counting (never used in this period).
    var unused: Bool = false

    /// Share that would be left right now if usage were spread evenly over the window.
    var pace: Double? {
        guard !unused, let resetsAt else { return nil }
        let left = resetsAt.timeIntervalSinceNow
        guard left > 0, windowSeconds > 0 else { return nil }
        return min(1, max(0, left / windowSeconds))
    }

    var isLow: Bool { !unused && remaining < 0.2 }
    /// Using faster than an even pace by a clear margin.
    var isFast: Bool { if let p = pace { return remaining < p - 0.1 } else { return false } }
}

struct QuotaGroup: Identifiable, Equatable {
    let id: String
    var subtitle: String
    var fiveHour: QuotaWindow?
    var weekly: QuotaWindow?
    /// Short name shown next to the numbers when an agent shows more than one group, e.g. "Gemini".
    var tag: String = ""

    /// True when neither window has started counting in this period.
    var isUnused: Bool { [fiveHour, weekly].compactMap { $0 }.allSatisfy(\.unused) }

    var lowest: Double? {
        [fiveHour, weekly].compactMap { $0 }.filter { !$0.unused }.map(\.remaining).min()
    }
}

struct AgentQuota: Equatable {
    let agent: AgentKind
    var groups: [QuotaGroup]
    var error: String?
    var updatedAt: Date
    /// The agent is signed out, so earlier numbers may belong to another account or period.
    var signedOut = false

    /// How long numbers may outlive a failing refresh (every 2 minutes) before the error shows instead.
    static let keepOldFor: TimeInterval = 15 * 60

    /// What to show after a refresh. A failed one keeps the last good numbers for a short while, but not once the
    /// agent is signed out or a window has reset since: old numbers must never pass for current ones.
    func replacing(_ old: AgentQuota?) -> AgentQuota {
        guard groups.isEmpty, !signedOut, var old, !old.groups.isEmpty,
              updatedAt.timeIntervalSince(old.updatedAt) < Self.keepOldFor,
              !old.groups.flatMap({ [$0.fiveHour, $0.weekly] }).contains(where: { ($0?.resetsAt).map { $0 <= updatedAt } ?? false })
        else { return self }
        old.error = error
        return old
    }

    /// Groups worth a row: the ones used in this period. An unused group (Antigravity's Claude and GPT models
    /// when you only use Gemini) is hidden until it's used. If nothing is used yet, the first group stays.
    var visibleGroups: [QuotaGroup] {
        let used = groups.filter { !$0.isUnused }
        return used.isEmpty ? Array(groups.prefix(1)) : used
    }

    /// The group with the least quota left, used for the compact strip.
    var tightestGroup: QuotaGroup? {
        groups.min { ($0.lowest ?? 1) < ($1.lowest ?? 1) }
    }
}
