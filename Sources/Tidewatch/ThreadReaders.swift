import Foundation

/// Finished threads stay in the list this long, then drop off.
let recentWindow: TimeInterval = 30 * 60

// MARK: - Activity text

/// What a thread is doing, assembled from three kinds of evidence in its log.
struct Activity {
    /// The step marked in progress in the agent's own plan / task list.
    var step: String?
    /// The latest thing the agent said or summarised mid-turn (commentary, thinking summary).
    var narrative: String?
    /// The latest concrete action (a command with its description, a file edit, a search).
    var action: String?

    /// One line for the row: the step (or narrative), then the action.
    var line: String {
        let head = step ?? narrative
        switch (head, action) {
        case let (h?, a?) where !a.isEmpty: return h + " · " + a
        case let (h?, _): return h
        case let (nil, a?): return a
        default: return ""
        }
    }

    /// Plan state rebuilt from plan tool calls, in order.
    struct Plan {
        var items: [(text: String, status: String)] = []
        var current: String? { items.first { $0.status == "in_progress" }?.text }

        mutating func replace(_ new: [(String, String)]) { items = new.map { (text: $0.0, status: $0.1) } }

        /// update_plan's {"advance": true}: finish the current step, start the next pending one.
        mutating func advance() {
            if let i = items.firstIndex(where: { $0.status == "in_progress" }) { items[i].status = "completed" }
            if let j = items.firstIndex(where: { $0.status == "pending" }) { items[j].status = "in_progress" }
        }

        /// update_plan's {"done": [n], "start": m} with 1-based indexes.
        mutating func mark(done: [Int], start: Int?) {
            for n in done where items.indices.contains(n - 1) { items[n - 1].status = "completed" }
            if let s = start, items.indices.contains(s - 1) {
                for i in items.indices where items[i].status == "in_progress" { items[i].status = "completed" }
                items[s - 1].status = "in_progress"
            }
        }

        mutating func finish() { for i in items.indices { items[i].status = "completed" } }
    }
}

enum Phrase {
    /// First sentence, cleaned of markdown emphasis, capped in length.
    static func firstSentence(_ s: String, max: Int = 60) -> String? {
        var t = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let line = t.split(whereSeparator: \.isNewline).first { t = String(line) }
        for sep in ["。", "！", "？", ". ", "! ", "? ", "：", ": "] {
            if let r = t.range(of: sep), t.distance(from: t.startIndex, to: r.lowerBound) >= 4 {
                t = String(t[..<r.lowerBound]); break
            }
        }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.count > max ? String(t.prefix(max)) + "…" : t
    }
}

/// Re-parsing a large log every few seconds is wasteful, so results are kept until the file grows.
final class ParseCache<Value> {
    private var store: [String: (size: UInt64, value: Value)] = [:]
    private let lock = NSLock()

    func value(for path: String, compute: () -> Value) -> Value {
        let size = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.uint64Value ?? 0
        lock.lock()
        if let hit = store[path], hit.size == size { lock.unlock(); return hit.value }
        lock.unlock()
        let v = compute()
        lock.lock(); store[path] = (size, v); lock.unlock()
        return v
    }
}

// MARK: - Claude Code
// ~/.claude/sessions/<pid>.json describes each running Claude Code process (status idle / busy / waiting).
// The transcript ~/.claude/projects/<encoded cwd>/<sessionId>.jsonl tells what it is doing.
// Thinking is stored without its text, so activity comes from the task list, mid-turn text and tool calls.

enum ClaudeThreads {
    static let sessionsDir = Paths.home + "/.claude/sessions"
    static let projectsDir = Paths.home + "/.claude/projects"

    struct Parsed {
        var running = Activity()
        var waitingAction: String?
        var finalText: String?
        /// The newest tool call that has no result yet: what Claude Code is waiting on.
        var pending: InputRequest?
    }

    private static let cache = ParseCache<Parsed>()

