import Foundation

/// Claude Code quota, from two sources in order:
/// 1. `~/.tidewatch/claude-usage.json`, written by the optional status line script (scripts/claude-statusline.sh)
///    whenever Claude Code runs in a terminal. Used when it is less than 10 minutes old.
/// 2. `claude -p /usage`, the same report the /usage command shows. It runs locally and uses no tokens.
enum ClaudeQuota {
    static let cachePath = Paths.dataDir + "/claude-usage.json"

    static func fetch() async -> AgentQuota {
        if let cached = fromStatusLineCache() { return cached }
        return await fromCLI()
    }

    // MARK: claude -p /usage

    private static func fromCLI() async -> AgentQuota {
        var q = AgentQuota(agent: .claude, groups: [], updatedAt: Date())
        guard let exe = Paths.executable("claude") else {
            q.error = L.f("%@ command not found", "claude"); return q
        }
        do {
            let out = try await Shell.run(exe, ["-p", "/usage", "--output-format", "json",
                                                "--no-session-persistence", "--strict-mcp-config"], timeout: 45)
            guard let start = out.firstIndex(of: "{"),
                  let obj = FileTail.json(String(out[start...])),
                  let text = obj["result"] as? String else {
                q.error = L.f("%@ returned no usage", "claude"); return q
            }
            let group = parse(text)
            if group.fiveHour == nil && group.weekly == nil {
                // Signed out, `/usage` still succeeds but prints only the session's cost, so ask separately.
                let status = try? await Shell.run(exe, ["auth", "status"], timeout: 15)
                q = noUsage(authStatus: status ?? "")
            } else {
                q.groups = [group]
            }
        } catch {
            q.error = "\(error)"
        }
        return q
    }

    /// Why `/usage` had no limits in it. Only `loggedIn` is read from `claude auth status`.
    static func noUsage(authStatus: String, now: Date = Date()) -> AgentQuota {
        var q = AgentQuota(agent: .claude, groups: [], error: L.f("%@ returned no usage", "claude"), updatedAt: now)
        if let start = authStatus.firstIndex(of: "{"), let end = authStatus.lastIndex(of: "}"), start < end,
           FileTail.json(String(authStatus[start...end]))?["loggedIn"] as? Bool == false {
            q.signedOut = true
            q.error = L.f("Sign in: %@", "claude auth login")
        }
        return q
    }

    /// Parses lines like
    ///   Current session: 19% used · resets Nov 28 at 4:10am (Europe/London)
    ///   Current week (all models): 11% used · day 1 of 7 · resets Nov 30 at 8pm (Europe/London)
    /// Only the share and the reset are read; whatever else stands between the dots is skipped, as it varies by version.
    static func parse(_ text: String) -> QuotaGroup {
        var group = QuotaGroup(id: "claude", subtitle: "")
        let pattern = #"^Current (session|week)(?: \(([^)]*)\))?:\s*([\d.]+)% used\b(?:.*?·\s*resets (.+?)(?: \(([^)]+)\))?\s*(?:·|$))?"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return group }
        for line in text.split(whereSeparator: \.isNewline).map(String.init) {
            let ns = line as NSString
            guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            func cap(_ i: Int) -> String? {
                let r = m.range(at: i); return r.location == NSNotFound ? nil : ns.substring(with: r)
            }
            guard let used = cap(3).flatMap(Double.init) else { continue }
            let reset = cap(4).flatMap { resetDate($0, zone: cap(5)) }
            if cap(1) == "session" {
                group.fiveHour = QuotaWindow(remaining: max(0, 1 - used / 100), resetsAt: reset, windowSeconds: 5 * 3600)
            } else if group.weekly == nil || (cap(2) ?? "").contains("all") {
                // Prefer the "all models" weekly line over model-specific ones.
                group.weekly = QuotaWindow(remaining: max(0, 1 - used / 100), resetsAt: reset, windowSeconds: 7 * 86400)
            }
        }
        return group
    }

    /// "Nov 28 at 4:10am", "Nov 30 at 8pm", or a time alone ("4:10am") meaning the next occurrence.
    static func resetDate(_ raw: String, zone: String?) -> Date? {
        let tz = zone.flatMap(TimeZone.init(identifier:)) ?? .current
        let s = raw.replacingOccurrences(of: " at ", with: " ").trimmingCharacters(in: .whitespaces)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let now = Date()

        for format in ["MMM d h:mma", "MMM d ha", "MMM d, yyyy h:mma", "MMM d, yyyy ha"] {
            f.dateFormat = format
            guard let d = f.date(from: s) else { continue }
            if format.contains("yyyy") { return d }
            var c = cal.dateComponents([.month, .day, .hour, .minute], from: d)
            c.year = cal.component(.year, from: now)
            guard var date = cal.date(from: c) else { continue }
            if date < now.addingTimeInterval(-86400) { date = cal.date(byAdding: .year, value: 1, to: date) ?? date }
            return date
        }
        for format in ["h:mma", "ha"] {
            f.dateFormat = format
            guard let t = f.date(from: s) else { continue }
            let tc = cal.dateComponents([.hour, .minute], from: t)
            var date = cal.date(bySettingHour: tc.hour ?? 0, minute: tc.minute ?? 0, second: 0, of: now) ?? now
            if date < now { date = cal.date(byAdding: .day, value: 1, to: date) ?? date }
            return date
        }
        return nil
    }

    // MARK: Status line cache

    private static func fromStatusLineCache() -> AgentQuota? {
        guard let mod = Paths.modDate(cachePath), Date().timeIntervalSince(mod) < 600,
              let data = FileManager.default.contents(atPath: cachePath),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let limits = obj["rate_limits"] as? [String: Any] else { return nil }
        let group = QuotaGroup(id: "claude", subtitle: "",
                               fiveHour: window(limits["five_hour"], seconds: 5 * 3600),
                               weekly: window(limits["seven_day"], seconds: 7 * 86400))
        guard group.fiveHour != nil || group.weekly != nil else { return nil }
        return AgentQuota(agent: .claude, groups: [group], updatedAt: mod)
    }

    private static func window(_ any: Any?, seconds: TimeInterval) -> QuotaWindow? {
        guard let w = any as? [String: Any],
              let used = (w["used_percentage"] as? NSNumber ?? w["utilization"] as? NSNumber)?.doubleValue else { return nil }
        var reset: Date?
        if let n = w["resets_at"] as? NSNumber {
            reset = Date(timeIntervalSince1970: n.doubleValue > 1e11 ? n.doubleValue / 1000 : n.doubleValue)
        } else {
            reset = Fmt.parseISO(w["resets_at"] as? String)
        }
        return QuotaWindow(remaining: max(0, 1 - used / 100), resetsAt: reset, windowSeconds: seconds)
    }
}
