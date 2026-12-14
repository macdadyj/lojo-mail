import LojoMailCore
import SwiftUI
import UIKit

enum Theme {
    /// Adobe red-orange. See `MailPalette`.
    static let accentUIColor = adaptive(MailPalette.accent)
    static let accent = Color(uiColor: accentUIColor)
    static let onAccent = Color(uiColor: adaptive(MailPalette.onAccent))
    static let secondary = Color(uiColor: adaptive(MailPalette.secondary))
    static let onSecondary = Color(uiColor: adaptive(MailPalette.onSecondary))
    static let bodyTextUIColor = adaptive(MailPalette.bodyText)
    static let bodyText = Color(uiColor: bodyTextUIColor)
    static let secondaryText = Color(uiColor: adaptive(MailPalette.secondaryText))
    static let card = Color(uiColor: adaptive(MailPalette.card))
    static let canvas = Color(uiColor: adaptive(MailPalette.canvas))
    static let canvasDeep = Color(uiColor: adaptive(MailPalette.canvasDeep))
    static let line = Color(uiColor: adaptive(MailPalette.line))
    static let dock = Color(uiColor: adaptive(MailPalette.dock))
    static let avatarChip = Color(uiColor: adaptive(MailPalette.avatarChip))
    static let tileShadow = Color(uiColor: adaptive(MailPalette.shadow))
    static let unread = Color(uiColor: adaptive(MailPalette.unread))
    static let star = Color(uiColor: adaptive(MailPalette.star))
    static let danger = Color(uiColor: adaptive(MailPalette.danger))
    static let dangerFill = Color(uiColor: adaptive(MailPalette.dangerFill))
    static let successFill = Color(uiColor: adaptive(MailPalette.successFill))
    static let warning = Color(uiColor: adaptive(MailPalette.warning))
    static let success = Color(uiColor: adaptive(MailPalette.success))
    /// SI (Super Intelligence). Never labeled "AI" in the interface.
    static let si = Color(uiColor: adaptive(MailPalette.si))
    static let ai = si

    static func palette(_ color: @escaping (MailPalette.Scheme) -> PaletteColor) -> UIColor {
        adaptive(color)
    }

    private static func adaptive(_ color: @escaping (MailPalette.Scheme) -> PaletteColor) -> UIColor {
        UIColor { traits in
            let scheme: MailPalette.Scheme = traits.userInterfaceStyle == .dark ? .dark : .light
            let resolved = color(scheme)
            return UIColor(red: resolved.red, green: resolved.green, blue: resolved.blue, alpha: 1)
        }
    }

    static let cardRadius: CGFloat = 24
    static let avatarSide: CGFloat = 44
    static let avatarCorner: CGFloat = 15
    static let spring = Animation.spring(duration: 0.34, bounce: 0.12)
}

struct Chip: View {
    var text: String
    var systemImage: String?
    var tint: Color = Theme.secondaryText

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text)
        }
        .font(LojoType.caption2)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(tint)
        .background(tint.opacity(MailPalette.chipOpacity), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

struct Avatar: View {
    var address: Address
    /// Spoken only for the account mark. Row avatars stay silent; the row already names the sender.
    var spokenName: String? = nil
    /// The account mark is a round accent disc. Message tiles use the plaster chip.
    var account: Bool = false
    var ink: AvatarInk = .accent
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = Theme.avatarSide

    private var initials: String {
        let source = address.name?.nonEmptyTrimmed ?? address.email
        let parts = source.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "@" || $0 == "_" }).prefix(2)
        return parts.compactMap(\.first).map { String($0).uppercased() }.joined()
    }

    private var inkColor: Color {
        if account { return Theme.onAccent }
        switch ink {
        case .accent: return Theme.accent
        case .secondary: return Theme.secondary
        }
    }

    var body: some View {
        Text(initials.isEmpty ? "?" : initials)
            .font(LojoType.initials)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .foregroundStyle(inkColor)
            .frame(width: size, height: size)
            .background { mark }
            .accessibilityHidden(spokenName == nil)
            .accessibilityLabel(spokenName ?? "")
    }

    @ViewBuilder
    private var mark: some View {
        if account {
            Circle().fill(Theme.accent)
        } else {
            RoundedRectangle(cornerRadius: size * (Theme.avatarCorner / Theme.avatarSide), style: .continuous)
                .fill(Theme.avatarChip)
        }
    }
}

/// Chips and other short items that wrap onto more lines instead of clipping at large text sizes.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(subviews, width: proposal.width ?? .infinity)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in line.indices {
                let size = subviews[index].sizeThatFits(.init(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2), proposal: .init(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var current = Line()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.init(width: width, height: nil))
            let itemWidth = min(size.width, width)
            if !current.indices.isEmpty && current.width + spacing + itemWidth > width {
                lines.append(current)
                current = Line()
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + itemWidth
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { lines.append(current) }
        return lines
    }
}

