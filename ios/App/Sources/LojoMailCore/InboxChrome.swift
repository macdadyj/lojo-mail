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

        let weekday = DateFormatter()
        weekday.calendar = calendar
        weekday.locale = locale
        weekday.dateFormat = "EEEE"
        let stamp = DateFormatter()
        stamp.calendar = calendar
        stamp.locale = locale
        stamp.dateFormat = "MMM d"
        let stampWithYear = DateFormatter()
        stampWithYear.calendar = calendar
        stampWithYear.locale = locale
        stampWithYear.dateFormat = "MMM d, yyyy"
        let dayKey = DateFormatter()
        dayKey.calendar = calendar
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
                weekday: weekday.string(from: start),
                stamp: label,
                groups: groups
            )
        }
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
