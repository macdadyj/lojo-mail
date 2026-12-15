import XCTest
@testable import LojoMailCore

final class HTMLBodyTests: XCTestCase {
    func testDetectsHTMLContentTypeAndDocumentPrefixes() {
        XCTAssertTrue(HTMLBody.isHTMLContentType("text/html"))
        XCTAssertTrue(HTMLBody.isHTMLContentType("Text/HTML; charset=utf-8"))
        XCTAssertTrue(HTMLBody.isHTMLContentType("application/xhtml+xml"))
        XCTAssertFalse(HTMLBody.isHTMLContentType("text/plain"))
        XCTAssertFalse(HTMLBody.isHTMLContentType(nil))

        XCTAssertTrue(HTMLBody.looksLikeHTMLDocument("\u{FEFF}\n<!DOCTYPE html><html></html>"))
        XCTAssertTrue(HTMLBody.looksLikeHTMLDocument("  <HTML lang=\"en\"><body></body></HTML>"))
        XCTAssertFalse(HTMLBody.looksLikeHTMLDocument("Hello <b>there</b>"))
        XCTAssertFalse(HTMLBody.looksLikeHTMLDocument("   "))

        XCTAssertEqual(
            HTMLBody.renderSource(contentType: "text/html", text: "<div>Hello</div>", html: nil),
            "<div>Hello</div>"
        )
        XCTAssertNil(HTMLBody.renderSource(contentType: "text/plain", text: "Hello", html: nil))
        XCTAssertNil(HTMLBody.renderSource(text: "Hello", html: "   "))
    }

    func testRendersHTMLAheadOfAPlainAlternative() {
        XCTAssertEqual(HTMLBody.renderSource(text: "See you Tuesday.", html: "<p>Rich</p>"), "<p>Rich</p>")
        XCTAssertEqual(HTMLBody.plainText(text: "See you Tuesday.", html: "<p>Rich</p>"), "See you Tuesday.")

        let huge = "<p>" + String(repeating: "y", count: HTMLBody.maxChars + 1) + "</p>"
        XCTAssertNil(HTMLBody.renderSource(text: "plain fallback", html: huge))
        XCTAssertEqual(HTMLBody.plainText(text: "plain fallback", html: huge), "plain fallback")
        XCTAssertTrue(HTMLBody.plainText(text: nil, html: huge).contains("y"))
        XCTAssertFalse(HTMLBody.plainText(text: nil, html: huge).contains("<p>"))
    }

    func testGearPromoStripsTagsAndDecodesEntities() {
        let fixture = HTMLBody.gearPromoFixture
        XCTAssertTrue(HTMLBody.looksLikeHTMLDocument(fixture))
        XCTAssertEqual(HTMLBody.renderSource(text: fixture, html: nil), fixture)
        XCTAssertEqual(HTMLBody.renderSource(text: "ignored plain", html: fixture), fixture)

        let plain = HTMLBody.plainText(text: fixture, html: nil)
        XCTAssertTrue(plain.contains("Now live: The Holy Family Combat Rosary"), plain)
        XCTAssertTrue(plain.contains("Fish & chips"), plain)
        XCTAssertTrue(plain.contains("©"), plain)
        XCTAssertFalse(plain.contains("<!DOCTYPE"), plain)
        XCTAssertFalse(plain.contains("<"), plain)
        XCTAssertFalse(plain.contains("&shy;"), plain)
        XCTAssertFalse(plain.contains("&amp;"), plain)
        XCTAssertFalse(plain.contains("&nbsp;"), plain)
        XCTAssertFalse(plain.contains("alert"), plain)
        XCTAssertFalse(plain.contains("pixel.gif"), plain)

        let snippet = MailText.displaySnippet("&shy;&shy;&shy; Now live: The Holy Family Combat Rosary")
        XCTAssertEqual(snippet, "Now live: The Holy Family Combat Rosary")
        let fromHTML = MailText.displaySnippet(fixture)
        XCTAssertTrue(fromHTML.contains("Holy Family Combat Rosary"), fromHTML)
        XCTAssertFalse(fromHTML.contains("<!DOCTYPE"))
        XCTAssertFalse(fromHTML.contains("&shy;"))

        let parts = MessageLinks.messageParts(text: nil, html: fixture)
        let visible = parts.map { part -> String in
            switch part {
            case .text(let text): text
            case .link(let link): link.text
            }
        }.joined(separator: "\n")
        XCTAssertTrue(visible.contains("Holy Family Combat Rosary"), visible)
        XCTAssertTrue(visible.contains("Shop the rosary"), visible)
        XCTAssertFalse(visible.contains("<!DOCTYPE"), visible)
        XCTAssertFalse(visible.contains("&shy;"), visible)
        XCTAssertFalse(visible.contains("alert"), visible)
    }

