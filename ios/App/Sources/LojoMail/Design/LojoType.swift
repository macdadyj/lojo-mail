import CoreText
import LojoMailCore
import SwiftUI
import UIKit

/// Bricolage Grotesque ExtraBold for the greeting and initials. Figtree for everything else.
/// Both are SIL Open Font License faces. The license files sit beside the fonts in the bundle.
enum LojoType {
    static let display = "BricolageGrotesque-ExtraBold"
    static let regular = "Figtree-Regular"
    static let medium = "Figtree-Medium"
    static let semibold = "Figtree-SemiBold"
    static let bold = "Figtree-Bold"
    static let extraBold = "Figtree-ExtraBold"

    static let files = [display, regular, medium, semibold, bold, extraBold]

    static func register() {
        for name in files {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        styleNavigationBar()
    }

    static func face(_ name: String, size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        .custom(name, size: size, relativeTo: style)
    }

    /// Large greeting. Scales with the large title.
    static var greeting: Font { face(display, size: 34, relativeTo: .largeTitle) }
    /// Avatar initials. Scales with the headline.
    static var initials: Font { face(display, size: 18, relativeTo: .headline) }
    static var greetingSub: Font { face(medium, size: 15, relativeTo: .subheadline) }
    /// Sender name, 15pt bold.
    static var sender: Font { face(bold, size: 15, relativeTo: .subheadline) }
    /// Subject, 16pt bold.
    static var subject: Font { face(bold, size: 16, relativeTo: .body) }
    /// Preview, 14pt medium.
    static var preview: Font { face(medium, size: 14, relativeTo: .subheadline) }
    /// TODAY / YESTERDAY, 12pt extra-bold.
    static var section: Font { face(extraBold, size: 12, relativeTo: .caption) }
    static var chip: Font { face(semibold, size: 14, relativeTo: .subheadline) }
    static var body: Font { face(regular, size: 17, relativeTo: .body) }
    static var bodyMedium: Font { face(medium, size: 17, relativeTo: .body) }
    static var bodySemibold: Font { face(semibold, size: 17, relativeTo: .body) }
    static var bodyBold: Font { face(bold, size: 17, relativeTo: .headline) }
    static var callout: Font { face(regular, size: 16, relativeTo: .callout) }
    static var subheadline: Font { face(regular, size: 15, relativeTo: .subheadline) }
    static var subheadlineMedium: Font { face(medium, size: 15, relativeTo: .subheadline) }
    static var subheadlineBold: Font { face(bold, size: 15, relativeTo: .subheadline) }
    static var footnote: Font { face(medium, size: 13, relativeTo: .footnote) }
    static var footnoteRegular: Font { face(regular, size: 13, relativeTo: .footnote) }
    static var caption: Font { face(semibold, size: 12, relativeTo: .caption) }
    static var captionRegular: Font { face(medium, size: 12, relativeTo: .caption) }
    static var caption2: Font { face(semibold, size: 11, relativeTo: .caption2) }
    static var title2: Font { face(bold, size: 22, relativeTo: .title2) }

    private static func styleNavigationBar() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = Theme.palette(MailPalette.canvas)
        appearance.shadowColor = .clear
        let title = UIFont(name: semibold, size: 17) ?? .systemFont(ofSize: 17, weight: .semibold)
        let large = UIFont(name: display, size: 34) ?? .systemFont(ofSize: 34, weight: .heavy)
        let text = Theme.palette(MailPalette.bodyText)
        appearance.titleTextAttributes = [.foregroundColor: text, .font: title]
        appearance.largeTitleTextAttributes = [.foregroundColor: text, .font: large]
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
    }
}
