import Foundation

/// An inline image part addressed by `cid:` in the HTML. The bytes are already base64.
public struct HTMLInlineImage: Equatable, Sendable {
    public var contentId: String
    public var contentType: String
    public var base64: String

    public init(contentId: String, contentType: String, base64: String) {
        self.contentId = contentId
        self.contentType = contentType
        self.base64 = base64
    }
}

/// How the wrapper paints the page when the message does not name a color.
public enum HTMLColorKind: Equatable, Sendable {
    /// The message names its own colors. The wrapper does not invert them.
    case author
    /// A background was added so the message's text stays readable.
    case backgroundFilled
    /// A text color was added so it stays readable on the message's background.
    case textFilled
    /// The message names no colors. Use the app appearance.
    case appearance
}

/// Colors inserted ahead of the author's styles. Nil means the author already set that side.
public struct HTMLColorPolicy: Equatable, Sendable {
    public var kind: HTMLColorKind
    /// `light` or `dark`. Never `light dark`, which lets WebKit invert only some of the message.
    public var colorScheme: String
    public var background: String?
    public var text: String?
    public var link: String?

    public var prefersDarkInterface: Bool { colorScheme == "dark" }
}

extension HTMLDocument {
    /// Read-only measurements. Used while the reader is pinched in, so the fit pass does not reset the zoom.
    public static let metricsScript = """
    (function() {
      var vv = window.visualViewport;
      var doc = document.documentElement;
      var body = document.body;
      return JSON.stringify({
        height: Math.ceil(Math.max(body ? body.scrollHeight : 0, doc.scrollHeight || 0)),
        scale: vv ? vv.scale : 1,
        offsetLeft: vv ? vv.offsetLeft : (window.scrollX || 0),
        viewWidth: (vv ? vv.width : window.innerWidth) || 0
      });
    })()
    """