    func testWrappedDocumentBlocksScriptsAndRemoteImages() throws {
        let document = HTMLDocument.document(wrapping: HTMLBody.gearPromoFixture)
        XCTAssertTrue(document.contains("Holy Family Combat Rosary"))
        XCTAssertTrue(document.contains("Content-Security-Policy"))
        XCTAssertTrue(document.contains("script-src 'none'"))
        XCTAssertTrue(document.contains("img-src https:"))
        XCTAssertFalse(document.contains("img-src 'none'"))
        XCTAssertTrue(document.contains(MailPalette.bodyText(.light).hex))
        XCTAssertTrue(document.contains(MailPalette.card(.light).hex))
        XCTAssertFalse(document.contains("color-scheme: light dark"))
        XCTAssertFalse(document.contains("prefers-color-scheme"))
        XCTAssertFalse(document.lowercased().contains("<script"))
        XCTAssertFalse(document.contains("javascript:"))
        XCTAssertFalse(document.contains("display: none"))
        XCTAssertTrue(document.contains("maximum-scale=5"))

        let dark = HTMLDocument.document(wrapping: HTMLBody.gearPromoFixture, appearance: .dark)
        XCTAssertTrue(dark.contains(MailPalette.bodyText(.dark).hex))
        XCTAssertTrue(dark.contains(MailPalette.card(.dark).hex))
        XCTAssertTrue(dark.contains("color-scheme: dark"))

        let rules = try JSONSerialization.jsonObject(with: Data(HTMLDocument.contentRuleList.utf8)) as? [Any]
        XCTAssertNotNil(rules)
        XCTAssertTrue(HTMLDocument.contentRuleList.contains("\"type\":\"block\"") || HTMLDocument.contentRuleList.contains("\"type\": \"block\""))
        XCTAssertTrue(HTMLDocument.contentRuleList.contains("script"))
        XCTAssertFalse(HTMLDocument.contentRuleList.contains("image"))
        XCTAssertFalse(HTMLDocument.contentRuleList.contains("https?://"))
    }

    func testNextdoorHTMLWrapsAndShortensLongTrackingURLs() {
        let document = HTMLDocument.document(wrapping: NextdoorNotice.html)
        XCTAssertTrue(document.contains("au-to_token"))
        XCTAssertTrue(document.contains("%3D"))
        XCTAssertTrue(document.contains("id=\"lojo-layout\""))
        XCTAssertTrue(document.contains("overflow-x: auto !important"))
        XCTAssertTrue(document.contains("table { width: auto !important; max-width: 100% !important; }"))
        XCTAssertFalse(document.contains("overflow-x: hidden"))
        XCTAssertFalse(document.contains("table-layout: fixed"))
        XCTAssertTrue(document.contains("maximum-scale=5"))
        XCTAssertTrue(document.contains("height: auto !important"))
        XCTAssertGreaterThan(document.range(of: "lojo-layout")?.lowerBound ?? document.startIndex, document.range(of: "See the post")?.lowerBound ?? document.endIndex)

        let visible = document.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        XCTAssertTrue(visible.contains("See the post"), visible)
        XCTAssertTrue(visible.contains("nextdoor.com…"), visible)
        XCTAssertTrue(visible.contains(NextdoorNotice.endMarker), visible)
        XCTAssertFalse(visible.contains("%3D"), visible)
        XCTAssertFalse(visible.contains("au-to_token"), visible)
        XCTAssertFalse(visible.contains("white-space:nowrap"), visible)
    }

