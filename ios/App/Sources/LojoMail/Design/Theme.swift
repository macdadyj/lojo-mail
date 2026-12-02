import LojoMailCore
import SwiftUI
import UIKit

enum Theme {
    /// Teal, a shade lighter in dark mode so body-size text keeps 4.5:1 on grouped cards (#1C1C1E) and a shade
    /// darker in light mode for the same on white.
    static let accentUIColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.28, green: 0.76, blue: 0.78, alpha: 1)
            : UIColor(red: 0.02, green: 0.42, blue: 0.46, alpha: 1)
    }
    static let accent = Color(uiColor: accentUIColor)
    static let unread = Color(red: 0.16, green: 0.47, blue: 0.96)
    static let star = Color.orange
    static let danger = Color.red
    /// SI (Super Intelligence). Never labeled "AI" in the interface.
    static let si = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.72, green: 0.58, blue: 0.98, alpha: 1)
            : UIColor(red: 0.42, green: 0.28, blue: 0.72, alpha: 1)
    })
    static let ai = si

    static let cardRadius: CGFloat = 18
    static let spring = Animation.spring(duration: 0.34, bounce: 0.12)

    static func avatarColor(for email: String) -> Color {
        let palette: [Color] = [.teal, .indigo, .orange, .pink, .green, .blue, .purple, .brown, .cyan, .mint]
        let sum = email.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[sum % palette.count]
    }
}

struct Chip: View {
    var text: String
    var systemImage: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text)
        }
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(tint)
        .background(tint.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

struct Avatar: View {
    var address: Address
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 38

    private var initials: String {
        let source = address.name?.nonEmptyTrimmed ?? address.email
        let parts = source.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "@" || $0 == "_" }).prefix(2)
        return parts.compactMap(\.first).map { String($0).uppercased() }.joined()
    }

    var body: some View {
        Text(initials.isEmpty ? "?" : initials)
            .font(.system(size: size * 0.36, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.avatarColor(for: address.email).gradient, in: Circle())
            .accessibilityHidden(true)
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
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.05)))
    }
}

struct ToastView: View {
    var toast: Toast
    var onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.systemImage)
            Text(toast.text).font(.subheadline.weight(.medium)).lineLimit(2)
            Spacer(minLength: 8)
            if toast.undo != nil {
                Button("Undo", action: onUndo).font(.subheadline.weight(.bold))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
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
    var tint: Color = .secondary

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.footnote.weight(.medium))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
    static let scheme = "lojo-confirm"

    let url: URL
    var id: String { url.absoluteString }
    var domain: String { url.host ?? url.absoluteString }

    init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        self.url = url
    }

    init?(marker: URL) {
        guard marker.scheme == Self.scheme,
              let target = URLComponents(url: marker, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "u" })?.value,
              let url = URL(string: target) else { return nil }
        self.init(url: url)
    }

    var marker: URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "u", value: url.absoluteString)]
        return components.url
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
                run.link = direct ? url : (GuardedLink(url: url)?.marker ?? nil)
            }
            if link.button { run.inlinePresentationIntent = .stronglyEmphasized }
            result += run
        }
    }
    return result
}
