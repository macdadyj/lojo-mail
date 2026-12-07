import Foundation

/// One row in a mailbox list: the messages of a thread that are in that folder, newest last.
public struct Conversation: Identifiable, Sendable, Hashable {
    public var id: String
    public var messages: [Message]

    public var latest: Message { messages[messages.count - 1] }
    public var subject: String { messages.first?.subject.nonEmpty ?? latest.subject.nonEmpty ?? "(no subject)" }
    public var unread: Bool { messages.contains(where: \.unread) }
    public var starred: Bool { messages.contains(where: \.starred) }
    public var hasAttachments: Bool { messages.contains { !$0.attachments.isEmpty } }
    public var phishy: Bool { messages.contains(where: \.looksPhishy) }
    public var count: Int { messages.count }
    public var date: Date? { latest.sentDate }

    /// Names of the other side, most recent first, without repeats.
    public func participants(me: String) -> String {
        var seen: [String] = []
        for message in messages.reversed() {
            let who: Address = message.origin == "sent" ? (message.to.first ?? message.from) : message.from
            let name = who.email.caseInsensitiveCompare(me) == .orderedSame ? "Me" : who.display
            if !seen.contains(name) { seen.append(name) }
        }
        return seen.prefix(3).joined(separator: ", ")
    }

    /// Groups a folder listing (newest first from the API) into conversations, newest conversation first.
    public static func group(_ messages: [Message]) -> [Conversation] {
        var order: [String] = []
        var byThread: [String: [Message]] = [:]
        for message in messages {
            if byThread[message.threadId] == nil { order.append(message.threadId) }
            byThread[message.threadId, default: []].append(message)
        }
        return order.compactMap { id in
            guard let items = byThread[id], !items.isEmpty else { return nil }
            let sorted = items.sorted { ($0.sentDate ?? .distantPast) < ($1.sentDate ?? .distantPast) }
            return Conversation(id: id, messages: sorted)
        }
        .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }
}

public enum MailText {
    public static func replySubject(_ subject: String) -> String {
        prefixed(subject, "Re:")
    }

    public static func forwardSubject(_ subject: String) -> String {
        prefixed(subject, "Fwd:")
    }

