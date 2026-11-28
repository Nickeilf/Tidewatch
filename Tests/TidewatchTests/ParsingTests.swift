import XCTest
@testable import Tidewatch

final class ClaudeUsageTests: IsolatedTestCase {
    func testParsesSessionAndWeeklyLines() {
        let text = """
        You are currently using your subscription to power your Claude Code usage

        Current session: 19% used · resets Nov 28 at 4:10am (Europe/London)
        Current week (all models): 11% used · resets Nov 30 at 8pm (Europe/London)
        Current week (Sonnet only): 40% used · resets Nov 30 at 8pm (Europe/London)
        """
        let g = ClaudeQuota.parse(text)
        XCTAssertEqual(g.fiveHour?.remaining ?? 0, 0.81, accuracy: 0.001)
        XCTAssertEqual(g.weekly?.remaining ?? 0, 0.89, accuracy: 0.001, "prefers the all-models line")
        XCTAssertNotNil(g.fiveHour?.resetsAt)
    }

    func testResetDateUsesGivenTimeZone() throws {
        let d = try XCTUnwrap(ClaudeQuota.resetDate("Nov 30 at 8pm", zone: "Europe/London"))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        let c = cal.dateComponents([.month, .day, .hour, .minute], from: d)
        XCTAssertEqual([c.month, c.day, c.hour, c.minute], [11, 30, 20, 0])
    }

    func testTimeOnlyResetIsInTheFuture() throws {
        let d = try XCTUnwrap(ClaudeQuota.resetDate("4:10am", zone: nil))
        XCTAssertGreaterThan(d, Date())
        XCTAssertLessThan(d.timeIntervalSinceNow, 86400 + 60)
    }

    func testUnrecognisedTextYieldsNoWindows() {
        let g = ClaudeQuota.parse("Usage is not available for API key accounts")
        XCTAssertNil(g.fiveHour)
        XCTAssertNil(g.weekly)
    }
}

final class PlanTests: IsolatedTestCase {
    func testAdvanceMovesToNextPendingStep() {
        var plan = Activity.Plan()
        plan.replace([("Look around", "in_progress"), ("Build", "pending"), ("Test", "pending")])
        XCTAssertEqual(plan.current, "Look around")
        plan.advance()
        XCTAssertEqual(plan.current, "Build")
        plan.mark(done: [2], start: 3)
        XCTAssertEqual(plan.current, "Test")
        plan.finish()
        XCTAssertNil(plan.current)
    }
}

final class TextTests: IsolatedTestCase {
    func testFirstSentenceStopsAtPunctuation() {
        XCTAssertEqual(Phrase.firstSentence("**Data formats look good.** Next I'll write code."), "Data formats look good")
        XCTAssertEqual(Phrase.firstSentence("界面改好了。接下来写代码"), "界面改好了")
        XCTAssertNil(Phrase.firstSentence("   "))
    }

    func testActivityLineJoinsStepAndAction() {
        XCTAssertEqual(Activity(step: "Build", narrative: "ignored", action: "Run tests").line, "Build · Run tests")
        XCTAssertEqual(Activity(step: nil, narrative: "Checking logs", action: nil).line, "Checking logs")
        XCTAssertEqual(Activity(step: nil, narrative: nil, action: "Edit a.swift").line, "Edit a.swift")
    }

    func testClaudeToolDescriptions() {
        XCTAssertEqual(ClaudeThreads.describeTool("Bash", ["command": "make", "description": "Build the app"], cwd: nil), "Build the app")
        XCTAssertEqual(ClaudeThreads.describeTool("Edit", ["file_path": "/x/y/Views.swift"], cwd: nil), "Edit Views.swift")
        XCTAssertNil(ClaudeThreads.describeTool("mcp__ccd_turn__wrap_up", [:], cwd: nil), "bookkeeping tools are skipped")
    }
}

final class InputRequestTests: IsolatedTestCase {
    func testBashRequestShowsCommandAndDescription() {
        let r = ClaudeThreads.describeRequest("Bash", ["command": "npm test -- --ci", "description": "Run the CI suite"], cwd: nil)
        XCTAssertEqual(r.kind, .approval)
        XCTAssertEqual(r.summary, "Run: npm test -- --ci")
        XCTAssertEqual(r.detail, "Run the CI suite")
    }

