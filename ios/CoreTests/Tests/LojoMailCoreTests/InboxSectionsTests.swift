import XCTest
@testable import LojoMailCore

final class InboxSectionsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private var now: Date { ISODate.parse("2026-12-10T12:00:00.000Z")! }

    func testGroupsByDayAndSenderAndClearsEveryMessage() {
        let adaMorning = message(id: "a1", thread: "t1", from: "Ada", email: "Ada@Example.com", date: "2026-10-15T14:05:00.000Z", subject: "Gate")
        let adaLater = message(id: "a2", thread: "t2", from: "Ada", email: "ada@example.com", date: "2026-10-15T18:00:00.000Z", subject: "Latch")
        let news = message(id: "n1", thread: "t3", from: "Northwind", email: "news@northwind.example", date: "2026-10-14T09:00:00.000Z", subject: "Notes")
        let sent = message(id: "s1", thread: "t4", from: "Me", email: "me@example.com", to: "Bea", toEmail: "bea@example.com", date: "2026-10-15T16:00:00.000Z", subject: "Reply", origin: "sent")
        let days = InboxSections.days(
            from: Conversation.group([adaMorning, adaLater, news, sent]),
            me: "me@example.com",
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(days.map(\.id), ["2026-10-15", "2026-10-14"])
        XCTAssertEqual(days[0].weekday, "Thursday")
        XCTAssertEqual(days[0].stamp, "OCT 15")
        XCTAssertEqual(days[0].groups.map(\.senderEmail), ["ada@example.com", "bea@example.com"])
        XCTAssertEqual(days[0].groups[0].conversations.map(\.id), ["t2", "t1"])
        XCTAssertEqual(days[0].groups[0].messages.map(\.id), ["a2", "a1"])
        XCTAssertEqual(days[0].groups[0].clearID, "mail.group.clear.2026-10-15-ada-at-example-com")
        XCTAssertEqual(days[1].groups.map(\.id), ["2026-10-14-news-at-northwind-example"])
        XCTAssertEqual(days[1].stamp, "OCT 14")
    }

    func testStampAddsTheYearWhenItIsNotThisYear() {
        let old = message(id: "o1", thread: "old", from: "Ada", email: "ada@example.com", date: "2024-12-08T12:00:00.000Z", subject: "Then")
        let days = InboxSections.days(from: Conversation.group([old]), me: "me@example.com", now: now, calendar: calendar)
        XCTAssertEqual(days.first?.weekday, "Sunday")
        XCTAssertEqual(days.first?.stamp, "DEC 8, 2024")
    }

    func testTokenKeepsTheAddressReadable() {
        XCTAssertEqual(InboxSections.token("news@northwind.example"), "news-at-northwind-example")
        XCTAssertEqual(InboxSections.token("  "), "sender")
    }

    private func message(
        id: String,
        thread: String,
        from: String,
        email: String,
        to: String = "Me",
        toEmail: String = "me@example.com",
        date: String,
        subject: String,
        origin: String = "inbound"
    ) -> Message {
        Message(
            id: id,
            threadId: thread,
            rfcMessageId: nil,
            references: nil,
            folder: "inbox",
            origin: origin,
            from: Address(name: from, email: email),
            to: [Address(name: to, email: toEmail)],
            cc: nil,
            subject: subject,
            date: date,
            snippet: subject,
            unread: true,
            labels: [],
            bulk: nil,
            pgpEncrypted: nil,
            verdicts: nil,
            ai: nil,
            locked: false,
            text: subject,
            html: nil,
            summary: nil,
            attachments: [],
            trashedAt: nil,
            trashedBy: nil,
            keepUntil: nil
        )
    }
}