    /// Runs inside the web view after load. JavaScript in the message stays off; the app calls this.
    /// Fits a wide message to the phone, then reports image boxes and whether text contrasts.
    public static let fitScript = """
    (function() {
      var meta = document.querySelector('meta[name="viewport"]');
      var doc = document.documentElement;
      var body = document.body;
      function contentWidth() {
        return Math.max(doc.scrollWidth || 0, body ? body.scrollWidth : 0, doc.offsetWidth || 0, body ? body.offsetWidth : 0);
      }
      var view = window.innerWidth || doc.clientWidth || 1;
      var width = contentWidth();
      var fitted = 0;
      if (body && !doc.dataset.lojoFit && width > view + 2) {
        var scale = Math.max(0.2, Math.min(1, view / width));
        doc.dataset.lojoFit = '1';
        doc.dataset.lojoScale = String(scale);
        body.style.transformOrigin = '0 0';
        body.style.transform = 'scale(' + scale + ')';
        body.style.width = Math.ceil(width) + 'px';
        if (meta) {
          meta.setAttribute('content', 'width=device-width, initial-scale=1, minimum-scale=0.2, maximum-scale=5, user-scalable=yes');
        }
        fitted = 1;
      }
      function rgb(value) {
        var match = String(value).match(/rgba?\\((\\d+),\\s*(\\d+),\\s*(\\d+)(?:,\\s*([0-9.]+))?/);
        if (!match) return null;
        return [+match[1], +match[2], +match[3], match[4] === undefined ? 1 : +match[4]];
      }
      function lin(channel) {
        var c = channel / 255;
        return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
      }
      function lum(parts) {
        return 0.2126 * lin(parts[0]) + 0.7152 * lin(parts[1]) + 0.0722 * lin(parts[2]);
      }
      function ratio(fg, bg) {
        var a = lum(fg), b = lum(bg);
        var hi = Math.max(a, b), lo = Math.min(a, b);
        return (hi + 0.05) / (lo + 0.05);
      }
      function paint(node) {
        var current = node;
        while (current && current.nodeType === 1) {
          var parts = rgb(getComputedStyle(current).backgroundColor);
          if (parts && parts[3] > 0.95) return parts;
          current = current.parentElement;
        }
        return [255, 255, 255, 1];
      }
      var worst = 21;
      var failed = '';
      var nodes = document.querySelectorAll('body *');
      for (var i = 0; i < nodes.length; i++) {
        var el = nodes[i];
        var style = getComputedStyle(el);
        if (style.display === 'none' || style.visibility === 'hidden') continue;
        var size = parseFloat(style.fontSize) || 0;
        if (size < 10) continue;
        var text = '';
        for (var c = 0; c < el.childNodes.length; c++) {
          if (el.childNodes[c].nodeType === 3) text += el.childNodes[c].textContent || '';
        }
        text = text.replace(/\\s+/g, ' ').trim();
        if (text.length < 2) continue;
        var fg = rgb(style.color);
        if (!fg) continue;
        var bg = paint(el);
        var score = ratio(fg, bg);
        var minimum = size >= 24 ? 3 : 4.5;
        if (score < worst) worst = score;
        if (score + 0.05 < minimum && !failed) failed = text.slice(0, 24) + ':' + score.toFixed(2);
      }
      var images = [];
      var list = document.images || [];
      for (var n = 0; n < list.length; n++) {
        var img = list[n];
        var box = img.getBoundingClientRect();
        images.push({
          id: img.id || img.alt || String(n),
          w: Math.round(box.width || img.clientWidth || 0),
          h: Math.round(box.height || img.clientHeight || 0),
          nw: img.naturalWidth || 0,
          nh: img.naturalHeight || 0
        });
      }
      var edge = document.getElementById('edge-right');
      var edges = 'na';
      var viewport = window.visualViewport;
      var visibleWidth = (viewport && viewport.width) || window.innerWidth || view;
      if (edge) {
        var rect = edge.getBoundingClientRect();
        edges = (rect.width > 0 && rect.left >= -4 && rect.right <= (visibleWidth + 4)) ? 'in' : 'out';
      }
      var boxHeight = body ? body.getBoundingClientRect().height : 0;
      var unscaled = Math.max(body ? body.scrollHeight : 0, doc.scrollHeight || 0);
      var reportedHeight = doc.dataset.lojoFit === '1' && boxHeight > 1 ? boxHeight : Math.max(boxHeight, unscaled);
      return JSON.stringify({
        height: Math.ceil(reportedHeight),
        contentWidth: contentWidth(),
        viewWidth: window.innerWidth || doc.clientWidth || 0,
        scale: viewport ? viewport.scale : 1,
        offsetLeft: viewport ? viewport.offsetLeft : (window.scrollX || 0),
        fitted: fitted,
        contrast: failed ? 'fail:' + failed : 'pass',
        images: images,
        edges: edges
      });
    })()
    """

    public static func colorPolicy(for html: String, appearance: MailPalette.Scheme) -> HTMLColorPolicy {
        let declared = HTMLColors.scan(html)
        if !declared.anyBackground && !declared.anyText {
            return appearancePolicy(appearance)
        }
        if declared.anyText && !declared.anyBackground {
            let sample = declared.pageText ?? declared.firstText ?? PaletteColor(hex: 0x222222)
            let background = HTMLColors.contrastingBackground(for: sample, appearance: appearance)
            return HTMLColorPolicy(
                kind: .backgroundFilled,
                colorScheme: HTMLColors.scheme(for: background),
                background: background.hex,
                text: nil,
                link: nil
            )
        }
        if declared.anyBackground && !declared.anyText {
            let canvas = declared.pageBackground ?? PaletteColor.white
            let text = HTMLColors.contrastingText(for: canvas, appearance: appearance)
            return HTMLColorPolicy(
                kind: .textFilled,
                colorScheme: HTMLColors.scheme(for: canvas),
                background: declared.pageBackground == nil ? PaletteColor.white.hex : nil,
                text: text.hex,
                link: nil
            )
        }
        var background: String?
        var text: String?
        var scheme = "light"
        if let pageBackground = declared.pageBackground, declared.pageText == nil {
            text = HTMLColors.contrastingText(for: pageBackground, appearance: appearance).hex
            scheme = HTMLColors.scheme(for: pageBackground)
        } else if let pageText = declared.pageText, declared.pageBackground == nil {
            let fill = HTMLColors.contrastingBackground(for: pageText, appearance: appearance)
            background = fill.hex
            scheme = HTMLColors.scheme(for: fill)
        } else if declared.pageBackground == nil && declared.pageText == nil {
            background = PaletteColor.white.hex
            text = "#1C1C1E"
            scheme = "light"
        } else if let pageBackground = declared.pageBackground {
            scheme = HTMLColors.scheme(for: pageBackground)
        }
        return HTMLColorPolicy(kind: .author, colorScheme: scheme, background: background, text: text, link: nil)
    }

