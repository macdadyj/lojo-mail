import Foundation

/// What the share sheet can hand to another app. Built only from text and files the phone has already
/// decrypted and shown. The message text stays a string in memory. Images stay image bytes. Other files
/// are the only items the app may write, and only to the protected temporary directory.
public enum MessageShare {
    public static let title = "Share"
    public static let fullTitle = "Full message"
    public static let selectionTitle = "Selected text"
    public static let cardTitle = "Subject and sender"
    public static let toolbarIdentifier = "mail.share.toolbar"
    public static let listIdentifier = "mail.share.list"
    public static let fullIdentifier = "mail.share.full"
    public static let selectionIdentifier = "mail.share.selection"
    public static let cardIdentifier = "mail.share.card"
    public static let contextFullIdentifier = "mail.share.context.full"
    public static let contextSelectionIdentifier = "mail.share.context.selection"
    public static let contextCardIdentifier = "mail.share.context.card"
    public static let sheetIdentifier = "mail.share.sheet"

    public static func bodyIdentifier(_ messageID: String) -> String {
        "mail.message.body.\(messageID)"
    }

    public static func attachmentIdentifier(_ attachmentID: String) -> String {
        "mail.share.attachment.\(attachmentID)"
    }

    public static func attachmentMenuIdentifier(_ attachmentID: String) -> String {
        "mail.share.attachment.menu.\(attachmentID)"
    }

    public static func attachmentRowIdentifier(_ attachmentID: String) -> String {
        "mail.attachment.row.\(attachmentID)"
    }

    /// `.shown` is the body text already open on screen. `.notShown` means the body is still sealed,
    /// decrypting, or failed, so only the list card (subject, sender, snippet) may be shared.
    public enum BodySource: Equatable, Sendable {
        case shown(String)
        case notShown
    }

    public enum Choice: Equatable, Hashable, Sendable {
        case fullMessage
        case selection(String)
        case visibleCard
    }

    public struct AttachmentBytes: Equatable, Sendable {
        public var filename: String
        public var contentType: String
        public var data: Data

        public init(filename: String, contentType: String, data: Data) {
            self.filename = filename
            self.contentType = contentType
            self.data = data
        }
    }

    public enum Item: Equatable, Sendable {
        case text(String)
        case image(data: Data, filename: String, contentType: String)
        case file(data: Data, filename: String, contentType: String)
    }

    /// Where an item is allowed to live until the user picks an app. Text and images stay in memory.
    public enum Delivery: Equatable, Sendable {
        case memoryText(String)
        case memoryImage(Data, filename: String)
        case protectedTemporaryFile(Data, filename: String)
    }

    public struct Payload: Equatable, Sendable {
        public var items: [Item]
        public var includesShownBody: Bool
        public var includesSelection: Bool

        public init(items: [Item], includesShownBody: Bool, includesSelection: Bool) {
            self.items = items
            self.includesShownBody = includesShownBody
            self.includesSelection = includesSelection
        }

        public var imageCount: Int {
            items.reduce(into: 0) { count, item in
                if case .image = item { count += 1 }
            }
        }

        public var fileCount: Int {
            items.reduce(into: 0) { count, item in
                if case .file = item { count += 1 }
            }
        }

        public var text: String? {
            for item in items {
                if case .text(let text) = item { return text }
            }
            return nil
        }
    }

    public static func title(_ choice: Choice, verbose: Bool) -> String {
        switch choice {
        case .fullMessage:
            return verbose ? "Share full message" : fullTitle
        case .selection:
            return verbose ? "Share selected text" : selectionTitle
        case .visibleCard:
            return verbose ? "Share subject and sender" : cardTitle
        }
    }

    public static func identifier(_ choice: Choice, inContextMenu: Bool) -> String {
        switch choice {
        case .fullMessage:
            return inContextMenu ? contextFullIdentifier : fullIdentifier
        case .selection:
            return inContextMenu ? contextSelectionIdentifier : selectionIdentifier
        case .visibleCard:
            return inContextMenu ? contextCardIdentifier : cardIdentifier
        }
    }

