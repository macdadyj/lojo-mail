import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// One sRGB color. Components are 0...1. The same numbers drive SwiftUI and the HTML stylesheet.
public struct PaletteColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    public var hex: String {
        String(format: "#%02X%02X%02X", channel(red), channel(green), channel(blue))
    }

    public static let white = PaletteColor(red: 1, green: 1, blue: 1)
    public static let black = PaletteColor(red: 0, green: 0, blue: 0)

    private func channel(_ value: Double) -> Int {
        min(255, max(0, Int((value * 255).rounded())))
    }
}

/// LOJO ink and teal. Dark is a warm ink wash, not pure black and not a borrowed plum.
/// Text and icons stay at WCAG AA on the card, the lighter canvas, and the deeper gradient stop.
public enum MailPalette {
    public enum Scheme: String, Sendable, CaseIterable {
        case light, dark
    }

    /// Chip fill is the tint mixed over the card at this opacity (`Chip` in the app).
    public static let chipOpacity = 0.14
    /// Banner fill (`Banner`).
    public static let bannerOpacity = 0.12
    /// Phishing and other alert cards.
    public static let alertOpacity = 0.10

    public static let bodyMinimum = 4.5
    public static let largeMinimum = 3.0

    /// Lifted paper. Lighter than the canvas so a card reads as floating.
    public static func card(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0xFFFCF6)
        case .dark: PaletteColor(hex: 0x3C4642)
        }
    }

    /// Lighter end of the wash. Text is checked here because it is the harder background.
    public static func canvas(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0xF3EFE6)
        case .dark: PaletteColor(hex: 0x2A3330)
        }
    }

    /// Deeper end of the wash, toward the bottom of the screen.
    public static func canvasDeep(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0xE4DDD0)
        case .dark: PaletteColor(hex: 0x17211F)
        }
    }

    /// Message body. Ink on cream cards, warm white on ink cards.
    public static func bodyText(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x1C1916)
        case .dark: PaletteColor(hex: 0xF6F1E8)
        }
    }

    public static func secondaryText(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x3E3832)
        case .dark: PaletteColor(hex: 0xE2DAD0)
        }
    }

    /// The mark's teal. Dark enough on cream, light enough on ink.
    public static func accent(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x0B5A48)
        case .dark: PaletteColor(hex: 0x7EEDD4)
        }
    }

    /// Ink or white that sits on a filled accent control (the clear check, the compose mark).
    public static func onAccent(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor.white
        case .dark: PaletteColor(hex: 0x1C1916)
        }
    }

    public static func si(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x5B3A9E)
        case .dark: PaletteColor(hex: 0xDDD0FF)
        }
    }

    public static func danger(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x9F1D14)
        case .dark: PaletteColor(hex: 0xFFD0C6)
        }
    }

    public static func warning(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x7A3E06)
        case .dark: PaletteColor(hex: 0xFFD28A)
        }
    }

    public static func success(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x0C5A2A)
        case .dark: PaletteColor(hex: 0xA4F0B0)
        }
    }

    /// Star icon. Same hues as warning; checked as an icon (3:1).
    public static func star(_ scheme: Scheme) -> PaletteColor {
        warning(scheme)
    }

    /// Unread dot. Checked as an icon (3:1).
    public static func unread(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x0B57D0)
        case .dark: PaletteColor(hex: 0x7AABFF)
        }
    }

    /// Filled danger button. Dark red in both schemes so white label text stays above 4.5:1.
    public static func dangerFill(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light, .dark: PaletteColor(hex: 0xB42318)
        }
    }

    /// Filled success control (swipe Restore). Dark green in both schemes so white icons stay above 4.5:1.
    public static func successFill(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light, .dark: PaletteColor(hex: 0x0E6B32)
        }
    }

    public static let onDangerFill = PaletteColor.white

    /// Avatar fills. White initials are checked at 4.5:1 against each one.
    public static let avatars: [PaletteColor] = [
        PaletteColor(hex: 0x0F6E56),
        PaletteColor(hex: 0x3949AB),
        PaletteColor(hex: 0x8A4B08),
        PaletteColor(hex: 0x9D174D),
        PaletteColor(hex: 0x0E6B32),
        PaletteColor(hex: 0x0B57D0),
        PaletteColor(hex: 0x5B21B6),
        PaletteColor(hex: 0x6B3E26),
        PaletteColor(hex: 0x0E7490),
        PaletteColor(hex: 0x0F766E),
    ]

    public static func blend(_ foreground: PaletteColor, opacity: Double, on background: PaletteColor) -> PaletteColor {
        let amount = min(1, max(0, opacity))
        return PaletteColor(
            red: foreground.red * amount + background.red * (1 - amount),
            green: foreground.green * amount + background.green * (1 - amount),
            blue: foreground.blue * amount + background.blue * (1 - amount)
        )
    }

    /// WCAG 2 contrast ratio. 1 is identical, 21 is black on white.
    public static func contrast(_ foreground: PaletteColor, _ background: PaletteColor) -> Double {
        let lighter = max(luminance(foreground), luminance(background))
        let darker = min(luminance(foreground), luminance(background))
        return (lighter + 0.05) / (darker + 0.05)
    }

    private static func luminance(_ color: PaletteColor) -> Double {
        func channel(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(color.red) + 0.7152 * channel(color.green) + 0.0722 * channel(color.blue)
    }
}