    /// A stable one-line description of how a message will be wrapped. Snapshot tests pin this.
    public static func renderingSnapshot(wrapping html: String, appearance: MailPalette.Scheme) -> String {
        let policy = colorPolicy(for: html, appearance: appearance)
        let document = document(wrapping: html, appearance: appearance)
        let kind: String
        switch policy.kind {
        case .author: kind = "author"
        case .backgroundFilled: kind = "backgroundFilled"
        case .textFilled: kind = "textFilled"
        case .appearance: kind = "appearance"
        }
        let showsImages = document.contains("display: none") ? "hidden" : "shown"
        let clips = document.contains("overflow-x: hidden") ? "clip" : "open"
        let zooms = document.contains("maximum-scale=5") ? "zoom" : "locked"
        let remote = document.contains("img-src https:") ? "remote" : "blocked"
        let inverts = document.contains("color-scheme: light dark") || document.contains("prefers-color-scheme") ? "invert" : "steady"
        return [
            "kind=\(kind)",
            "scheme=\(policy.colorScheme)",
            "background=\(policy.background ?? "-")",
            "text=\(policy.text ?? "-")",
            "images=\(showsImages)",
            "overflow=\(clips)",
            "scale=\(zooms)",
            "img=\(remote)",
            "colors=\(inverts)",
        ].joined(separator: " ")
    }

    static func embedInlineImages(_ html: String, _ images: [HTMLInlineImage]) -> String {
        var result = html
        for image in images {
            let type = image.contentType.split(separator: ";", maxSplits: 1).first
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } ?? ""
            guard ["image/png", "image/jpeg", "image/jpg", "image/gif", "image/webp"].contains(type) else { continue }
            let id = image.contentId.trimmingCharacters(in: CharacterSet(charactersIn: "<> \n\r\t"))
            guard !id.isEmpty else { continue }
            let clean = image.base64.filter { !$0.isWhitespace }
            guard !clean.isEmpty, clean.allSatisfy(isBase64) else { continue }
            result = replacingCID(result, id: id, with: "data:\(type);base64,\(clean)")
        }
        return result
    }

    private static func appearancePolicy(_ appearance: MailPalette.Scheme) -> HTMLColorPolicy {
        HTMLColorPolicy(
            kind: .appearance,
            colorScheme: appearance == .dark ? "dark" : "light",
            background: MailPalette.card(appearance).hex,
            text: MailPalette.bodyText(appearance).hex,
            link: MailPalette.accent(appearance).hex
        )
    }

    private static func isBase64(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "+" || character == "/" || character == "="
    }

    private static func replacingCID(_ html: String, id: String, with dataURL: String) -> String {
        var result = ""
        var index = html.startIndex
        let needle = "cid:"
        while let range = html.range(of: needle, options: [.caseInsensitive], range: index..<html.endIndex) {
            result += html[index..<range.lowerBound]
            let valueStart = range.upperBound
            guard html[valueStart...].lowercased().hasPrefix(id.lowercased()) else {
                result += html[range]
                index = range.upperBound
                continue
            }
            let valueEnd = html.index(valueStart, offsetBy: id.count)
            let boundary = valueEnd < html.endIndex ? html[valueEnd] : "\""
            let closes = boundary == "\"" || boundary == "'" || boundary == ")" || boundary == ">" || boundary.isWhitespace || boundary == "#"
            guard closes else {
                result += html[range]
                index = range.upperBound
                continue
            }
            result += dataURL
            index = valueEnd
        }
        result += html[index...]
        return result
    }
}

