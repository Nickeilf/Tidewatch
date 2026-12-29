import SwiftUI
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

    func testUnusedGroupsHideUntilUsed() {
        let used = QuotaWindow(remaining: 0.6, resetsAt: Date().addingTimeInterval(3600), windowSeconds: 18000)
        let idle = QuotaWindow(remaining: 1, resetsAt: nil, windowSeconds: 18000, unused: true)
        func quota(_ second: QuotaWindow) -> AgentQuota {
            AgentQuota(agent: .antigravity, groups: [
                QuotaGroup(id: "gemini", subtitle: "", fiveHour: used, weekly: used, tag: "Gemini"),
                QuotaGroup(id: "3p", subtitle: "", fiveHour: second, weekly: second, tag: "Claude · GPT"),
            ], updatedAt: Date())
        }
        XCTAssertEqual(quota(idle).visibleGroups.map(\.id), ["gemini"], "an unused group is hidden")
        XCTAssertEqual(quota(used).visibleGroups.map(\.id), ["gemini", "3p"], "it appears once used")
        let nothing = AgentQuota(agent: .antigravity, groups: [
            QuotaGroup(id: "gemini", subtitle: "", fiveHour: idle, weekly: idle),
            QuotaGroup(id: "3p", subtitle: "", fiveHour: idle, weekly: idle)], updatedAt: Date())
        XCTAssertEqual(nothing.visibleGroups.map(\.id), ["gemini"], "with nothing used, the first group stays")
    }

    func testGroupLabelsOnlyWhenAnAgentHasSeveral() {
        func rec(_ agent: AgentKind, _ group: String, _ label: String) -> WindowRecord {
            WindowRecord(agent: agent.rawValue, group: group, groupLabel: label, window: "5h",
                         resetsAt: Date(), length: 18000, peakUsed: 0.5, lastSeen: Date())
        }
        let groups = QuotaHistory.groups([rec(.codex, "codex", "Plus plan"),
                                          rec(.antigravity, "gemini", "Gemini models"),
                                          rec(.antigravity, "3p", "Claude and GPT models")])
        XCTAssertEqual(groups.first { $0.agent == .codex }?.label, "", "a lone group shows no label, so no plan name")
        XCTAssertEqual(groups.filter { $0.agent == .antigravity }.map(\.label), ["Gemini models", "Claude and GPT models"])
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

    func testIdleWindowsAreNotSaved() {
        let h = QuotaHistory(records: [])
        let now = Date()
        // An idle Codex window: 0% used, and the reset moves with the clock.
        for minutes in stride(from: 0.0, through: 60, by: 15) {
            let t = now.addingTimeInterval(minutes * 60)
            h.record([quota(used: 0, reset: t.addingTimeInterval(5 * 3600))], at: t)
        }
        XCTAssertTrue(h.all.isEmpty)
        // Once something is used the window is saved, and a later 0% reading of it keeps the peak.
        let reset = now.addingTimeInterval(5 * 3600)
        h.record([quota(used: 0.12, reset: reset)], at: now)
        h.record([quota(used: 0, reset: reset.addingTimeInterval(60))], at: now)
        XCTAssertEqual(h.all.map(\.peakUsed), [0.12])
    }

    func testStatsSkipIdleFiveHourWindowsOnly() {
        let now = Date()
        func rec(_ window: String, _ hoursFromNow: Double, _ used: Double) -> WindowRecord {
            WindowRecord(agent: "codex", group: "codex", groupLabel: "", window: window,
                         resetsAt: now.addingTimeInterval(hoursFromNow * 3600), length: 5 * 3600, peakUsed: used, lastSeen: now)
        }
        let records = [rec("5h", -30, 0), rec("5h", -20, 0.6), rec("5h", -10, 0), rec("weekly", 24, 0)]
        let five = QuotaHistory.stats(records, agent: .codex, group: "codex", window: "5h", days: 7, now: now)
        XCTAssertEqual(five.cycles.map(\.peakUsed), [0.6])
        XCTAssertEqual(five.averageUsed ?? 0, 0.6, accuracy: 0.001)
        let week = QuotaHistory.stats(records, agent: .codex, group: "codex", window: "weekly", days: 21, now: now)
        XCTAssertEqual(week.cycles.count, 1, "a weekly window at 0% still shows as 0% this week")
    }

    /// Noon on Nov 30: the axis runs from Nov 17 00:00 to Dec 1 00:00, 336 hours, with now at hour 324.
    private let axisNow = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 12))!
    private func x(hoursAgo h: Double) -> Double { (324 - h) / 336 }
    private func rec(startHoursAgo h: Double, _ used: Double = 0.5, now: Date? = nil) -> WindowRecord {
        let now = now ?? axisNow
        return WindowRecord(agent: "codex", group: "codex", groupLabel: "", window: "5h",
                            resetsAt: now.addingTimeInterval((-h + 5) * 3600), length: 5 * 3600, peakUsed: used, lastSeen: now)
    }

    func testBarsSitOnTheSharedDayAxis() throws {
        let now = axisNow
        let old = rec(startHoursAgo: 326), early = rec(startHoursAgo: 100), running = rec(startHoursAgo: 1)
        let spans = WindowBars.spans([old, early, running], now: now)
        XCTAssertEqual(spans.count, 3)
        // A window that started before the chart is cut at the left edge.
        XCTAssertEqual(spans[0].from, 0)
        XCTAssertEqual(spans[0].to, 3.0 / 336, accuracy: 1e-9)
        // Bars sit where their windows started, with a gap for idle time, and last 5 hours.
        XCTAssertEqual(spans[1].from, x(hoursAgo: 100), accuracy: 1e-9)
        XCTAssertEqual(spans[1].to - spans[1].from, 5.0 / 336, accuracy: 1e-9)
        XCTAssertEqual(spans[2].from, x(hoursAgo: 1), accuracy: 1e-9)
        // Bars move left a day at a time, as the axis does.
        let tomorrow = WindowBars.spans([early], now: now.addingTimeInterval(24 * 3600))
        XCTAssertEqual(try XCTUnwrap(tomorrow.first).from, spans[1].from - 24.0 / 336, accuracy: 1e-9)
        // Once its day leaves the axis, a window drops off.
        XCTAssertFalse(WindowBars.spans([early], now: now.addingTimeInterval(9 * 86400)).isEmpty)
        XCTAssertTrue(WindowBars.spans([early], now: now.addingTimeInterval(10 * 86400)).isEmpty)
        // Midnight lines split the axis into 14 equal days.
        let midnights = DayAxis.midnights(now: now)
        XCTAssertEqual(midnights.count, 13)
        for (k, m) in midnights.enumerated() { XCTAssertEqual(m, Double(k + 1) / 14, accuracy: 1e-9) }
    }

    private func tokens(_ startHoursAgo: Double, _ n: Int = 1000, cached: Int = 0) -> TokenWindow {
        TokenWindow(start: axisNow.addingTimeInterval(-startHoursAgo * 3600), tally: TokenTally(input: n, cacheRead: cached))
    }

    func testTokenBarsSitWhereQuotaBarsDo() {
        let chart: CGFloat = 190
        let windows = [tokens(100), tokens(40), tokens(28)]
        let quota = WindowBars.drawn(WindowBars.spans([rec(startHoursAgo: 100), rec(startHoursAgo: 40), rec(startHoursAgo: 28)],
                                                      now: axisNow), chartWidth: chart)
        let placed = TokenBars.placed(windows, now: axisNow, chartWidth: chart)
        XCTAssertEqual(placed.map(\.from), quota.map(\.from), "same start, same place, same width")
        XCTAssertEqual(placed.map(\.to), quota.map(\.to))
        XCTAssertEqual(TokenBars.window(at: x(hoursAgo: 40) + 0.001, in: placed), windows[1])
        XCTAssertNil(TokenBars.window(at: x(hoursAgo: 60), in: placed), "idle time has no bar")
        // Windows that ended before the axis are left out.
        XCTAssertTrue(TokenBars.placed([tokens(400)], now: axisNow, chartWidth: chart).isEmpty)
    }

    func testBackToBackTokenBarsKeepAGap() {
        let chart: CGFloat = 190
        let placed = TokenBars.placed([tokens(15), tokens(10), tokens(5)], now: axisNow, chartWidth: chart)
        for (a, b) in zip(placed, placed.dropFirst()) {
            XCTAssertGreaterThanOrEqual((b.from - a.to) * Double(chart), Double(DayAxis.spacing) - 1e-9)
        }
    }

    func testQuotaBarsKeepTheirWidthInsideTheChart() {
        let chart: CGFloat = 190   // the chart column in the 560 pt popover
        let width = Double(WindowBars.barWidth(chart) / chart)
        let late = axisNow.addingTimeInterval(11 * 3600 + 59 * 60)   // 23:59, same day
        let drawn = WindowBars.drawn(WindowBars.spans([rec(startHoursAgo: 100), rec(startHoursAgo: 0, now: late)], now: late),
                                     chartWidth: chart)
        XCTAssertEqual(drawn[0].from, x(hoursAgo: 100), accuracy: 1e-9, "a bar starts where its window started")
        for d in drawn { XCTAssertEqual(d.to - d.from, width, accuracy: 1e-9) }
        XCTAssertEqual(drawn[1].to, 1, accuracy: 1e-9, "a window started just before midnight stays inside the chart")
    }

    func testBackToBackQuotaBarsKeepAGap() {
        let chart: CGFloat = 190
        // Three windows back to back, and one Codex reported overlapping the last of them.
        let cycles = [rec(startHoursAgo: 40), rec(startHoursAgo: 35), rec(startHoursAgo: 30), rec(startHoursAgo: 28)]
        let drawn = WindowBars.drawn(WindowBars.spans(cycles, now: axisNow), chartWidth: chart)
        XCTAssertEqual(drawn.map(\.record), cycles)
        for (a, b) in zip(drawn, drawn.dropFirst()) {
            XCTAssertGreaterThanOrEqual((b.from - a.to) * Double(chart), Double(DayAxis.spacing) - 1e-9)
        }
        XCTAssertEqual(drawn[3].from, x(hoursAgo: 28), accuracy: 1e-9, "the newest bar stays where its window started")
    }

    func testHoverFindsTheWindowUnderThePointer() {
        let a = rec(startHoursAgo: 50, 0.92), b = rec(startHoursAgo: 47, 0.26)   // overlapping, as Codex reports
        let spans = WindowBars.spans([a, b], now: axisNow)
        XCTAssertEqual(WindowBars.record(at: x(hoursAgo: 49), in: spans), a)
        XCTAssertEqual(WindowBars.record(at: x(hoursAgo: 46), in: spans), b, "the newer window wins where they overlap")
        XCTAssertNil(WindowBars.record(at: x(hoursAgo: 30), in: spans), "idle time has no window")
    }

    func testHoverTextShowsTimeAndUse() {
        var c = WindowRecord(agent: "codex", group: "codex", groupLabel: "", window: "5h",
                             resetsAt: Date().addingTimeInterval(-3600), length: 5 * 3600, peakUsed: 0.92, lastSeen: Date())
        XCTAssertTrue(WindowBars.describe(c).hasSuffix(" · 92%"))
        c.resetsAt = Date().addingTimeInterval(3600)
        XCTAssertTrue(WindowBars.describe(c).hasSuffix("92% so far"))
        // The end is only a time, even across midnight, so the line stays short.
        let evening = Calendar.current.date(bySettingHour: 22, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))!
        c.resetsAt = evening.addingTimeInterval(5 * 3600)
        XCTAssertEqual(WindowBars.describe(c).components(separatedBy: "–").last?.hasPrefix("03:00"), true)
    }

    @MainActor
    func testHoverTextNeverChangesTheCaptionHeight() {
        func height(_ hovered: String?) -> CGFloat {
            let view = NSHostingView(rootView: ChartCaption(summary: "13 windows · avg 27%", hovered: hovered)
                .frame(width: 150, alignment: .leading))
            return view.fittingSize.height
        }
        let long = "Nov 29, 22:00 – 03:00 · 19% so far, and then some more text that has to shrink"
        XCTAssertEqual(height(long), height(nil))
    }

    func testTokenHoverTextShowsWindowTotalAndCacheHit() {
        let w = TokenWindow(start: Date(), tally: TokenTally(input: 100, cacheWrite: 0, cacheRead: 800, output: 100))
        let text = TokenBars.describe(w)
        XCTAssertTrue(text.contains("1.0K"), text)
        XCTAssertTrue(text.contains("89% cached"), text)
    }

    /// The hover line must fit the chart column unshrunk, or its end (the cache share) is cut off.
    @MainActor
    func testHoverTextsFitTheChartColumn() {
        func width(_ text: String) -> CGFloat {
            NSHostingView(rootView: Text(verbatim: text).font(.system(size: 11).monospacedDigit()).fixedSize()).fittingSize.width
        }
        let september = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 30))!
        let big = TokenTally(input: 1, cacheWrite: 0, cacheRead: 999_000_000, output: 0)
        let window = TokenWindow(start: september.addingTimeInterval(23 * 3600 + 59 * 60), tally: big)
        XCTAssertLessThanOrEqual(width(TokenBars.describe(window)), 190, TokenBars.describe(window))
        let c = WindowRecord(agent: "codex", group: "codex", groupLabel: "", window: "5h",
                             resetsAt: Date().addingTimeInterval(3600), length: 5 * 3600, peakUsed: 1, lastSeen: Date())
        XCTAssertLessThanOrEqual(width(WindowBars.describe(c)), 190, WindowBars.describe(c))
    }
}