    func testQuestionRequestShowsQuestionAndOptions() {
        let input: [String: Any] = ["questions": [["question": "Which database?", "options": [["label": "Postgres"], ["label": "SQLite"]]]]]
        let r = ClaudeThreads.describeRequest("AskUserQuestion", input, cwd: nil)
        XCTAssertEqual(r.kind, .question)
        XCTAssertEqual(r.summary, "Which database?")
        XCTAssertEqual(r.detail, "Postgres / SQLite")
    }

    func testPendingToolIsTheOneWithoutAResult() throws {
        let path = try fixture("t.jsonl")
        let lines = [
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"a","name":"Read","input":{"file_path":"/x/a.swift"}}]}}"#,
            #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"a","content":"ok"}]}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"b","name":"Bash","input":{"command":"rm -rf build","description":"Clean build output"}}]}}"#,
        ]
        try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        let parsed = ClaudeThreads.parse(path, cwd: nil)
        XCTAssertEqual(parsed.pending?.summary, "Run: rm -rf build")
        XCTAssertEqual(parsed.pending?.detail, "Clean build output")
    }
}

final class WaitingDetectionTests: IsolatedTestCase {
    func testCodexEscalatedExecCallIsAnApproval() {
        let js = #"text(await tools.exec_command({cmd:"echo hi > out.txt",workdir:"/tmp",sandbox_permissions:"require_escalated",justification:"Allow writing out.txt?"}))"#
        let r = CodexThreads.escalationRequest(["type": "custom_tool_call", "name": "exec", "input": js], cwd: nil)
        XCTAssertEqual(r?.summary, "Run: echo hi > out.txt")
        XCTAssertEqual(r?.detail, "Allow writing out.txt?")
    }

    func testCodexSandboxedCallIsNotAnApproval() {
        let js = #"text(await tools.exec_command({cmd:"ls"}))"#
        XCTAssertNil(CodexThreads.escalationRequest(["type": "custom_tool_call", "name": "exec", "input": js], cwd: nil))
    }

    func testAntigravityQuestionRequest() {
        let args: [String: Any] = ["questions": #"[{"is_multi_select":false,"options":["Tea","Coffee"],"question":"Tea or coffee?"}]"#]
        let r = AntigravityThreads.request("ask_question", args)
        XCTAssertEqual(r.kind, .question)
        XCTAssertEqual(r.summary, "Tea or coffee?")
        XCTAssertEqual(r.detail, "Tea / Coffee")
    }
}

final class LivenessTests: IsolatedTestCase {
    func testLockProbeSeesAHeldLockAndAFreeOne() throws {
        let path = try fixture("thread.lock", contents: "")
        XCTAssertFalse(Liveness.isLockHeld(path), "nobody holds a fresh lock file")
        let fd = open(path, O_RDONLY)
        defer { close(fd) }
        XCTAssertEqual(flock(fd, LOCK_EX), 0)
        XCTAssertTrue(Liveness.isLockHeld(path), "an exclusive lock is seen as held")
        flock(fd, LOCK_UN)
        XCTAssertFalse(Liveness.isLockHeld(path))
    }
}

final class HistoryTests: IsolatedTestCase {
    private func quota(used: Double, reset: Date) -> AgentQuota {
        AgentQuota(agent: .codex, groups: [QuotaGroup(id: "codex", subtitle: "",
            fiveHour: QuotaWindow(remaining: 1 - used, resetsAt: reset, windowSeconds: 5 * 3600), weekly: nil)], updatedAt: Date())
    }

    func testSameWindowKeepsPeakAndNewWindowStartsNewCycle() {
        let h = QuotaHistory(records: [])
        let now = Date()
        let first = now.addingTimeInterval(3600)
        h.record([quota(used: 0.30, reset: first)], at: now)
        h.record([quota(used: 0.55, reset: first.addingTimeInterval(120))], at: now)   // same cycle, reset read 2 min later
        h.record([quota(used: 0.10, reset: first.addingTimeInterval(120))], at: now)   // lower reading never lowers the peak
        h.record([quota(used: 0.05, reset: first.addingTimeInterval(5 * 3600))], at: now) // next window
        let fives = h.all.filter { $0.window == "5h" }
        XCTAssertEqual(fives.count, 2)
        XCTAssertEqual(fives[0].peakUsed, 0.55, accuracy: 0.001)
        XCTAssertEqual(fives[1].peakUsed, 0.05, accuracy: 0.001)
    }