    private static func prefixed(_ subject: String, _ prefix: String) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased().hasPrefix(prefix.lowercased()) { return trimmed }
        return "\(prefix) \(trimmed)"
    }

    public static func quoted(_ text: String, from: Address, date: Date?) -> String {
        let when = date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "earlier"
        let body = text.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }.joined(separator: "\n")
        return "\n\nOn \(when), \(from.display) <\(from.email)> wrote:\n\(body)"
    }

    public static func forwarded(_ text: String, message: Message) -> String {
        let when = message.sentDate.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? message.date
        let to = message.to.map { "\($0.display) <\($0.email)>" }.joined(separator: ", ")
        return """


        ---------- Forwarded message ----------
        From: \(message.from.display) <\(message.from.email)>
        Date: \(when)
        Subject: \(message.subject)
        To: \(to)

        \(text)
        """
    }

    /// Reply All. To is the sender plus the original To line. Cc is the original Cc line.
    /// `me` is every address Jon sends as. Those, and repeats, are left out.
    public static func replyAll(to message: Message, me: String) -> (to: [String], cc: [String]) {
        replyAll(to: message, me: [me])
    }

    public static func replyAll(to message: Message, me: [String]) -> (to: [String], cc: [String]) {
        let mine = Set(me.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        var seen = mine
        func take(_ email: String, into list: inout [String]) {
            let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = trimmed.lowercased()
            guard !key.isEmpty, seen.insert(key).inserted else { return }
            list.append(trimmed)
        }
        var to: [String] = []
        var cc: [String] = []
        let fromSelf = message.origin == "sent" || mine.contains(message.from.email.lowercased())
        if !fromSelf { take(message.from.email, into: &to) }
        for address in message.to { take(address.email, into: &to) }
        for address in message.cc ?? [] { take(address.email, into: &cc) }
        return (to, cc)
    }

    /// In-Reply-To is the message's own id. References is the chain, with that id last, once.
    public static func replyReferences(of message: Message) -> [String] {
        var chain: [String] = []
        var seen = Set<String>()
        let ids = (message.references ?? []) + (message.rfcMessageId.map { [$0] } ?? [])
        for id in ids {
            let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = trimmed.lowercased()
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            chain.append(trimmed)
        }
        return chain
    }

    /// A readable plain-text fallback for HTML-only mail. Scripts, styles, and hidden text never reach the reader or SI.
    public static func plainText(fromHTML html: String) -> String {
        var text = html
        for tag in ["script", "style", "head"] {
            text = text.replacingOccurrences(of: "<\(tag)[^>]*>[\\s\\S]*?</\(tag)>", with: "", options: [.regularExpression, .caseInsensitive])
        }
        text = HiddenHTML.strip(text)
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</(p|div|tr|li|h[1-6])>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = HTMLEntities.decode(text).replacingOccurrences(of: "\u{00AD}", with: "")
        text = text.replacingOccurrences(of: "[ \\t]+\n", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Inbox and collapsed-message preview. Strips tags when the snippet is HTML and decodes entities either way.
    public static func displaySnippet(_ raw: String) -> String {
        let stripped = raw.contains("<") ? plainText(fromHTML: raw) : HTMLEntities.decode(raw)
        let readable = stripped.replacingOccurrences(of: "\u{00AD}", with: "")
        let flat = readable.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return flat.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Drops elements a reader does not see, including nested content, before plain text is taken.
/// Visible markup is left in place for the tag-to-text pass.
private enum HiddenHTML {
    private struct Frame {
        var name: String
        var hidden: Bool
        var color: String?
        var background: String?
    }

    private struct Tag {
        var name: String
        var closing: Bool
        var selfClosing: Bool
        var passthrough: Bool
        var attrs: [String: String]
        var raw: Substring
        var end: String.Index
    }

    private static let voidTags: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]
    private static let namedColors: [String: String] = [
        "black": "000000", "silver": "c0c0c0", "gray": "808080", "grey": "808080", "white": "ffffff",
        "maroon": "800000", "red": "ff0000", "purple": "800080", "fuchsia": "ff00ff", "magenta": "ff00ff",
        "green": "008000", "lime": "00ff00", "olive": "808000", "yellow": "ffff00", "navy": "000080",
        "blue": "0000ff", "teal": "008080", "aqua": "00ffff", "cyan": "00ffff", "orange": "ffa500",
    ]
    private static let zeroLength = #"^[+-]?(?:0+(?:\.0+)?|\.0+)(?:vmax|vmin|rem|em|ex|ch|vh|vw|px|pt|pc|in|cm|mm|%)?$"#

    static func strip(_ html: String) -> String {
        var out = ""
        out.reserveCapacity(html.count)
        var stack = [Frame(name: "", hidden: false, color: nil, background: nil)]
        var index = html.startIndex
        while index < html.endIndex {
            guard let lt = html[index...].firstIndex(of: "<") else {
                append(html[index...], stack: stack, to: &out)
                break
            }
            if lt > index { append(html[index..<lt], stack: stack, to: &out) }
            guard let tag = readTag(html, at: lt), tag.end > lt else {
                append(html[lt...lt], stack: stack, to: &out)
                index = html.index(after: lt)
                continue
            }
            index = tag.end
            if tag.passthrough {
                if stack.last?.hidden != true { out.append(contentsOf: tag.raw) }
                continue
            }
            if tag.closing {
                if let closeAt = stack.lastIndex(where: { $0.name == tag.name }), closeAt > 0 {
                    let closing = stack[closeAt]
                    stack.removeSubrange(closeAt...)
                    if !closing.hidden { out.append(contentsOf: tag.raw) }
                } else if stack.last?.hidden != true {
                    out.append(contentsOf: tag.raw)
                }
                continue
            }
            let parent = stack[stack.count - 1]
            let decls = styleDecls(tag.attrs["style"] ?? "")
            let hidden = parent.hidden || elementHidden(tag.attrs, decls)
            if !hidden { out.append(contentsOf: tag.raw) }
            if !tag.selfClosing, !voidTags.contains(tag.name) {
                stack.append(Frame(
                    name: tag.name,
                    hidden: hidden,
                    color: colorOf(tag.attrs, decls) ?? parent.color,
                    background: backgroundOf(tag.attrs, decls) ?? parent.background
                ))
            }
        }
        return out
    }

    private static func append(_ text: Substring, stack: [Frame], to out: inout String) {
        guard let frame = stack.last, !frame.hidden else { return }
        if let color = frame.color, let background = frame.background, color == background { return }
        out.append(contentsOf: text)
    }

    private static func elementHidden(_ attrs: [String: String], _ decls: [String: String]) -> Bool {
        if attrs["hidden"] != nil { return true }
        if isAriaHidden(attrs["aria-hidden"]) { return true }
        if let cls = attrs["class"], isPreheaderClass(cls) { return true }
        return styleHides(decls)
    }

    private static func isAriaHidden(_ value: String?) -> Bool {
        guard let value else { return false }
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty || normalized == "true" || normalized == "hidden"
    }

    private static func isPreheaderClass(_ value: String) -> Bool {
        for token in value.split(whereSeparator: { $0.isWhitespace }) {
            let name = token.lowercased()
            if name.contains("preheader") || name.contains("preview-text") || name.contains("preview_text") || name == "previewtext" || name == "email-preview" {
                return true
            }
        }
        return false
    }

    private static func styleHides(_ decls: [String: String]) -> Bool {
        if decls["display"] == "none" { return true }
        if decls["visibility"] == "hidden" { return true }
        if let opacity = decls["opacity"], isZero(opacity) { return true }
        if let fontSize = decls["font-size"], isZero(fontSize) { return true }
        if let maxHeight = decls["max-height"], isZero(maxHeight), decls["overflow"] == "hidden" { return true }
        return false
    }

    private static func isZero(_ value: String) -> Bool {
        value.range(of: zeroLength, options: .regularExpression) != nil
    }

    private static func styleDecls(_ style: String) -> [String: String] {
        var map: [String: String] = [:]
        for part in style.split(separator: ";", omittingEmptySubsequences: true) {
            guard let colon = part.firstIndex(of: ":"), colon > part.startIndex else { continue }
            let key = part[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            map[key] = cssValue(String(part[part.index(after: colon)...]))
        }
        return map
    }

    private static func cssValue(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasSuffix("!important") {
            value = String(value.dropLast("!important".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value.lowercased()
    }

    private static func colorOf(_ attrs: [String: String], _ decls: [String: String]) -> String? {
        if let styled = decls["color"], let color = parseColor(styled) { return color }
        if let attr = attrs["color"] { return parseColor(attr) }
        return nil
    }

    private static func backgroundOf(_ attrs: [String: String], _ decls: [String: String]) -> String? {
        for key in ["background-color", "background"] {
            if let raw = decls[key], let color = parseColor(raw) { return color }
        }
        if let bgcolor = attrs["bgcolor"] { return parseColor(bgcolor) }
        return nil
    }

    private static func parseColor(_ raw: String) -> String? {
        let value = cssValue(raw)
        if value.isEmpty || value == "transparent" { return nil }
        if let named = namedColors[value] { return named }
        if value.hasPrefix("#") {
            let hex = String(value.dropFirst())
            let chars = Array(hex)
            switch chars.count {
            case 3, 4:
                if chars.count == 4, chars[3] != "f" { return nil }
                return chars.prefix(3).map { "\($0)\($0)" }.joined()
            case 6:
                return hex
            case 8:
                if !hex.hasSuffix("ff") { return nil }
                return String(hex.prefix(6))
            default:
                return nil
            }
        }
        guard value.hasPrefix("rgb"), let open = value.firstIndex(of: "("), let close = value.lastIndex(of: ")"), open < close else { return nil }
        let body = value[value.index(after: open)..<close]
        let parts = body.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3 || parts.count == 4 else { return nil }
        if parts.count == 4, let alpha = parts.last, !isOpaque(alpha) { return nil }
        let channels = parts.prefix(3).compactMap { channel($0) }
        guard channels.count == 3 else { return nil }
        return channels.map { String(format: "%02x", $0) }.joined()
    }

    private static func channel(_ raw: some StringProtocol) -> Int? {
        if raw.hasSuffix("%") {
            guard let n = Double(raw.dropLast()) else { return nil }
            return clamp(Int((n / 100 * 255).rounded()))
        }
        guard let n = Double(raw) else { return nil }
        return clamp(Int(n.rounded()))
    }

    private static func clamp(_ n: Int) -> Int {
        min(255, max(0, n))
    }

    private static func isOpaque(_ alpha: some StringProtocol) -> Bool {
        if alpha.hasSuffix("%") {
            guard let n = Double(alpha.dropLast()) else { return false }
            return n >= 100
        }
        guard let n = Double(alpha) else { return false }
        return n >= 1
    }

    private static func readTag(_ html: String, at start: String.Index) -> Tag? {
        guard html[start] == "<" else { return nil }
        if html[start...].hasPrefix("<!--") {
            let from = html.index(start, offsetBy: 4)
            if let range = html.range(of: "-->", range: from..<html.endIndex) {
                return pass(html[start..<range.upperBound], end: range.upperBound)
            }
            return pass(html[start...], end: html.endIndex)
        }
        let mark = html.index(after: start)
        if mark < html.endIndex, html[mark] == "!" || html[mark] == "?" {
            guard let close = html[mark...].firstIndex(of: ">") else { return nil }
            let end = html.index(after: close)
            return pass(html[start..<end], end: end)
        }
        var j = html.index(after: start)
        var closing = false
        if j < html.endIndex, html[j] == "/" {
            closing = true
            j = html.index(after: j)
        }
        let nameStart = j
        while j < html.endIndex, isTagNameChar(html[j]) { j = html.index(after: j) }
        if j == nameStart { return nil }
        let name = html[nameStart..<j].lowercased()
        if j < html.endIndex {
            let boundary = html[j]
            if boundary != ">", boundary != "/", !isSpace(boundary) { return nil }
        } else {
            return nil
        }
        var attrs: [String: String] = [:]
        var selfClosing = false
        while j < html.endIndex {
            while j < html.endIndex, isSpace(html[j]) { j = html.index(after: j) }
            if j >= html.endIndex { return nil }
            if html[j] == ">" {
                j = html.index(after: j)
                break
            }
            if html[j] == "/" {
                let next = html.index(after: j)
                if next < html.endIndex, html[next] == ">" {
                    selfClosing = true
                    j = html.index(after: next)
                    break
                }
                return nil
            }
            let attrStart = j
            while j < html.endIndex, isAttrNameChar(html[j]) { j = html.index(after: j) }
            if j == attrStart { return nil }
            let attrName = html[attrStart..<j].lowercased()
            while j < html.endIndex, isSpace(html[j]) { j = html.index(after: j) }
            var value = ""
            if j < html.endIndex, html[j] == "=" {
                j = html.index(after: j)
                while j < html.endIndex, isSpace(html[j]) { j = html.index(after: j) }
                if j < html.endIndex, html[j] == "\"" || html[j] == "'" {
                    let quote = html[j]
                    j = html.index(after: j)
                    let valueStart = j
                    while j < html.endIndex, html[j] != quote { j = html.index(after: j) }
                    value = String(html[valueStart..<j])
                    if j < html.endIndex, html[j] == quote { j = html.index(after: j) }
                } else {
                    let valueStart = j
                    while j < html.endIndex, !isSpace(html[j]), html[j] != ">" { j = html.index(after: j) }
                    value = String(html[valueStart..<j])
                }
            }
            if attrs[attrName] == nil { attrs[attrName] = HTMLEntities.decode(value) }
        }
        guard j > start else { return nil }
        return Tag(name: name, closing: closing, selfClosing: selfClosing, passthrough: false, attrs: attrs, raw: html[start..<j], end: j)
    }

    private static func pass(_ raw: Substring, end: String.Index) -> Tag {
        Tag(name: "", closing: false, selfClosing: false, passthrough: true, attrs: [:], raw: raw, end: end)
    }

    private static func isSpace(_ c: Character) -> Bool {
        c == " " || c == "\n" || c == "\r" || c == "\t" || c == "\u{000C}"
    }

    private static func isTagNameChar(_ c: Character) -> Bool {
        guard let v = c.asciiValue else { return false }
        return (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || (v >= 48 && v <= 57)
    }

    private static func isAttrNameChar(_ c: Character) -> Bool {
        isTagNameChar(c) || c == "-" || c == ":" || c == "_"
    }
}

extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
