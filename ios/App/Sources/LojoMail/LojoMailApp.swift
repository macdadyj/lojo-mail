import LojoMailCore
import SwiftUI
import UserNotifications

@main
struct LojoMailApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppearancePreference.storageKey) private var appearanceRaw = AppearancePreference.system.rawValue

    init() {
        LojoType.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.accent)
                .preferredColorScheme(AppearancePreference(rawValue: appearanceRaw)?.preferredColorScheme)
                .task {
                    UNUserNotificationCenter.current().delegate = model.notificationRouter
                    Notifier.registerWatchActions()
                    model.start()
                    WatchSessionBridge.shared.attach(model)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                model.startPolling()
                if model.phase == .ready { Task { await model.refreshAll() } }
                WatchSessionBridge.shared.publish()
            case .background:
                model.stopPolling()
                Notifier.scheduleRefresh()
                if model.incomingKey == nil { Provisioning.purgeInbox() }
            case .inactive:
                break
            @unknown default:
                break
            }
        }
        .backgroundTask(.appRefresh(Notifier.refreshTaskId)) {
            await model.backgroundRefresh()
        }
    }
}

extension AppearancePreference {
    /// `nil` follows the iPhone. Light and Dark override it for this app only.
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
