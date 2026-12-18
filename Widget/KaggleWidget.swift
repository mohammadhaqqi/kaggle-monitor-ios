import AppIntents
import SwiftUI
import WidgetKit

// A free Apple ID can't give the app and its widget a shared App Group, so the widget cannot read the app's data.
// Instead it asks Kaggle itself, with the API token(s) you paste into the widget's own settings
// (press and hold the widget, then Edit Widget). Up to three accounts. The token stays on this iPhone.

struct KaggleWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Kaggle accounts"
    static let description = IntentDescription("Paste the API token of up to three of your accounts. The widget asks Kaggle itself.")

    @Parameter(title: "Token 1") var token1: String?
    @Parameter(title: "Name 1 (optional)") var name1: String?
    @Parameter(title: "Token 2") var token2: String?
    @Parameter(title: "Name 2 (optional)") var name2: String?
    @Parameter(title: "Token 3") var token3: String?
    @Parameter(title: "Name 3 (optional)") var name3: String?
}

struct KaggleEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

private func widgetCleanToken(_ s: String) -> String {
    let raw = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if raw.hasPrefix("{"), let d = raw.data(using: .utf8),
       let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let key = j["key"] as? String {
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return String(raw.filter { !$0.isWhitespace })
}

struct KaggleProvider: AppIntentTimelineProvider {
    typealias Intent = KaggleWidgetIntent
    typealias Entry = KaggleEntry

    func placeholder(in context: Context) -> KaggleEntry {
        KaggleEntry(date: Date(), snapshot: .sample)
    }

    func snapshot(for configuration: KaggleWidgetIntent, in context: Context) async -> KaggleEntry {
        context.isPreview ? placeholder(in: context) : await load(configuration)
    }

    func timeline(for configuration: KaggleWidgetIntent, in context: Context) async -> Timeline<KaggleEntry> {
        let entry = await load(configuration)
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60)))
    }

    private func load(_ c: KaggleWidgetIntent) async -> KaggleEntry {
        var accounts: [(Int, String, String)] = []   // number, token, name
        let wanted: [(Int, String?, String?)] = [(1, c.token1, c.name1), (2, c.token2, c.name2), (3, c.token3, c.name3)]
        for item in wanted {
            let token = widgetCleanToken(item.1 ?? "")
            if token.count >= 20 {
                accounts.append((item.0, token, (item.2 ?? "").trimmingCharacters(in: .whitespaces)))
            }
        }
        if accounts.isEmpty { return KaggleEntry(date: Date(), snapshot: nil) }

        var results: [(Int, String, AccountData)] = []
        await withTaskGroup(of: (Int, String, AccountData).self) { group in
            for a in accounts {
                group.addTask { (a.0, a.2, await KaggleAPI.checkAccount(label: a.2, token: a.1)) }
            }
            for await r in group { results.append(r) }
        }
        results.sort { $0.0 < $1.0 }
        return KaggleEntry(date: Date(), snapshot: Self.makeSnapshot(results))
    }

    private static func makeSnapshot(_ results: [(Int, String, AccountData)]) -> WidgetSnapshot {
        var running = 0, queued = 0, done = 0, failed = 0
        var gpu = 0.0
        var rows: [WidgetRow] = []
        for (n, name, a) in results {
            let c = Status.counts(a.kernels)
            running += c.running
            queued += c.queued
            gpu += a.gpu?.left ?? 0
            var kind = "idle"
            var label = ""
            if a.error != nil && a.gpu == nil {
                kind = "fail"
                label = "⚠ error"
            } else if c.running > 0 {
                kind = "run"
                label = c.running > 1 ? "▶ \(c.running) RUN" : "▶ RUN"
            } else if c.queued > 0 {
                kind = "queue"
                label = "⏸ QUEUE"
            } else if let k = a.kernels.first, let t = k.lastRun, Date().timeIntervalSince(t) < 24 * 3600 {
                // nothing running: show how the latest notebook ended, if that was in the last day
                if k.status == "COMPLETE" {
                    kind = "ok"
                    label = "✓ DONE"
                    done += 1
                } else if k.status == "ERROR" {
                    kind = "fail"
                    label = "✕ ERROR"
                    failed += 1
                } else if k.status.hasPrefix("CANCEL") {
                    kind = "fail"
                    label = "■ STOP"
                    failed += 1
                }
            }
            rows.append(WidgetRow(id: n, name: name.isEmpty ? nil : name, kind: kind, label: label,
                                  gpuLeft: a.gpu?.left, gpuTotal: a.gpu?.total))
        }
        return WidgetSnapshot(running: running, queued: queued, done: done, failed: failed,
                              gpuLeft: gpu, rows: rows, updated: Date())
    }
}

private func kindColor(_ kind: String) -> Color {
    switch kind {
    case "run": return Theme.run
    case "queue": return Theme.queue
    case "ok": return Theme.done
    case "fail": return Theme.fail
    default: return Theme.muted
    }
}

private func ageText(_ d: Date) -> String {
    d == .distantPast ? "not checked yet" : (Fmt.ago(d) == "now" ? "just now" : "\(Fmt.ago(d)) ago")
}

