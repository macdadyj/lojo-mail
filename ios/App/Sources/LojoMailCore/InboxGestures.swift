import Foundation

/// Names shared by the inbox swipe buttons and the VoiceOver actions that do the same thing.
public enum InboxGestures {
    public static let archive = "Archive"
    /// One control archives every conversation in the day-and-sender group.
    public static let clearGroup = "Clear group"

    public static func markRead(unread: Bool) -> String {
        unread ? "Mark as read" : "Mark as unread"
    }
}
