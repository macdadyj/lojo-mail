import Foundation

/// Shared Watch companion contract. Foundation only, so Linux tests and the Watch app compile the same rules.
/// The envelope key and the session token never appear in these payloads. The iPhone decrypts; the Watch reads.

public enum WatchMailbox: String, CaseIterable, Codable, Sendable, Identifiable {
    case inbox
    case unread
    case flagged
    case archive
    case trash

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inbox: "Inbox"
        case .unread: "Unread"
        case .flagged: "Flagged"
        case .archive: "Archive"
        case .trash: "Trash"
        }
    }

    public var systemImage: String {
        switch self {
        case .inbox: "tray"
        case .unread: "envelope.badge"
        case .flagged: "flag"
        case .archive: "archivebox"
        case .trash: "trash"
        }
    }

    public var identifier: String { "watch.mailbox.\(rawValue)" }

    /// Folder the iPhone refreshes for this Watch mailbox. Unread and Flagged are views of Inbox.
    public var sourceFolder: Folder {
        switch self {
        case .inbox, .unread, .flagged: .inbox
        case .archive: .archive
        case .trash: .trash
        }
    }
}

public enum WatchLinkState: String, Codable, Sendable, Equatable {
    case unpaired
    case disconnected
    case phoneLocked
    case appLocked
    case signedOut
    case missingKey
    case ready

    public var title: String {
        switch self {
        case .unpaired: "No paired iPhone"
        case .disconnected: "iPhone unavailable"
        case .phoneLocked: "iPhone is locked"
        case .appLocked: "LOJO Mail is locked"
        case .signedOut: "Sign in on iPhone"
        case .missingKey: "Envelope key needed"
        case .ready: "LOJO Mail"
        }
    }

    public var detail: String {
        switch self {
        case .unpaired:
            "Pair this Watch with the iPhone that has LOJO Mail, then open LOJO Mail on the iPhone."
        case .disconnected:
            "Open LOJO Mail on the iPhone and keep the Watch nearby. Cached mail stays on this Watch."
        case .phoneLocked:
            "Unlock the iPhone so LOJO Mail can read the envelope key. The key stays on the iPhone."
        case .appLocked:
            "Unlock LOJO Mail on the iPhone with Face ID. Mail stays hidden on the Watch until then."
        case .signedOut:
            "Sign in to LOJO Mail on the iPhone. The Watch never stores the passphrase or the session."
        case .missingKey:
            "Load the envelope key in LOJO Mail on the iPhone. The Watch never receives that key."
        case .ready:
            "Mail is synced from the iPhone."
        }
    }

    public var identifier: String { "watch.status.\(rawValue)" }

    public var showsMail: Bool {
        switch self {
        case .ready, .disconnected, .missingKey: true
        case .unpaired, .phoneLocked, .appLocked, .signedOut: false
        }
    }

    /// Locked, signed-out, and unpaired Watches must not show a real unread count.
    public func publishedUnreadCount(_ count: Int) -> Int {
        showsMail ? count : 0
    }
}

public enum WatchMessageAction: String, Codable, Sendable, CaseIterable {
    case archive
    case trash
    case markRead
    case markUnread
    case flag
    case unflag
    case restore

    public var title: String {
        switch self {
        case .archive: "Archive"
        case .trash: "Trash"
        case .markRead: "Mark as Read"
        case .markUnread: "Mark as Unread"
        case .flag: "Flag"
        case .unflag: "Unflag"
        case .restore: "Restore"
        }
    }

    public var identifier: String { "watch.action.\(rawValue)" }
}