final class CodexLongTurnTests: IsolatedTestCase {
    /// A rollout whose turn markers sit before the last 512 KB, as the Codex desktop app writes them.
    private func rollout(finished: Bool) throws -> String {
        func line(_ o: [String: Any]) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self)
        }
        let ts = "2026-12-03T23:39:36.000Z"
        var lines = [
            try line(["timestamp": ts, "type": "session_meta", "payload": ["id": "long-turn", "cwd": "/tmp/project"]]),
            try line(["timestamp": ts, "type": "turn_context", "payload": ["approval_policy": "on-request"]]),
            try line(["timestamp": ts, "type": "event_msg", "payload": ["type": "task_started"]]),
        ]
        if finished {
            lines.append(try line(["timestamp": ts, "type": "event_msg", "payload": ["type": "task_complete", "last_agent_message": "Done."]]))
        }
        // Tool output that quotes a turn marker must not count as one: inside a JSON string it is escaped.
        let quoted = #"{"type":"task_complete"} "# + String(repeating: "x", count: 4000)
        let step = try line(["timestamp": ts, "type": "event_msg",
                             "payload": ["type": "item_completed", "item": ["type": "ToolCall", "output": quoted]]])
        lines += Array(repeating: step, count: (CodexThreads.tailBytes / step.utf8.count) * 2)
        let path = try fixture("rollout-long-turn.jsonl", contents: lines.joined(separator: "\n") + "\n")
        let size = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber).intValue
        XCTAssertGreaterThan(size, CodexThreads.tailBytes * 2 - 10_000, "the markers must lie outside the tail")
        return path
    }

    func testARunningTurnLongerThanTheTailStillShows() throws {
        let t = try XCTUnwrap(CodexThreads.parse(try rollout(finished: false), modified: Date(), names: [:]))
        XCTAssertEqual(t.status, .running)
        XCTAssertEqual(t.since, Fmt.parseISO("2026-12-03T23:39:36.000Z"))
    }

    func testAFinishedTurnLongerThanTheTailIsDone() throws {
        let t = try XCTUnwrap(CodexThreads.parse(try rollout(finished: true), modified: Date(), names: [:]))
        XCTAssertEqual(t.status, .done)
    }
}

