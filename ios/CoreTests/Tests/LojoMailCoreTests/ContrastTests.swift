import XCTest
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import LojoMailCore

/// WCAG 2.1 contrast for the palette. The ratio is computed here, not trusted from a stub in the app.
final class ContrastTests: XCTestCase {
    func testBlackOnWhiteIs21AndAGrayFailsAA() {
        let black = PaletteColor.black
        let white = PaletteColor.white
        XCTAssertEqual(wcag(black, white), 21, accuracy: 0.05)
        XCTAssertEqual(wcag(black, white), MailPalette.contrast(black, white), accuracy: 0.001)
        XCTAssertLessThan(wcag(PaletteColor(hex: 0x777777), white), MailPalette.bodyMinimum)
    }

    func testPaletteMeetsWCAGAAInLightAndDark() {
        let text: [(String, (MailPalette.Scheme) -> PaletteColor)] = [
            ("body", MailPalette.bodyText),
            ("secondary", MailPalette.secondaryText),
            ("accent", MailPalette.accent),
            ("si", MailPalette.si),
            ("danger", MailPalette.danger),
            ("warning", MailPalette.warning),
            ("success", MailPalette.success),
        ]
        let icons: [(String, (MailPalette.Scheme) -> PaletteColor)] = [
            ("unread", MailPalette.unread),
            ("star", MailPalette.star),
        ]
        for scheme in MailPalette.Scheme.allCases {
            let card = MailPalette.card(scheme)
            let canvas = MailPalette.canvas(scheme)
            let deep = MailPalette.canvasDeep(scheme)
            for (name, token) in text {
                let color = token(scheme)
                assertRatio(color, card, minimum: 4.5, "\(name) on card \(scheme.rawValue)")
                assertRatio(color, canvas, minimum: 4.5, "\(name) on canvas \(scheme.rawValue)")
                assertRatio(color, deep, minimum: 4.5, "\(name) on deep \(scheme.rawValue)")
                let chip = MailPalette.blend(color, opacity: MailPalette.chipOpacity, on: card)
                assertRatio(color, chip, minimum: 4.5, "\(name) chip \(scheme.rawValue)")
                let banner = MailPalette.blend(color, opacity: MailPalette.bannerOpacity, on: card)
                assertRatio(color, banner, minimum: 4.5, "\(name) banner \(scheme.rawValue)")
            }
            for (name, token) in [("danger", MailPalette.danger), ("warning", MailPalette.warning), ("success", MailPalette.success)] {
                let color = token(scheme)
                let alert = MailPalette.blend(color, opacity: MailPalette.alertOpacity, on: card)
                assertRatio(color, alert, minimum: 4.5, "\(name) alert \(scheme.rawValue)")
            }
            for (name, token) in icons {
                let color = token(scheme)
                assertRatio(color, card, minimum: 3, "\(name) on card \(scheme.rawValue)")
                assertRatio(color, canvas, minimum: 3, "\(name) on canvas \(scheme.rawValue)")
                assertRatio(color, deep, minimum: 3, "\(name) on deep \(scheme.rawValue)")
            }
            assertRatio(MailPalette.onAccent(scheme), MailPalette.accent(scheme), minimum: 4.5, "mark on accent \(scheme.rawValue)")
            assertRatio(MailPalette.onDangerFill, MailPalette.dangerFill(scheme), minimum: 4.5, "white on danger fill \(scheme.rawValue)")
            assertRatio(MailPalette.onDangerFill, MailPalette.successFill(scheme), minimum: 4.5, "white on success fill \(scheme.rawValue)")
            for avatar in MailPalette.avatars {
                assertRatio(PaletteColor.white, avatar, minimum: 4.5, "avatar \(avatar.hex) \(scheme.rawValue)")
            }
        }
    }

