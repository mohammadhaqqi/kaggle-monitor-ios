import Foundation
import SwiftUI
import UserNotifications
import WidgetKit
#if canImport(BackgroundTasks)
import BackgroundTasks
#endif
#if canImport(UIKit)
import UIKit
#endif

enum RowState {
    case off, idle
    case run(Int, Int)      // running, queued
    case queue(Int)
    case ok(String)
    case fail(String)

    var tint: Color? {
        switch self {
        case .run: return Theme.run
        case .queue: return Theme.queue
        case .ok: return Theme.done
        case .fail: return Theme.fail
        default: return nil
        }
    }

    /// A plain name for the widget: run, queue, ok, fail, idle or off.
    var key: String {
        switch self {
        case .off: return "off"
        case .idle: return "idle"
        case .run: return "run"
        case .queue: return "queue"
        case .ok: return "ok"
        case .fail: return "fail"
        }
    }

    var label: String {
        switch self {
        case .run(let r, let q): return (r > 1 ? "▶ \(r) RUN" : "▶ RUN") + (q > 0 ? " +\(q)Q" : "")
        case .queue(let q): return q > 1 ? "⏸ \(q) QUEUE" : "⏸ QUEUE"
        case .ok(let s), .fail(let s): return s
        default: return ""
        }
    }
}

struct Summary {
    var running = 0, queued = 0, done = 0, failed = 0
    var gpuLeft = 0.0
}

/// The same logic as the Windows app: only ticked accounts are checked, one after another with a pause
/// between two accounts; running notebooks are re-checked every 2 minutes; marks and notifications when a
/// notebook starts, finishes or stops.
@MainActor
final class Monitor: ObservableObject {
    static let shared = Monitor()
    static let refreshID = "app.kagglemonitor.refresh"
    private static let quickEvery: TimeInterval = 120

    @Published var accounts: [Account] = []
    @Published var data: [Int: AccountData] = [:]
    @Published var alerts: [Int: Mark] = [:]
    @Published var settings = AppSettings() { didSet { settingsChanged(oldValue) } }
    @Published var lastFull: Date?
    @Published var nextAt: Date?            // next account, during the pause between two accounts
    @Published var progressIndex: Int?
    @Published var progressTotal = 0
    @Published var revealNames = false
    private(set) var nextFull = Date()      // next full round

    private var known: [String: String]?    // last status seen per notebook; nil until the first check
    private var loop: Task<Void, Never>?
    private var checking = false
    private var wake = false
    private var lastQuick = Date()
    private let defaults = UserDefaults.standard

    private init() {
        accounts = load("accounts", as: [Account].self) ?? []
        data = load("data", as: [Int: AccountData].self) ?? [:]
        alerts = load("alerts", as: [Int: Mark].self) ?? [:]
        settings = load("settings", as: AppSettings.self) ?? AppSettings()
        known = load("known", as: [String: String].self)
        lastFull = defaults.object(forKey: "lastFull") as? Date
    }

    // MARK: Persistence

    private func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        guard let d = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    private func save<T: Encodable>(_ key: String, _ value: T) {
        if let d = try? JSONEncoder().encode(value) { defaults.set(d, forKey: key) }
    }

    private func persist() {
        save("accounts", accounts)
        save("data", data)
        save("alerts", alerts)
        if let known { save("known", known) }
        if let lastFull { defaults.set(lastFull, forKey: "lastFull") }
        syncBadge()
    }

    // MARK: Widget

    private var lastWidgetData: Data?

    /// True when this copy of the app contains the widget extension.
    var widgetBuiltIn: Bool {
        guard let dir = Bundle.main.builtInPlugInsURL else { return false }
        let items = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return items.contains { $0.hasSuffix(".appex") }
    }

    /// A free Apple ID can't share data between the app and its widget, so each widget asks Kaggle itself.
    var widgetStatus: String {
        widgetBuiltIn ? "Included" : "Not in this build"
    }

    /// Puts a saved token on the clipboard for two minutes (this iPhone only, not shared to other devices),
    /// so it can be pasted into the widget's settings.
    func copyTokenForWidget(_ id: Int) {
        guard let t = Keychain.get(id) else { return }
        #if canImport(UIKit)
        UIPasteboard.general.setItems(
            [["public.utf8-plain-text": t]],
            options: [.expirationDate: Date().addingTimeInterval(120), .localOnly: true]
        )
        #endif
    }

