import Foundation

/// Named and numeric character references (`&shy;`, `&nbsp;`, `&#169;`, `&#x41;`).
public enum HTMLEntities {
    public static func decode(_ value: String) -> String {
        guard value.contains("&"), let regex = try? NSRegularExpression(pattern: "&(#x?[0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);") else { return value }
        let ns = value as NSString
        var out = ""
        var last = 0
        for match in regex.matches(in: value, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            let entity = ns.substring(with: match.range)
            let body = ns.substring(with: match.range(at: 1))
            out += replacement(for: body) ?? entity
            last = match.range.location + match.range.length
        }
        out += ns.substring(from: last)
        return out
    }

    private static func replacement(for body: String) -> String? {
        switch body.lowercased() {
        case "amp": "&"
        case "lt": "<"
        case "gt": ">"
        case "quot": "\""
        case "apos": "'"
        case "nbsp": " "
        case "shy": "\u{00AD}"
        case "zwnj": "\u{200C}"
        case "zwj": "\u{200D}"
        case "mdash": "\u{2014}"
        case "ndash": "\u{2013}"
        case "hellip": "\u{2026}"
        case "rsquo": "\u{2019}"
        case "lsquo": "\u{2018}"
        case "rdquo": "\u{201D}"
        case "ldquo": "\u{201C}"
        case "bull": "\u{2022}"
        case "copy": "\u{00A9}"
        default: numeric(body)
        }
    }

    private static func numeric(_ body: String) -> String? {
        guard body.hasPrefix("#") else { return nil }
        let hex = body.lowercased().hasPrefix("#x")
        guard let code = UInt32(body.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10), code > 0, code <= 0x10FFFF,
              !(0xD800...0xDFFF).contains(code), let scalar = Unicode.Scalar(code) else { return nil }
        return String(Character(scalar))
    }
}

/// Whether a decrypted body is HTML, and the plain text used for snippets, quotes, and SI.
public enum HTMLBody {
    public static let maxChars = 200_000

    /// A short promotional message in the shape of the Dec 2026 report: a doctype, `&shy;` preheader
    /// padding, and the real sentence buried after it.
    public static let gearPromoFixture = """
    <!DOCTYPE html>
    <html>
    <head>
    <meta charset="utf-8">
    <title>Now live</title>
    <style>.preheader{display:none}</style>
    </head>
    <body>
    <div class="preheader">&shy;&shy;&shy;&shy;&shy;&shy;&shy;&shy;&shy;&shy;&shy;&shy;&shy;&shy;&shy;&shy;</div>
    <h1>Now live: The Holy Family Combat Rosary</h1>
    <p>The Holy Family Combat Rosary is available from Roman Catholic Gear.</p>
    <p>Fish &amp; chips&nbsp;&#169; &#x41;</p>
    <a href="https://romancatholicgear.com/rosary">Shop the rosary</a>
    <img src="https://romancatholicgear.com/pixel.gif" alt="tracking pixel">
    <script>alert(1)</script>
    </body>
    </html>
    """

    public static func isHTMLContentType(_ contentType: String?) -> Bool {
        guard let contentType else { return false }
        let type = contentType.split(separator: ";", maxSplits: 1).first
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } ?? ""
        return type == "text/html" || type == "application/xhtml+xml"
    }

    /// A text body that is really an HTML document, ignoring a leading byte-order mark and whitespace.
    public static func looksLikeHTMLDocument(_ text: String?) -> Bool {
        var raw = text ?? ""
        if raw.hasPrefix("\u{FEFF}") { raw.removeFirst() }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = trimmed.prefix(32).lowercased()
        return head.hasPrefix("<!doctype") || head.hasPrefix("<html")
    }

    /// True when `text` should be treated as HTML rather than a multipart text/plain part.
    public static func isMarkup(contentType: String?, text: String?) -> Bool {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return false }
        if looksLikeHTMLDocument(trimmed) { return true }
        return isHTMLContentType(contentType) && trimmed.contains("<")
    }

    /// HTML to draw. The HTML part wins. A text/plain part is used only when this returns nil.
    /// Nil means the message stays plain text (no HTML, or the HTML is over `maxChars`).
    public static func renderSource(contentType: String? = nil, text: String?, html: String?) -> String? {
        if let html {
            let trimmed = html.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, trimmed.count <= maxChars { return html }
        }
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isMarkup(contentType: contentType, text: trimmed), trimmed.count <= maxChars else { return nil }
        return text
    }

    /// Plain text for a preview, a quote, or the SI input.
    /// A real text/plain part is kept. A text body that is HTML is stripped and decoded.
    public static func plainText(contentType: String? = nil, text: String?, html: String?) -> String {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let markup = isMarkup(contentType: contentType, text: trimmed)
        if renderSource(contentType: contentType, text: text, html: html) == nil {
            if !trimmed.isEmpty, !markup { return trimmed }
            if markup { return MailText.plainText(fromHTML: trimmed) }
            if let html, !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return MailText.plainText(fromHTML: html)
            }
            return trimmed
        }
        if !trimmed.isEmpty, !markup { return trimmed }
        let source = renderSource(contentType: contentType, text: text, html: html) ?? trimmed
        return MailText.plainText(fromHTML: source)
    }
}

