import SwiftUI
import UserNotifications

@main
struct LojoMailWatchApp: App {
    @State private var model = WatchMailModel()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .task {
                    NotifierWatch.register()
                    model.start()
                }
        }
    }
}

enum NotifierWatch {
    static func register() {
        let markRead = UNNotificationAction(
            identifier: WatchNotificationAction.markRead.identifier,
            title: WatchNotificationAction.markRead.title,
            options: []
        )
        let archive = UNNotificationAction(
            identifier: WatchNotificationAction.archive.identifier,
            title: WatchNotificationAction.archive.title,
            options: [.destructive]
        )
        let reply = UNTextInputNotificationAction(
            identifier: WatchNotificationAction.reply.identifier,
            title: WatchNotificationAction.reply.title,
            options: [],
            textInputButtonTitle: "Send",
            textInputPlaceholder: "Reply"
        )
        let category = UNNotificationCategory(
            identifier: WatchNotificationAction.category,
            actions: [markRead, archive, reply],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }
}
