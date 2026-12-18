import SwiftUI
import WidgetKit

// The widget only draws what the app saved in the shared App Group. It never sees a token.

struct KaggleEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let sharingWorks: Bool
}

struct KaggleProvider: TimelineProvider {
    func placeholder(in context: Context) -> KaggleEntry {
        KaggleEntry(date: Date(), snapshot: .sample, sharingWorks: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (KaggleEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<KaggleEntry>) -> Void) {
        // The app asks for a reload whenever it has new numbers; this is just the fallback refresh.
        completion(Timeline(entries: [current()], policy: .after(Date().addingTimeInterval(15 * 60))))
    }

    private func current() -> KaggleEntry {
        KaggleEntry(date: Date(), snapshot: AppGroup.load(), sharingWorks: AppGroup.isAvailable)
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

    // ---- no data yet: say why, so the problem is visible
    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("KAGGLE").font(.caption.bold()).foregroundStyle(Theme.kaggle)
            Text(entry.sharingWorks ? "Open the app once" : "No shared data")
                .font(.headline)
            Text(entry.sharingWorks
                 ? "The widget fills in after the app checks your accounts."
                 : "The App Group was not granted to this copy of the app.")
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
            Text("#\(r.id)").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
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
                if s.rows.isEmpty { Text("No accounts ticked").font(.caption).foregroundStyle(Theme.muted) }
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
            if s.rows.isEmpty { Text("No accounts ticked").font(.caption).foregroundStyle(Theme.muted) }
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
        StaticConfiguration(kind: "KaggleStatus", provider: KaggleProvider()) { entry in
            KaggleWidgetView(entry: entry)
                .containerBackground(for: .widget) { Theme.card }
        }
        .configurationDisplayName("Kaggle Monitor")
        .description("Running notebooks, GPU hours left and your ticked accounts.")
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
