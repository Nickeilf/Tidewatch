import Foundation

// Token use per agent per day, read from each agent's own local logs. Only what this Mac's logs record.
// - Claude Code: `message.usage` in ~/.claude/projects/**/*.jsonl. One reply is written on several lines
//   (one per content block) with the same message id and usage, so each id counts once.
// - Codex: `token_count` events in ~/.codex/sessions/**/*.jsonl. `last_token_usage` is the call's own use;
//   an event repeated with an unchanged running total is skipped.
// - Antigravity: steps with `input_tokens` in brain/<id>/.system_generated/logs/transcript.jsonl.

/// Tokens of one call, or a sum of calls. `input` excludes cached input.
struct TokenTally: Equatable {
    var input = 0
    var cacheWrite = 0
    var cacheRead = 0
    var output = 0

    var total: Int { input + cacheWrite + cacheRead + output }
    var cached: Int { cacheWrite + cacheRead }
    /// Share of the prompt served from cache: cache reads ÷ (fresh input + cache writes + cache reads).
    var cacheHitRate: Double? {
        let prompt = input + cacheWrite + cacheRead
        return prompt > 0 ? Double(cacheRead) / Double(prompt) : nil
    }

    static func + (a: TokenTally, b: TokenTally) -> TokenTally {
        TokenTally(input: a.input + b.input, cacheWrite: a.cacheWrite + b.cacheWrite,
                   cacheRead: a.cacheRead + b.cacheRead, output: a.output + b.output)
    }
    static func += (a: inout TokenTally, b: TokenTally) { a = a + b }
}

/// Tokens used in one 5-hour window. A window opens with the first call after the last one closed and lasts
/// 5 hours, the way a quota window does, so idle time between them is a gap.
struct TokenWindow: Equatable {
    var start: Date
    var tally: TokenTally
    var end: Date { start.addingTimeInterval(TokenUsage.windowLength) }
}

/// Daily totals and 5-hour windows for every agent. Days are local midnights.
struct TokenUsage: Equatable {
    var days: [AgentKind: [Date: TokenTally]] = [:]
    var windows: [AgentKind: [TokenWindow]] = [:]
    static let windowLength: TimeInterval = 5 * 3600

    /// Groups per-minute totals into 5-hour windows, oldest first.
    static func windows(_ minutes: [Date: TokenTally]) -> [TokenWindow] {
        var out: [TokenWindow] = []
        for minute in minutes.keys.sorted() {
            if let last = out.last, minute < last.end {
                out[out.count - 1].tally += minutes[minute]!
            } else {
                out.append(TokenWindow(start: minute, tally: minutes[minute]!))
            }
        }
        return out
    }

    /// The last `count` days ending today, oldest first, with zero for days without use.
    func series(_ agent: AgentKind, count: Int, now: Date = Date()) -> [(day: Date, tally: TokenTally)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        return (0..<count).reversed().map { back in
            let day = cal.date(byAdding: .day, value: -back, to: today)!
            return (day, days[agent]?[day] ?? TokenTally())
        }
    }

    /// Sum over the 7 days ending today (`weeksBack` 0) or the 7 before that (1).
    func week(_ agent: AgentKind, weeksBack: Int = 0, now: Date = Date()) -> TokenTally {
        series(agent, count: 7 * (weeksBack + 1), now: now).prefix(7).reduce(TokenTally()) { $0 + $1.tally }
    }

    var isEmpty: Bool { days.values.allSatisfy { $0.isEmpty } }
}

// MARK: - Line parsers

enum TokenLines {
    struct Call { var id: String?; var at: Date; var tally: TokenTally; var runningTotal: Int? }

    static func claude(_ line: String) -> Call? {
        guard line.contains("\"usage\""), let o = FileTail.json(line),
              let m = o["message"] as? [String: Any], let u = m["usage"] as? [String: Any],
              let at = Fmt.parseISO(o["timestamp"] as? String) else { return nil }
        let t = TokenTally(input: int(u["input_tokens"]), cacheWrite: int(u["cache_creation_input_tokens"]),
                           cacheRead: int(u["cache_read_input_tokens"]), output: int(u["output_tokens"]))
        guard t.total > 0 else { return nil }
        return Call(id: m["id"] as? String, at: at, tally: t)
    }

    static func codex(_ line: String) -> Call? {
        guard line.contains("\"token_count\""), let o = FileTail.json(line),
              let p = o["payload"] as? [String: Any], let info = p["info"] as? [String: Any],
              let last = info["last_token_usage"] as? [String: Any],
              let at = Fmt.parseISO(o["timestamp"] as? String) else { return nil }
        let cached = int(last["cached_input_tokens"])
        let t = TokenTally(input: max(0, int(last["input_tokens"]) - cached), cacheWrite: int(last["cache_write_input_tokens"]),
                           cacheRead: cached, output: int(last["output_tokens"]))
        guard t.total > 0 else { return nil }
        let running = (info["total_token_usage"] as? [String: Any]).map { int($0["total_tokens"]) }
        return Call(id: nil, at: at, tally: t, runningTotal: running)
    }