enum HTMLColors {
    struct Declared: Equatable {
        var pageBackground: PaletteColor?
        var pageText: PaletteColor?
        var firstBackground: PaletteColor?
        var firstText: PaletteColor?
        var anyBackground = false
        var anyText = false
    }

    static func scan(_ html: String) -> Declared {
        var declared = Declared()
        let page = pageTagColors(html)
        declared.pageBackground = page.background
        declared.pageText = page.text
        if page.background != nil { declared.anyBackground = true; declared.firstBackground = page.background }
        if page.text != nil { declared.anyText = true; declared.firstText = page.text }

        let masked = html
            .replacingOccurrences(of: "background-color", with: "background-fill", options: .caseInsensitive)
            .replacingOccurrences(of: "border-color", with: "border-fill", options: .caseInsensitive)
            .replacingOccurrences(of: "outline-color", with: "outline-fill", options: .caseInsensitive)
            .replacingOccurrences(of: "text-decoration-color", with: "decoration-fill", options: .caseInsensitive)
            .replacingOccurrences(of: "-webkit-text-fill-color", with: "webkit-fill", options: .caseInsensitive)

        for token in values(in: html, property: "bgcolor") {
            note(token, background: true, into: &declared)
        }
        for token in cssValues(in: html, property: "background-color") + cssValues(in: html, property: "background-fill") {
            note(token, background: true, into: &declared)
        }
        for token in cssValues(in: html, property: "background") {
            note(token, background: true, into: &declared)
        }
        for token in cssValues(in: masked, property: "color") {
            note(token, background: false, into: &declared)
        }
        for token in values(in: html, property: "text") {
            note(token, background: false, into: &declared)
        }
        return declared
    }

    static func contrastingText(for background: PaletteColor, appearance: MailPalette.Scheme) -> PaletteColor {
        let preferred = MailPalette.bodyText(appearance)
        if MailPalette.contrast(preferred, background) >= MailPalette.bodyMinimum { return preferred }
        let ink = PaletteColor(hex: 0x1C1C1E)
        let paper = PaletteColor.white
        return MailPalette.contrast(paper, background) >= MailPalette.contrast(ink, background) ? paper : ink
    }

    static func contrastingBackground(for text: PaletteColor, appearance: MailPalette.Scheme) -> PaletteColor {
        let preferred = MailPalette.card(appearance)
        if MailPalette.contrast(text, preferred) >= MailPalette.bodyMinimum { return preferred }
        let paper = PaletteColor.white
        let night = MailPalette.card(.dark)
        return MailPalette.contrast(text, paper) >= MailPalette.contrast(text, night) ? paper : night
    }

    static func scheme(for color: PaletteColor) -> String {
        MailPalette.contrast(color, .white) > MailPalette.contrast(color, .black) ? "dark" : "light"
    }

    private static func note(_ token: String, background: Bool, into declared: inout Declared) {
        switch parse(token) {
        case .color(let color):
            if background {
                declared.anyBackground = true
                if declared.firstBackground == nil { declared.firstBackground = color }
            } else {
                declared.anyText = true
                if declared.firstText == nil { declared.firstText = color }
            }
        case .unrecognized:
            if background { declared.anyBackground = true } else { declared.anyText = true }
        case .transparent:
            break
        }
    }

    private enum Parsed {
        case color(PaletteColor)
        case transparent
        case unrecognized
    }