public struct WatchMailRow: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var threadId: String
    public var folder: String
    public var sender: String
    public var senderEmail: String
    public var subject: String
    public var preview: String
    public var date: String
    public var unread: Bool
    public var flagged: Bool
    public var locked: Bool

    public init(
        id: String,
        threadId: String,
        folder: String,
        sender: String,
        senderEmail: String,
        subject: String,
        preview: String,
        date: String,
        unread: Bool,
        flagged: Bool,
        locked: Bool
    ) {
        self.id = id
        self.threadId = threadId
        self.folder = folder
        self.sender = sender
        self.senderEmail = senderEmail
        self.subject = subject
        self.preview = preview
        self.date = date
        self.unread = unread
        self.flagged = flagged
        self.locked = locked
    }

    public init(_ message: Message) {
        self.init(
            id: message.id,
            threadId: message.threadId,
            folder: message.folder,
            sender: message.from.display,
            senderEmail: message.from.email,
            subject: message.subject,
            preview: MailText.displaySnippet(message.snippet ?? message.text ?? ""),
            date: message.date,
            unread: message.unread,
            flagged: message.starred,
            locked: message.locked
        )
    }

    public var identifier: String { "watch.row.\(id)" }

    public var accessibilityLabel: String {
        MailReading.rowLabel(
            unread: unread,
            sender: sender,
            count: 1,
            subject: subject,
            snippet: preview,
            starred: flagged,
            attachments: false
        )
    }
}

public struct WatchMailBody: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var threadId: String
    public var sender: String
    public var senderEmail: String
    public var to: [String]
    public var cc: [String]
    public var subject: String
    public var date: String
    public var text: String
    public var unread: Bool
    public var flagged: Bool
    public var folder: String
    public var locked: Bool
    public var error: String?

    public init(
        id: String,
        threadId: String,
        sender: String,
        senderEmail: String,
        to: [String],
        cc: [String],
        subject: String,
        date: String,
        text: String,
        unread: Bool,
        flagged: Bool,
        folder: String,
        locked: Bool,
        error: String? = nil
    ) {
        self.id = id
        self.threadId = threadId
        self.sender = sender
        self.senderEmail = senderEmail
        self.to = to
        self.cc = cc
        self.subject = subject
        self.date = date
        self.text = text
        self.unread = unread
        self.flagged = flagged
        self.folder = folder
        self.locked = locked
        self.error = error
    }

    public static func readable(message: Message, body: SealedBody?) -> WatchMailBody {
        let text: String
        if let body {
            text = HTMLBody.plainText(text: body.text, html: body.html)
        } else if message.locked {
            text = ""
        } else {
            text = HTMLBody.plainText(text: message.text, html: message.html)
        }
        return WatchMailBody(
            id: message.id,
            threadId: message.threadId,
            sender: message.from.display,
            senderEmail: message.from.email,
            to: message.to.map(\.display),
            cc: (message.cc ?? []).map(\.display),
            subject: message.subject,
            date: message.date,
            text: text,
            unread: message.unread,
            flagged: message.starred,
            folder: message.folder,
            locked: message.locked && body == nil,
            error: message.locked && body == nil ? WatchLinkState.missingKey.detail : nil
        )
    }
}

public struct WatchSnapshot: Codable, Sendable, Equatable {
    public var state: WatchLinkState
    public var mailbox: String
    public var unreadCount: Int
    public var rows: [WatchMailRow]
    public var updatedAt: Date

    public init(state: WatchLinkState, mailbox: String, unreadCount: Int, rows: [WatchMailRow], updatedAt: Date = Date()) {
        self.state = state
        self.mailbox = mailbox
        self.unreadCount = unreadCount
        self.rows = rows
        self.updatedAt = updatedAt
    }
}

public enum WatchRequest: Codable, Sendable, Equatable {
    case refresh(mailbox: String)
    case open(messageId: String, mailbox: String)
    case act(messageId: String, action: WatchMessageAction, mailbox: String)
    case reply(messageId: String, text: String, mailbox: String)
    case notification(messageId: String, action: WatchNotificationAction, reply: String?, mailbox: String)

    public var kind: String {
        switch self {
        case .refresh: "refresh"
        case .open: "open"
        case .act: "act"
        case .reply: "reply"
        case .notification: "notification"
        }
    }

