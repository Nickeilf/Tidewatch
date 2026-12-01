import Foundation

/// One quota window cycle (a single 5-hour window, or a single week) and the most of it that was used.
struct WindowRecord: Codable, Equatable {
    var agent: AgentKind.RawValue
    var group: String
    var groupLabel: String
    /// "5h" or "weekly"
    var window: String
    /// When this cycle resets; identifies the cycle.
    var resetsAt: Date
    var length: TimeInterval
    /// Highest share used that was seen during the cycle, 0...1.
    var peakUsed: Double
    var lastSeen: Date

    var key: String { "\(agent)|\(group)|\(window)" }
    var start: Date { resetsAt.addingTimeInterval(-length) }
    var isCurrent: Bool { resetsAt > Date() }
    /// Codex and Antigravity report an idle 5-hour window as 0% used with a reset that keeps moving, so a
    /// window only counts once something was used in it.
    var wasUsed: Bool { peakUsed >= 0.005 }
}

/// Summary of one agent group's windows over a period, for the Stats tab.
struct WindowStats: Equatable {
    /// Peak use of each cycle, oldest first; the last one may still be running.
    var cycles: [WindowRecord]
    var finished: [WindowRecord] { cycles.filter { !$0.isCurrent } }
    var averageUsed: Double? {
        let f = finished
        return f.isEmpty ? nil : f.map(\.peakUsed).reduce(0, +) / Double(f.count)
    }
    /// Cycles that hit the limit (95% or more).
    var maxedCount: Int { finished.filter { $0.peakUsed >= 0.95 }.count }
}

/// Keeps a small local history of quota windows in `~/.tidewatch/history.json`.
/// Every quota refresh updates the running cycle's peak; Codex history is also rebuilt from its own logs.
final class QuotaHistory {
    static let shared = QuotaHistory()
    static let path = Paths.dataDir + "/history.json"

    private let lock = NSLock()
    private var records: [WindowRecord] = []
    private let keepDays: Double = 35
    /// Where records are saved; nil keeps them in memory only (tests), so the real history is never overwritten.
    private let savePath: String?

    init(records: [WindowRecord]? = nil) {
        if let records { self.records = records; savePath = nil; return }
        savePath = Self.path
        if let data = FileManager.default.contents(atPath: Self.path),
           let decoded = try? Self.decoder.decode([WindowRecord].self, from: data) {
            self.records = decoded
        }
    }

    var all: [WindowRecord] { lock.lock(); defer { lock.unlock() }; return records }

    // MARK: Recording

    /// Folds the latest quota readings into the history and saves it.
    func record(_ quotas: [AgentQuota], at now: Date = Date()) {
        lock.lock()
        for q in quotas {
            for g in q.groups {
                for (w, name) in [(g.fiveHour, "5h"), (g.weekly, "weekly")] {
                    guard let w, !w.unused, let reset = w.resetsAt, w.windowSeconds > 0 else { continue }
                    merge(WindowRecord(agent: q.agent.rawValue, group: g.id, groupLabel: g.subtitle, window: name,
                                       resetsAt: reset, length: w.windowSeconds, peakUsed: 1 - w.remaining, lastSeen: now))
                }
            }
        }
        prune(now: now)
        let snapshot = records
        lock.unlock()
        save(snapshot)
    }

    /// Same key and a reset time within 10 minutes means the same cycle (reset times read from text are rounded).
    private func merge(_ r: WindowRecord) {
        if let i = records.firstIndex(where: { $0.key == r.key && abs($0.resetsAt.timeIntervalSince(r.resetsAt)) < 600 }) {
            records[i].peakUsed = max(records[i].peakUsed, r.peakUsed)
            records[i].lastSeen = max(records[i].lastSeen, r.lastSeen)
            if !r.groupLabel.isEmpty { records[i].groupLabel = r.groupLabel }
        } else if r.window != "5h" || r.wasUsed {
            // An idle 5-hour window would otherwise add a new 0% record every few minutes.
            records.append(r)
        }
    }