/// Keeps long-form content to a comfortable line length on iPad and in landscape.
extension View {
    func readableWidth(_ maxWidth: CGFloat = 760) -> some View {
        frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
    }

    func lojoCard(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .lojoTile()
    }

    func lojoTile() -> some View {
        modifier(LojoTile())
    }
}

private struct LojoTile: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        content
            .background(Theme.card, in: shape)
            .overlay(shape.strokeBorder(Theme.line, lineWidth: 1))
            .shadow(color: Theme.tileShadow.opacity(colorScheme == .dark ? 0.45 : 0.14), radius: 16, y: 7)
    }
}

struct ToastView: View {
    var toast: Toast
    var onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.systemImage)
            Text(toast.text).font(LojoType.subheadlineMedium).lineLimit(2)
            Spacer(minLength: 8)
            if toast.undo != nil {
                Button("Undo", action: onUndo)
                    .font(.subheadline.weight(.bold))
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("mail.undo")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
        .padding(.horizontal)
    }
}

extension View {
    /// Pins the Archived/Undo notice to the bottom of this scroll container.
    /// The list lays its rows out in the space above the notice.
    func mailToastInset() -> some View {
        modifier(MailToastInset())
    }
}

private struct MailToastInset: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: model.toast == nil ? 0 : 8) {
            if let toast = model.toast {
                ToastView(toast: toast) {
                    if let undo = toast.undo { Task { await model.perform(undo) } }
                }
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(toast.undo == nil ? 4 : 12))
                    if model.toast?.id == toast.id { model.toast = nil }
                }
            }
        }
    }
}

struct StateView: View {
    var title: String
    var systemImage: String
    var message: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message { Text(message) }
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.borderedProminent)
            }
        }
    }
}

struct Banner: View {
    var text: String
    var systemImage: String
    var tint: Color = Theme.secondaryText

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(LojoType.footnote)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(tint.opacity(MailPalette.bannerOpacity), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

enum Haptics {
    @MainActor static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    @MainActor static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    @MainActor static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

extension String {
    var nonEmptyTrimmed: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension Date {
    /// "9:41 AM" today, "Tue" this week, "Sep 3" this year, else "9/3/25".
    var mailListStamp: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(self) { return "Yesterday" }
        if let days = calendar.dateComponents([.day], from: self, to: Date()).day, days < 7 { return formatted(.dateTime.weekday(.abbreviated)) }
        if calendar.isDate(self, equalTo: Date(), toGranularity: .year) { return formatted(.dateTime.month(.abbreviated).day()) }
        return formatted(date: .numeric, time: .omitted)
    }
}

/// Plain text with links made tappable. No HTML, no remote content.
func linkified(_ text: String, schemes: Set<String> = ["http", "https", "mailto"]) -> AttributedString {
    var attributed = AttributedString(text)
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return attributed }
    let ns = text as NSString
    for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        guard let url = match.url, let scheme = url.scheme?.lowercased(), schemes.contains(scheme),
              let range = Range(match.range, in: text), let lower = AttributedString.Index(range.lowerBound, within: attributed),
              let upper = AttributedString.Index(range.upperBound, within: attributed) else { continue }
        attributed[lower..<upper].link = url
    }
    return attributed
}

/// A link in a message that waits for a confirmation. Carried through `Text` as a private-scheme URL so the
/// `openURL` handler can tell it from a link that opens directly.
struct GuardedLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
    var domain: String { url.host ?? url.absoluteString }

    init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" || scheme == "mailto" else { return nil }
        self.url = url
    }

    init?(marker: URL) {
        guard let url = MessageLinks.confirmedTarget(of: marker) else { return nil }
        self.url = url
    }

    var marker: URL? {
        MessageLinks.confirmMarker(wrapping: url)
    }
}

/// Message text with its links. Links from a verified, trusted sender open on tap; every other http(s) link asks first.
/// A button-style link (short text, no URL in it) is bold so it reads as the action in the mail.
func messageAttributedString(_ parts: [MessagePart], direct: Bool) -> AttributedString {
    var result = AttributedString()
    for part in parts {
        switch part {
        case .text(let text):
            result += linkified(text, schemes: ["mailto"])
        case .link(let link):
            var run = AttributedString(link.text)
            if let url = URL(string: link.href) {
                if direct {
                    run.link = url
                } else if let marker = MessageLinks.confirmMarker(wrapping: url) {
                    run.link = marker
                } else {
                    run.link = url
                }
            }
            if link.button { run.inlinePresentationIntent = .stronglyEmphasized }
            result += run
        }
    }
    return result
}
