import SwiftUI

/// One account: its GPU / TPU quota and its last notebooks. Tap a notebook to open it on Kaggle.
struct AccountDetailView: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let id: Int
    @State private var revealed = false

    private var account: Account? { m.accounts.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            List {
                if let acc = account {
                    infoSection(acc)
                    notebooksSection
                    actionsSection(acc)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Account \(id)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.kaggle)
    }

    @ViewBuilder
    private func infoSection(_ acc: Account) -> some View {
        let d = m.data[id]
        Section {
            HStack {
                Text("Name")
                Spacer()
                NameText(name: m.displayName(acc), hidden: m.settings.maskNames && !revealed)
                    .foregroundStyle(Theme.muted)
                    .onTapGesture { revealed.toggle() }
            }
            if let g = d?.gpu { quotaRow("GPU", g) }
            if let t = d?.tpu { quotaRow("TPU", t) }
            if let r = d?.refresh {
                HStack {
                    Text("Quota renews")
                    Spacer()
                    Text(r.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Theme.muted)
                }
            }
            if let c = d?.checked, c > .distantPast {
                HStack {
                    Text("Checked")
                    Spacer()
                    let a = Fmt.ago(c)
                    Text(a == "now" ? "just now" : "\(a) ago").foregroundStyle(Theme.muted)
                }
            }
            if let e = d?.error {
                Text(e).font(.footnote).foregroundStyle(Theme.fail)
            }
        }
        .listRowBackground(Theme.card)
    }

    private func quotaRow(_ label: String, _ q: Quota) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.system(.subheadline, design: .monospaced).bold())
                Spacer()
                Text("\(Fmt.hours(q.left)) of \(Int(q.total))h left")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            ProgressView(value: q.total > 0 ? q.used / q.total : 0)
                .tint(label == "GPU" ? Theme.quotaColor(left: q.left) : Color(hex: 0xB29CF0))
        }
        .padding(.vertical, 2)
    }

    private var notebooksSection: some View {
        let kernels = m.data[id]?.kernels ?? []
        return Section("Last notebooks") {
            if kernels.isEmpty {
                Text("No notebooks").foregroundStyle(Theme.muted)
            }
            ForEach(kernels) { k in
                Button {
                    if let url = URL(string: "https://www.kaggle.com/code/\(k.ref)") { openURL(url) }
                } label: {
                    HStack(spacing: 10) {
                        Text(label(for: k))
                            .font(.system(.caption2, design: .monospaced).weight(.bold))
                            .foregroundStyle(Theme.statusColor(k))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Theme.line, in: RoundedRectangle(cornerRadius: 5))
                        Text(k.title)
                            .lineLimit(1)
                            .foregroundStyle(Color.primary)
                        Spacer(minLength: 4)
                        Text(when(for: k))
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .listRowBackground(Theme.card)
    }

    private func actionsSection(_ acc: Account) -> some View {
        Section {
            Toggle("Check periodically", isOn: Binding(
                get: { account?.ticked ?? false },
                set: { m.setTick(id, $0) }
            ))
            Button("Check this account now") { Task { await m.check(id) } }
        }
        .listRowBackground(Theme.card)
    }

    private func label(for k: KernelInfo) -> String {
        switch k.status {
        case "CANCEL_ACKNOWLEDGED": return "CANCELLED"
        case "CANCEL_REQUESTED": return "CANCELLING"
        default: return k.status
        }
    }

    private func when(for k: KernelInfo) -> String {
        let a = Fmt.ago(k.lastRun)
        if Status.running.contains(k.status) { return a.isEmpty ? "" : "running \(a)" }
        if Status.isStaleQueued(k) { return "stuck >1 day" }
        if Status.queued.contains(k.status) { return a.isEmpty ? "" : "queued \(a)" }
        return a.isEmpty ? "" : "\(a) ago"
    }
}