final class TokenWindowTests: IsolatedTestCase {
    func testCallsGroupIntoFiveHourWindows() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func at(_ h: Double) -> Date { t0.addingTimeInterval(h * 3600) }
        let minutes: [Date: TokenTally] = [at(0): TokenTally(output: 1), at(2): TokenTally(output: 2), at(4.9): TokenTally(output: 4),
                                           at(5): TokenTally(output: 8), at(12): TokenTally(output: 16)]
        let w = TokenUsage.windows(minutes)
        XCTAssertEqual(w.map(\.start), [at(0), at(5), at(12)], "a window opens with the first call after the last one closed")
        XCTAssertEqual(w.map(\.tally.total), [7, 8, 16])
    }

    func testScannerKeepsMinutesForWindows() throws {
        let line = #"{"timestamp":"2026-12-03T10:15:42.000Z","message":{"id":"m1","usage":{"input_tokens":5,"output_tokens":7}}}"#
        let path = try fixture("session.jsonl", contents: line + "\n")
        let state = TokenScanner().update(path, cutoff: .distantPast, parse: TokenLines.claude)
        XCTAssertEqual(state.minutes, [Fmt.parseISO("2026-12-03T10:15:00.000Z")!: TokenTally(input: 5, output: 7)])
    }
}

final class GrokQuotaTests: IsolatedTestCase {
    private func json(used: String = "3.8139", period: String = "weekly", status: String = "ok", failure: String = "null") -> String {
        """
        {"status": "\(status)", "plan": "Premium", "period": "\(period)", "usedPercent": \(used),
         "resetsAt": "2026-12-27T14:21:49Z", "payAsYouGo": {"mode": "unlimited", "usedCents": 0}, "partialFailure": \(failure)}
        """
    }

