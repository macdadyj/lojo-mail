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

    func testSectionLabelUsesTodayAndYesterday() {
        let today = message(id: "t", thread: "today", from: "Ada", email: "ada@example.com", date: "2026-12-10T08:00:00.000Z", subject: "Now")
        let yesterday = message(id: "y", thread: "yesterday", from: "Bea", email: "bea@example.com", date: "2026-12-09T08:00:00.000Z", subject: "Then")
        let older = message(id: "o", thread: "older", from: "Northwind", email: "news@northwind.example", date: "2026-10-15T08:00:00.000Z", subject: "Notes")
        let days = InboxSections.days(
            from: Conversation.group([today, yesterday, older]),
            me: "me@example.com",
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(days.map(\.sectionLabel), ["TODAY", "YESTERDAY", "THURSDAY"])
    }

    func testGreetingFollowsTheHourAndCountsReplies() {
        XCTAssertEqual(InboxGreeting.title(hour: 5), "Good morning")
        XCTAssertEqual(InboxGreeting.title(hour: 11), "Good morning")
        XCTAssertEqual(InboxGreeting.title(hour: 12), "Good afternoon")
        XCTAssertEqual(InboxGreeting.title(hour: 16), "Good afternoon")
        XCTAssertEqual(InboxGreeting.title(hour: 17), "Good evening")
        XCTAssertEqual(InboxGreeting.title(hour: 4), "Good evening")
        XCTAssertEqual(InboxGreeting.title(hour: 23), "Good evening")
        XCTAssertEqual(InboxGreeting.subtitle(unread: 3, needsReply: 2), "3 new, 2 need a reply")
        XCTAssertEqual(InboxGreeting.subtitle(unread: 1, needsReply: 1), "1 new, 1 needs a reply")
        XCTAssertEqual(InboxGreeting.subtitle(unread: 0, needsReply: 0), "You're caught up")

        let person = message(id: "p", thread: "person", from: "Ada", email: "ada@example.com", date: "2026-12-10T08:00:00.000Z", subject: "Question")
        var newsletter = message(id: "n", thread: "news", from: "Northwind", email: "news@northwind.example", date: "2026-12-10T09:00:00.000Z", subject: "Digest")
        newsletter.labels = ["newsletters"]
        newsletter.bulk = true
        var read = message(id: "r", thread: "read", from: "Bea", email: "bea@example.com", date: "2026-12-10T07:00:00.000Z", subject: "Done")
        read.unread = false
        let summary = InboxGreeting.summary(conversations: Conversation.group([person, newsletter, read]))
        XCTAssertEqual(summary.unread, 2)
        XCTAssertEqual(summary.needsReply, 1)
        XCTAssertEqual(summary.subtitle, "2 new, 1 needs a reply")
        XCTAssertEqual(AvatarInk.alternating(0), .accent)
        XCTAssertEqual(AvatarInk.alternating(1), .secondary)
        XCTAssertEqual(AvatarInk.alternating(2), .accent)
    }

    func testFilterChipsPreferMailboxLabels() {
        let suggested = InboxFilters.chips(mailboxLabels: [], messageLabels: [])
        XCTAssertEqual(suggested.map(\.title), ["All mail", "Receipts", "Newsletters", "Church", "Family", "Work"])
        XCTAssertEqual(suggested.first?.identifier, "mail.filter.all")
        XCTAssertNil(suggested.first?.label)

        let mailbox = InboxFilters.chips(mailboxLabels: ["work", "Work", " family "], messageLabels: ["church"])
        XCTAssertEqual(mailbox.map(\.title), ["All mail", "Work", "Family"])
        XCTAssertEqual(mailbox[1].identifier, "mail.filter.work")
        XCTAssertEqual(mailbox[1].label, "work")

        let fromMail = InboxFilters.chips(mailboxLabels: [], messageLabels: ["church", "church"])
        XCTAssertEqual(fromMail.map(\.title), ["All mail", "Church"])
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