    /// Menu order: the open message, then a highlighted portion of that message, then the list card.
    /// A portion is offered only when it is non-empty text inside the body that is on screen.
    public static func choices(body: BodySource, selection: String) -> [Choice] {
        switch body {
        case .notShown:
            return [.visibleCard]
        case .shown(let text):
            var offered: [Choice] = [.fullMessage]
            if let portion = highlightedPortion(in: text, selection: selection) {
                offered.append(.selection(portion))
            }
            offered.append(.visibleCard)
            return offered
        }
    }

    /// `nil` when the choice asks for text that is not on screen. Attachment bytes are included only
    /// for a full message whose body is shown. A selection or the list card never includes files.
    public static func payload(
        senderName: String,
        senderEmail: String,
        subject: String,
        snippet: String?,
        body: BodySource,
        choice: Choice,
        attachments: [AttachmentBytes] = []
    ) -> Payload? {
        switch choice {
        case .selection(let raw):
            guard case .shown(let text) = body, let portion = highlightedPortion(in: text, selection: raw) else { return nil }
            return Payload(items: [.text(portion)], includesShownBody: false, includesSelection: true)
        case .visibleCard:
            let card = messageText(senderName: senderName, senderEmail: senderEmail, subject: subject, body: trimmed(snippet) ?? "")
            return Payload(items: [.text(card)], includesShownBody: false, includesSelection: false)
        case .fullMessage:
            guard case .shown(let text) = body else { return nil }
            let opened = trimmed(text)
            let bodyText = opened ?? trimmed(snippet) ?? ""
            let message = messageText(senderName: senderName, senderEmail: senderEmail, subject: subject, body: bodyText)
            var items: [Item] = [.text(message)]
            items.append(contentsOf: attachments.compactMap {
                fileItem(filename: $0.filename, contentType: $0.contentType, data: $0.data)
            })
            return Payload(items: items, includesShownBody: opened != nil, includesSelection: false)
        }
    }

    /// One attachment the user asked to share from the open message. Empty bytes are refused.
    public static func attachmentPayload(filename: String, contentType: String, data: Data) -> Payload? {
        guard let item = fileItem(filename: filename, contentType: contentType, data: data) else { return nil }
        return Payload(items: [item], includesShownBody: false, includesSelection: false)
    }

    public static func delivery(of item: Item) -> Delivery {
        switch item {
        case .text(let text):
            return .memoryText(text)
        case .image(let data, let filename, _):
            return .memoryImage(data, filename: filename)
        case .file(let data, let filename, _):
            return .protectedTemporaryFile(data, filename: filename)
        }
    }

    public static func isRasterImage(_ contentType: String) -> Bool {
        let type = normalizedType(contentType)
        guard type.hasPrefix("image/") else { return false }
        return type != "image/svg+xml" && type != "image/svg"
    }

    public static func highlightedPortion(in shown: String, selection: String) -> String? {
        let portion = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !portion.isEmpty, shown.contains(portion) else { return nil }
        return portion
    }

    public static func messageText(senderName: String, senderEmail: String, subject: String, body: String) -> String {
        var lines: [String] = []
        let name = senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = senderEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, !email.isEmpty {
            lines.append("From: \(name) <\(email)>")
        } else if !email.isEmpty {
            lines.append("From: \(email)")
        } else if !name.isEmpty {
            lines.append("From: \(name)")
        }
        let title = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        lines.append("Subject: \(title.isEmpty ? "(no subject)" : title)")
        let header = lines.joined(separator: "\n")
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else { return header }
        return header + "\n\n" + trimmedBody
    }

    private static func fileItem(filename: String, contentType: String, data: Data) -> Item? {
        guard !data.isEmpty else { return nil }
        let name = OutgoingAttachment.cleanFilename(filename)
        let type = normalizedType(contentType)
        if isRasterImage(type) {
            return .image(data: data, filename: name, contentType: type)
        }
        return .file(data: data, filename: name, contentType: type)
    }

    private static func normalizedType(_ contentType: String) -> String {
        let first = contentType.split(separator: ";", maxSplits: 1).first.map(String.init) ?? contentType
        let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? "application/octet-stream" : trimmed
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