    func widgetSnapshot() -> WidgetSnapshot {
        let s = summary
        let rows = accounts.filter { $0.ticked }.map { a -> WidgetRow in
            let g = data[a.id]?.gpu
            let st = rowState(a)
            return WidgetRow(id: a.id, kind: st.key, label: st.label, gpuLeft: g?.left, gpuTotal: g?.total)
        }
        return WidgetSnapshot(running: s.running, queued: s.queued, done: s.done, failed: s.failed,
                              gpuLeft: s.gpuLeft, rows: rows, updated: lastFull ?? .distantPast)
    }

    func pushWidget(force: Bool = false) {
        guard let d = try? JSONEncoder().encode(widgetSnapshot()) else { return }
        if !force && d == lastWidgetData { return }
        lastWidgetData = d
        AppGroup.save(d)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func syncBadge() {
        Notifier.setBadge(settings.notify ? alerts.count : 0)
    }

    // MARK: Notification permission and test

    /// True when the user turned notifications off for this app in iPhone Settings.
    @Published var notificationsDenied = false

    func refreshNotificationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let denied = s.authorizationStatus == .denied
            Task { @MainActor in self.notificationsDenied = denied }
        }
    }

    func sendTestNotification() {
        Notifier.requestPermission()
        Notifier.post(title: "✓ Finished: Example notebook", body: "Account 1 · complete",
                      url: "https://www.kaggle.com/", thread: "test")
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            refreshNotificationStatus()
        }
    }

    private func settingsChanged(_ old: AppSettings) {
        save("settings", settings)
        if settings.intervalMin != old.intervalMin {
            nextFull = min(nextFull, Date().addingTimeInterval(Double(settings.intervalMin) * 60))
        }
        if settings.gapSeconds < old.gapSeconds { wake = true }
        if settings.keepAwake != old.keepAwake { applyKeepAwake() }
        if settings.notify && !old.notify { Notifier.requestPermission() }
    }

    // MARK: Loop (while the app is open)

    func start() {
        applyKeepAwake()
        if settings.notify { Notifier.requestPermission() }
        refreshNotificationStatus()
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func tick() async {
        guard !checking else { return }
        let now = Date()
        if now >= nextFull {
            await fullRound(background: false)
        } else if now.timeIntervalSince(lastQuick) >= Self.quickEvery {
            await quickCheck()
        }
    }

    func checkNow() {
        nextFull = Date()
        wake = true
    }

    func phaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            persist()
            scheduleRefresh()
        case .active:
            applyKeepAwake()
            refreshNotificationStatus()
            start()
        default:
            break
        }
    }

    private func applyKeepAwake() {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = settings.keepAwake
        #endif
    }

    // MARK: Checks

    /// Checks the ticked accounts one after another. In the background there are no pauses: iOS only
    /// gives a short time.
    func fullRound(background: Bool) async {
        let ids = accounts.filter { $0.ticked }.map { $0.id }
        let again = Date().addingTimeInterval(Double(settings.intervalMin) * 60)
        guard !ids.isEmpty else {
            nextFull = again
            return
        }
        checking = true
        defer {
            checking = false
            progressIndex = nil
            nextAt = nil
        }
        var done = 0
        for id in ids {
            if Task.isCancelled { break }
            if !isTicked(id) { continue }  // unticked or removed while this round was running
            if done > 0 && !background { await pause(settings.gapSeconds) }
            if !isTicked(id) { continue }
            progressIndex = ids.firstIndex(of: id)
            progressTotal = ids.count
            await check(id)
            done += 1
        }
        if done > 0 {
            lastFull = Date()
            persist()
        }
        nextFull = Date().addingTimeInterval(Double(settings.intervalMin) * 60)
    }

    private func isTicked(_ id: Int) -> Bool {
        accounts.contains { $0.id == id && $0.ticked }
    }

    /// Wait between two accounts. A long pause still re-checks running notebooks every 2 minutes, so a
    /// finish isn't noticed late; "Check now" ends it.
    private func pause(_ seconds: Double) async {
        guard seconds > 0 else { return }
        let end = Date().addingTimeInterval(seconds)
        nextAt = end
        wake = false
        var lastQ = Date()
        while Date() < end, !Task.isCancelled, !wake {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Date().timeIntervalSince(lastQ) >= Self.quickEvery, end.timeIntervalSinceNow > 10 {
                await quickCheck()
                lastQ = Date()
            }
        }
        nextAt = nil
    }

    func check(_ id: Int) async {
        guard let acc = accounts.first(where: { $0.id == id }) else { return }
        guard let token = Keychain.get(id) else {
            var d = data[id] ?? AccountData()
            d.error = "Token not found. Replace it from the accounts screen."
            data[id] = d
            return
        }
        let result = await KaggleAPI.checkAccount(label: acc.label, token: token)
        apply(result, to: id)
    }

    private func apply(_ result: AccountData, to id: Int) {
        guard let acc = accounts.first(where: { $0.id == id }) else { return }
        var r = result
        // A failed check keeps what we knew, without notifying.
        let keepOld = r.error != nil && r.kernels.isEmpty && !(data[id]?.kernels.isEmpty ?? true)
        if keepOld, let old = data[id] { r.kernels = old.kernels }
        data[id] = r
        if !keepOld && acc.ticked { compare(acc, r.kernels) }
        persist()
    }

    /// Status of the notebooks that were running, so a stop is noticed within about 2 minutes.
    func quickCheck() async {
        lastQuick = Date()
        for acc in accounts where acc.ticked {
            let refs = (data[acc.id]?.kernels ?? [])
                .filter { Status.active.contains($0.status) && !Status.isStaleQueued($0) }
                .map { $0.ref }
            guard !refs.isEmpty, let token = Keychain.get(acc.id) else { continue }
            let statuses = await KaggleAPI(token: token).statuses(refs)
            guard var d = data[acc.id] else { continue }
            for i in d.kernels.indices {
                if let s = statuses[d.kernels[i].ref], s != "UNKNOWN" { d.kernels[i].status = s }
            }
            data[acc.id] = d
            compare(acc, d.kernels)
        }
        persist()
    }

    // MARK: Background refresh (iOS decides when it runs, usually every 15 minutes or much less often)

    func backgroundRefresh() async {
        await fullRound(background: true)
        scheduleRefresh()
    }

    func scheduleRefresh() {
        #if canImport(BackgroundTasks)
        guard settings.bgRefresh else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Double(max(settings.intervalMin, 5)) * 60)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    // MARK: Notifications

    private enum Note { case start, queue, ok, fail }

    private func compare(_ acc: Account, _ kernels: [KernelInfo]) {
        let first = known == nil
        if first { known = [:] }
        for k in kernels {
            let new = k.status
            if new.isEmpty || new == "UNKNOWN" { continue }
            let old = known?[k.ref]
            known?[k.ref] = new
            if first || old == new { continue }

            let oldStatus = old ?? ""
            let wasStuck = Status.queued.contains(oldStatus)
                && Status.isStaleQueued(KernelInfo(ref: k.ref, title: k.title, lastRun: k.lastRun, status: oldStatus))
            if Status.active.contains(new) && !Status.isStaleQueued(k) { alerts[acc.id] = nil }

            if Status.running.contains(new) && !Status.running.contains(oldStatus) {
                // started running (also straight from the queue)
                post(.start, acc, k, title: "▶ Running: \(k.title)", detail: "running")
            } else if Status.queued.contains(new) && !Status.active.contains(oldStatus) {
                if !Status.isStaleQueued(k) {
                    post(.queue, acc, k, title: "⏸ Queued: \(k.title)", detail: "waiting for a machine")
                }
            } else if wasStuck && !Status.active.contains(new) {
                // left the queue after more than a day stuck there: no notification, no mark
            } else if Status.active.contains(oldStatus) && !Status.active.contains(new) {
                if new == "COMPLETE" {
                    alerts[acc.id] = Mark(kind: .ok, label: "✓ DONE", title: k.title, at: Date())
                    post(.ok, acc, k, title: "✓ Finished: \(k.title)", detail: "complete")
                } else {
                    let cancelled = new.hasPrefix("CANCEL")
                    alerts[acc.id] = Mark(kind: .fail, label: cancelled ? "■ STOP" : "✕ ERROR", title: k.title, at: Date())
                    post(.fail, acc, k, title: "■ Stopped: \(k.title)", detail: cancelled ? "cancelled" : new.lowercased())
                }
            }
        }
        if let known { save("known", known) }
        save("alerts", alerts)
    }

    private func post(_ kind: Note, _ acc: Account, _ k: KernelInfo, title: String, detail: String) {
        guard settings.notify else { return }
        // Notifications can't be tapped to reveal a name: with hidden names they say only the number.
        let who = settings.maskNames ? "Account \(acc.id)" : "Account \(acc.id) · \(displayName(acc))"
        Notifier.post(title: title, body: "\(who) · \(detail)", url: "https://www.kaggle.com/code/\(k.ref)",
                      thread: "account-\(acc.id)")
    }

    // MARK: Accounts

    func setTick(_ id: Int, _ on: Bool) {
        guard let i = accounts.firstIndex(where: { $0.id == id }), accounts[i].ticked != on else { return }
        accounts[i].ticked = on
        if on {
            Task { await check(id) }  // a newly ticked account is checked at once
        } else {
            alerts[id] = nil
            for k in data[id]?.kernels ?? [] { known?.removeValue(forKey: k.ref) }  // ticking it again starts fresh
        }
        persist()
    }

    func setAll(_ on: Bool) {
        for a in accounts { setTick(a.id, on) }
    }

    static func cleanToken(_ s: String) -> String {
        let raw = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("{"), let d = raw.data(using: .utf8),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let key = j["key"] as? String {
            return key.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(raw.filter { !$0.isWhitespace })
    }

    /// Checks the token with Kaggle first and saves it only if it works. Returns an error message or nil.
    func addAccount(token: String, label: String) async -> String? {
        let t = Self.cleanToken(token)
        if t.count < 20 { return "Paste the whole token first." }
        if let error = await KaggleAPI.validate(token: t) { return error }
        let id = (accounts.map { $0.id }.max() ?? 0) + 1
        guard Keychain.set(id, t) else { return "Couldn't save the token in the Keychain." }
        accounts.append(Account(id: id, label: label.trimmingCharacters(in: .whitespaces), ticked: true))
        persist()
        Task { await check(id) }
        return nil
    }

    func replaceToken(_ id: Int, token: String, label: String) async -> String? {
        let t = Self.cleanToken(token)
        if t.count < 20 { return "Paste the whole token first." }
        if let error = await KaggleAPI.validate(token: t) { return error }
        guard Keychain.set(id, t) else { return "Couldn't save the token in the Keychain." }
        if let i = accounts.firstIndex(where: { $0.id == id }) {
            accounts[i].label = label.trimmingCharacters(in: .whitespaces)
        }
        data[id] = nil
        persist()
        Task { await check(id) }
        return nil
    }

    func remove(_ id: Int) {
        for k in data[id]?.kernels ?? [] { known?.removeValue(forKey: k.ref) }
        Keychain.remove(id)
        accounts.removeAll { $0.id == id }
        data[id] = nil
        alerts[id] = nil
        persist()
    }

    func acknowledge(_ id: Int) {
        if alerts[id] != nil {
            alerts[id] = nil
            persist()
        }
    }

    // MARK: Display

    func displayName(_ a: Account) -> String {
        if !a.label.isEmpty { return a.label }
        if let n = data[a.id]?.name, !n.isEmpty { return n }
        return "Account \(a.id)"
    }

    var namesHidden: Bool { settings.maskNames && !revealNames }

    func revealNamesBriefly() {
        revealNames = true
        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            revealNames = false
        }
    }

    func rowState(_ a: Account) -> RowState {
        guard a.ticked else { return .off }
        let c = Status.counts(data[a.id]?.kernels ?? [])
        if c.running > 0 { return .run(c.running, c.queued) }
        if c.queued > 0 { return .queue(c.queued) }
        if let al = alerts[a.id] { return al.kind == .ok ? .ok(al.label) : .fail(al.label) }
        return .idle
    }

    var summary: Summary {
        var s = Summary()
        for a in accounts where a.ticked {
            if let d = data[a.id] {
                let c = Status.counts(d.kernels)
                s.running += c.running
                s.queued += c.queued
                s.gpuLeft += d.gpu?.left ?? 0
            }
            if let al = alerts[a.id] {
                if al.kind == .ok { s.done += 1 } else { s.failed += 1 }
            }
        }
        return s
    }

    func statusText(now: Date) -> String {
        if accounts.isEmpty { return "No accounts yet · open Accounts and add a token" }
        if !accounts.contains(where: { $0.ticked }) { return "No accounts ticked" }
        if let i = progressIndex {
            if let n = nextAt {
                return "\(i + 1)/\(progressTotal) · next in " + Fmt.countdown(max(0, Int(n.timeIntervalSince(now))))
            }
            return "checking \(i + 1)/\(progressTotal)"
        }
        guard let l = lastFull else { return "starting…" }
        let a = Fmt.ago(l, now: now)
        let next = "next check in " + Fmt.countdown(max(0, Int(nextFull.timeIntervalSince(now))))
        return (a == "now" ? "checked just now" : "checked \(a) ago") + " · " + next
    }
}