    private static func pageTagColors(_ html: String) -> (background: PaletteColor?, text: PaletteColor?) {
        var background: PaletteColor?
        var text: PaletteColor?
        for tag in ["html", "body"] {
            guard let open = openingTag(html, tag) else { continue }
            if background == nil, let value = attribute("bgcolor", in: open), case .color(let color) = parse(value) {
                background = color
            }
            if text == nil, let value = attribute("text", in: open), case .color(let color) = parse(value) {
                text = color
            }
            if let style = attribute("style", in: open) {
                if background == nil, let value = cssValues(in: style, property: "background-color").first ?? cssValues(in: style, property: "background").first,
                   case .color(let color) = parse(value) {
                    background = color
                }
                let masked = style.replacingOccurrences(of: "background-color", with: "background-fill", options: .caseInsensitive)
                if text == nil, let value = cssValues(in: masked, property: "color").first, case .color(let color) = parse(value) {
                    text = color
                }
            }
        }
        for block in styleBlocks(html) {
            let rules = block.replacingOccurrences(of: "\n", with: " ")
            for part in rules.components(separatedBy: "}") {
                let pieces = part.components(separatedBy: "{")
                guard pieces.count == 2 else { continue }
                let selector = pieces[0].lowercased()
                guard selectorMentionsPage(selector) else { continue }
                let body = pieces[1]
                if background == nil, let value = cssValues(in: body, property: "background-color").first ?? cssValues(in: body, property: "background").first,
                   case .color(let color) = parse(value) {
                    background = color
                }
                let masked = body.replacingOccurrences(of: "background-color", with: "background-fill", options: .caseInsensitive)
                if text == nil, let value = cssValues(in: masked, property: "color").first, case .color(let color) = parse(value) {
                    text = color
                }
            }
        }
        return (background, text)
    }

    private static func selectorMentionsPage(_ selector: String) -> Bool {
        for word in ["body", "html"] {
            var rest = selector[...]
            while let range = rest.range(of: word) {
                let before = range.lowerBound == rest.startIndex ? " " : rest[rest.index(before: range.lowerBound)]
                let afterIndex = range.upperBound
                let after = afterIndex == rest.endIndex ? " " : rest[afterIndex]
                let boundaryBefore = !before.isLetter && before != "-" && before != "_"
                let boundaryAfter = !after.isLetter && after != "-" && after != "_"
                if boundaryBefore && boundaryAfter { return true }
                rest = rest[range.upperBound...]
            }
        }
        return false
    }

    private static func styleBlocks(_ html: String) -> [String] {
        var blocks: [String] = []
        var rest = html[...]
        while let open = rest.range(of: "<style", options: [.caseInsensitive]) {
            guard let start = rest[open.upperBound...].firstIndex(of: ">") else { break }
            let bodyStart = rest.index(after: start)
            guard let close = rest[bodyStart...].range(of: "</style", options: [.caseInsensitive]) else { break }
            blocks.append(String(rest[bodyStart..<close.lowerBound]))
            rest = rest[close.upperBound...]
        }
        return blocks
    }

    private static func openingTag(_ html: String, _ name: String) -> String? {
        guard let open = html.range(of: "<\(name)", options: [.caseInsensitive]) else { return nil }
        let next = open.upperBound
        guard next == html.endIndex || html[next].isWhitespace || html[next] == ">" || html[next] == "/" else { return nil }
        guard let end = html[open.lowerBound...].firstIndex(of: ">") else { return nil }
        return String(html[open.lowerBound...end])
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        guard let key = tag.range(of: name, options: [.caseInsensitive]) else { return nil }
        var cursor = tag.distance(from: tag.startIndex, to: key.upperBound)
        let scalars = Array(tag)
        while cursor < scalars.count, scalars[cursor].isWhitespace { cursor += 1 }
        guard cursor < scalars.count, scalars[cursor] == "=" else { return nil }
        cursor += 1
        while cursor < scalars.count, scalars[cursor].isWhitespace { cursor += 1 }
        guard cursor < scalars.count else { return nil }
        let quote = scalars[cursor]
        if quote == "\"" || quote == "'" {
            cursor += 1
            let start = cursor
            while cursor < scalars.count, scalars[cursor] != quote { cursor += 1 }
            guard cursor <= scalars.count else { return nil }
            return String(scalars[start..<cursor])
        }
        let start = cursor
        while cursor < scalars.count, !scalars[cursor].isWhitespace, scalars[cursor] != ">" { cursor += 1 }
        return String(scalars[start..<cursor])
    }

