import SwiftUI

enum TokenFormTarget: Identifiable {
    case add
    case replace(Int)

    var id: String {
        switch self {
        case .add: return "add"
        case .replace(let n): return "replace-\(n)"
        }
    }
}

/// Add an account, replace a token, remove accounts.
struct ManageAccountsView: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var form: TokenFormTarget?
    @State private var toRemove: [Int] = []

    private var notWorking: [Int] {
        m.accounts.filter { a in
            guard let d = m.data[a.id] else { return false }
            return d.error != nil && d.gpu == nil
        }.map { $0.id }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if m.accounts.isEmpty {
                        Text("No accounts yet. Tap “Add account”.").foregroundStyle(Theme.muted)
                    }
                    ForEach(m.accounts) { a in
                        row(a)
                            .swipeActions(edge: .trailing) {
                                Button("Remove", role: .destructive) { toRemove = [a.id] }
                                Button("Replace token") { form = .replace(a.id) }.tint(Theme.kaggle)
                            }
                    }
                } footer: {
                    Text("Swipe an account to replace its token or remove it. Tokens are kept in the iPhone Keychain.")
                }
                .listRowBackground(Theme.card)

                Section {
                    Button("Add account…") { form = .add }
                    if !notWorking.isEmpty {
                        Button("Remove all not working (\(notWorking.count))…", role: .destructive) {
                            toRemove = notWorking
                        }
                    }
                } footer: {
                    Text("On kaggle.com: sign in to the account, then Settings → API → Generate New Token, copy it and paste it in the app.")
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .sheet(item: $form) { target in
                TokenFormView(target: target).environmentObject(m)
            }
            .alert("Remove \(toRemove.count > 1 ? "\(toRemove.count) accounts" : "account")?",
                   isPresented: Binding(get: { !toRemove.isEmpty }, set: { if !$0 { toRemove = [] } })) {
                Button("Remove", role: .destructive) {
                    for id in toRemove { m.remove(id) }
                    toRemove = []
                }
                Button("Cancel", role: .cancel) { toRemove = [] }
            } message: {
                Text("The saved token is deleted from this iPhone. You can add the account again with a token.")
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.kaggle)
    }

    private func row(_ a: Account) -> some View {
        let d = m.data[a.id]
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text("\(a.id)").font(.system(.subheadline, design: .monospaced)).foregroundStyle(Theme.muted)
                NameText(name: m.displayName(a), hidden: m.namesHidden)
                Spacer()
                if let d {
                    if let g = d.gpu {
                        Text("Working · GPU " + Fmt.hours(g.left)).font(.caption).foregroundStyle(Theme.run)
                    } else if d.error != nil {
                        Text("Not working").font(.caption).foregroundStyle(Theme.fail)
                    }
                } else {
                    Text("Not checked yet").font(.caption).foregroundStyle(Theme.muted)
                }
            }
            if let d, d.gpu == nil, let e = d.error {
                Text(e).font(.caption2).foregroundStyle(Theme.fail)
            }
        }
    }
}

/// Paste a token. It is checked with Kaggle before it is saved.
struct TokenFormView: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.dismiss) private var dismiss
    let target: TokenFormTarget
    @State private var token = ""
    @State private var label = ""
    @State private var busy = false
    @State private var message: String?

    private var replacingID: Int? {
        if case .replace(let id) = target { return id }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Paste the token here", text: $token)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text(replacingID.map { "API token for account \($0)" } ?? "API token for a new account")
                } footer: {
                    Text("On kaggle.com sign in to that account, open Settings → API and tap Generate New Token. Copy it and paste it here.")
                }
                Section {
                    TextField("Shown instead of the Kaggle username", text: $label)
                } header: {
                    Text("Name (optional)")
                }
                if let message {
                    Section { Text(message).foregroundStyle(Theme.fail) }
                }
            }
            .navigationTitle(replacingID == nil ? "Add account" : "Replace token")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(busy ? "Checking…" : "Check and save") { submit() }.disabled(busy)
                }
            }
            .onAppear {
                if let id = replacingID, let a = m.accounts.first(where: { $0.id == id }) { label = a.label }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.kaggle)
    }

    private func submit() {
        busy = true
        message = nil
        Task {
            let error: String?
            if let id = replacingID {
                error = await m.replaceToken(id, token: token, label: label)
            } else {
                error = await m.addAccount(token: token, label: label)
            }
            busy = false
            if let error { message = "Not saved: \(error)" } else { dismiss() }
        }
    }
}
