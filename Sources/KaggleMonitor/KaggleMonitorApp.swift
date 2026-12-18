import SwiftUI
import UserNotifications

@main
struct KaggleMonitorApp: App {
    @Environment(\.scenePhase) private var phase
    @StateObject private var monitor = Monitor.shared
    private static let notificationDelegate = NotificationDelegate()

    init() {
        UNUserNotificationCenter.current().delegate = Self.notificationDelegate
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(monitor)
                .preferredColorScheme(monitor.settings.appearance.scheme)
                .onAppear { monitor.start() }
        }
        .onChange(of: phase) { _, newPhase in
            monitor.phaseChanged(newPhase)
        }
        // iOS wakes the app for a short check now and then; it decides when, not the app.
        .backgroundTask(.appRefresh(Monitor.refreshID)) {
            await Monitor.shared.backgroundRefresh()
        }
    }
}