    private static func values(in html: String, property: String) -> [String] {
        var found: [String] = []
        var rest = html[...]
        while let range = rest.range(of: property, options: [.caseInsensitive]) {
            let next = range.upperBound < rest.endIndex ? rest[range.upperBound] : " "
            guard next == "=" || next.isWhitespace else {
                rest = rest[range.upperBound...]
                continue
            }
            if let value = attribute(property, in: "<x \(rest[range.lowerBound..<rest.endIndex].prefix(while: { $0 != ">" }))>") {
                found.append(value)
            }
            rest = rest[range.upperBound...]
        }
        return found
    }

    private static func cssValues(in css: String, property: String) -> [String] {
        var found: [String] = []
        var rest = css[...]
        while let range = rest.range(of: property, options: [.caseInsensitive]) {
            let before = range.lowerBound == rest.startIndex ? " " : rest[rest.index(before: range.lowerBound)]
            guard !before.isLetter, before != "-", before != "_" else {
                rest = rest[range.upperBound...]
                continue
            }
            var cursor = range.upperBound
            while cursor < rest.endIndex, rest[cursor].isWhitespace { cursor = rest.index(after: cursor) }
            guard cursor < rest.endIndex, rest[cursor] == ":" else {
                rest = rest[range.upperBound...]
                continue
            }
            cursor = rest.index(after: cursor)
            while cursor < rest.endIndex, rest[cursor].isWhitespace { cursor = rest.index(after: cursor) }
            let start = cursor
            while cursor < rest.endIndex, rest[cursor] != ";", rest[cursor] != "}" { cursor = rest.index(after: cursor) }
            let token = rest[start..<cursor].trimmingCharacters(in: .whitespacesAndNewlines)
            if !token.isEmpty { found.append(String(token.split(whereSeparator: { $0.isWhitespace }).first ?? token[...])) }
            rest = rest[cursor...]
        }
        return found
    }

    private static func parse(_ raw: String) -> Parsed {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let bang = value.firstIndex(of: "!") { value = String(value[..<bang]).trimmingCharacters(in: .whitespaces) }
        if value.isEmpty || value == "transparent" || value == "none" || value == "inherit" || value == "initial" || value == "unset" || value == "currentcolor" || value.hasPrefix("url") || value.hasPrefix("linear-gradient") || value.hasPrefix("radial-gradient") {
            return value.isEmpty ? .unrecognized : .transparent
        }
        if value.hasPrefix("#") {
            let hex = value.dropFirst().filter { $0.isHexDigit }
            if hex.count == 3 || hex.count == 4, let number = UInt32(hex.prefix(3), radix: 16) {
                let r = (number >> 8) & 0xF
                let g = (number >> 4) & 0xF
                let b = number & 0xF
                return .color(PaletteColor(hex: (r << 20) | (r << 16) | (g << 12) | (g << 8) | (b << 4) | b))
            }
            if hex.count >= 6, let number = UInt32(hex.prefix(6), radix: 16) {
                return .color(PaletteColor(hex: number))
            }
            return .unrecognized
        }
        if value.hasPrefix("rgb") {
            let numbers = value.split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { Double($0) }
            guard numbers.count >= 3 else { return .unrecognized }
            if numbers.count >= 4, numbers[3] < 0.95 { return .transparent }
            func channel(_ number: Double) -> UInt32 {
                let scaled = number <= 1 && value.contains("%") ? number / 100 * 255 : number
                return UInt32(min(255, max(0, scaled.rounded())))
            }
            return .color(PaletteColor(hex: (channel(numbers[0]) << 16) | (channel(numbers[1]) << 8) | channel(numbers[2])))
        }
        let names: [String: UInt32] = [
            "white": 0xFFFFFF, "black": 0x000000, "red": 0xFF0000, "blue": 0x0000FF, "green": 0x008000,
            "gray": 0x808080, "grey": 0x808080, "silver": 0xC0C0C0, "navy": 0x000080, "maroon": 0x800000,
            "orange": 0xFFA500, "yellow": 0xFFFF00, "purple": 0x800080, "teal": 0x008080, "aqua": 0x00FFFF,
            "fuchsia": 0xFF00FF, "lime": 0x00FF00, "olive": 0x808000,
        ]
        if let hex = names[value] { return .color(PaletteColor(hex: hex)) }
        return .unrecognized
    }
}