    /// Mailbox the Watch is showing. The iPhone uses this after a restart, when its remembered mailbox is Inbox.
    public var mailbox: String {
        switch self {
        case .refresh(let mailbox), .open(_, let mailbox), .act(_, _, let mailbox), .reply(_, _, let mailbox), .notification(_, _, _, let mailbox):
            mailbox
        }
    }

    /// Only a refresh may be queued while the iPhone is unreachable. Replies and mutations must fail immediately.
    public var mayQueueWhenUnreachable: Bool {
        switch self {
        case .refresh: true
        case .open, .act, .reply, .notification: false
        }
    }

    /// Queued `transferUserInfo` deliveries may refresh a snapshot. Mutations and replies are ignored.
    public var acceptedFromQueuedTransfer: Bool {
        mayQueueWhenUnreachable
    }
}

public enum WatchReplyPayload: Codable, Sendable, Equatable {
    case snapshot(WatchSnapshot)
    case body(WatchMailBody)
    case ack(String)
    case failure(String)
}

public enum WatchNotificationAction: String, Codable, Sendable, CaseIterable {
    case markRead
    case archive
    case reply

    public var title: String {
        switch self {
        case .markRead: "Mark as Read"
        case .archive: "Archive"
        case .reply: "Reply"
        }
    }

    public var identifier: String {
        switch self {
        case .markRead: "WATCH_MARK_READ"
        case .archive: "WATCH_ARCHIVE"
        case .reply: "WATCH_REPLY"
        }
    }

    public static let category = "LOJO_MAIL_NEW"

    public static func from(identifier: String) -> WatchNotificationAction? {
        allCases.first { $0.identifier == identifier }
    }
}

public enum WatchQuickReply {
    public static let suggestions = [
        "Thanks",
        "On my way",
        "I'll call you later",
        "Got it",
        "Can we talk later?",
    ]

    public static func identifier(for suggestion: String) -> String {
        "watch.quickreply.\(suggestion)"
    }
}

public enum WatchMailChrome {
    public static let appGroup = "group.com.lojo.Mail"
    public static let unreadDefaultsKey = "watch.unreadCount"
    public static let companionBundleId = "com.lojo.Mail"
    public static let watchBundleId = "com.lojo.Mail.watchkitapp"
    public static let widgetsBundleId = "com.lojo.Mail.watchkitapp.widgets"
    public static let refreshIdentifier = "watch.refresh"
    public static let mailboxesIdentifier = "watch.mailboxes"
    public static let replyIdentifier = "watch.reply"
    public static let replyFieldIdentifier = "watch.reply.field"
    public static let replySendIdentifier = "watch.reply.send"
    public static let replyCancelIdentifier = "watch.reply.cancel"
    public static let replyConfirmIdentifier = "watch.reply.confirm"
    public static let statusRetryIdentifier = "watch.status.retry"
    public static let bodyIdentifier = "watch.body"
    public static let complicationKind = "LojoMailUnread"