    func testInMemoryHistoryNeverWritesAFile() {
        let before = FileManager.default.contents(atPath: QuotaHistory.path)
        let h = QuotaHistory(records: [])
        h.record([quota(used: 0.42, reset: Date().addingTimeInterval(3600))])
        XCTAssertEqual(FileManager.default.contents(atPath: QuotaHistory.path), before)
    }

    func testStatsAverageOnlyFinishedWindows() {
        let now = Date()
        func rec(_ hoursFromNow: Double, _ used: Double) -> WindowRecord {
            WindowRecord(agent: "codex", group: "codex", groupLabel: "", window: "5h",
                         resetsAt: now.addingTimeInterval(hoursFromNow * 3600), length: 5 * 3600, peakUsed: used, lastSeen: now)
        }
        let records = [rec(-200, 0.9), rec(-30, 0.4), rec(-10, 1.0), rec(2, 0.2)]   // first is older than 7 days
        let s = QuotaHistory.stats(records, agent: .codex, group: "codex", window: "5h", days: 7, now: now)
        XCTAssertEqual(s.cycles.count, 3)
        XCTAssertEqual(s.finished.count, 2)
        XCTAssertEqual(s.averageUsed ?? 0, 0.7, accuracy: 0.001)
        XCTAssertEqual(s.maxedCount, 1)
    }
}

final class LocalizationTests: IsolatedTestCase {
    /// Every format key must keep the same placeholders in the Chinese table, or String(format:) misbehaves.
    func testChineseTableKeepsPlaceholders() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/zh-Hans.lproj/Localizable.strings")
        let table = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
        XCTAssertFalse(table.isEmpty)
        let re = try NSRegularExpression(pattern: #"%(\d\$)?[@d]"#)
        func placeholders(_ s: String) -> [String] {
            re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { (s as NSString).substring(with: $0.range) }.sorted()
        }
        for (key, value) in table {
            XCTAssertEqual(placeholders(key).count, placeholders(value).count, "placeholder count differs for \(key)")
        }
    }
}

final class QuotaWindowTests: IsolatedTestCase {
    func testPaceAndFlags() {
        let w = QuotaWindow(remaining: 0.1, resetsAt: Date().addingTimeInterval(2.5 * 3600), windowSeconds: 5 * 3600)
        XCTAssertEqual(w.pace ?? 0, 0.5, accuracy: 0.01)
        XCTAssertTrue(w.isLow)
        XCTAssertTrue(w.isFast)
        let unused = QuotaWindow(remaining: 1, resetsAt: nil, windowSeconds: 3600, unused: true)
        XCTAssertNil(unused.pace)
        XCTAssertFalse(unused.isLow)
    }

    func testSQLiteTimestampParsing() {
        XCTAssertNotNil(Fmt.parseISO("2026-11-27 23:30:08.44006+00:00"))
        XCTAssertNotNil(Fmt.parseISO("2026-11-28T04:27:45Z"))
    }
}

final class MenuBarIconTests: IsolatedTestCase {
    func testIdleDotFollowsMenuBarAndStaysFainterThanCodex() {
        for dark in [false, true] {
            let idle = MenuBarIcon.idleColor(dark: dark).usingColorSpace(.sRGB)!
            var codex: NSColor!
            NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
                codex = AgentKind.codex.menuBarColor.usingColorSpace(.sRGB)
            }
            XCTAssertEqual(idle.brightnessComponent > 0.5, dark, "whitish on dark, grey on light")
            XCTAssertLessThan(idle.alphaComponent, codex.alphaComponent - 0.25, "idle must not look like an active Codex bar")
        }
    }

    func testSettingsHaveTranslations() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/zh-Hans.lproj/Localizable.strings")
        let table = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
        for key in ["Appearance", "Match System", "Light", "Dark"] {
            XCTAssertNotNil(table[key], key)
        }
    }
}
