import Foundation

/// What the app tells the widget. Only numbers and states, never tokens.
struct WidgetRow: Codable, Identifiable, Equatable {
    var id: Int            // account number
    var name: String? = nil  // optional name typed in the widget settings
    var kind: String       // run, queue, ok, fail or idle
    var label: String      // "▶ RUN", "⏸ QUEUE", "✓ DONE", "✕ ERROR" ...
    var gpuLeft: Double?
    var gpuTotal: Double?
}

struct WidgetSnapshot: Codable, Equatable {
    var running: Int
    var queued: Int
    var done: Int
    var failed: Int
    var gpuLeft: Double
    var rows: [WidgetRow]  // ticked accounts only
    var updated: Date      // when the accounts were last checked

    static let sample = WidgetSnapshot(
        running: 2, queued: 1, done: 1, failed: 0, gpuLeft: 54.7,
        rows: [
            WidgetRow(id: 1, kind: "run", label: "▶ RUN", gpuLeft: 24.7, gpuTotal: 30),
            WidgetRow(id: 2, kind: "queue", label: "⏸ QUEUE", gpuLeft: 30, gpuTotal: 30),
            WidgetRow(id: 3, kind: "ok", label: "✓ DONE", gpuLeft: 15.8, gpuTotal: 30),
            WidgetRow(id: 4, kind: "idle", label: "", gpuLeft: 22.6, gpuTotal: 30),
        ],
        updated: Date()
    )
}

/// The App Group is the only place the app and its widget can share data.
/// If the phone did not grant it to this signed copy of the app, `isAvailable` is false.
enum AppGroup {
    static let id = "group.app.kagglemonitor.s7k2"
    private static let key = "widget-snapshot"

    static var isAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil
    }

    static func save(_ data: Data) {
        guard isAvailable else { return }
        UserDefaults(suiteName: id)?.set(data, forKey: key)
    }

    static func load() -> WidgetSnapshot? {
        guard isAvailable, let d = UserDefaults(suiteName: id)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: d)
    }
}