    public static func timestamp(_ iso: String, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date = ISODate.parse(iso) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        if calendar.isDate(date, inSameDayAs: now) {
            formatter.dateFormat = "h:mm a"
            return formatter.string(from: date)
        }
        if let week = calendar.date(byAdding: .day, value: -6, to: now), date >= week {
            formatter.dateFormat = "EEE"
            return formatter.string(from: date)
        }
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    public static func unreadCount(in messages: [Message]) -> Int {
        Set(messages.filter(\.unread).map(\.threadId)).count
    }

    /// Rows and the open message stay hidden, and the unread count is zero, while the Watch cannot show mail.
    public static func visibleSession(
        state: WatchLinkState,
        mailbox: WatchMailbox,
        unreadCount: Int,
        rows: [WatchMailRow],
        openedMessageId: String?,
        showMailboxes: Bool
    ) -> (unreadCount: Int, rows: [WatchMailRow], openedMessageId: String?, showMailboxes: Bool) {
        if state.showsMail {
            return (unreadCount, rows, openedMessageId, showMailboxes)
        }
        return (state.publishedUnreadCount(unreadCount), [], nil, false)
    }

    /// An action reply must keep the mailbox the Watch is showing.
    public static func mailboxAfterAction(current: WatchMailbox) -> WatchMailbox {
        current
    }

    public static func rows(for mailbox: WatchMailbox, inbox: [Message], archive: [Message], trash: [Message]) -> [WatchMailRow] {
        let source: [Message]
        switch mailbox {
        case .inbox:
            source = inbox
        case .unread:
            source = inbox.filter(\.unread)
        case .flagged:
            source = inbox.filter(\.starred)
        case .archive:
            source = archive
        case .trash:
            source = trash
        }
        return source
            .sorted { ($0.sentDate ?? .distantPast) > ($1.sentDate ?? .distantPast) }
            .map(WatchMailRow.init)
    }

    public static func linkState(
        paired: Bool,
        reachable: Bool,
        phoneLocked: Bool,
        appLocked: Bool,
        signedIn: Bool,
        hasKey: Bool,
        hasCache: Bool
    ) -> WatchLinkState {
        if !paired { return .unpaired }
        if appLocked { return .appLocked }
        if phoneLocked { return .phoneLocked }
        if !signedIn { return .signedOut }
        if !reachable { return hasCache ? .disconnected : .disconnected }
        if !hasKey { return .missingKey }
        return .ready
    }

    /// Application-context dictionary. Values are property-list types WatchConnectivity accepts.
    public static func context(from snapshot: WatchSnapshot) throws -> [String: Any] {
        let data = try JSONEncoder.watch.encode(snapshot)
        return ["snapshot": data, "unreadCount": snapshot.unreadCount]
    }

    public static func snapshot(from context: [String: Any]) -> WatchSnapshot? {
        guard let data = context["snapshot"] as? Data else { return nil }
        return try? JSONDecoder.watch.decode(WatchSnapshot.self, from: data)
    }

    public static func encode(_ request: WatchRequest) throws -> [String: Any] {
        ["request": try JSONEncoder.watch.encode(request)]
    }

    public static func decodeRequest(_ message: [String: Any]) -> WatchRequest? {
        guard let data = message["request"] as? Data else { return nil }
        return try? JSONDecoder.watch.decode(WatchRequest.self, from: data)
    }

    public static func encode(_ reply: WatchReplyPayload) throws -> [String: Any] {
        ["reply": try JSONEncoder.watch.encode(reply)]
    }

    public static func decodeReply(_ message: [String: Any]) -> WatchReplyPayload? {
        guard let data = message["reply"] as? Data else { return nil }
        return try? JSONDecoder.watch.decode(WatchReplyPayload.self, from: data)
    }

    /// Secrets that must never ride WatchConnectivity.
    public static let forbiddenPayloadKeys = ["sessionToken", "passphrase", "envelope", "privateKey", "d"]

    public static func payloadContainsSecret(_ payload: [String: Any]) -> Bool {
        let blob = String(describing: payload).lowercased()
        if blob.contains("hs_") { return true }
        return forbiddenPayloadKeys.contains { key in
            payload.keys.contains { $0.caseInsensitiveCompare(key) == .orderedSame }
        }
    }
}

public struct WatchMailStore: Sendable, Equatable {
    public var inbox: [Message]
    public var archive: [Message]
    public var trash: [Message]
    public var bodies: [String: SealedBody]
    public var lastReply: (messageId: String, text: String)?

    public init(inbox: [Message] = [], archive: [Message] = [], trash: [Message] = [], bodies: [String: SealedBody] = [:]) {
        self.inbox = inbox
        self.archive = archive
        self.trash = trash
        self.bodies = bodies
    }