/// The document handed to the sandboxed web view. Scripts, frames, and remote styles are removed.
/// Images stay: remote https pictures and `cid:` parts rewritten to data URLs.
public enum HTMLDocument {
    /// Includes a fingerprint of the rule JSON so a lookup cannot reuse an older compiled list.
    public static var ruleListIdentifier: String {
        var hash: UInt64 = 5381
        for byte in contentRuleList.utf8 {
            hash = hash &* 33 &+ UInt64(byte)
        }
        return "lojo.mail.html.block-remote.\(String(hash, radix: 16))"
    }

    /// Blocks remote scripts, style sheets, fonts, and media. Images are not in this list, so a
    /// newsletter photo can load. The CSP still refuses scripts and connections.
    public static let contentRuleList = """
    [{"trigger":{"url-filter":".*","resource-type":["style-sheet","font","media","script","svg-document","popup","raw"]},"action":{"type":"block"}}]
    """

    /// Allows pinch zoom. A wide message is refit to its content width after layout.
    public static let viewport = "width=device-width, initial-scale=1, minimum-scale=0.25, maximum-scale=5, user-scalable=yes"

    public static func sanitized(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "\0", with: "")
        for tag in ["script", "iframe", "object", "embed", "applet", "form", "noscript"] {
            text = replace(text, "<\(tag)\\b[\\s\\S]*?</\(tag)\\s*>", "")
            text = replace(text, "<\(tag)\\b[^>]*>", "")
        }
        text = replace(text, "<base\\b[^>]*>", "")
        text = replace(text, "<link\\b[^>]*>", "")
        text = replace(text, "<meta\\b[^>]*http-equiv\\s*=\\s*['\"]?refresh['\"]?[^>]*>", "")
        text = replace(text, "\\s+formaction\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+)", "")
        text = replace(text, "\\s+on[a-zA-Z]+\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+)", "")
        text = replace(text, "(href|src)\\s*=\\s*(['\"])\\s*javascript:[^'\"]*\\2", "$1=$2#$2")
        text = replace(text, "(href|src)\\s*=\\s*javascript:[^\\s>]+", "$1=\"#\"")
        return text
    }

    /// Full document with a CSP. Author styles loaded after this block still win.
    /// `appearance` fills in a background and text color only when the message did not set them.
    /// Inline `cid:` images are rewritten to data URLs before the web view loads the document.
    public static func document(
        wrapping html: String,
        appearance: MailPalette.Scheme = .light,
        inlineImages: [HTMLInlineImage] = []
    ) -> String {
        let safe = shortenLongURLText(shortenLongURLAnchors(embedInlineImages(sanitized(html), inlineImages)))
        let policy = colorPolicy(for: safe, appearance: appearance)
        let head = """
        <meta charset="utf-8">\
        <meta name="viewport" content="\(viewport)">\
        <meta http-equiv="Content-Security-Policy" content="\(csp)">\
        <style>\(colorCSS(policy))</style>
        """
        let wrapped: String
        if let range = safe.range(of: "<head[^>]*>", options: [.regularExpression, .caseInsensitive]) {
            var copy = safe
            copy.insert(contentsOf: head, at: range.upperBound)
            wrapped = copy
        } else if let range = safe.range(of: "<html[^>]*>", options: [.regularExpression, .caseInsensitive]) {
            var copy = safe
            copy.insert(contentsOf: "<head>\(head)</head>", at: range.upperBound)
            wrapped = copy
        } else {
            wrapped = "<!DOCTYPE html><html><head>\(head)</head><body>\(safe)</body></html>"
        }
        return appendLayoutStyle(wrapped)
    }

    /// An anchor whose visible text is a long URL is shown as its host plus an ellipsis.
    /// The href is left as written so the tap still carries the checked address.
    static func shortenLongURLAnchors(_ html: String) -> String {
        var result = ""
        var index = html.startIndex
        while let open = html.range(of: "<a", options: [.caseInsensitive], range: index..<html.endIndex) {
            let next = open.upperBound
            let boundary = next < html.endIndex ? html[next] : ">"
            guard boundary.isWhitespace || boundary == ">" || boundary == "/" else {
                result += html[index..<open.upperBound]
                index = open.upperBound
                continue
            }
            result += html[index..<open.lowerBound]
            guard let tagEnd = html[open.lowerBound...].firstIndex(of: ">") else {
                result += html[open.lowerBound...]
                return result
            }
            let openTag = String(html[open.lowerBound...tagEnd])
            let innerStart = html.index(after: tagEnd)
            guard let close = html.range(of: "</a>", options: [.caseInsensitive], range: innerStart..<html.endIndex) else {
                result += html[open.lowerBound...]
                return result
            }
            let inner = String(html[innerStart..<close.lowerBound])
            result += openTag
            result += shortenedAnchorInner(openTag: openTag, inner: inner) ?? inner
            result += html[close]
            index = close.upperBound
        }
        result += html[index...]
        return result
    }

    /// A bare `https://` run outside a tag, the shape of a text/plain alternative pasted into HTML.
    static func shortenLongURLText(_ html: String) -> String {
        var result = ""
        var index = html.startIndex
        var inTag = false
        while index < html.endIndex {
            let char = html[index]
            if char == "<" { inTag = true }
            if inTag {
                result.append(char)
                if char == ">" { inTag = false }
                index = html.index(after: index)
                continue
            }
            if char == "h" || char == "H" {
                let rest = html[index...]
                let head = rest.prefix(8).lowercased()
                if head.hasPrefix("https://") || head.hasPrefix("http://") {
                    let end = rest.firstIndex(where: { $0.isWhitespace || $0 == "<" || $0 == ")" || $0 == "\"" || $0 == "'" }) ?? html.endIndex
                    let raw = String(html[index..<end])
                    let decoded = HTMLEntities.decode(raw)
                    if MessageLinks.prefersShortDisplay(decoded), let prepared = MessageLinks.prepareLink(decoded) {
                        result += escapeText(MessageLinks.shortenedDisplay(domain: prepared.domain))
                        index = end
                        continue
                    }
                }
            }
            result.append(char)
            index = html.index(after: index)
        }
        return result
    }

    private static func shortenedAnchorInner(openTag: String, inner: String) -> String? {
        let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains("<"), !trimmed.contains(">") else { return nil }
        let decoded = HTMLEntities.decode(trimmed)
        guard MessageLinks.prefersShortDisplay(decoded) else { return nil }
        guard let href = hrefAttribute(in: openTag) else { return nil }
        guard let prepared = MessageLinks.prepareLink(HTMLEntities.decode(href)) else { return nil }
        let short = MessageLinks.shortenedDisplay(domain: prepared.domain)
        let leading = inner.prefix { $0.isWhitespace }
        let trailing = inner.reversed().prefix { $0.isWhitespace }
        return String(leading) + escapeText(short) + String(trailing.reversed())
    }

    private static func hrefAttribute(in openTag: String) -> String? {
        guard let key = openTag.range(of: "href", options: [.caseInsensitive]) else { return nil }
        let scalars = Array(openTag)
        var cursor = openTag.distance(from: openTag.startIndex, to: key.upperBound)
        while cursor < scalars.count, scalars[cursor].isWhitespace { cursor += 1 }
        guard cursor < scalars.count, scalars[cursor] == "=" else { return nil }
        cursor += 1
        while cursor < scalars.count, scalars[cursor].isWhitespace { cursor += 1 }
        guard cursor < scalars.count else { return nil }
        let quote = scalars[cursor]
        if quote == "\"" || quote == "'" {
            cursor += 1
            let valueStart = cursor
            while cursor < scalars.count, scalars[cursor] != quote { cursor += 1 }
            guard cursor < scalars.count else { return nil }
            return String(scalars[valueStart..<cursor])
        }
        let valueStart = cursor
        while cursor < scalars.count, !scalars[cursor].isWhitespace, scalars[cursor] != ">" { cursor += 1 }
        return String(scalars[valueStart..<cursor])
    }

    private static func escapeText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func appendLayoutStyle(_ html: String) -> String {
        let style = "<style id=\"lojo-layout\">\(layoutCSS)</style>"
        if let range = html.range(of: "</body>", options: [.caseInsensitive]) {
            var copy = html
            copy.insert(contentsOf: style, at: range.lowerBound)
            return copy
        }
        return html + style
    }

    /// Last in the document. Layout only: it does not repaint the author's colors.
    /// `width: auto` beats a fixed HTML width, then `max-width` keeps the sheet on the phone.
    /// Images keep their aspect ratio. Anything that still sticks out can be panned.
    private static var layoutCSS: String {
        """
        html, body { max-width: 100% !important; overflow-x: auto !important; }
        body { overflow-wrap: anywhere; word-wrap: break-word; }
        img, picture, video { width: auto !important; max-width: 100% !important; height: auto !important; }
        table { width: auto !important; max-width: 100% !important; }
        td, th { max-width: 100% !important; overflow-wrap: anywhere; word-wrap: break-word; }
        """
    }

    /// Viewport that fits `content` CSS pixels into the phone, or the normal device width when it already fits.
    /// `maximum-scale=5` keeps pinch zoom available.
    public static func viewport(fittingContentWidth content: Double, viewWidth: Double) -> String {
        guard content > viewWidth + 1, viewWidth > 1 else { return viewport }
        let width = Int(content.rounded(.up))
        return "width=\(width), initial-scale=1, minimum-scale=0.2, maximum-scale=5, user-scalable=yes"
    }

    private static var csp: String {
        "default-src 'none'; style-src 'unsafe-inline'; img-src https: data: blob:; media-src 'none'; font-src 'none'; connect-src 'none'; script-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'; worker-src 'none'"
    }

    private static func colorCSS(_ policy: HTMLColorPolicy) -> String {
        var body = [
            "margin: 0",
            "padding: 0",
            "font: -apple-system-body",
            "line-height: 1.45",
            "overflow-wrap: anywhere",
            "word-wrap: break-word",
        ]
        if let background = policy.background { body.append("background: \(background)") }
        if let text = policy.text { body.append("color: \(text)") }
        var css = ":root { color-scheme: \(policy.colorScheme); }\nhtml, body { \(body.joined(separator: "; ")); }\n"
        if let link = policy.link {
            css += "a { color: \(link); }\n"
        }
        return css
    }

    private static func replace(_ text: String, _ pattern: String, _ template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}

