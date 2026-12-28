import Foundation

/// The floating dock that replaces the full-width tab bar.
public enum MailDock: String, CaseIterable, Sendable, Identifiable {
    case home
    case archive
    case search
    case spark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: "Home"
        case .archive: "Archive"
        case .search: "Search"
        case .spark: "Spark"
        }
    }

    public var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .archive: "archivebox.fill"
        case .search: "magnifyingglass"
        case .spark: "sparkles"
        }
    }

    /// Square hit target for every dock item, including Search.
    public static let hitSize = 44.0

    /// The magnifying glass draws smaller than the other symbols at the same point size.
    public var iconPointSize: Double {
        switch self {
        case .home, .archive, .spark: 20
        case .search: 24
        }
    }

    public var identifier: String { "nav.\(rawValue)" }
}

/// What Spark opens. Filter, Rules, and Settings stay one tap away. Review is not here.
public enum SparkMenu: String, CaseIterable, Sendable, Identifiable {
    case filter
    case rules
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .filter: SiEntry.filterTitle
        case .rules: "Rules"
        case .settings: "Settings"
        }
    }

    public var identifier: String {
        switch self {
        case .filter: "nav.filter"
        case .rules: "nav.rules"
        case .settings: "nav.settings"
        }
    }
}

/// A quiet inbox. The line names the day; it does not borrow another app's wording.
public enum InboxAtmosphere {
    public static func calmTitle(weekday: String) -> String {
        let day = weekday.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !day.isEmpty else { return "A still day" }
        return "A still \(day)"
    }
}

/// Inbox sections: one day header, then a clearable group per sender that day.
public enum InboxSections {
    public struct Day: Equatable, Sendable, Identifiable {
        public var id: String
        public var start: Date
        public var weekday: String
        public var stamp: String
        /// TODAY, YESTERDAY, or the weekday in capitals.
        public var sectionLabel: String
        public var groups: [Group]
    }

    public struct Group: Equatable, Sendable, Identifiable {
        public var id: String
        public var senderEmail: String
        public var senderName: String
        public var conversations: [Conversation]

        public var containerID: String { "mail.group.\(id)" }
        public var clearID: String { "mail.group.clear.\(id)" }

        public var messages: [Message] {
            conversations.flatMap(\.messages)
        }
    }

    public static func days(
        from conversations: [Conversation],
        me: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = Locale(identifier: "en_US")
    ) -> [Day] {
        var calendar = calendar
        calendar.locale = locale
        var dayOrder: [Date] = []
        var buckets: [Date: [String: [Conversation]]] = [:]
        var senderOrder: [Date: [String]] = [:]
        var senderNames: [String: String] = [:]

        for conversation in conversations {
            let when = conversation.date ?? now
            let start = calendar.startOfDay(for: when)
            let who = correspondent(conversation, me: me)
            if buckets[start] == nil {
                dayOrder.append(start)
                buckets[start] = [:]
            }
            if buckets[start]?[who.email] == nil {
                senderOrder[start, default: []].append(who.email)
                senderNames[who.email] = who.name
            }
            buckets[start]?[who.email, default: []].append(conversation)
        }

        // DateFormatter keeps the process time zone unless it is set, even after calendar is assigned.
        let weekday = DateFormatter()
        weekday.calendar = calendar
        weekday.timeZone = calendar.timeZone
        weekday.locale = locale
        weekday.dateFormat = "EEEE"
        let stamp = DateFormatter()
        stamp.calendar = calendar
        stamp.timeZone = calendar.timeZone
        stamp.locale = locale
        stamp.dateFormat = "MMM d"
        let stampWithYear = DateFormatter()
        stampWithYear.calendar = calendar
        stampWithYear.timeZone = calendar.timeZone
        stampWithYear.locale = locale
        stampWithYear.dateFormat = "MMM d, yyyy"
        let dayKey = DateFormatter()
        dayKey.calendar = calendar
        dayKey.timeZone = calendar.timeZone
        dayKey.locale = Locale(identifier: "en_US_POSIX")
        dayKey.dateFormat = "yyyy-MM-dd"

        return dayOrder.sorted(by: >).map { start in
            let emails = (senderOrder[start] ?? []).sorted { lhs, rhs in
                let left = buckets[start]?[lhs]?.compactMap(\.date).max() ?? .distantPast
                let right = buckets[start]?[rhs]?.compactMap(\.date).max() ?? .distantPast
                return left > right
            }
            let key = dayKey.string(from: start)
            let sameYear = calendar.isDate(start, equalTo: now, toGranularity: .year)
            let label = (sameYear ? stamp.string(from: start) : stampWithYear.string(from: start)).uppercased()
            let weekdayName = weekday.string(from: start)
            let groups = emails.map { email in
                let items = (buckets[start]?[email] ?? []).sorted {
                    ($0.date ?? .distantPast) > ($1.date ?? .distantPast)
                }
                return Group(
                    id: "\(key)-\(token(email))",
                    senderEmail: email,
                    senderName: senderNames[email] ?? email,
                    conversations: items
                )
            }
            return Day(
                id: key,
                start: start,
                weekday: weekdayName,
                stamp: label,
                sectionLabel: sectionLabel(start: start, now: now, calendar: calendar, weekday: weekdayName),
                groups: groups
            )
        }
    }