    static func antigravity(_ line: String) -> Call? {
        guard line.contains("\"input_tokens\""), let o = FileTail.json(line),
              let at = Fmt.parseISO(o["created_at"] as? String) else { return nil }
        let t = TokenTally(input: int(o["input_tokens"]), cacheRead: int(o["cache_read_tokens"]), output: int(o["output_tokens"]))
        guard t.total > 0 else { return nil }
        return Call(id: nil, at: at, tally: t)
    }

    private static func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
}

// MARK: - Incremental scanning

/// Reads only what each log file gained since the last scan, so refreshing is cheap even for large transcripts.
final class TokenScanner {
    static let shared = TokenScanner()

    struct FileState {
        var offset: UInt64 = 0
        var days: [Date: TokenTally] = [:]
        /// Totals per minute, which `TokenUsage.windows` groups into 5-hour windows.
        var minutes: [Date: TokenTally] = [:]
        var seenIDs = Set<String>()
        var lastRunningTotal: Int?
    }

    private let lock = NSLock()
    private var states: [String: FileState] = [:]
    /// How far back to read. Two weeks of bars plus a margin.
    let daysBack = 15

    func scan(now: Date = Date()) -> TokenUsage {
        lock.lock(); defer { lock.unlock() }
        let cutoff = Calendar.current.date(byAdding: .day, value: -daysBack, to: Calendar.current.startOfDay(for: now))!
        var usage = TokenUsage()
        var live = Set<String>()
        let sources: [(AgentKind, [String], (String) -> TokenLines.Call?)] = [
            (.claude, Self.files(under: [ClaudeThreads.projectsDir], since: cutoff), TokenLines.claude),
            (.codex, Self.files(under: [CodexThreads.sessionsDir], since: cutoff), TokenLines.codex),
            (.antigravity, Self.files(under: AntigravityThreads.roots.map { $0 + "/brain" }, since: cutoff,
                                      named: "transcript.jsonl"), TokenLines.antigravity),
        ]
        for (agent, paths, parse) in sources {
            var days: [Date: TokenTally] = [:], minutes: [Date: TokenTally] = [:]
            for path in paths {
                live.insert(path)
                let state = update(path, cutoff: cutoff, parse: parse)
                for (d, t) in state.days where d >= cutoff { days[d, default: TokenTally()] += t }
                for (m, t) in state.minutes where m >= cutoff { minutes[m, default: TokenTally()] += t }
            }
            usage.days[agent] = days
            usage.windows[agent] = TokenUsage.windows(minutes)
        }
        states = states.filter { live.contains($0.key) }
        return usage
    }

    /// Reads what `path` gained since the last call. Internal for tests.
    func update(_ path: String, cutoff: Date, parse: (String) -> TokenLines.Call?) -> FileState {
        var s = states[path] ?? FileState()
        let size = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.uint64Value ?? 0
        if size < s.offset { s = FileState() }          // rewritten or truncated: start over
        guard size > s.offset, let h = FileHandle(forReadingAtPath: path) else { states[path] = s; return s }
        defer { try? h.close() }
        try? h.seek(toOffset: s.offset)
        let data = (try? h.readToEnd()) ?? Data()
        // Stop at the last complete line; a half-written one is read next time.
        guard let end = data.lastIndex(of: UInt8(ascii: "\n")) else { states[path] = s; return s }
        let chunk = data[data.startIndex...end]
        s.offset += UInt64(chunk.count)
        let cal = Calendar.current
        for line in String(decoding: chunk, as: UTF8.self).split(separator: "\n") {
            guard let call = parse(String(line)), call.at >= cutoff else { continue }
            if let id = call.id {
                guard s.seenIDs.insert(id).inserted else { continue }
            }
            if let running = call.runningTotal {
                guard running != s.lastRunningTotal else { continue }
                s.lastRunningTotal = running
            }
            s.days[cal.startOfDay(for: call.at), default: TokenTally()] += call.tally
            let minute = Date(timeIntervalSince1970: (call.at.timeIntervalSince1970 / 60).rounded(.down) * 60)
            s.minutes[minute, default: TokenTally()] += call.tally
        }
        states[path] = s
        return s
    }

    /// `.jsonl` files below the roots changed since `since` (or only files called `named`).
    static func files(under roots: [String], since: Date, named: String? = nil) -> [String] {
        var out: [String] = []
        let fm = FileManager.default
        for root in roots {
            guard let e = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.contentModificationDateKey],
                                        options: [.skipsPackageDescendants]) else { continue }
            for case let url as URL in e {
                if let named { guard url.lastPathComponent == named else { continue } }
                else { guard url.pathExtension == "jsonl" else { continue } }
                guard let mod = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      mod >= since else { continue }
                out.append(url.path)
            }
        }
        return out
    }
}

extension Fmt {
    /// "950", "12.3K", "4.1M", "1.2B"
    static func tokens(_ n: Int) -> String {
        let v = Double(n)
        func f(_ x: Double, _ unit: String) -> String {
            x >= 100 ? "\(Int(x.rounded()))\(unit)" : String(format: "%.1f%@", x, unit)
        }
        if n < 1000 { return "\(n)" }
        if v < 1e6 { return f(v / 1e3, "K") }
        if v < 1e9 { return f(v / 1e6, "M") }
        return f(v / 1e9, "B")
    }
}