    private func prune(now: Date) {
        records.removeAll { $0.resetsAt < now.addingTimeInterval(-keepDays * 86400) }
        records.sort { $0.resetsAt < $1.resetsAt }
    }

    private func save(_ snapshot: [WindowRecord]) {
        guard let savePath else { return }
        let url = URL(fileURLWithPath: savePath)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? Self.encoder.encode(snapshot) { try? data.write(to: url, options: .atomic) }
    }

    // MARK: Codex backfill

    /// Codex logs a `rate_limits` snapshot with most turns, so its past windows can be rebuilt from the
    /// last week of rollout logs. Safe to run repeatedly: cycles are merged by peak.
    func backfillCodex(days: Int = 8) {
        let root = Paths.home + "/.codex/sessions"
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        guard let walker = FileManager.default.enumerator(atPath: root) else { return }
        var found: [WindowRecord] = []
        while let rel = walker.nextObject() as? String {
            guard rel.hasSuffix(".jsonl") else { continue }
            let path = root + "/" + rel
            guard let mod = Paths.modDate(path), mod > cutoff,
                  let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") where line.contains("\"rate_limits\"") {
                guard let o = FileTail.json(String(line)),
                      let ts = Fmt.parseISO(o["timestamp"] as? String),
                      let limits = Self.findRateLimits(o) else { continue }
                for (key, name) in [("primary", "5h"), ("secondary", "weekly")] {
                    guard let w = limits[key] as? [String: Any],
                          let used = (w["used_percent"] as? NSNumber)?.doubleValue,
                          let reset = (w["resets_at"] as? NSNumber)?.doubleValue,
                          let mins = (w["window_minutes"] as? NSNumber)?.doubleValue else { continue }
                    found.append(WindowRecord(agent: AgentKind.codex.rawValue, group: "codex", groupLabel: "", window: name,
                                              resetsAt: Date(timeIntervalSince1970: reset), length: mins * 60,
                                              peakUsed: used / 100, lastSeen: ts))
                }
            }
        }
        guard !found.isEmpty else { return }
        lock.lock()
        found.forEach(merge)
        prune(now: Date())
        let snapshot = records
        lock.unlock()
        save(snapshot)
        log.notice("Backfilled \(found.count, privacy: .public) Codex rate-limit snapshots")
    }

    private static func findRateLimits(_ any: Any) -> [String: Any]? {
        if let d = any as? [String: Any] {
            if let r = d["rate_limits"] as? [String: Any] { return r }
            for v in d.values { if let r = findRateLimits(v) { return r } }
        }
        return nil
    }

    // MARK: Stats

    /// Windows that ended (or are running) in the last `days` days, per agent group. 5-hour windows with
    /// nothing used are left out (older versions saved them while an agent sat idle).
    static func stats(_ records: [WindowRecord], agent: AgentKind, group: String, window: String,
                      days: Double, now: Date = Date()) -> WindowStats {
        let from = now.addingTimeInterval(-days * 86400)
        let cycles = records
            .filter { $0.agent == agent.rawValue && $0.group == group && $0.window == window && $0.resetsAt > from }
            .filter { window != "5h" || $0.wasUsed }
            .sorted { $0.resetsAt < $1.resetsAt }
        return WindowStats(cycles: cycles)
    }

    /// Distinct (agent, group) pairs that have history, in agent order.
    static func groups(_ records: [WindowRecord]) -> [(agent: AgentKind, group: String, label: String)] {
        var seen = Set<String>()
        var out: [(AgentKind, String, String)] = []
        for agent in AgentKind.allCases {
            for r in records where r.agent == agent.rawValue && !seen.contains(r.group) {
                seen.insert(r.group)
                let label = records.last { $0.agent == r.agent && $0.group == r.group && !$0.groupLabel.isEmpty }?.groupLabel ?? ""
                out.append((agent, r.group, label))
            }
        }
        // A label only tells groups apart; an agent with a single group gets none (older records may hold a plan name).
        return out.map { item in
            let several = out.filter { $0.0 == item.0 }.count > 1
            return (agent: item.0, group: item.1, label: several ? item.2 : "")
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d
    }()
}