    /// TODAY and YESTERDAY follow `now`. Older days use the weekday in capitals.
    public static func sectionLabel(start: Date, now: Date, calendar: Calendar, weekday: String) -> String {
        let today = calendar.startOfDay(for: now)
        if calendar.isDate(start, inSameDayAs: today) { return "TODAY" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), calendar.isDate(start, inSameDayAs: yesterday) {
            return "YESTERDAY"
        }
        let name = weekday.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "DAY" : name.uppercased()
    }

    /// Stable piece of an accessibility id. `@` becomes `-at-` so the id stays readable.
    public static func token(_ value: String) -> String {
        var out = ""
        var pendingHyphen = false
        func hyphen() {
            guard !out.isEmpty else { return }
            pendingHyphen = true
        }
        for scalar in value.lowercased().unicodeScalars {
            if scalar == "@" {
                hyphen()
                if pendingHyphen, !out.hasSuffix("-") { out.append("-") }
                pendingHyphen = false
                out.append("at-")
            } else if CharacterSet.alphanumerics.contains(scalar) {
                if pendingHyphen, !out.hasSuffix("-") { out.append("-") }
                pendingHyphen = false
                out.unicodeScalars.append(scalar)
            } else {
                hyphen()
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "sender" : out
    }

    private static func correspondent(_ conversation: Conversation, me: String) -> (email: String, name: String) {
        let latest = conversation.latest
        let address: Address
        if latest.origin == "sent" {
            address = latest.to.first ?? latest.from
        } else {
            address = latest.from
        }
        let email = address.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let name = address.display.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = name.isEmpty ? (email.isEmpty ? "Unknown" : email) : name
        return (email.isEmpty ? "unknown" : email, shown)
    }
}

/// Which ink an avatar's initials use. Senders alternate accent, then sky blue.
public enum AvatarInk: String, Sendable, Equatable {
    case accent
    case secondary

    public static func alternating(_ index: Int) -> AvatarInk {
        index.isMultiple(of: 2) ? .accent : .secondary
    }
}

/// The large inbox header. Morning is 5:00–11:59, afternoon is 12:00–16:59, and the rest is evening.
public enum InboxGreeting {
    public struct Summary: Equatable, Sendable {
        public var unread: Int
        public var needsReply: Int
        public var subtitle: String
    }

    public static func title(at date: Date, calendar: Calendar = .current) -> String {
        title(hour: calendar.component(.hour, from: date))
    }

    public static func title(hour: Int) -> String {
        switch hour {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    /// Unread conversations are new. One needs a reply when the latest message came in from a person,
    /// and it is not bulk mail, a receipt, or a newsletter.
    public static func summary(conversations: [Conversation]) -> Summary {
        var unread = 0
        var needsReply = 0
        for conversation in conversations {
            guard conversation.unread else { continue }
            unread += 1
            if expectsReply(conversation) { needsReply += 1 }
        }
        return Summary(unread: unread, needsReply: needsReply, subtitle: subtitle(unread: unread, needsReply: needsReply))
    }

    public static func subtitle(unread: Int, needsReply: Int) -> String {
        if unread == 0 && needsReply == 0 { return "You're caught up" }
        let fresh = unread == 1 ? "1 new" : "\(unread) new"
        let reply: String
        switch needsReply {
        case 0: reply = "none need a reply"
        case 1: reply = "1 needs a reply"
        default: reply = "\(needsReply) need a reply"
        }
        return "\(fresh), \(reply)"
    }

    private static func expectsReply(_ conversation: Conversation) -> Bool {
        let latest = conversation.latest
        if latest.origin == "sent" { return false }
        if latest.bulk == true { return false }
        let skip: Set<String> = ["newsletters", "newsletter", "receipts", "receipt", "orders"]
        if latest.labels.contains(where: { skip.contains($0.lowercased()) }) { return false }
        return true
    }
}

/// Pills under the greeting. All mail, then the mailbox's labels, or the app's suggested labels.
public struct MailFilterChip: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// Nil shows every message in the folder.
    public var label: String?
    public var identifier: String
}

public enum InboxFilters {
    public static let allTitle = "All mail"

    public static func chips(mailboxLabels: [String], messageLabels: [String]) -> [MailFilterChip] {
        let mailbox = unique(mailboxLabels)
        let messages = unique(messageLabels)
        let source = !mailbox.isEmpty ? mailbox : (!messages.isEmpty ? messages : SiLabels.suggested)
        var chips = [MailFilterChip(id: "all", title: allTitle, label: nil, identifier: "mail.filter.all")]
        for label in source {
            chips.append(MailFilterChip(
                id: label,
                title: SiLabels.title(label),
                label: label,
                identifier: "mail.filter.\(InboxSections.token(label))"
            ))
        }
        return chips
    }

    private static func unique(_ labels: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in labels {
            let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            out.append(key)
        }
        return out
    }
}
