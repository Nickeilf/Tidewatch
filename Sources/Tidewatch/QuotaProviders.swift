import Foundation

// MARK: - Codex: `codex app-server` → account/rateLimits/read

enum CodexQuota {
    static func fetch() async -> AgentQuota {
        var q = AgentQuota(agent: .codex, groups: [], updatedAt: Date())
        guard let exe = Paths.executable("codex") else {
            q.error = L.f("%@ command not found", "codex"); return q
        }
        let input = [
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"tidewatch","version":"0.1"}}}"#,
            #"{"jsonrpc":"2.0","method":"initialized"}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"account/rateLimits/read"}"#,
        ].joined(separator: "\n") + "\n"
        do {
            let out = try await Shell.run(exe, ["app-server"], input: input, timeout: 25) { text in
                text.split(separator: "\n").contains { $0.hasPrefix(#"{"id":2,"#) || $0.contains(#""id":2,"result""#) }
            }
            guard let line = out.split(separator: "\n").first(where: { $0.contains(#""id":2"#) }),
                  let obj = FileTail.json(String(line)),
                  let result = obj["result"] as? [String: Any],
                  let limits = result["rateLimits"] as? [String: Any] else {
                q.error = L.f("%@ returned no usage", "codex"); return q
            }
            // The plan type is left out on purpose: Antigravity doesn't report one, so no agent shows it.
            q.groups = [QuotaGroup(id: "codex", subtitle: "",
                                   fiveHour: window(limits["primary"]), weekly: window(limits["secondary"]))]
        } catch {
            q.error = "\(error)"
        }
        return q
    }

    private static func window(_ any: Any?) -> QuotaWindow? {
        guard let w = any as? [String: Any], let used = (w["usedPercent"] as? NSNumber)?.doubleValue else { return nil }
        let mins = (w["windowDurationMins"] as? NSNumber)?.doubleValue ?? 0
        let resets = (w["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        return QuotaWindow(remaining: max(0, 1 - used / 100), resetsAt: resets, windowSeconds: mins * 60)
    }
}

// MARK: - Antigravity: `agy -p /usage --output-format json`

enum AntigravityQuota {
    static func fetch() async -> AgentQuota {
        var q = AgentQuota(agent: .antigravity, groups: [], updatedAt: Date())
        guard let exe = Paths.executable("agy") else {
            q.error = L.f("%@ command not found", "agy"); return q
        }
        do {
            let out = try await Shell.run(exe, ["-p", "/usage", "--output-format", "json", "--print-timeout", "40s"], timeout: 45)
            guard let start = out.firstIndex(of: "{"),
                  let obj = FileTail.json(String(out[start...])),
                  let data = (obj["command"] as? [String: Any])?["data"] as? [String: Any],
                  let groups = data["groups"] as? [[String: Any]] else {
                q.error = L.f("%@ returned no usage", "agy"); return q
            }
            q.groups = groups.map { g in
                let name = g["name"] as? String ?? ""
                var group = QuotaGroup(id: name, subtitle: groupLabel(name), tag: groupTag(name))
                for b in g["buckets"] as? [[String: Any]] ?? [] {
                    let frac = (b["remaining_fraction"] as? NSNumber)?.doubleValue ?? 1
                    let reset = Fmt.parseISO(b["reset_time"] as? String)
                    let unused = (reset?.timeIntervalSince1970 ?? 0) < 86400 // 1970 = window not started
                    switch b["window"] as? String {
                    case "5h":
                        group.fiveHour = QuotaWindow(remaining: frac, resetsAt: unused ? nil : reset, windowSeconds: 5 * 3600, unused: unused)
                    case "weekly":
                        group.weekly = QuotaWindow(remaining: frac, resetsAt: unused ? nil : reset, windowSeconds: 7 * 86400, unused: unused)
                    default: break
                    }
                }
                return group
            }
        } catch {
            q.error = "\(error)"
        }
        return q
    }

    private static func groupTag(_ name: String) -> String {
        switch name.lowercased() {
        case let n where n.hasPrefix("gemini"): return "Gemini"
        case let n where n.contains("claude") && n.contains("gpt"): return "Claude · GPT"
        default: return name
        }
    }

    private static func groupLabel(_ name: String) -> String {
        switch name.lowercased() {
        case let n where n.hasPrefix("gemini"): return L.t("Gemini models")
        case let n where n.contains("claude") && n.contains("gpt"): return L.t("Claude and GPT models")
        default: return name
        }
    }
}


// MARK: - Grok: `grok usage --json`

/// The weekly limit of the Grok plan. Grok Build, Grok Bot and the `grok` command share it, so the command's answer
/// covers all three. Only the command talks to Grok; Tidewatch never reads its login.
enum GrokQuota {
    static func fetch() async -> AgentQuota {
        guard let exe = Paths.executable("grok") else {
            return AgentQuota(agent: .grok, groups: [], error: L.f("%@ command not found", "grok"), updatedAt: Date())
        }
        do {
            return parse(try await Shell.run(exe, ["usage", "--json"], withErrors: true, timeout: 25))
        } catch {
            return AgentQuota(agent: .grok, groups: [], error: "\(error)", updatedAt: Date())
        }
    }

    /// Reads `{"status":"ok","period":"weekly","usedPercent":3.8,"resetsAt":"…","partialFailure":null}`.
    /// Anything incomplete is an error, never 0% used.
    static func parse(_ out: String, now: Date = Date()) -> AgentQuota {
        var q = AgentQuota(agent: .grok, groups: [], updatedAt: now)
        guard let start = out.firstIndex(of: "{"), let end = out.lastIndex(of: "}"), start < end,
              let o = FileTail.json(String(out[start...end])) else {
            q.signedOut = out.localizedCaseInsensitiveContains("not signed in")
            q.error = q.signedOut ? L.f("Sign in: %@", "grok login") : L.f("%@ returned no usage", "grok")
            return q
        }
        guard o["status"] as? String == "ok", o["partialFailure"] == nil || o["partialFailure"] is NSNull,
              let used = (o["usedPercent"] as? NSNumber)?.doubleValue, (0...100).contains(used) else {
            q.error = L.f("%@ returned no usage", "grok"); return q
        }
        // Older Cursor plans count by month, which would be wrong under "Weekly".
        guard o["period"] as? String == "weekly" else { q.error = L.t("Not a weekly plan"); return q }
        q.groups = [QuotaGroup(id: "grok", subtitle: "", weekly: QuotaWindow(
            remaining: 1 - used / 100, resetsAt: Fmt.parseISO(o["resetsAt"] as? String), windowSeconds: 7 * 86400))]
        return q
    }
}