    public static func == (lhs: WatchMailStore, rhs: WatchMailStore) -> Bool {
        lhs.inbox == rhs.inbox && lhs.archive == rhs.archive && lhs.trash == rhs.trash && lhs.bodies == rhs.bodies
            && lhs.lastReply?.messageId == rhs.lastReply?.messageId && lhs.lastReply?.text == rhs.lastReply?.text
    }

    public func message(id: String) -> Message? {
        (inbox + archive + trash).first { $0.id == id }
    }

    public func snapshot(mailbox: WatchMailbox, state: WatchLinkState) -> WatchSnapshot {
        WatchSnapshot(
            state: state,
            mailbox: mailbox.rawValue,
            unreadCount: WatchMailChrome.unreadCount(in: inbox),
            rows: WatchMailChrome.rows(for: mailbox, inbox: inbox, archive: archive, trash: trash)
        )
    }

    public mutating func apply(_ action: WatchMessageAction, to id: String) -> Bool {
        guard var message = message(id: id) else { return false }
        switch action {
        case .markRead:
            message.unread = false
            replace(message)
        case .markUnread:
            message.unread = true
            replace(message)
        case .flag:
            if !message.labels.contains(Message.starLabel) { message.labels.append(Message.starLabel) }
            replace(message)
        case .unflag:
            message.labels.removeAll { $0 == Message.starLabel }
            replace(message)
        case .archive:
            remove(id)
            message.folder = Folder.archive.rawValue
            message.unread = false
            archive.insert(message, at: 0)
        case .trash:
            remove(id)
            message.folder = Folder.trash.rawValue
            trash.insert(message, at: 0)
        case .restore:
            remove(id)
            message.folder = Folder.inbox.rawValue
            inbox.insert(message, at: 0)
        }
        return true
    }

    public mutating func reply(to id: String, text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard message(id: id) != nil, !trimmed.isEmpty else { return false }
        lastReply = (id, trimmed)
        if var message = message(id: id) {
            message.unread = false
            replace(message)
        }
        return true
    }

    public mutating func applyNotification(_ action: WatchNotificationAction, to id: String, reply: String?) -> Bool {
        switch action {
        case .markRead:
            return apply(.markRead, to: id)
        case .archive:
            return apply(.archive, to: id)
        case .reply:
            return self.reply(to: id, text: reply ?? "")
        }
    }

    private mutating func replace(_ message: Message) {
        if let index = inbox.firstIndex(where: { $0.id == message.id }) { inbox[index] = message }
        if let index = archive.firstIndex(where: { $0.id == message.id }) { archive[index] = message }
        if let index = trash.firstIndex(where: { $0.id == message.id }) { trash[index] = message }
    }

    private mutating func remove(_ id: String) {
        inbox.removeAll { $0.id == id }
        archive.removeAll { $0.id == id }
        trash.removeAll { $0.id == id }
    }
}

public enum WatchUITestFixture {
    public static let launchArgument = "-LojoMailWatchUITest"
    public static let stateArgument = "-LojoMailWatchState"

    public static func store() throws -> WatchMailStore {
        let inbox = try flaggedInbox()
        let archive = try UITestFixtures.archive()
        let trash = try UITestFixtures.trash()
        var bodies: [String: SealedBody] = [:]
        for message in inbox + archive + trash {
            bodies[message.id] = UITestFixtures.body(for: message)
        }
        return WatchMailStore(inbox: inbox, archive: archive, trash: trash, bodies: bodies)
    }

    public static func flaggedInbox() throws -> [Message] {
        var inbox = try UITestFixtures.inbox()
        if let index = inbox.firstIndex(where: { $0.id == UITestFixtures.messageId }) {
            inbox[index].labels = [Message.starLabel]
        }
        return inbox
    }
}

extension JSONEncoder {
    public static let watch: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
}

extension JSONDecoder {
    public static let watch: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