/// What the sandboxed web view should do with one navigation. A subframe, a form submit, and a
/// refresh that has not been stripped never open a URL and never ask. Only a real link activation
/// may open immediately for a trusted sender. VoiceOver and UI tests arrive as `.other` and ask.
public enum HTMLNavigation: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case linkActivated
        case other
        case formSubmitted
        case formResubmitted
        case reload
        case backForward
    }

    /// `blank` is a nil target frame, which is how `target=_blank` is delivered.
    public enum Frame: Equatable, Sendable {
        case main
        case blank
        case sub
    }

    public enum Decision: Equatable, Sendable {
        case loadDocument
        case reader(URL, allowDirectOpen: Bool)
        case ignore
    }

    public static func decide(url: URL?, kind: Kind, frame: Frame, documentLoaded: Bool) -> Decision {
        switch kind {
        case .formSubmitted, .formResubmitted:
            return .ignore
        case .linkActivated, .other, .reload, .backForward:
            break
        }
        switch frame {
        case .sub:
            return .ignore
        case .main, .blank:
            break
        }
        if outbound(url), let url {
            switch kind {
            case .linkActivated:
                return .reader(url, allowDirectOpen: true)
            case .other where documentLoaded:
                return .reader(url, allowDirectOpen: false)
            case .other, .reload, .backForward, .formSubmitted, .formResubmitted:
                return .ignore
            }
        }
        if !documentLoaded, initialDocument(url) {
            return .loadDocument
        }
        return .ignore
    }

    private static func outbound(_ url: URL?) -> Bool {
        switch url?.scheme?.lowercased() {
        case "http", "https", "mailto":
            return true
        default:
            return false
        }
    }

    /// The local message document. Remote http(s) and javascript are not it.
    private static func initialDocument(_ url: URL?) -> Bool {
        guard let scheme = url?.scheme?.lowercased(), !scheme.isEmpty else { return true }
        switch scheme {
        case "http", "https", "javascript":
            return false
        default:
            return true
        }
    }
}
