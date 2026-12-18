import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct AccountRef: Identifiable {
    let id: Int
}

struct ContentView: View {
    @EnvironmentObject var m: Monitor
    @State private var detail: AccountRef?
    @State private var showAccounts = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            List {
                if m.notificationsDenied && m.settings.notify {
                    Section {
                        Button {
                            openSystemSettings()
                        } label: {
                            Label("Notifications are off for this app. Tap to turn them on.", systemImage: "bell.slash")
                                .font(.footnote)
                                .foregroundStyle(Theme.warn)
                        }
                    }
                    .listRowBackground(Theme.card)
                }

                Section {
                    SummaryCard()
                }
                .listRowBackground(Theme.card)

                Section {
                    if m.accounts.isEmpty {
                        VStack(spacing: 10) {
                            Text("No accounts yet")
                                .foregroundStyle(Theme.muted)
                            Button("Add account") { showAccounts = true }
                                .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    ForEach(m.accounts) { acc in
                        AccountRow(account: acc)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                m.acknowledge(acc.id)
                                detail = AccountRef(id: acc.id)
                            }
                    }
                } header: {
                    Text("Tick the accounts to check")
                } footer: {
                    Text("Only ticked accounts are checked on schedule. Tap an account for its notebooks.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Kaggle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button { m.revealNamesBriefly() } label: {
                        Image(systemName: m.namesHidden ? "eye.slash" : "eye")
                    }
                    Button { showAccounts = true } label: { Image(systemName: "person.2") }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { m.checkNow() } label: { Image(systemName: "arrow.clockwise") }
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .refreshable { m.checkNow() }
            .sheet(item: $detail) { ref in
                AccountDetailView(id: ref.id).environmentObject(m)
            }
            .sheet(isPresented: $showAccounts) {
                ManageAccountsView().environmentObject(m)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView().environmentObject(m)
            }
        }
        .themed()
    }
}

/// Opens this app's page in the iPhone Settings app.
func openSystemSettings() {
    #if canImport(UIKit)
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    #endif
}

struct SummaryCard: View {
    @EnvironmentObject var m: Monitor

    var body: some View {
        let s = m.summary
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if s.running > 0 {
                    Label("\(s.running) running", systemImage: "play.fill").foregroundStyle(Theme.run)
                } else if s.queued == 0 {
                    Text("Nothing running").foregroundStyle(Theme.muted)
                }
                if s.queued > 0 {
                    Label("\(s.queued) queued", systemImage: "pause.fill").foregroundStyle(Theme.queue)
                }
                if s.done > 0 {
                    Label("\(s.done)", systemImage: "checkmark").foregroundStyle(Theme.done)
                }
                if s.failed > 0 {
                    Label("\(s.failed)", systemImage: "xmark").foregroundStyle(Theme.fail)
                }
                Spacer()
                Text("GPU " + Fmt.hours(s.gpuLeft))
                    .font(.system(.body, design: .monospaced).bold())
            }
            .font(.headline)
            StatusLine()
        }
        .padding(.vertical, 4)
    }
}

struct StatusLine: View {
    @EnvironmentObject var m: Monitor

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(m.statusText(now: context.date))
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
    }
}

struct AccountRow: View {
    @EnvironmentObject var m: Monitor
    let account: Account

    var body: some View {
        let state = m.rowState(account)
        let d = m.data[account.id]
        let tint = state.tint
        HStack(spacing: 10) {
            // The tick box: include the account in the periodic checks or leave it out.
            Button {
                m.setTick(account.id, !account.ticked)
            } label: {
                Image(systemName: account.ticked ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(account.ticked ? Theme.kaggle : Theme.muted)
            }
            .buttonStyle(.plain)

            Text("\(account.id)")
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(tint ?? Theme.muted)
                .frame(width: 22, alignment: .trailing)

            NameText(name: m.displayName(account), hidden: m.namesHidden)
                .font(.subheadline.weight(tint == nil ? .regular : .semibold))
                .foregroundStyle(tint ?? Color.primary)

            Spacer(minLength: 6)

            if !state.label.isEmpty {
                Text(state.label)
                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                    .foregroundStyle(tint ?? Theme.muted)
            }

            if let g = d?.gpu {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(Fmt.hours(g.left))
                        .font(.system(.subheadline, design: .monospaced).bold())
                    ProgressView(value: g.total > 0 ? g.left / g.total : 0)
                        .progressViewStyle(.linear)
                        .tint(Theme.quotaColor(left: g.left))
                        .frame(width: 44)
                }
            } else if d?.error != nil {
                Text("error").font(.caption).foregroundStyle(Theme.fail)
            } else {
                Text("…").foregroundStyle(Theme.muted)
            }
        }
        .padding(.vertical, 4)
        .opacity(account.ticked ? 1 : 0.5)
        .listRowBackground(rowBackground(tint))
    }

    private func rowBackground(_ tint: Color?) -> Color {
        tint.map { $0.opacity(0.16) } ?? Theme.card
    }
}