    func testWeeklyUseAndReset() throws {
        let q = GrokQuota.parse("warning: something on stderr\n" + json() + "\n")
        XCTAssertNil(q.error)
        let group = try XCTUnwrap(q.groups.first)
        XCTAssertNil(group.fiveHour)
        let weekly = try XCTUnwrap(group.weekly)
        XCTAssertEqual(weekly.remaining, 0.961861, accuracy: 1e-6)
        XCTAssertEqual(weekly.resetsAt, Fmt.parseISO("2026-12-27T14:21:49Z"))
        XCTAssertNotNil(weekly.resetsAt)
        XCTAssertEqual(weekly.windowSeconds, 7 * 86400)
    }

    func testIncompleteAnswersAreErrorsNotZero() {
        for out in ["", "{}", json(used: "null"), json(used: "140"), json(status: "error"), json(failure: "\"timeout\""), json(period: "monthly")] {
            let q = GrokQuota.parse(out)
            XCTAssertTrue(q.groups.isEmpty, out)
            XCTAssertNotNil(q.error, out)
            XCTAssertFalse(q.signedOut, out)
        }
    }

    func testSigningOutDropsTheOldNumbersButAFailureKeepsThem() {
        // A fixed time before the reset in the sample, so the result doesn't depend on today's date.
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let good = GrokQuota.parse(json(), now: now)
        let signedOut = GrokQuota.parse("Error: Not signed in. To authenticate without a browser, run:\n  grok login --device-code\n", now: now)
        XCTAssertTrue(signedOut.signedOut)
        XCTAssertTrue(signedOut.replacing(good).groups.isEmpty)
        let kept = GrokQuota.parse("", now: now).replacing(good)
        XCTAssertEqual(kept.groups, good.groups)
        XCTAssertNotNil(kept.error)
        XCTAssertNil(good.replacing(kept).error)
    }

