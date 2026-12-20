import Foundation
import OSLog
import UserNotifications

let log = Logger(subsystem: "app.tidewatch.Tidewatch", category: "app")

@MainActor
final class Store: ObservableObject {
    @Published private(set) var threads: [AgentThread] = []
    /// The agents with a row of their own on this Mac.
    @Published private(set) var agents: [AgentKind] = AgentKind.shown(hasGrok: AgentKind.hasGrok)
    @Published private(set) var quotas: [AgentKind: AgentQuota] = [:]
    @Published private(set) var threadsUpdatedAt: Date?
    @Published private(set) var loadingQuotas = false
    /// Past quota windows, for the Stats tab.
    @Published private(set) var history: [WindowRecord] = []
    /// Tokens per agent per day from local logs, for the Stats tab.
    @Published private(set) var tokens = TokenUsage()

    @Published var notifyLowQuota: Bool = UserDefaults.standard.object(forKey: "notifyLowQuota") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notifyLowQuota, forKey: "notifyLowQuota") }
    }
    @Published var notifyWaiting: Bool = UserDefaults.standard.object(forKey: "notifyWaiting") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notifyWaiting, forKey: "notifyWaiting") }
    }

    private var timers: [Timer] = []
    private var notifiedLow = Set<String>()
    private var knownWaiting = Set<String>()
    private var waitingSince: [String: Date] = [:]
    private let canNotify = Bundle.main.bundleIdentifier != nil

    /// Fixed sample data and no refreshing, for README screenshots.
    init(sample: Void) {
        agents = AgentKind.allCases
        threads = SampleData.threads()
        quotas = SampleData.quotas()
        threadsUpdatedAt = Date().addingTimeInterval(-3)
        history = SampleData.history()
        tokens = SampleData.tokens()
    }

    init() {
        if canNotify {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
                log.notice("Notification permission granted=\(granted, privacy: .public) error=\(String(describing: error), privacy: .public)")
            }
        }
        refreshThreads()
        history = QuotaHistory.shared.all
        Task.detached(priority: .background) {
            QuotaHistory.shared.backfillCodex()
            let all = QuotaHistory.shared.all
            await MainActor.run { self.history = all }
        }
        Task { await refreshQuotas() }
        refreshTokens()
        timers.append(Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshTokens() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshThreads() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshQuotas() }
        })
    }

    /// Reads what the logs gained since last time, off the main thread.
    func refreshTokens() {
        Task.detached(priority: .utility) {
            let usage = TokenScanner.shared.scan()
            await MainActor.run { if self.tokens != usage { self.tokens = usage } }
        }
    }

    // MARK: Derived values for the views

    func threads(for agent: AgentKind) -> [AgentThread] { threads.filter { $0.agent == agent } }
    var activeCount: Int { threads.filter { $0.status != .done }.count }
    var waitingCount: Int { threads.filter { $0.status == .waiting }.count }
    var doneCount: Int { threads.filter { $0.status == .done }.count }
    func activeCount(_ agent: AgentKind) -> Int { threads.filter { $0.agent == agent && $0.status != .done }.count }

    /// The lowest remaining share across every quota window, for the warning line.
    var tightest: (agent: AgentKind, group: QuotaGroup, window: QuotaWindow, label: String)? {
        var best: (AgentKind, QuotaGroup, QuotaWindow, String)?
        for q in quotas.values {
            for g in q.groups {
                for (w, label) in [(g.fiveHour, "5h"), (g.weekly, L.t("weekly"))] {
                    guard let w, !w.unused else { continue }
                    if best == nil || w.remaining < best!.2.remaining { best = (q.agent, g, w, label) }
                }
            }
        }
        return best.map { (agent: $0.0, group: $0.1, window: $0.2, label: $0.3) }
    }

    // MARK: Refresh

    func refreshThreads() {
        Task.detached(priority: .utility) {
            let all = ClaudeThreads.read() + CodexThreads.read() + AntigravityThreads.read()
            let sorted = all.sorted { a, b in
                a.status != b.status ? a.status < b.status : a.since > b.since
            }
            await MainActor.run {
                self.notifyNewWaiting(sorted)
                self.threads = sorted
                self.threadsUpdatedAt = Date()
            }
        }
    }

    func refreshQuotas() async {
        guard !loadingQuotas else { return }
        loadingQuotas = true
        async let c = ClaudeQuota.fetch()
        async let x = CodexQuota.fetch()
        async let a = AntigravityQuota.fetch()
        let shown = AgentKind.shown(hasGrok: AgentKind.hasGrok)
        if agents != shown { agents = shown }
        async let g = shown.contains(.grok) ? GrokQuota.fetch() : nil
        for q in await [c, x, a, g].compactMap({ $0 }) { quotas[q.agent] = q.replacing(quotas[q.agent]) }
        if !shown.contains(.grok) { quotas[.grok] = nil }
        loadingQuotas = false
        notifyLow()
        let snapshot = quotas.values.filter { $0.error == nil }
        Task.detached(priority: .utility) {
            QuotaHistory.shared.record(Array(snapshot))
            let all = QuotaHistory.shared.all
            await MainActor.run { self.history = all }
        }
    }

    // MARK: Notifications

    /// Notifies once per wait. If the log doesn't say what is being asked yet, waits up to ~10 s for it
    /// so the notification can name the exact command, file or question.
    private func notifyNewWaiting(_ new: [AgentThread]) {
        let waitingNow = new.filter { $0.status == .waiting }
        waitingSince = waitingSince.filter { id, _ in waitingNow.contains { $0.id == id } }
        knownWaiting = knownWaiting.filter { id in waitingNow.contains { $0.id == id } }
        guard notifyWaiting, threadsUpdatedAt != nil else {
            knownWaiting.formUnion(waitingNow.map(\.id)); return
        }
        for t in waitingNow where !knownWaiting.contains(t.id) {
            let first = waitingSince[t.id] ?? Date()
            waitingSince[t.id] = first
            guard t.request != nil || Date().timeIntervalSince(first) > 10 else { continue }
            knownWaiting.insert(t.id)
            postWaiting(t)
        }
    }

    func postWaiting(_ t: AgentThread) {
        log.notice("Waiting detected: \(t.agent.name, privacy: .public) \(t.id, privacy: .public)")
        let title = t.request?.kind == .question
            ? L.f("%@ has a question", t.agent.name)
            : L.f("%@ needs your approval", t.agent.name)
        let body = [t.request?.summary ?? t.activity, t.request?.detail].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: "\n")
        post(id: "wait-\(t.id)-\(Int(Date().timeIntervalSince1970))", title: title, subtitle: t.title, body: body, agent: t.agent, link: t.link,
             terminal: t.terminal)
    }

    private func notifyLow() {
        for q in quotas.values {
            for g in q.groups {
                for (w, label) in [(g.fiveHour, L.t("5-hour")), (g.weekly, L.t("weekly"))] {
                    guard let w else { continue }
                    let key = "\(q.agent.rawValue)-\(g.id)-\(label)"
                    if w.isLow {
                        guard notifyLowQuota, !notifiedLow.contains(key) else { continue }
                        notifiedLow.insert(key)
                        let name = q.agent == .antigravity ? "\(q.agent.name) · \(g.subtitle)" : q.agent.name
                        post(id: "low-" + key, title: L.f("%1$@ %2$@ quota at %3$d%%", name, label, Int(w.remaining * 100)),
                             body: Fmt.reset(w.resetsAt))
                    } else {
                        notifiedLow.remove(key)
                    }
                }
            }
        }
    }

    private func post(id: String, title: String, subtitle: String = "", body: String, agent: AgentKind? = nil, link: URL? = nil,
                      terminal: TerminalProcess? = nil) {
        guard canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = body
        content.sound = .default
        if let agent { content.userInfo = ["agent": agent.rawValue] }
        if let link { content.userInfo["link"] = link.absoluteString }
        for (k, v) in terminal?.userInfo() ?? [:] { content.userInfo[k] = v }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { error in
            if let error {
                log.error("Notification failed: \(error.localizedDescription, privacy: .public)")
            } else {
                log.notice("Notification posted: \(title, privacy: .public) | \(subtitle, privacy: .public) | \(body, privacy: .public)")
            }
        }
    }
}
