import SwiftUI

enum AgentKind: String, CaseIterable, Identifiable {
    case claude, codex, antigravity

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        }
    }

    var mono: String {
        switch self {
        case .claude: return "CC"
        case .codex: return "CX"
        case .antigravity: return "AG"
        }
    }

    var color: Color {
        switch self {
        case .claude: return Color(hex: 0xE8956B)
        case .codex: return Color(hex: 0x86A8FF)
        case .antigravity: return Color(hex: 0x6FD3A8)
        }
    }

    /// Name of the desktop app to bring forward when a thread row is clicked.
    var appName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        }
    }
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

    var lowest: Double? {
        [fiveHour, weekly].compactMap { $0 }.filter { !$0.unused }.map(\.remaining).min()
    }
}

struct AgentQuota: Equatable {
    let agent: AgentKind
    var groups: [QuotaGroup]
    var error: String?
    var updatedAt: Date

    /// The group with the least quota left, used for the compact strip.
    var tightestGroup: QuotaGroup? {
        groups.min { ($0.lowest ?? 1) < ($1.lowest ?? 1) }
    }
}