    func testGrokOnlyShowsWhereItIsInstalled() {
        XCTAssertEqual(AgentKind.shown(hasGrok: false), [.claude, .codex, .antigravity])
        XCTAssertEqual(AgentKind.shown(hasGrok: true), AgentKind.allCases)
    }
}

/// A failed refresh used to leave the last numbers up for days.
final class StaleQuotaTests: IsolatedTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func good(resetsIn: TimeInterval) -> AgentQuota {
        AgentQuota(agent: .claude, groups: [QuotaGroup(id: "claude", subtitle: "", fiveHour: QuotaWindow(
            remaining: 0.98, resetsAt: now.addingTimeInterval(resetsIn), windowSeconds: 5 * 3600))], updatedAt: now)
    }

    private func failure(after: TimeInterval) -> AgentQuota {
        ClaudeQuota.noUsage(authStatus: "", now: now.addingTimeInterval(after))
    }

    /// claude 2.1.358 put the elapsed time between the share and the reset, which hid both limits.
    func testExtraPartsInClaudeLinesAreSkipped() throws {
        let g = ClaudeQuota.parse("""
        You are currently using your subscription to power your Claude Code usage

        Current session: 44% used · 3h 7m of 5h · resets Dec 29 at 7pm (Europe/London)
        Current week (all models): 19% used · day 1 of 7 · resets Jan 4, 2027 at 8pm (Europe/London) · new part

          92%  Start fresh when you switch tasks · run /clear
        """)
        let five = try XCTUnwrap(g.fiveHour), week = try XCTUnwrap(g.weekly)
        XCTAssertEqual(five.remaining, 0.56, accuracy: 1e-9)
        XCTAssertEqual(week.remaining, 0.81, accuracy: 1e-9)
        XCTAssertEqual(week.resetsAt, Fmt.parseISO("2027-01-04T20:00:00Z"))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/London"))
        let c = cal.dateComponents([.month, .day, .hour, .minute], from: try XCTUnwrap(five.resetsAt))
        XCTAssertEqual([c.month, c.day, c.hour, c.minute], [12, 29, 19, 0])
        // No reset yet: the share still counts.
        let bare = ClaudeQuota.parse("Current session: 2% used · 1m of 5h")
        XCTAssertEqual(try XCTUnwrap(bare.fiveHour).remaining, 0.98, accuracy: 1e-9)
        XCTAssertNil(bare.fiveHour?.resetsAt)
    }

    func testAnswerWithoutLimitsHasNoWindows() {
        let g = ClaudeQuota.parse("Estimated cost:        $0.0000\nUsage:                 0 input, 0 output")
        XCTAssertNil(g.fiveHour)
        XCTAssertNil(g.weekly)
    }

    func testSignedOutClaudeDropsOldNumbersAtOnce() {
        let out = ClaudeQuota.noUsage(authStatus: "{\"loggedIn\": false, \"authMethod\": \"none\"}", now: now)
        XCTAssertTrue(out.signedOut)
        XCTAssertTrue(out.replacing(good(resetsIn: 3600)).groups.isEmpty)
        XCTAssertFalse(ClaudeQuota.noUsage(authStatus: "{\"loggedIn\": true}").signedOut)
        XCTAssertFalse(ClaudeQuota.noUsage(authStatus: "").signedOut)
    }

    func testOldNumbersAreKeptOnlyBriefly() {
        let old = good(resetsIn: 3600)
        XCTAssertEqual(failure(after: 120).replacing(old).groups, old.groups)
        XCTAssertTrue(failure(after: 16 * 60).replacing(old).groups.isEmpty)
        // Failing again and again must not renew them.
        let kept = failure(after: 10 * 60).replacing(old)
        XCTAssertTrue(failure(after: 16 * 60).replacing(kept).groups.isEmpty)
    }

    func testNumbersFromBeforeAResetAreDropped() {
        XCTAssertTrue(failure(after: 120).replacing(good(resetsIn: 60)).groups.isEmpty)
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

final class TokenTests: IsolatedTestCase {
    private let old = Date(timeIntervalSince1970: 0)

    func testClaudeCountsEachMessageOnce() throws {
        let reply = #"{"timestamp":"2026-11-27T10:00:00.000Z","message":{"id":"msg_1","usage":{"input_tokens":10,"cache_creation_input_tokens":200,"cache_read_input_tokens":3000,"output_tokens":40}}}"#
        let path = try fixture("claude.jsonl", contents: [reply, reply, reply].joined(separator: "\n") + "\n")
        let state = TokenScanner().update(path, cutoff: old, parse: TokenLines.claude)
        let total = state.days.values.reduce(TokenTally(), +)
        XCTAssertEqual(total, TokenTally(input: 10, cacheWrite: 200, cacheRead: 3000, output: 40), "one reply over three lines counts once")
    }

    func testCodexSkipsRepeatedEventsAndSplitsCachedInput() throws {
        func event(_ total: Int) -> String {
            #"{"timestamp":"2026-11-27T10:00:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":"# + "\(total)" + #"},"last_token_usage":{"input_tokens":1000,"cached_input_tokens":800,"output_tokens":50,"total_tokens":1050}}}}"#
        }
        let path = try fixture("rollout.jsonl", contents: [event(1050), event(1050), event(2100)].joined(separator: "\n") + "\n")
        let total = TokenScanner().update(path, cutoff: old, parse: TokenLines.codex).days.values.reduce(TokenTally(), +)
        XCTAssertEqual(total, TokenTally(input: 400, cacheRead: 1600, output: 100), "the repeated event is skipped")
        XCTAssertEqual(total.total, 2100)
    }

    func testAntigravityAddsCacheReadsToInput() {
        let line = #"{"step_index":3,"created_at":"2026-11-28T01:55:35Z","model":"gemini","input_tokens":3628,"cache_read_tokens":8434,"output_tokens":266}"#
        XCTAssertEqual(TokenLines.antigravity(line)?.tally.total, 3628 + 8434 + 266)
    }

    func testReadsOnlyNewCompleteLines() throws {
        let line = { (id: String) in #"{"timestamp":"2026-11-27T10:00:00.000Z","message":{"id":""# + id + #"","usage":{"input_tokens":1,"output_tokens":1}}}"# }
        let path = try fixture("grow.jsonl", contents: line("a") + "\n" + line("b"))   // second line not finished yet
        let scanner = TokenScanner()
        XCTAssertEqual(scanner.update(path, cutoff: old, parse: TokenLines.claude).days.values.reduce(0) { $0 + $1.total }, 2)
        let h = try XCTUnwrap(FileHandle(forWritingAtPath: path))
        h.seekToEndOfFile(); h.write(Data("\n".utf8)); try h.close()
        XCTAssertEqual(scanner.update(path, cutoff: old, parse: TokenLines.claude).days.values.reduce(0) { $0 + $1.total }, 4)
    }

    func testCacheHitRateIsCacheReadsOverPrompt() {
        let t = TokenTally(input: 50, cacheWrite: 50, cacheRead: 900, output: 30)
        XCTAssertEqual(t.cacheHitRate ?? 0, 0.9, accuracy: 0.0001, "output tokens don't count towards the prompt")
        XCTAssertNil(TokenTally(output: 10).cacheHitRate)
    }

    func testWeekSumsAndCompactFormat() {
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        var usage = TokenUsage()
        usage.days[.codex] = [today: TokenTally(output: 5), cal.date(byAdding: .day, value: -8, to: today)!: TokenTally(output: 7)]
        XCTAssertEqual(usage.week(.codex, now: now).total, 5)
        XCTAssertEqual(usage.week(.codex, weeksBack: 1, now: now).total, 7)
        XCTAssertEqual(usage.series(.codex, count: 14, now: now).count, 14)
        XCTAssertEqual(Fmt.tokens(950), "950")
        XCTAssertEqual(Fmt.tokens(12_340), "12.3K")
        XCTAssertEqual(Fmt.tokens(275_000_000), "275M")
        XCTAssertEqual(Fmt.tokens(1_200_000_000), "1.2B")
    }
}

final class PopoverSizeTests: IsolatedTestCase {
    /// The popover pins its content to the top with a flexible frame; its fitting size must still be the
    /// content's height, or MenuBarExtra would size the window to the whole screen.
    @MainActor
    func testPopoverFitsItsContentOnEveryTab() {
        let store = Store(sample: ())
        for tab in [Tab.activity, .quota, .stats] {
            let view = NSHostingView(rootView: PopoverView(initialTab: tab).environmentObject(store))
            let size = view.fittingSize
            XCTAssertEqual(size.width, 560, accuracy: 1)
            XCTAssertGreaterThan(size.height, 150, "\(tab)")
            XCTAssertLessThan(size.height, 700, "\(tab) must fit its content, not fill the screen")
        }
    }
}

final class ThreadLinkTests: IsolatedTestCase {
    func testClaudeDesktopSessionsGetALink() {
        XCTAssertEqual(ThreadLink.claude(hostSessionId: "local_1a2b-3c")?.absoluteString,
                       "claude://code/continue?session=local_1a2b-3c")
        // Terminal sessions have no desktop id; anything odd is refused rather than put in a URL.
        XCTAssertNil(ThreadLink.claude(hostSessionId: nil))
        XCTAssertNil(ThreadLink.claude(hostSessionId: "1a2b-3c"))
        XCTAssertNil(ThreadLink.claude(hostSessionId: "local_x&session=y"))
    }

    func testClaudeTerminalSessionsCanBeImported() {
        XCTAssertEqual(ThreadLink.claudeResume(sessionId: "966C8AEE-73B0-43C7-829E-B13E682B6E2F")?.absoluteString,
                       "claude://resume?session=966c8aee-73b0-43c7-829e-b13e682b6e2f")
        XCTAssertNil(ThreadLink.claudeResume(sessionId: "not-a-uuid"))
    }

    func testAnImportedSessionShowsOnce() {
        let id = "966c8aee-73b0-43c7-829e-b13e682b6e2f"
        let terminal = AgentThread(id: "cc-" + id, agent: .claude, title: "t", activity: "", status: .waiting,
                                   since: Date(), link: ThreadLink.claudeResume(sessionId: id), terminal: .pid(42))
        let app = AgentThread(id: "cc-" + id, agent: .claude, title: "t", activity: "", status: .done,
                              since: Date(), link: ThreadLink.claude(hostSessionId: "local_" + id))
        let other = AgentThread(id: "cc-other", agent: .claude, title: "o", activity: "", status: .running, since: Date())
        let merged = ClaudeThreads.mergeSameSession([terminal, other, app])
        XCTAssertEqual(merged.map(\.id), ["cc-" + id, "cc-other"])
        // The waiting copy's status, the app's own session link, and the terminal process.
        XCTAssertEqual(merged[0].status, .waiting)
        XCTAssertEqual(merged[0].link?.absoluteString, "claude://code/continue?session=local_" + id)
        XCTAssertEqual(merged[0].terminal, .pid(42))
    }

    func testEveryCodexThreadGetsALink() {
        // The Codex app opens CLI threads too, so the originator doesn't matter.
        XCTAssertEqual(ThreadLink.codex(id: "01a2-ff")?.absoluteString, "codex://threads/01a2-ff")
        XCTAssertNil(ThreadLink.codex(id: "../x"))
        XCTAssertNil(ThreadLink.codex(id: "a?b"))
    }

    func testTerminalProcessSurvivesANotification() {
        let started: (Int32) -> TimeInterval? = { _ in 1_764_500_000.123456 }
        for t in [TerminalProcess.pid(4242), .lockHolder("/tmp/presence/abc.lock")] {
            XCTAssertEqual(TerminalProcess(userInfo: t.userInfo(startTime: started), startTime: started), t)
        }
        XCTAssertNil(TerminalProcess(userInfo: ["link": "codex://threads/x"]))
        XCTAssertNil(TerminalProcess(userInfo: ["terminalPid": "not a pid"]))
    }

    func testANotificationIgnoresAReusedProcessId() {
        let info = TerminalProcess.pid(4242).userInfo(startTime: { _ in 100 })
        // Another process now has the id, or the process is gone, or nothing was recorded.
        XCTAssertNil(TerminalProcess(userInfo: info, startTime: { _ in 200 }))
        XCTAssertNil(TerminalProcess(userInfo: info, startTime: { _ in nil }))
        XCTAssertNil(TerminalProcess(userInfo: ["terminalPid": "4242"], startTime: { _ in 100 }))
    }

    func testProcessStartTimeIsStable() throws {
        let first = try XCTUnwrap(TerminalFocus.startTime(of: getpid()))
        XCTAssertEqual(TerminalFocus.startTime(of: getpid()), first)
        XCTAssertLessThanOrEqual(first, Date().timeIntervalSince1970)
    }

    func testScriptsRunOnlyForTheHostTerminal() {
        let terminal = TerminalFocus.terminalBundleID, iTerm = TerminalFocus.iTermBundleID
        XCTAssertEqual(TerminalFocus.steps(hasTTY: true, hostBundleID: terminal, iTermRunning: true),
                       [.script(terminal), .activateHost])
        XCTAssertEqual(TerminalFocus.steps(hasTTY: true, hostBundleID: iTerm, iTermRunning: true),
                       [.script(iTerm), .activateHost])
        // A session in another app never asks to control Terminal or iTerm2.
        XCTAssertEqual(TerminalFocus.steps(hasTTY: true, hostBundleID: "com.microsoft.VSCode", iTermRunning: true),
                       [.activateHost])
        XCTAssertEqual(TerminalFocus.steps(hasTTY: false, hostBundleID: "com.google.antigravity", iTermRunning: true),
                       [.activateHost])
        // iTerm2's session servers have no app parent.
        XCTAssertEqual(TerminalFocus.steps(hasTTY: true, hostBundleID: nil, iTermRunning: true), [.script(iTerm)])
        XCTAssertEqual(TerminalFocus.steps(hasTTY: true, hostBundleID: nil, iTermRunning: false), [])
        XCTAssertEqual(TerminalFocus.steps(hasTTY: false, hostBundleID: nil, iTermRunning: true), [])
    }

    func testScriptResultIsRead() {
        XCTAssertTrue(TerminalFocus.runBool("return true"))
        XCTAssertFalse(TerminalFocus.runBool("return false"))
        XCTAssertFalse(TerminalFocus.runBool("this is not applescript"))
    }

    func testOnlyPlainTTYNamesGoIntoScripts() {
        XCTAssertTrue(TerminalFocus.isValidTTY("ttys003"))
        XCTAssertFalse(TerminalFocus.isValidTTY("??"))
        XCTAssertFalse(TerminalFocus.isValidTTY("ttys003\" then do shell script \"x"))
        XCTAssertTrue(TerminalFocus.terminalScript(tty: "ttys003").contains("\"/dev/ttys003\""))
        XCTAssertTrue(TerminalFocus.iTermScript(tty: "ttys003").contains("\"/dev/ttys003\""))
    }
}
