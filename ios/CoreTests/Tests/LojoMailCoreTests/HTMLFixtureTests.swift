import XCTest
@testable import LojoMailCore

/// Snapshots of how each synthetic message is wrapped, plus the fit and image rules.
final class HTMLFixtureTests: XCTestCase {
    func testRenderingSnapshotsStayReadable() {
        let steady = "images=shown overflow=open scale=zoom img=remote colors=steady"
        let cases: [(String, String, MailPalette.Scheme, String)] = [
            ("wide", HTMLMailFixtures.wideNewsletter, .light, "kind=author scheme=light background=- text=- \(steady)"),
            ("wide-dark", HTMLMailFixtures.wideNewsletter, .dark, "kind=author scheme=light background=- text=- \(steady)"),
            ("dark", HTMLMailFixtures.darkPalette, .light, "kind=author scheme=dark background=- text=- \(steady)"),
            ("dark-on-dark", HTMLMailFixtures.darkPalette, .dark, "kind=author scheme=dark background=- text=- \(steady)"),
            ("light", HTMLMailFixtures.lightPalette, .dark, "kind=author scheme=light background=- text=- \(steady)"),
            ("colorless", HTMLMailFixtures.colorless, .light, "kind=appearance scheme=light background=\(MailPalette.card(.light).hex) text=\(MailPalette.bodyText(.light).hex) \(steady)"),
            ("colorless-dark", HTMLMailFixtures.colorless, .dark, "kind=appearance scheme=dark background=\(MailPalette.card(.dark).hex) text=\(MailPalette.bodyText(.dark).hex) \(steady)"),
            ("ink", HTMLMailFixtures.textWithoutBackground, .dark, "kind=backgroundFilled scheme=light background=#FFFFFF text=- \(steady)"),
            ("ground", HTMLMailFixtures.backgroundWithoutText, .light, "kind=textFilled scheme=dark background=- text=#FFFFFF \(steady)"),
        ]
        for (name, html, appearance, expected) in cases {
            let actual = HTMLDocument.renderingSnapshot(wrapping: html, appearance: appearance)
            XCTAssertEqual(actual, expected, name)
            assertReadable(html, appearance, name)
        }
        assertPair(0x241C18, 0xFFFFFF, "wide sheet")
        assertPair(0xF5F5F5, 0x121212, "dark page")
        assertPair(0x1A1A1A, 0xFFFFFF, "light page")
        assertPair(0x222222, 0xFFFFFF, "ink on the filled background")
        assertPair(0xFFFFFF, 0x0D0D0D, "text filled onto the dark ground")
    }

    private func assertPair(_ foreground: UInt32, _ background: UInt32, _ name: String) {
        let ratio = MailPalette.contrast(PaletteColor(hex: foreground), PaletteColor(hex: background))
        XCTAssertGreaterThanOrEqual(ratio, MailPalette.bodyMinimum, "\(name) is \(String(format: "%.2f", ratio)):1")
    }

    func testWideMailFitsAndStillAllowsZoom() {
        XCTAssertEqual(
            HTMLDocument.viewport(fittingContentWidth: 760, viewWidth: 390),
            "width=760, initial-scale=1, minimum-scale=0.2, maximum-scale=5, user-scalable=yes"
        )
        XCTAssertEqual(
            HTMLDocument.viewport(fittingContentWidth: 800, viewWidth: 430),
            "width=800, initial-scale=1, minimum-scale=0.2, maximum-scale=5, user-scalable=yes"
        )
        XCTAssertEqual(HTMLDocument.viewport(fittingContentWidth: 320, viewWidth: 390), HTMLDocument.viewport)
        XCTAssertFalse(HTMLDocument.viewport.contains("maximum-scale=1"))

        let document = HTMLDocument.document(wrapping: HTMLMailFixtures.wideNewsletter)
        XCTAssertTrue(document.contains("width=\"760\"") || document.contains("width:760px"))
        XCTAssertTrue(document.contains("id=\"edge-right\""))
        XCTAssertTrue(document.contains("data:image/png;base64,"))
        let remote = HTMLDocument.document(wrapping: "<img src=\"https://images.example.com/harbor/noon.png\" alt=\"Remote harbor\" width=\"640\" height=\"200\">")
        XCTAssertTrue(remote.contains("img-src https:"))
        XCTAssertTrue(remote.contains("https://images.example.com/harbor/noon.png"))
        XCTAssertFalse(remote.contains("display: none"))
        XCTAssertFalse(document.contains("table-layout: fixed"))
        XCTAssertFalse(document.contains("overflow-x: hidden"))
    }

