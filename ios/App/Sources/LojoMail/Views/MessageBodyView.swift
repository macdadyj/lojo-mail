import LojoMailCore
import SwiftUI
import UIKit

/// The open message, selectable so Jon can share a highlighted portion. Link taps use the same
/// confirmation as the rest of the reader. Nothing remote is loaded.
struct SelectableMessageBody: UIViewRepresentable {
    var attributed: AttributedString
    var accessibilityIdentifier: String
    var onSelection: (String) -> Void
    var onLink: (URL) -> Void

    func makeUIView(context: Context) -> SelfSizingTextView {
        let view = SelfSizingTextView()
        view.backgroundColor = .clear
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.textContainer.lineBreakMode = .byCharWrapping
        view.textContainer.widthTracksTextView = true
        view.textContainer.maximumNumberOfLines = 0
        view.dataDetectorTypes = []
        view.clipsToBounds = true
        view.font = UIFont.preferredFont(forTextStyle: .body)
        view.textColor = Theme.bodyTextUIColor
        view.tintColor = Theme.accentUIColor
        view.linkTextAttributes = [
            .foregroundColor: Theme.accentUIColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .vertical)
        view.accessibilityIdentifier = accessibilityIdentifier
        return view
    }

    func updateUIView(_ view: SelfSizingTextView, context: Context) {
        context.coordinator.onSelection = onSelection
        context.coordinator.onLink = onLink
        view.accessibilityIdentifier = accessibilityIdentifier
        view.font = UIFont.preferredFont(forTextStyle: .body)
        view.textColor = Theme.bodyTextUIColor
        let next = MessageBodyText.render(attributed)
        let style = view.traitCollection.userInterfaceStyle
        if view.attributedText.string != next.string || context.coordinator.appliedStyle != style {
            view.attributedText = next
            view.textColor = Theme.bodyTextUIColor
            context.coordinator.appliedStyle = style
            view.invalidateIntrinsicContentSize()
        }
        // A text view that is one accessibility element hides its links. Leaving it a container
        // when it has links lets a tap reach the same action VoiceOver and UI tests use.
        view.isAccessibilityElement = !Self.containsLink(next)
    }

    private static func containsLink(_ text: NSAttributedString) -> Bool {
        guard text.length > 0 else { return false }
        var found = false
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { value, _, stop in
            guard value != nil else { return }
            found = true
            stop.pointee = true
        }
        return found
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SelfSizingTextView, context: Context) -> CGSize? {
        guard let width = Self.proposedWidth(proposal, fallback: uiView.bounds.width) else { return nil }
        uiView.textContainer.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        let height = uiView.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height
        return CGSize(width: width, height: max(ceil(height), 1))
    }

    private static func proposedWidth(_ proposal: ProposedViewSize, fallback: CGFloat) -> CGFloat? {
        if let width = proposal.width, width.isFinite, width > 1 { return width }
        if fallback.isFinite, fallback > 1 { return fallback }
        return nil
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelection: onSelection, onLink: onLink)
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var onSelection: (String) -> Void
        var onLink: (URL) -> Void
        var appliedStyle: UIUserInterfaceStyle = .unspecified

        init(onSelection: @escaping (String) -> Void, onLink: @escaping (URL) -> Void) {
            self.onSelection = onSelection
            self.onLink = onLink
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            let range = textView.selectedRange
            guard range.length > 0, let text = textView.text, let swiftRange = Range(range, in: text) else {
                // Tapping Share resigns the field and drops the highlight before the menu is built.
                if textView.isFirstResponder { onSelection("") }
                return
            }
            onSelection(String(text[swiftRange]))
        }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            if case .link(let url) = textItem.content {
                onLink(url)
                return UIAction { _ in }
            }
            return defaultAction
        }
    }
}

enum MessageBodyText {
    static func render(_ source: AttributedString) -> NSAttributedString {
        let mutable = NSMutableAttributedString(attributedString: NSAttributedString(source))
        guard mutable.length > 0 else { return mutable }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = CGFloat(MailReading.bodyLineSpacing)
        // A tracking URL has no spaces. Word wrapping leaves it as one line, the text view
        // reports that width, and the thread scroll view stops scrolling vertically.
        style.lineBreakMode = .byCharWrapping
        let full = NSRange(location: 0, length: mutable.length)
        mutable.addAttribute(.paragraphStyle, value: style, range: full)
        mutable.enumerateAttribute(.link, in: full) { value, range, _ in
            let color: UIColor = value == nil ? Theme.bodyTextUIColor : Theme.accentUIColor
            mutable.addAttribute(.foregroundColor, value: color, range: range)
        }
        return mutable
    }
}

final class SelfSizingTextView: UITextView {
    private var laidOutWidth: CGFloat = 0

    override var intrinsicContentSize: CGSize {
        let width = bounds.width > 1 ? bounds.width : 320
        let height = sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height
        return CGSize(width: UIView.noIntrinsicMetric, height: max(ceil(height), 1))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        guard width > 1, abs(width - laidOutWidth) > 0.5 else { return }
        laidOutWidth = width
        textContainer.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        let next = sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)).height
        if abs(next - bounds.height) > 0.5 {
            invalidateIntrinsicContentSize()
        }
    }
}
