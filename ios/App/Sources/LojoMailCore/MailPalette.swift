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

/// Adobe Noon. Warm New Mexico plaster, an adobe red-orange accent, and a sky-blue secondary.
/// Text and icons stay at WCAG AA on the card, the plaster ground, and the dock.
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

    /// White in the light theme, warm brown in the dark theme. Cards float on the plaster.
    public static func card(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0xFFFFFF)
        case .dark: PaletteColor(hex: 0x2B1E19)
        }
    }

    /// Plaster ground. Light is adobe noon (#FFF3E6). Dark is the same clay after sunset.
    public static func canvas(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0xFFF3E6)
        case .dark: PaletteColor(hex: 0x1C1411)
        }
    }

    /// The ground is flat. The dock fade uses this same plaster so contrast does not change under it.
    public static func canvasDeep(_ scheme: Scheme) -> PaletteColor {
        canvas(scheme)
    }

    /// Message body.
    public static func bodyText(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x33201A)
        case .dark: PaletteColor(hex: 0xFBEBDD)
        }
    }

    public static func secondaryText(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x6B5044)
        case .dark: PaletteColor(hex: 0xCDB3A3)
        }
    }

    /// Adobe red-orange. Filled chips, the unread dot, and the account mark.
    public static func accent(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0xB3441B)
        case .dark: PaletteColor(hex: 0xFF9F73)
        }
    }

    /// Label and icon color on a filled accent control.
    public static func onAccent(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor.white
        case .dark: PaletteColor(hex: 0x2A1208)
        }
    }

    /// Sky blue. The compose button and every other sender's initials.
    public static func secondary(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x245C9E)
        case .dark: PaletteColor(hex: 0x8FB5F2)
        }
    }

    /// Label and icon color on a filled secondary control.
    public static func onSecondary(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor.white
        case .dark: PaletteColor(hex: 0x0E2344)
        }
    }

    /// Hairline on cards, chips, and the dock.
    public static func line(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0xF0DCCB)
        case .dark: PaletteColor(hex: 0x3B2B24)
        }
    }

    /// The floating dock. White at noon, a lifted clay at night.
    public static func dock(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor.white
        case .dark: PaletteColor(hex: 0x2F211B)
        }
    }

    /// Initials sit on this chip. Accent and secondary both clear 4.5:1 here.
    public static func avatarChip(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0xFCE3D2)
        case .dark: PaletteColor(hex: 0x43291E)
        }
    }

    /// Warm shadow tint. Drawn at low opacity, so it is not a text color.
    public static func shadow(_ scheme: Scheme) -> PaletteColor {
        switch scheme {
        case .light: PaletteColor(hex: 0x8A5A3B)
        case .dark: PaletteColor.black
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

    /// Unread dot. The accent, checked as an icon (3:1) and used as 9pt text-adjacent mark.
    public static func unread(_ scheme: Scheme) -> PaletteColor {
        accent(scheme)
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