    func testInlineCIDImageBecomesADataURL() {
        let image = HTMLInlineImage(
            contentId: HTMLMailFixtures.cidContentId,
            contentType: "image/png",
            base64: HTMLMailFixtures.badgeBase64
        )
        let document = HTMLDocument.document(wrapping: HTMLMailFixtures.wideNewsletter, inlineImages: [image])
        XCTAssertTrue(document.contains("data:image/png;base64,\(HTMLMailFixtures.badgeBase64)"))
        XCTAssertFalse(document.lowercased().contains("cid:"))
        XCTAssertTrue(document.contains("id=\"badge\""))

        let quoted = "<img src='cid:Badge@fixture.example' alt='badge'>"
        let wrapped = HTMLDocument.document(wrapping: quoted, inlineImages: [image])
        XCTAssertTrue(wrapped.contains("data:image/png;base64,"))
        XCTAssertFalse(wrapped.lowercased().contains("cid:"))

        let script = HTMLInlineImage(contentId: "x", contentType: "text/html", base64: "PGh0bWw+")
        let refused = HTMLDocument.document(wrapping: "<img src=\"cid:x\">", inlineImages: [script])
        XCTAssertFalse(refused.contains("data:text/html"))
        XCTAssertTrue(refused.contains("cid:x"))
    }

    func testPlainTextIsNotWrappedAsHTML() {
        XCTAssertNil(HTMLBody.renderSource(contentType: "text/plain", text: HTMLMailFixtures.plainText, html: nil))
        XCTAssertEqual(HTMLBody.plainText(text: HTMLMailFixtures.plainText, html: nil), HTMLMailFixtures.plainText)
        XCTAssertTrue(HTMLMailFixtures.plainText.contains("Nothing here is markup"))
    }

    func testFitScriptReportsImagesContrastAndEdges() {
        XCTAssertTrue(HTMLDocument.fitScript.contains("maximum-scale=5"))
        XCTAssertTrue(HTMLDocument.fitScript.contains("scale("))
        XCTAssertTrue(HTMLDocument.fitScript.contains("lojoFit"))
        XCTAssertTrue(HTMLDocument.fitScript.contains("naturalWidth"))
        XCTAssertTrue(HTMLDocument.fitScript.contains("edge-right"))
        XCTAssertTrue(HTMLDocument.fitScript.contains("contrast"))
        XCTAssertFalse(HTMLDocument.fitScript.contains("document.write"))
    }

    /// Writes the wrapped fixtures for a browser pass. Set LOJO_HTML_PREVIEW to a directory.
    func testWriteHTMLPreviewsWhenAsked() throws {
        guard let root = ProcessInfo.processInfo.environment["LOJO_HTML_PREVIEW"], !root.isEmpty else { return }
        let directory = URL(fileURLWithPath: root, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let image = HTMLInlineImage(
            contentId: HTMLMailFixtures.cidContentId,
            contentType: "image/png",
            base64: HTMLMailFixtures.badgeBase64
        )
        let pages: [(String, String, MailPalette.Scheme)] = [
            ("wide-light", HTMLMailFixtures.wideNewsletter, .light),
            ("wide-dark", HTMLMailFixtures.wideNewsletter, .dark),
            ("dark-light", HTMLMailFixtures.darkPalette, .light),
            ("dark-dark", HTMLMailFixtures.darkPalette, .dark),
            ("light-light", HTMLMailFixtures.lightPalette, .light),
            ("light-dark", HTMLMailFixtures.lightPalette, .dark),
            ("colorless-light", HTMLMailFixtures.colorless, .light),
            ("colorless-dark", HTMLMailFixtures.colorless, .dark),
            ("ink-light", HTMLMailFixtures.textWithoutBackground, .light),
            ("ink-dark", HTMLMailFixtures.textWithoutBackground, .dark),
            ("ground-light", HTMLMailFixtures.backgroundWithoutText, .light),
            ("ground-dark", HTMLMailFixtures.backgroundWithoutText, .dark),
        ]
        for (name, html, appearance) in pages {
            let images = name.hasPrefix("wide") ? [image] : []
            let document = HTMLDocument.document(wrapping: html, appearance: appearance, inlineImages: images)
            try document.write(to: directory.appendingPathComponent("\(name).html"), atomically: true, encoding: .utf8)
        }
        try HTMLDocument.fitScript.write(to: directory.appendingPathComponent("fit.js"), atomically: true, encoding: .utf8)
        try HTMLMailFixtures.plainText.write(to: directory.appendingPathComponent("plain.txt"), atomically: true, encoding: .utf8)
    }

    private func assertReadable(_ html: String, _ appearance: MailPalette.Scheme, _ name: String) {
        let policy = HTMLDocument.colorPolicy(for: html, appearance: appearance)
        XCTAssertNotEqual(policy.colorScheme, "light dark", name)
        if let background = policy.background, let text = policy.text {
            let ratio = MailPalette.contrast(palette(text), palette(background))
            XCTAssertGreaterThanOrEqual(ratio, MailPalette.bodyMinimum, "\(name) is \(String(format: "%.2f", ratio)):1")
        }
        let document = HTMLDocument.document(wrapping: html, appearance: appearance)
        XCTAssertFalse(document.contains("<script"), name)
        XCTAssertFalse(document.contains("display: none"), name)
    }

    private func palette(_ hex: String) -> PaletteColor {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return PaletteColor(hex: value)
    }
}
