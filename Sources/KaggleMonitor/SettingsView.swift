import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var copied: Int?

    private struct Gap: Identifiable {
        let value: Double
        let label: String
        var id: Double { value }
    }

    private static let gaps: [Gap] = [
        Gap(value: 0, label: "None"), Gap(value: 3, label: "3 seconds"), Gap(value: 30, label: "30 seconds"),
        Gap(value: 60, label: "1 minute"), Gap(value: 120, label: "2 minutes"),
        Gap(value: 300, label: "5 minutes"), Gap(value: 600, label: "10 minutes"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Theme", selection: $m.settings.appearance) {
                        ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("System follows your iPhone: light by day, dark at night if you set Auto in Display & Brightness.")
                }

                Section {
                    Picker("Check every", selection: $m.settings.intervalMin) {
                        ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                    Picker("Pause between accounts", selection: $m.settings.gapSeconds) {
                        ForEach(Self.gaps) { Text($0.label).tag($0.value) }
                    }
                } header: {
                    Text("Checks")
                } footer: {
                    Text("Only ticked accounts are checked. Running notebooks are re-checked every 2 minutes, even during a long pause.")
                }

                Section {
                    Toggle("Notify me", isOn: $m.settings.notify)
                    Button("Send a test notification") { m.sendTestNotification() }
                    if m.notificationsDenied {
                        Button {
                            openSystemSettings()
                        } label: {
                            Label("Notifications are off for this app. Open iPhone Settings", systemImage: "bell.slash")
                                .foregroundStyle(Theme.warn)
                        }
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("When a notebook starts running, is queued, finishes or stops. Notifications of one account are grouped, and the number on the app icon counts finished or stopped marks you haven't seen. A notebook queued for more than a day is ignored.")
                }

                Section {
                    HStack {
                        Text("Widget")
                        Spacer()
                        Text(m.widgetStatus)
                            .foregroundStyle(m.widgetBuiltIn ? Theme.run : Theme.muted)
                    }
                    if m.widgetBuiltIn {
                        Menu {
                            ForEach(m.accounts) { a in
                                Button("Account \(a.id)") {
                                    m.copyTokenForWidget(a.id)
                                    copied = a.id
                                }
                            }
                        } label: {
                            Label("Copy a token for the widget", systemImage: "doc.on.doc")
                        }
                        if let c = copied {
                            Text("Account \(c)'s token is on the clipboard for 2 minutes. Press and hold the widget, tap Edit Widget, then paste it in Token 1.")
                                .font(.footnote)
                                .foregroundStyle(Theme.run)
                        }
                        Button("Refresh widgets now") { m.pushWidget(force: true) }
                    }
                } header: {
                    Text("Widgets")
                } footer: {
                    Text("To add one: press and hold the Home Screen, tap +, search Kaggle Monitor. A free Apple ID can't let a widget read the app's data, so the widget asks Kaggle itself with a token you paste in its settings (up to 3 accounts). That token stays on this iPhone.")
                }

                Section {
                    Toggle("Hide account names", isOn: $m.settings.maskNames)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Names are blurred. Tap the eye icon to show them for 5 seconds. Notifications show only the account number.")
                }

                Section {
                    Toggle("Keep the screen on while the app is open", isOn: $m.settings.keepAwake)
                    Toggle("Background refresh", isOn: $m.settings.bgRefresh)
                } header: {
                    Text("Staying up to date")
                } footer: {
                    Text("iPhone pauses an app that is not on screen. While the app is open and the screen is on, accounts are checked exactly on your schedule. In the background iOS wakes the app for a short check only when it decides to, often every 15 to 60 minutes or less, so a notification can come late.")
                }

                Section {
                    Text("Read-only: this app never starts, stops or edits anything on Kaggle.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .themed()
    }
}
