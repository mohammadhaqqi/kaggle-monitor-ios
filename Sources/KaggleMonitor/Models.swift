import Foundation
import SwiftUI

// MARK: - Data

struct Account: Codable, Identifiable, Equatable {
    var id: Int
    var label: String = ""
    /// Only ticked accounts are checked periodically.
    var ticked: Bool = true
}

struct Quota: Codable, Equatable {
    var used: Double   // hours
    var total: Double  // hours
    var left: Double { max(0, total - used) }
}

struct KernelInfo: Codable, Identifiable, Equatable {
    var ref: String
    var title: String
    var lastRun: Date?
    var status: String
    var id: String { ref }
}

struct AccountData: Codable, Equatable {
    var name: String = ""
    var gpu: Quota?
    var tpu: Quota?
    var refresh: Date?
    var kernels: [KernelInfo] = []
    var error: String?
    var checked: Date = .distantPast
}

/// A finished / stopped mark shown on an account until it is tapped.
struct Mark: Codable, Equatable {
    enum Kind: String, Codable { case ok, fail }
    var kind: Kind
    var label: String
    var title: String
    var at: Date
}

enum Appearance: String, Codable, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    /// nil = follow the phone.
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct AppSettings: Codable, Equatable {
    var intervalMin: Int = 5          // how often the ticked accounts are checked
    var gapSeconds: Double = 3        // pause between two accounts
    var notify: Bool = true
    var maskNames: Bool = true        // names blurred until revealed
    var keepAwake: Bool = false       // keep the screen on while the app is open
    var bgRefresh: Bool = true        // ask iOS for background refreshes (iOS decides when)
    var appearance: Appearance = .system

    enum CodingKeys: String, CodingKey {
        case intervalMin, gapSeconds, notify, maskNames, keepAwake, bgRefresh, appearance
    }

    init() {}

    /// Settings saved by an older version have no "appearance": keep everything else as it was.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        intervalMin = try c.decodeIfPresent(Int.self, forKey: .intervalMin) ?? 5
        gapSeconds = try c.decodeIfPresent(Double.self, forKey: .gapSeconds) ?? 3
        notify = try c.decodeIfPresent(Bool.self, forKey: .notify) ?? true
        maskNames = try c.decodeIfPresent(Bool.self, forKey: .maskNames) ?? true
        keepAwake = try c.decodeIfPresent(Bool.self, forKey: .keepAwake) ?? false
        bgRefresh = try c.decodeIfPresent(Bool.self, forKey: .bgRefresh) ?? true
        appearance = try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .system
    }
}

// MARK: - Notebook states

enum Status {
    static let running: Set<String> = ["RUNNING"]
    /// Waiting for a machine. Not counted as running.
    static let queued: Set<String> = ["QUEUED", "NEW_SCRIPT"]
    static var active: Set<String> { running.union(queued) }
    /// A notebook queued for longer than this is considered stuck and is ignored completely.
    static let staleQueue: TimeInterval = 24 * 3600

    static func isStaleQueued(_ k: KernelInfo, now: Date = Date()) -> Bool {
        guard queued.contains(k.status), let t = k.lastRun else { return false }
        return now.timeIntervalSince(t) > staleQueue
    }

    /// (running, queued) among an account's notebooks; stuck queued ones are left out.
    static func counts(_ ks: [KernelInfo]) -> (running: Int, queued: Int) {
        var r = 0, q = 0
        for k in ks {
            if running.contains(k.status) { r += 1 }
            else if queued.contains(k.status), !isStaleQueued(k) { q += 1 }
        }
        return (r, q)
    }
}

// MARK: - Formatting

enum Dates {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain = ISO8601DateFormatter()

    static func parse(_ s: String?) -> Date? {
        guard let s else { return nil }
        return fractional.date(from: s) ?? plain.date(from: s)
    }

    /// Kaggle sends durations like "11366.657s".
    static func hours(_ s: String?) -> Double {
        guard let s else { return 0 }
        let n = s.trimmingCharacters(in: CharacterSet(charactersIn: "s "))
        return (Double(n) ?? 0) / 3600
    }
}

enum Fmt {
    static func ago(_ d: Date?, now: Date = Date()) -> String {
        guard let d else { return "" }
        let m = max(0, Int(now.timeIntervalSince(d) / 60))
        if m < 1 { return "now" }
        if m < 60 { return "\(m)m" }
        if m < 2880 { return "\(m / 60)h " + String(format: "%02d", m % 60) + "m" }
        return "\(m / 1440)d"
    }

    static func hours(_ h: Double) -> String { String(format: "%.1fh", h) }

    static func countdown(_ seconds: Int) -> String {
        seconds >= 60 ? "\(seconds / 60)m " + String(format: "%02d", seconds % 60) + "s" : "\(seconds)s"
    }
}
