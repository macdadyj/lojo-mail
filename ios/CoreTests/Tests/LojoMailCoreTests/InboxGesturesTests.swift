import XCTest
@testable import LojoMailCore

final class InboxGesturesTests: XCTestCase {
    func testSwipeAndVoiceOverShareTheSameNames() throws {
        XCTAssertEqual(InboxGestures.archive, "Archive")
        XCTAssertEqual(InboxGestures.clearGroup, "Clear group")
        XCTAssertEqual(InboxGestures.markRead(unread: true), "Mark as read")
        XCTAssertEqual(InboxGestures.markRead(unread: false), "Mark as unread")
        let joined = [InboxGestures.archive, InboxGestures.clearGroup, InboxGestures.markRead(unread: true), InboxGestures.markRead(unread: false)].joined(separator: " ")
        XCTAssertFalse(joined.localizedCaseInsensitiveContains("test mode"))
        XCTAssertFalse(joined.contains("AI"))

        let view = try [mailboxView(), groupClearView(), inboxChrome()]
            .map { try String(contentsOf: $0, encoding: .utf8) }
            .joined(separator: "\n")
        XCTAssertTrue(view.contains("InboxGestures.archive"))
        XCTAssertTrue(view.contains("InboxGestures.markRead"))
        XCTAssertTrue(view.contains("InboxGestures.clearGroup"))
        XCTAssertTrue(view.contains("accessibilityAction(named:"))
        XCTAssertTrue(view.contains("si.filter.swipe"))
        XCTAssertTrue(view.contains("mail.group.clear"))
    }

    private func mailboxView() -> URL {
        appSource("Views/MailboxView.swift")
    }

    private func groupClearView() -> URL {
        appSource("Design/GroupClear.swift")
    }

    private func inboxChrome() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("App/Sources/LojoMailCore/InboxChrome.swift")
    }

    private func appSource(_ relative: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("App/Sources/LojoMail")
            .appendingPathComponent(relative)
    }
}