    func testAdobeNoonTokensMeetWCAGAA() {
        XCTAssertEqual(MailPalette.canvas(.light).hex, "#FFF3E6")
        XCTAssertEqual(MailPalette.canvas(.dark).hex, "#1C1411")
        XCTAssertEqual(MailPalette.card(.light).hex, "#FFFFFF")
        XCTAssertEqual(MailPalette.card(.dark).hex, "#2B1E19")
        XCTAssertEqual(MailPalette.bodyText(.light).hex, "#33201A")
        XCTAssertEqual(MailPalette.bodyText(.dark).hex, "#FBEBDD")
        XCTAssertEqual(MailPalette.secondaryText(.light).hex, "#6B5044")
        XCTAssertEqual(MailPalette.secondaryText(.dark).hex, "#CDB3A3")
        XCTAssertEqual(MailPalette.accent(.light).hex, "#B3441B")
        XCTAssertEqual(MailPalette.accent(.dark).hex, "#FF9F73")
        XCTAssertEqual(MailPalette.onAccent(.light).hex, "#FFFFFF")
        XCTAssertEqual(MailPalette.onAccent(.dark).hex, "#2A1208")
        XCTAssertEqual(MailPalette.secondary(.light).hex, "#245C9E")
        XCTAssertEqual(MailPalette.secondary(.dark).hex, "#8FB5F2")
        XCTAssertEqual(MailPalette.onSecondary(.light).hex, "#FFFFFF")
        XCTAssertEqual(MailPalette.onSecondary(.dark).hex, "#0E2344")
        XCTAssertEqual(MailPalette.line(.light).hex, "#F0DCCB")
        XCTAssertEqual(MailPalette.line(.dark).hex, "#3B2B24")
        XCTAssertEqual(MailPalette.dock(.light).hex, "#FFFFFF")
        XCTAssertEqual(MailPalette.dock(.dark).hex, "#2F211B")
        XCTAssertEqual(MailPalette.avatarChip(.light).hex, "#FCE3D2")
        XCTAssertEqual(MailPalette.avatarChip(.dark).hex, "#43291E")
        XCTAssertEqual(MailPalette.canvasDeep(.light), MailPalette.canvas(.light))
        XCTAssertEqual(MailPalette.canvasDeep(.dark), MailPalette.canvas(.dark))
        XCTAssertEqual(MailPalette.unread(.light), MailPalette.accent(.light))
        XCTAssertEqual(MailPalette.unread(.dark), MailPalette.accent(.dark))

        for scheme in MailPalette.Scheme.allCases {
            assertRatio(MailPalette.onSecondary(scheme), MailPalette.secondary(scheme), minimum: 4.5, "mark on secondary \(scheme.rawValue)")
            assertRatio(MailPalette.accent(scheme), MailPalette.avatarChip(scheme), minimum: 4.5, "accent initials \(scheme.rawValue)")
            assertRatio(MailPalette.secondary(scheme), MailPalette.avatarChip(scheme), minimum: 4.5, "secondary initials \(scheme.rawValue)")
            assertRatio(MailPalette.bodyText(scheme), MailPalette.dock(scheme), minimum: 4.5, "dock icon \(scheme.rawValue)")
            assertRatio(MailPalette.onAccent(scheme), MailPalette.accent(scheme), minimum: 4.5, "selected dock icon \(scheme.rawValue)")
            assertRatio(MailPalette.secondary(scheme), MailPalette.card(scheme), minimum: 4.5, "secondary on card \(scheme.rawValue)")
            assertRatio(MailPalette.secondary(scheme), MailPalette.canvas(scheme), minimum: 4.5, "secondary on canvas \(scheme.rawValue)")
            assertRatio(MailPalette.secondaryText(scheme), MailPalette.dock(scheme), minimum: 4.5, "secondary on dock \(scheme.rawValue)")
        }
    }

    private func assertRatio(_ foreground: PaletteColor, _ background: PaletteColor, minimum: Double, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let ratio = wcag(foreground, background)
        XCTAssertEqual(ratio, MailPalette.contrast(foreground, background), accuracy: 0.001, name, file: file, line: line)
        XCTAssertGreaterThanOrEqual(ratio, minimum, "\(name) is \(String(format: "%.2f", ratio)):1", file: file, line: line)
    }

    /// WCAG 2 relative luminance and contrast ratio for sRGB components in 0...1.
    private func wcag(_ foreground: PaletteColor, _ background: PaletteColor) -> Double {
        func channel(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func luminance(_ color: PaletteColor) -> Double {
            0.2126 * channel(color.red) + 0.7152 * channel(color.green) + 0.0722 * channel(color.blue)
        }
        let lighter = max(luminance(foreground), luminance(background))
        let darker = min(luminance(foreground), luminance(background))
        return (lighter + 0.05) / (darker + 0.05)
    }
}