struct KaggleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: KaggleEntry

    var body: some View {
        if let s = entry.snapshot {
            switch family {
            case .accessoryInline: inline(s)
            case .accessoryCircular: circular(s)
            case .accessoryRectangular: rectangular(s)
            case .systemSmall: small(s)
            case .systemMedium: medium(s)
            default: large(s)
            }
        } else {
            empty
        }
    }

    // ---- no token yet: say what to do
    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("KAGGLE").font(.caption.bold()).foregroundStyle(Theme.kaggle)
            Text("Add a token").font(.headline)
            Text("Press and hold this widget, tap Edit Widget and paste a token. In the app: Settings, Widgets, Copy a token.")
                .font(.caption2)
                .foregroundStyle(Theme.muted)
        }
    }

    // ---- pieces
    private func counts(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 8) {
            if s.queued > 0 { Text("⏸ \(s.queued)").foregroundStyle(Theme.queue) }
            if s.done > 0 { Text("✓ \(s.done)").foregroundStyle(Theme.done) }
            if s.failed > 0 { Text("✕ \(s.failed)").foregroundStyle(Theme.fail) }
        }
        .font(.caption.bold())
    }

    private func row(_ r: WidgetRow) -> some View {
        HStack(spacing: 6) {
            Circle().fill(kindColor(r.kind)).frame(width: 7, height: 7)
            Text(r.name ?? "#\(r.id)").font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
            if !r.label.isEmpty {
                Text(r.label).font(.caption2.bold()).foregroundStyle(kindColor(r.kind))
            }
            Spacer(minLength: 4)
            if let g = r.gpuLeft {
                Text(Fmt.hours(g)).font(.caption.monospacedDigit().bold())
            }
        }
    }

    private func header(_ s: WidgetSnapshot) -> some View {
        HStack {
            Text("KAGGLE").font(.caption.bold()).foregroundStyle(Theme.kaggle)
            Spacer()
            Text(ageText(s.updated)).font(.caption2).foregroundStyle(Theme.muted)
        }
    }

    // ---- sizes
    private func small(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            header(s)
            Spacer(minLength: 0)
            if s.running > 0 {
                Text("\(s.running)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.run)
                Text("running").font(.caption).foregroundStyle(Theme.run)
            } else {
                Text("Nothing running").font(.headline).foregroundStyle(Theme.muted)
            }
            counts(s)
            Text("GPU " + Fmt.hours(s.gpuLeft)).font(.caption.monospacedDigit().bold())
        }
    }

    private func medium(_ s: WidgetSnapshot) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("KAGGLE").font(.caption.bold()).foregroundStyle(Theme.kaggle)
                Spacer(minLength: 0)
                Text(s.running > 0 ? "\(s.running)" : "–")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(s.running > 0 ? Theme.run : Theme.muted)
                Text("running").font(.caption).foregroundStyle(Theme.muted)
                counts(s)
                Text("GPU " + Fmt.hours(s.gpuLeft)).font(.caption.monospacedDigit().bold())
            }
            .frame(maxWidth: 110, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(s.rows.prefix(4))) { row($0) }
                Spacer(minLength: 0)
                Text(ageText(s.updated)).font(.caption2).foregroundStyle(Theme.muted)
            }
        }
    }

    private func large(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(s)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(s.running > 0 ? "▶ \(s.running) running" : "Nothing running")
                    .font(.title3.bold())
                    .foregroundStyle(s.running > 0 ? Theme.run : Theme.muted)
                counts(s)
                Spacer()
                Text("GPU " + Fmt.hours(s.gpuLeft)).font(.callout.monospacedDigit().bold())
            }
            Divider()
            ForEach(Array(s.rows.prefix(9))) { row($0) }
            Spacer(minLength: 0)
        }
    }

    // ---- lock screen
    private func inline(_ s: WidgetSnapshot) -> some View {
        Text("Kaggle ▶ \(s.running) · GPU " + Fmt.hours(s.gpuLeft))
    }

    private func circular(_ s: WidgetSnapshot) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text("\(s.running)").font(.title2.bold())
                Image(systemName: s.running > 0 ? "play.fill" : "pause.fill").font(.caption2)
            }
        }
    }

    private func rectangular(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Kaggle").font(.headline)
            Text(s.running > 0 ? "▶ \(s.running) running" : "Nothing running")
            Text("GPU " + Fmt.hours(s.gpuLeft)
                 + (s.queued > 0 ? " · ⏸ \(s.queued)" : "")
                 + (s.done > 0 ? " · ✓ \(s.done)" : "")
                 + (s.failed > 0 ? " · ✕ \(s.failed)" : ""))
                .font(.caption)
        }
    }
}

struct KaggleStatusWidget: Widget {
    var body: some WidgetConfiguration {
        // The kind has a new name: the earlier version (no token) used "KaggleStatus". Remove that old widget
        // from the Home Screen and add this one.
        AppIntentConfiguration(kind: "KaggleStatusToken", intent: KaggleWidgetIntent.self, provider: KaggleProvider()) { entry in
            KaggleWidgetView(entry: entry)
                .containerBackground(for: .widget) { Theme.card }
        }
        .configurationDisplayName("Kaggle Monitor")
        .description("Running notebooks and GPU hours left. Add a token in Edit Widget.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

@main
struct KaggleWidgetBundle: WidgetBundle {
    var body: some Widget {
        KaggleStatusWidget()
    }
}
