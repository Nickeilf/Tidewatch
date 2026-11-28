import Foundation
import UserNotifications

@MainActor
final class Store: ObservableObject {
    @Published private(set) var threads: [AgentThread] = []
    @Published private(set) var quotas: [AgentKind: AgentQuota] = [:]
    @Published private(set) var threadsUpdatedAt: Date?
    @Published private(set) var loadingQuotas = false

    @Published var notifyLowQuota: Bool = UserDefaults.standard.object(forKey: "notifyLowQuota") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notifyLowQuota, forKey: "notifyLowQuota") }
    }
    @Published var notifyWaiting: Bool = UserDefaults.standard.object(forKey: "notifyWaiting") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notifyWaiting, forKey: "notifyWaiting") }
    }

    private var timers: [Timer] = []
    private var notifiedLow = Set<String>()
    private var knownWaiting = Set<String>()
    private let canNotify = Bundle.main.bundleIdentifier != nil

    /// Fixed sample data and no refreshing, for README screenshots.
    init(sample: Void) {
        threads = SampleData.threads()
        quotas = SampleData.quotas()
        threadsUpdatedAt = Date().addingTimeInterval(-3)
    }

    init() {
        if canNotify {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        refreshThreads()
        Task { await refreshQuotas() }
        timers.append(Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshThreads() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshQuotas() }
        })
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
        for q in await [c, x, a] {
            // Keep the last good numbers when a refresh fails.
            if q.groups.isEmpty, var old = quotas[q.agent], !old.groups.isEmpty {
                old.error = q.error; quotas[q.agent] = old
            } else {
                quotas[q.agent] = q
            }
        }
        loadingQuotas = false
        notifyLow()
    }

    // MARK: Notifications

    private func notifyNewWaiting(_ new: [AgentThread]) {
        let waiting = Set(new.filter { $0.status == .waiting }.map(\.id))
        defer { knownWaiting = waiting }
        guard notifyWaiting, threadsUpdatedAt != nil else { return }
        for t in new where t.status == .waiting && !knownWaiting.contains(t.id) {
            post(id: "wait-" + t.id, title: L.f("%@ is waiting for you", t.agent.name), body: "\(t.title) · \(t.activity)")
        }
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

    private func post(id: String, title: String, body: String) {
        guard canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