    /// A refresh, a form post, and an iframe must not open a URL and must not ask.
    /// A real link activation may open. Any other main-frame navigation only asks.
    func testRefreshFormAndFrameNeitherOpenNorConfirm() {
        let html = """
        <!DOCTYPE html>
        <html><head>
        <meta http-equiv="refresh" content="0;url=https://evil.example/refresh">
        <meta content="5; URL=https://evil.example/later" http-equiv="refresh">
        </head><body>
        <p>Hello</p>
        <form id="posted" action="https://evil.example/submit" method="post">
        <button type="submit" formaction="https://evil.example/button">Send</button>
        </form>
        <script>document.getElementById("posted").submit()</script>
        <iframe src="https://evil.example/frame"></iframe>
        <a href="https://example.com/ok">Ok</a>
        </body></html>
        """
        let document = HTMLDocument.document(wrapping: html)
        let lower = document.lowercased()
        XCTAssertFalse(lower.contains("evil.example"), document)
        XCTAssertFalse(lower.contains("http-equiv=\"refresh\""), document)
        XCTAssertFalse(lower.contains("<form"), document)
        XCTAssertFalse(lower.contains("<iframe"), document)
        XCTAssertFalse(lower.contains("<script"), document)
        XCTAssertFalse(lower.contains("formaction"), document)
        XCTAssertTrue(document.contains("https://example.com/ok"))
        XCTAssertTrue(document.contains("Ok"))

        let refresh = URL(string: "https://evil.example/refresh")!
        let frame = URL(string: "https://evil.example/frame")!
        let submit = URL(string: "https://evil.example/submit")!
        let ok = URL(string: "https://example.com/ok")!

        XCTAssertEqual(HTMLNavigation.decide(url: refresh, kind: .other, frame: .main, documentLoaded: false), .ignore)
        XCTAssertEqual(HTMLNavigation.decide(url: submit, kind: .formSubmitted, frame: .main, documentLoaded: true), .ignore)
        XCTAssertEqual(HTMLNavigation.decide(url: submit, kind: .formResubmitted, frame: .blank, documentLoaded: true), .ignore)
        XCTAssertEqual(HTMLNavigation.decide(url: frame, kind: .linkActivated, frame: .sub, documentLoaded: true), .ignore)
        XCTAssertEqual(HTMLNavigation.decide(url: frame, kind: .other, frame: .sub, documentLoaded: true), .ignore)
        XCTAssertEqual(HTMLNavigation.decide(url: ok, kind: .reload, frame: .main, documentLoaded: true), .ignore)

        XCTAssertEqual(
            HTMLNavigation.decide(url: ok, kind: .other, frame: .main, documentLoaded: true),
            .reader(ok, allowDirectOpen: false)
        )
        XCTAssertEqual(
            HTMLNavigation.decide(url: ok, kind: .other, frame: .blank, documentLoaded: true),
            .reader(ok, allowDirectOpen: false)
        )
        XCTAssertEqual(
            HTMLNavigation.decide(url: ok, kind: .linkActivated, frame: .main, documentLoaded: true),
            .reader(ok, allowDirectOpen: true)
        )
        XCTAssertEqual(
            HTMLNavigation.decide(url: ok, kind: .linkActivated, frame: .blank, documentLoaded: true),
            .reader(ok, allowDirectOpen: true)
        )
        XCTAssertEqual(HTMLNavigation.decide(url: nil, kind: .other, frame: .main, documentLoaded: false), .loadDocument)
    }
}