    static func read() -> [AgentThread] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: sessionsDir)) ?? []
        var result: [AgentThread] = []
        for f in files where f.hasSuffix(".json") {
            guard let data = FileManager.default.contents(atPath: sessionsDir + "/" + f),
                  let s = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let pid = (s["pid"] as? NSNumber)?.int32Value, kill(pid, 0) == 0,
                  let sessionId = s["sessionId"] as? String else { continue }

            let raw = (s["status"] as? String ?? "").lowercased()
            let waitingFor = s["waitingFor"]
            let changed = ((s["statusUpdatedAt"] ?? s["updatedAt"]) as? NSNumber)
                .map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } ?? Date()

            let status: ThreadStatus
            if (waitingFor != nil && !(waitingFor is NSNull)) || ["waiting", "requires_action", "blocked"].contains(raw) {
                status = .waiting
            } else if ["busy", "running", "working"].contains(raw) {
                status = .running
            } else {
                guard Date().timeIntervalSince(changed) < recentWindow else { continue }
                status = .done
            }

            let cwd = s["cwd"] as? String
            let title = (s["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Claude Code"

            var activity = ""
            var request: InputRequest?
            if let path = transcriptPath(sessionId: sessionId, cwd: cwd) {
                let p = cache.value(for: path) { parse(path, cwd: cwd) }
                switch status {
                case .running: activity = p.running.line
                case .waiting:
                    request = p.pending
                    activity = p.pending?.summary ?? L.f("Wants to: %@", p.waitingAction ?? p.running.action ?? L.t("continue"))
                case .done: activity = p.finalText ?? p.running.line
                }
            }
            // Desktop sessions open in the Claude app. A terminal session has no desktop id: the app can
            // import it, or its terminal tab can be selected.
            let hostLink = ThreadLink.claude(hostSessionId: s["hostSessionId"] as? String)
            result.append(AgentThread(id: "cc-" + sessionId, agent: .claude, title: title, activity: activity,
                                      status: status, since: changed, cwd: cwd, request: request,
                                      link: hostLink ?? ThreadLink.claudeResume(sessionId: sessionId),
                                      terminal: hostLink == nil ? .pid(pid) : nil))
        }
        return mergeSameSession(result)
    }

    /// Once the Claude app imports a terminal session, both processes report the same session.
    /// Keep one row: the busiest status, the app's link, and the terminal process if there is one.
    static func mergeSameSession(_ threads: [AgentThread]) -> [AgentThread] {
        var merged: [String: AgentThread] = [:]
        var order: [String] = []
        for t in threads {
            guard var kept = merged[t.id] else { merged[t.id] = t; order.append(t.id); continue }
            let appLink = [kept, t].first { $0.terminal == nil }?.link
            let terminal = kept.terminal ?? t.terminal
            if t.status < kept.status || (t.status == kept.status && t.since > kept.since) { kept = t }
            kept.link = appLink ?? kept.link
            kept.terminal = terminal
            merged[t.id] = kept
        }
        return order.compactMap { merged[$0] }
    }

    private static func transcriptPath(sessionId: String, cwd: String?) -> String? {
        if let cwd {
            let encoded = String(cwd.map { $0.isLetter || $0.isNumber ? $0 : "-" })
            let p = "\(projectsDir)/\(encoded)/\(sessionId).jsonl"
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        let dirs = (try? FileManager.default.contentsOfDirectory(atPath: projectsDir)) ?? []
        return dirs.map { "\(projectsDir)/\($0)/\(sessionId).jsonl" }.first { FileManager.default.fileExists(atPath: $0) }
    }

    /// Walks the end of the transcript in order, tracking the plan, the latest commentary and the latest action.
    static func parse(_ path: String, cwd: String?) -> Parsed {
        var plan = Activity.Plan()
        var narrative: String?, action: String?, lastTool: String?, finalText: String?
        var pending: [(id: String, name: String, input: [String: Any])] = []

        for line in FileTail.lines(path, bytes: 768 * 1024) {
            guard let obj = FileTail.json(line), obj["isSidechain"] as? Bool != true,
                  let message = obj["message"] as? [String: Any] else { continue }
            let type = obj["type"] as? String

            if type == "user" {
                // A typed prompt starts a new turn; tool results don't.
                let isPrompt = message["content"] is String
                    || ((message["content"] as? [[String: Any]])?.contains { $0["type"] as? String == "text" } ?? false)
                if isPrompt, obj["isMeta"] as? Bool != true {
                    narrative = nil; action = nil; finalText = nil; pending.removeAll()
                }
                let answered = (message["content"] as? [[String: Any]])?
                    .compactMap { $0["type"] as? String == "tool_result" ? $0["tool_use_id"] as? String : nil } ?? []
                pending.removeAll { answered.contains($0.id) }
                continue
            }
            guard type == "assistant", let content = message["content"] as? [[String: Any]] else { continue }
            for block in content {
                switch block["type"] as? String {
                case "text":
                    if let t = block["text"] as? String, let s = Phrase.firstSentence(t) { narrative = s; finalText = Fmt.oneLine(t) }
                case "tool_use":
                    let name = block["name"] as? String ?? ""
                    let input = block["input"] as? [String: Any] ?? [:]
                    if let id = block["id"] as? String { pending.append((id, name, input)) }
                    if updatePlan(&plan, name: name, input: input) { continue }
                    if let a = describeTool(name, input, cwd: cwd) { action = a; lastTool = a }
                default: break
                }
            }
        }
        var running = Activity(step: plan.current, narrative: narrative, action: action)
        if running.step == nil && running.narrative == nil && running.action == nil { running.action = lastTool }
        let request = pending.last.map { describeRequest($0.name, $0.input, cwd: cwd) }
        return Parsed(running: running, waitingAction: lastTool, finalText: finalText, pending: request)
    }

    /// Phrases a tool call that is waiting for the user as a request: what exactly would run or change.
    static func describeRequest(_ name: String, _ input: [String: Any], cwd: String?) -> InputRequest {
        func str(_ k: String) -> String? { (input[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        switch name {
        case "Bash":
            return InputRequest(kind: .approval, summary: L.f("Run: %@", Fmt.oneLine(str("command") ?? "", max: 160)),
                                detail: str("description"))
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            return InputRequest(kind: .approval, summary: L.f("Edit: %@", Fmt.path(str("file_path") ?? "", cwd: cwd)))
        case "WebFetch":
            return InputRequest(kind: .approval, summary: L.f("Open: %@", str("url") ?? ""))
        case "AskUserQuestion":
            let q = (input["questions"] as? [[String: Any]])?.first
            let options = (q?["options"] as? [[String: Any]])?.compactMap { $0["label"] as? String } ?? []
            return InputRequest(kind: .question, summary: (q?["question"] as? String).map { Fmt.oneLine($0, max: 160) } ?? L.t("Has a question"),
                                detail: options.isEmpty ? nil : options.joined(separator: " / "))
        case "ExitPlanMode":
            return InputRequest(kind: .approval, summary: L.t("Approve the plan"),
                                detail: str("plan").map { Fmt.oneLine($0, max: 160) })
        default:
            let what = describeTool(name, input, cwd: cwd) ?? L.f("Call %@", name.split(separator: "__").last.map(String.init) ?? name)
            return InputRequest(kind: .approval, summary: what)
        }
    }

    /// Applies TodoWrite and the desktop app's update_plan / wrap_up to the plan. Returns true if handled.
    private static func updatePlan(_ plan: inout Activity.Plan, name: String, input: [String: Any]) -> Bool {
        if name == "TodoWrite", let todos = input["todos"] as? [[String: Any]] {
            plan.replace(todos.map { (($0["activeForm"] ?? $0["content"]) as? String ?? "", $0["status"] as? String ?? "") })
            return true
        }
        if name.hasSuffix("__update_plan") {
            if let items = input["items"] as? [[String: Any]] {
                plan.replace(items.map { ($0["content"] as? String ?? "", $0["status"] as? String ?? "") })
            }
            if input["advance"] as? Bool == true { plan.advance() }
            let done = (input["done"] as? [NSNumber])?.map(\.intValue) ?? []
            let start = (input["start"] as? NSNumber)?.intValue
            if !done.isEmpty || start != nil { plan.mark(done: done, start: start) }
            return true
        }
        if name.hasSuffix("__wrap_up") { plan.finish(); return true }
        return false
    }

    /// A short phrase for a tool call, or nil for bookkeeping tools that say nothing about the work.
    static func describeTool(_ name: String, _ input: [String: Any], cwd: String?) -> String? {
        func str(_ k: String) -> String? { (input[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        func file(_ k: String) -> String { str(k).map { URL(fileURLWithPath: $0).lastPathComponent } ?? "" }
        switch name {
        case "Bash":
            if let d = str("description") { return Fmt.oneLine(d, max: 70) }
            return L.f("Run %@", Fmt.oneLine(str("command") ?? "", max: 60))
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return L.f("Edit %@", file("file_path"))
        case "Read": return L.f("Read %@", file("file_path"))
        case "Grep", "Glob": return L.f("Search %@", str("pattern") ?? "")
        case "WebFetch": return L.t("Read web page")
        case "WebSearch": return L.f("Web search %@", str("query") ?? "")
        case "Task", "Agent": return L.f("Subtask: %@", str("description") ?? "")
        case "Skill": return L.f("Load skill %@", str("skill") ?? "")
        case "ToolSearch", "TodoWrite", "AskUserQuestion", "ExitPlanMode", "EnterPlanMode": return nil
        default: break
        }
        if name.hasPrefix("mcp__ccd_") || name.hasPrefix("mcp__visualize__read_me") { return nil }
        if name.hasPrefix("mcp__Claude_Browser__") || name.hasPrefix("mcp__claude-in-chrome__") { return L.t("Use browser") }
        if name == "Artifact" { return L.t("Publish page") }
        let short = name.split(separator: "__").last.map(String.init) ?? name
        return L.f("Call %@", short)
    }
}

// MARK: - Codex
// ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl: one file per thread. A turn is running between
// event_msg task_started and task_complete / turn_aborted. Tool calls carry a human `title`, the agent
// posts commentary mid-turn (AgentMessage), and update_plan holds its step list. Reasoning is encrypted.

enum CodexThreads {
    static let sessionsDir = Paths.home + "/.codex/sessions"
    static let indexPath = Paths.home + "/.codex/session_index.jsonl"

    private static var nameCache: (date: Date, names: [String: String])?
    private static let cache = ParseCache<AgentThread?>()

    static func read() -> [AgentThread] {
        let cutoff = Date().addingTimeInterval(-6 * 3600)
        var files: [(String, Date)] = []
        // Only the last two day folders can hold threads active in the past few hours.
        for day in [Date(), Date().addingTimeInterval(-86400)] {
            let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
            let dir = String(format: "%@/%04d/%02d/%02d", sessionsDir, c.year!, c.month!, c.day!)
            for f in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".jsonl") {
                let p = dir + "/" + f
                if let m = Paths.modDate(p), m > cutoff { files.append((p, m)) }
            }
        }
        let names = threadNames()
        var terminals: [(started: Date, cwd: String?)]?   // fetched once, only if a thread needs it
        return files.compactMap { file in
            // Status depends on the clock as well as the file, so re-check the age windows on cached results.
            guard var t = cache.value(for: file.0, compute: { parse(file.0, modified: file.1, names: names) }) else { return nil }
            if let n = names[String(t.id.dropFirst(3))] { t.title = n }
            if t.status == .done, Date().timeIntervalSince(t.since) > recentWindow { return nil }
            if t.status != .done, Date().timeIntervalSince(file.1) > 3600 { return nil }
            if t.status != .done, !isAlive(t, terminals: &terminals) { return nil }
            return t
        }
    }

    static let locksDir = Paths.home + "/.codex/thread-writer-locks"

    /// A running or waiting thread is real only if some Codex process still has it open:
    /// - nobody holds its lock: it was closed;
    /// - only the background CLI daemon holds it: it belongs to a terminal session, which must still be open,
    ///   in the same folder, and opened before the thread's current turn started.
    /// The Codex desktop app holding it counts as alive, since you can answer it there.
    static func isAlive(_ t: AgentThread, terminals: inout [(started: Date, cwd: String?)]?) -> Bool {
        let lock = "\(locksDir)/\(t.id.dropFirst(3)).lock"
        guard FileManager.default.fileExists(atPath: lock) else { return true } // older Codex without locks
        guard Liveness.isLockHeld(lock) else { return false }
        let holders = Liveness.holders(of: lock)
        let onlyDaemon = !holders.isEmpty && holders.allSatisfy { $0.contains("app-server") && !$0.contains(".app/") }
        guard onlyDaemon else { return true }
        if terminals == nil {
            // A terminal session is a plain `codex` command: not one bundled in an app, and not one of its servers.
            terminals = Liveness.processes().filter { p in
                let exe = p.command.split(separator: " ").first.map(String.init) ?? ""
                guard exe == "codex" || exe.hasSuffix("/codex"), !exe.contains(".app/") else { return false }
                return !p.command.contains("app-server") && !p.command.contains("exec-server")
            }.map { ($0.started, Liveness.cwd(of: $0.pid)) }
        }
        return terminals!.contains { term in
            term.started <= t.since.addingTimeInterval(5) && (term.cwd == nil || t.cwd == nil || term.cwd == t.cwd)
        }
    }

    private static func threadNames() -> [String: String] {
        let mod = Paths.modDate(indexPath) ?? .distantPast
        if let c = nameCache, c.date == mod { return c.names }
        var names: [String: String] = [:]
        if let text = try? String(contentsOfFile: indexPath, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                if let o = FileTail.json(String(line)), let id = o["id"] as? String, let n = o["thread_name"] as? String {
                    names[id] = n
                }
            }
        }
        nameCache = (mod, names)
        return names
    }

    /// How much of the end of a rollout is read on each change.
    static let tailBytes = 512 * 1024

    static func parse(_ path: String, modified: Date, names: [String: String]) -> AgentThread? {
        guard let head = FileTail.firstLine(path).flatMap(FileTail.json),
              let meta = head["payload"] as? [String: Any],
              let id = (meta["id"] ?? meta["session_id"]) as? String else { return nil }
        let cwd = meta["cwd"] as? String

        var started: Date?, finished: Date?, waitingSince: Date?, request: InputRequest?
        var plan = Activity.Plan()
        // Codex doesn't log approval prompts. A call that asks for escalated permissions and has no output
        // yet, under a policy where the user reviews approvals, is waiting on the user.
        var pendingCalls: [(id: String, payload: [String: Any])] = []
        var approvalPolicy = "", reviewer = "user"
        var narrative: String?, action: String?, lastMessage = "", firstUser = ""
        // Codex marks a turn's start and end once each, and the desktop app logs every step at length, so a
        // long turn pushes its start out of the tail. Then find the last markers and settings before it.
        var lines = FileTail.lines(path, bytes: tailBytes)
        let markers = ["task_started", "task_complete", "turn_aborted"]
        if !lines.contains(where: { l in markers.contains { l.contains("\"type\":\"\($0)\"") } }),
           let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.uint64Value,
           size > UInt64(tailBytes) {
            lines = FileTail.lastLines(path, types: markers + ["turn_context", "thread_settings_applied"],
                                       before: size - UInt64(tailBytes)) + lines
        }
        for line in lines {
            guard let o = FileTail.json(line), let p = o["payload"] as? [String: Any] else { continue }
            let ts = Fmt.parseISO(o["timestamp"] as? String) ?? modified
            let kind = p["type"] as? String ?? ""
            switch (o["type"] as? String ?? "", kind) {
            case ("event_msg", "task_started"):
                started = ts; finished = nil; waitingSince = nil; narrative = nil; action = nil; pendingCalls.removeAll()
            case ("turn_context", _), ("event_msg", "thread_settings_applied"):
                let settings = (p["thread_settings"] as? [String: Any]) ?? p
                if let a = settings["approval_policy"] as? String { approvalPolicy = a }
                if let r = settings["approvals_reviewer"] as? String { reviewer = r }
            case ("response_item", "function_call_output"), ("response_item", "custom_tool_call_output"):
                if let callId = p["call_id"] as? String { pendingCalls.removeAll { $0.id == callId } }
            case ("event_msg", "task_complete"), ("event_msg", "turn_aborted"):
                finished = ts; waitingSince = nil
                if let m = p["last_agent_message"] as? String, !m.isEmpty { lastMessage = Fmt.oneLine(m) }
            case ("event_msg", let k) where k.contains("approval_request"):
                waitingSince = ts
                request = codexRequest(p, cwd: cwd)
            case ("event_msg", "item_completed"):
                if let item = p["item"] as? [String: Any], item["type"] as? String == "AgentMessage", finished == nil {
                    let text = (item["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
                    if let s = Phrase.firstSentence(text) { narrative = s }
                }
            case ("response_item", "function_call"), ("response_item", "custom_tool_call"), ("response_item", "local_shell_call"):
                if let callId = p["call_id"] as? String { pendingCalls.append((callId, p)) }
                if (p["name"] as? String) == "update_plan" {
                    if let args = (p["arguments"] as? String).flatMap(FileTail.json), let steps = args["plan"] as? [[String: Any]] {
                        plan.replace(steps.map { ($0["step"] as? String ?? "", $0["status"] as? String ?? "") })
                    }
                } else if let a = describeCall(p, cwd: cwd) {
                    action = a
                }
                waitingSince = nil; request = nil
            case ("response_item", "message"):
                let text = ((p["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()) ?? ""
                if p["role"] as? String == "user", firstUser.isEmpty, !text.hasPrefix("<") { firstUser = Fmt.oneLine(text, max: 40) }
            default: break
            }
        }

        if finished == nil, waitingSince == nil, approvalPolicy != "never", reviewer == "user",
           let call = pendingCalls.last, let escalated = escalationRequest(call.payload, cwd: cwd) {
            waitingSince = modified
            request = escalated
        }

        let status: ThreadStatus, since: Date, activity: String
        let current = Activity(step: plan.current, narrative: narrative, action: action)
        if let finished {
            status = .done; since = finished
            activity = lastMessage.isEmpty ? current.line : lastMessage
        } else if let started {
            status = waitingSince != nil ? .waiting : .running
            since = started
            activity = status == .waiting ? (request?.summary ?? L.f("Waiting for approval: %@", action ?? "")) : current.line
        } else {
            return nil
        }
        let title = names[id] ?? (firstUser.isEmpty ? (cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Codex") : firstUser)
        return AgentThread(id: "cx-" + id, agent: .codex, title: title, activity: activity,
                           status: status, since: since, cwd: cwd, request: status == .waiting ? request : nil,
                           link: ThreadLink.codex(id: id))
    }

    /// A tool call that asks to run outside the sandbox, phrased as the approval Codex is showing.
    static func escalationRequest(_ p: [String: Any], cwd: String?) -> InputRequest? {
        let input = p["input"] as? String ?? ""
        var args: [String: Any] = [:]
        if let s = p["arguments"] as? String, let o = FileTail.json(s) { args = o }
        let escalated = input.contains("require_escalated")
            || args["sandbox_permissions"] as? String == "require_escalated"
            || args["with_escalated_permissions"] as? Bool == true
        guard escalated else { return nil }

        let cmd = (args["cmd"] as? String) ?? (args["command"] as? String)
            ?? (args["command"] as? [String]).map { $0.count >= 3 && $0[1] == "-lc" ? $0[2] : $0.joined(separator: " ") }
            ?? jsString("cmd", in: input)
        let reason = (args["justification"] as? String) ?? jsString("justification", in: input)
        return InputRequest(kind: .approval, summary: L.f("Run: %@", Fmt.oneLine(cmd ?? "", max: 160)), detail: reason)
    }

    /// Reads `key:"value"` out of the JavaScript Codex sends to its exec tool.
    static func jsString(_ key: String, in js: String) -> String? {
        guard let raw = firstMatch(key + #"\s*:\s*"((?:[^"\\]|\\.)*)""#, in: js) else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(("\"" + raw + "\"").utf8), options: .fragmentsAllowed) as? String) ?? raw
    }

    /// Codex approval events carry the command (exec) or the files to change (patch), plus an optional reason.
    private static func codexRequest(_ p: [String: Any], cwd: String?) -> InputRequest {
        let reason = (p["reason"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let parts = p["command"] as? [String] {
            let cmd = parts.count >= 3 && parts[1] == "-lc" ? parts[2] : parts.joined(separator: " ")
            return InputRequest(kind: .approval, summary: L.f("Run: %@", Fmt.oneLine(cmd, max: 160)), detail: reason)
        }
        if let cmd = p["command"] as? String {
            return InputRequest(kind: .approval, summary: L.f("Run: %@", Fmt.oneLine(cmd, max: 160)), detail: reason)
        }
        if let changes = p["changes"] as? [String: Any], !changes.isEmpty {
            let files = changes.keys.sorted().map { URL(fileURLWithPath: $0).lastPathComponent }
            return InputRequest(kind: .approval, summary: L.f("Edit: %@", files.prefix(3).joined(separator: ", ")), detail: reason)
        }
        return InputRequest(kind: .approval, summary: reason ?? L.t("Approve the next step"))
    }

    private static func describeCall(_ p: [String: Any], cwd: String?) -> String? {
        let name = p["name"] as? String ?? "shell"
        var args: [String: Any] = [:]
        if let s = p["arguments"] as? String, let o = FileTail.json(s) { args = o }
        if let a = p["action"] as? [String: Any] { args = a }
        let input = p["input"] as? String ?? ""

        // Most Codex tools carry a short human title written by the model.
        if let title = args["title"] as? String, !title.isEmpty { return Fmt.oneLine(title, max: 70) }
        if let title = firstMatch(#"title\s*:\s*"((?:[^"\\]|\\.)+)""#, in: input) { return Fmt.oneLine(title, max: 70) }

        if let cmd = args["cmd"] as? String ?? args["command"] as? String { return L.f("Run %@", Fmt.oneLine(cmd, max: 60)) }
        if let parts = args["command"] as? [String] {
            let joined = parts.count >= 3 && parts[1] == "-lc" ? parts[2] : parts.joined(separator: " ")
            return L.f("Run %@", Fmt.oneLine(joined, max: 60))
        }
        if let cmd = firstMatch(#"cmd\s*:\s*"((?:[^"\\]|\\.)+)""#, in: input) { return L.f("Run %@", Fmt.oneLine(cmd, max: 60)) }
        if name == "apply_patch" || input.contains("*** Begin Patch") {
            let file = input.split(separator: "\n").first { $0.hasPrefix("*** Update File:") || $0.hasPrefix("*** Add File:") }
                .map { String($0.split(separator: ":", maxSplits: 1).last ?? "").trimmingCharacters(in: .whitespaces) }
            return L.f("Edit %@", file.map { URL(fileURLWithPath: $0).lastPathComponent } ?? L.t("file"))
        }
        if name.contains("search") || name.contains("web") { return L.t("Research") }
        return L.f("Call %@", name)
    }

    private static func firstMatch(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }
}

// MARK: - Antigravity
// Both the Antigravity app and the agy CLI keep a conversation_summaries.db with a title and
// a run status (CASCADE_RUN_STATUS_RUNNING / BUSY / CANCELING / IDLE) per conversation.
// Each conversation's brain/<id>/.system_generated/logs/transcript.jsonl holds readable thinking summaries.

enum AntigravityThreads {
    static let roots = [Paths.home + "/.gemini/antigravity", Paths.home + "/.gemini/antigravity-cli"]
    private static let cache = ParseCache<(Activity, InputRequest?)>()
    /// Step status that Antigravity gives a step paused on the user (a question, or an approval).
    static let waitingStepStatus = "9"

    /// A conversation's own files live under whichever app created it; the IDE's summary DB also lists CLI ones.
    static func locate(_ id: String, _ relative: (String) -> String) -> (root: String, path: String)? {
        for root in roots {
            let p = root + "/" + relative(id)
            if FileManager.default.fileExists(atPath: p) { return (root, p) }
        }
        return nil
    }

    static func read() -> [AgentThread] {
        // Merge both summary DBs by conversation id, keeping a non-empty title from either.
        var byId: [String: [String: String]] = [:]
        var order: [String] = []
        for root in roots {
            let db = root + "/conversation_summaries.db"
            guard FileManager.default.fileExists(atPath: db) else { continue }
            let rows = SQLiteReader.query(db, """
                SELECT conversation_id, title, preview, step_count, last_modified_time, last_user_input_time,
                       workspace_uris, status, killed
                FROM conversation_summaries ORDER BY last_modified_time DESC LIMIT 30
                """)
            for r in rows {
                guard let id = r["conversation_id"] else { continue }
                if var existing = byId[id] {
                    for (k, v) in r where (existing[k] ?? "").isEmpty && !v.isEmpty { existing[k] = v }
                    byId[id] = existing
                } else {
                    byId[id] = r; order.append(id)
                }
            }
        }
        var result: [AgentThread] = []
        for id in order {
            guard let r = byId[id], r["killed"] != "1" else { continue }
            do {
                let raw = r["status"] ?? ""
                let modified = Fmt.parseISO(r["last_modified_time"]) ?? .distantPast
                // An agy session holds presence/<id>.lock while it is open; if nobody holds it, the agent exited.
                let presence = locate(id) { "presence/\($0).lock" }?.path
                let exited = presence.map { !Liveness.isLockHeld($0) } ?? false
                // The run status goes back to IDLE while a step waits on the user; the step itself says WAITING.
                let waitingOnUser = !exited && Date().timeIntervalSince(modified) < 86400 && isWaiting(conversation: id)
                var status: ThreadStatus, since: Date
                if !exited, raw.hasSuffix("RUNNING") || raw.hasSuffix("BUSY") || raw.hasSuffix("CANCELING") {
                    status = .running
                    since = Fmt.parseISO(r["last_user_input_time"]) ?? modified
                } else {
                    guard waitingOnUser || Date().timeIntervalSince(modified) < recentWindow else { continue }
                    status = .done; since = modified
                }
                let workspace = workspacePath(r["workspace_uris"])
                let title = [r["title"], r["preview"]].compactMap { $0 }.first { !$0.isEmpty }.map { Fmt.oneLine($0, max: 60) }
                    ?? workspace.map { URL(fileURLWithPath: $0).lastPathComponent } ?? L.t("Antigravity conversation")

                let transcript = locate(id) { "brain/\($0)/.system_generated/logs/transcript.jsonl" }?.path
                let (act, lastCall) = transcript.map { t in cache.value(for: t) { parse(t) } } ?? (Activity(), nil)
                var activity = act.line

                var request: InputRequest?
                // The run status goes back to IDLE while a step waits on the user; the step itself says WAITING.
                if waitingOnUser {
                    status = .waiting
                    request = lastCall ?? InputRequest(kind: .approval, summary: L.t("Approve the next step"))
                    activity = request?.summary ?? activity
                }
                if activity.isEmpty {
                    activity = L.f("Step %@", r["step_count"] ?? "0")
                    if let workspace { activity += " · " + Fmt.path(workspace, cwd: nil) }
                }
                // Antigravity has no link to one conversation. An agy session is reached through its terminal,
                // found from whoever holds the presence lock; an app conversation brings the app forward.
                result.append(AgentThread(id: "ag-" + id, agent: .antigravity, title: title, activity: activity,
                                          status: status, since: since, cwd: workspace, request: request,
                                          terminal: presence.map { .lockHolder($0) }))
            }
        }
        return result
    }

    /// True when one of the conversation's latest steps is paused on the user.
    static func isWaiting(conversation id: String) -> Bool {
        guard let db = locate(id, { "conversations/\($0).db" })?.path else { return false }
        let rows = SQLiteReader.query(db, "SELECT status FROM steps ORDER BY idx DESC LIMIT 3")
        return rows.contains { $0["status"] == waitingStepStatus }
    }

    /// Latest thinking summary and tool call of the current turn, plus that tool call phrased as a request.
    static func parse(_ path: String) -> (Activity, InputRequest?) {
        var act = Activity()
        var lastCall: InputRequest?
        for line in FileTail.lines(path, bytes: 512 * 1024) {
            guard let o = FileTail.json(line) else { continue }
            switch o["type"] as? String {
            case "USER_INPUT":
                act = Activity(); lastCall = nil
            case "PLANNER_RESPONSE":
                if let t = o["thinking"] as? String, let s = Phrase.firstSentence(t) { act.narrative = s }
                if let calls = o["tool_calls"] as? [[String: Any]], let last = calls.last {
                    let name = last["name"] as? String ?? "", args = last["args"] as? [String: Any] ?? [:]
                    act.action = describe(name, args)
                    lastCall = request(name, args)
                }
            default: break
            }
        }
        return (act, lastCall)
    }

    /// A tool call phrased as what the user is asked to answer or approve.
    static func request(_ name: String, _ args: [String: Any]) -> InputRequest {
        func arg(_ k: String) -> String { (args[k] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
        switch name {
        case "ask_question":
            // `questions` is a JSON string: [{"question": …, "options": [ … ]}]
            let list = (args["questions"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [[String: Any]]
            let q = list?.first
            let options = (q?["options"] as? [String]) ?? []
            return InputRequest(kind: .question, summary: (q?["question"] as? String) ?? L.t("Has a question"),
                                detail: options.isEmpty ? nil : options.joined(separator: " / "))
        case "run_command":
            let cmd = arg("CommandLine").isEmpty ? arg("command") : arg("CommandLine")
            return InputRequest(kind: .approval, summary: L.f("Run: %@", Fmt.oneLine(cmd, max: 160)))
        case "write_to_file", "replace_file_content", "multi_replace_file_content", "edit_file":
            let f = ["TargetFile", "Path", "AbsolutePath"].map(arg).first { !$0.isEmpty } ?? ""
            return InputRequest(kind: .approval, summary: L.f("Edit: %@", Fmt.path(f, cwd: nil)))
        default:
            return InputRequest(kind: .approval, summary: describe(name, args))
        }
    }

    private static func describe(_ name: String, _ args: [String: Any]) -> String {
        func arg(_ k: String) -> String {
            (args[k] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        }
        switch name {
        case "run_command": return L.f("Run %@", Fmt.oneLine(arg("CommandLine").isEmpty ? arg("command") : arg("CommandLine"), max: 60))
        case "read_file", "view_file": return L.f("Read %@", URL(fileURLWithPath: arg("Path").isEmpty ? arg("AbsolutePath") : arg("Path")).lastPathComponent)
        case "search_web": return L.t("Web search")
        case "write_to_file", "replace_file_content", "multi_replace_file_content", "edit_file":
            let f = ["TargetFile", "Path", "AbsolutePath"].map(arg).first { !$0.isEmpty } ?? ""
            return L.f("Edit %@", URL(fileURLWithPath: f).lastPathComponent)
        case "grep_search", "find_by_name", "codebase_search": return L.t("Search code")
        case let n where n.hasPrefix("browser"): return L.t("Use browser")
        default: return L.f("Call %@", name)
        }
    }

    private static func workspacePath(_ json: String?) -> String? {
        guard let json, let arr = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String],
              let first = arr.first, let url = URL(string: first) else { return nil }
        return url.path
    }
}
