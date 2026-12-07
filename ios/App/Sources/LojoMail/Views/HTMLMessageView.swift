import LojoMailCore
import SwiftUI
import UIKit
@preconcurrency import WebKit

/// HTML mail inside the message scroll view. JavaScript is off, remote images and other
/// subresources are blocked, and a tapped link is handed to the reader before it can leave the app.
struct HTMLMessageView: View {
    var html: String
    var plainText: String
    var identifier: String
    var onLink: (URL, Bool) -> Void
    var onFailure: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var height: CGFloat = 44

    private var paletteScheme: MailPalette.Scheme {
        switch colorScheme {
        case .light: .light
        case .dark: .dark
        @unknown default: .light
        }
    }

    var body: some View {
        HTMLWebRepresentable(
            html: html,
            scheme: paletteScheme,
            plainText: plainText,
            identifier: identifier,
            height: $height,
            onLink: onLink,
            onFailure: onFailure
        )
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .frame(height: max(height, 1))
        .clipped()
    }
}

private struct HTMLWebRepresentable: UIViewRepresentable {
    var html: String
    var scheme: MailPalette.Scheme
    var plainText: String
    var identifier: String
    @Binding var height: CGFloat
    var onLink: (URL, Bool) -> Void
    var onFailure: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(height: $height, onLink: onLink, onFailure: onFailure)
    }

    func makeUIView(context: Context) -> WKWebView {
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = false
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences = preferences
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.scrollView.bounces = false
        view.scrollView.alwaysBounceHorizontal = false
        view.scrollView.alwaysBounceVertical = false
        view.scrollView.showsHorizontalScrollIndicator = false
        view.scrollView.showsVerticalScrollIndicator = false
        view.scrollView.isDirectionalLockEnabled = true
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.backgroundColor = .clear
        view.clipsToBounds = true
        view.allowsLinkPreview = false
        // A label on the web view is what UI tests and VoiceOver read. Leaving it as a
        // container (not a single accessibility element) keeps the WebKit element type.
        view.isAccessibilityElement = false
        view.accessibilityLabel = "Loading message"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: WKWebView, context: Context) -> CGSize? {
        guard let width = Self.proposedWidth(proposal, fallback: uiView.bounds.width) else { return nil }
        let height = max(context.coordinator.height.wrappedValue, 1)
        return CGSize(width: width, height: height)
    }

    /// The thread scroll view sometimes proposes an infinite width. A tracking URL's
    /// document then reports that width and the message can no longer scroll vertically.
    private static func proposedWidth(_ proposal: ProposedViewSize, fallback: CGFloat) -> CGFloat? {
        if let width = proposal.width, width.isFinite, width > 1 { return width }
        if fallback.isFinite, fallback > 1 { return fallback }
        return nil
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.height = $height
        context.coordinator.onLink = onLink
        context.coordinator.onFailure = onFailure
        context.coordinator.plainText = plainText
        view.overrideUserInterfaceStyle = interfaceStyle
        view.accessibilityIdentifier = identifier
        let spoken = MessageLinks.spokenText(plainText)
        if view.accessibilityLabel == "Loading message", !spoken.isEmpty {
            view.accessibilityLabel = spoken
            view.accessibilityValue = spoken
        }
        let key = "\(scheme.rawValue)\n\(html)"
        if view.bounds.width > 1,
           context.coordinator.loadedKey == key,
           abs(view.bounds.width - context.coordinator.measuredWidth) > 1 {
            context.coordinator.measuredWidth = view.bounds.width
            Task { await context.coordinator.measure(view) }
        }
        guard context.coordinator.loadedKey != key else { return }
        context.coordinator.loadedKey = key
        context.coordinator.allowedDocumentLoad = false
        let document = HTMLDocument.document(wrapping: html)
        let coordinator = context.coordinator
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: HTMLDocument.ruleListIdentifier,
            encodedContentRuleList: HTMLDocument.contentRuleList
        ) { list, _ in
            Task { @MainActor in
                guard coordinator.loadedKey == key else { return }
                if let list {
                    view.configuration.userContentController.removeAllContentRuleLists()
                    view.configuration.userContentController.add(list)
                }
                view.loadHTMLString(document, baseURL: nil)
            }
        }
    }

    private var interfaceStyle: UIUserInterfaceStyle {
        switch scheme {
        case .light: .light
        case .dark: .dark
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var height: Binding<CGFloat>
        var onLink: (URL, Bool) -> Void
        var onFailure: () -> Void
        var plainText = ""
        var loadedKey: String?
        var allowedDocumentLoad = false
        var measuredWidth: CGFloat = 0

        init(height: Binding<CGFloat>, onLink: @escaping (URL, Bool) -> Void, onFailure: @escaping () -> Void) {
            self.height = height
            self.onLink = onLink
            self.onFailure = onFailure
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let decision = HTMLNavigation.decide(
                url: navigationAction.request.url,
                kind: Self.kind(navigationAction.navigationType),
                frame: Self.frame(navigationAction),
                documentLoaded: allowedDocumentLoad
            )
            switch decision {
            case .loadDocument:
                allowedDocumentLoad = true
                decisionHandler(.allow)
            case .reader(let url, let allowDirectOpen):
                onLink(url, allowDirectOpen)
                decisionHandler(.cancel)
            case .ignore:
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { await measure(webView) }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            guard !Self.cancelled(error) else { return }
            onFailure()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard !Self.cancelled(error) else { return }
            onFailure()
        }

        fileprivate func measure(_ webView: WKWebView) async {
            let heightValue = try? await webView.evaluateJavaScript(
                "Math.ceil(Math.max(document.body ? document.body.scrollHeight : 0, document.documentElement.scrollHeight))"
            )
            let textValue = try? await webView.evaluateJavaScript("document.body ? document.body.innerText : ''")
            if let measured = Self.points(heightValue), measured > 1 {
                height.wrappedValue = measured
            } else if webView.scrollView.contentSize.height > 1 {
                height.wrappedValue = webView.scrollView.contentSize.height
            }
            let rendered = (textValue as? String)?
                .replacingOccurrences(of: "\u{00AD}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let label = (rendered?.isEmpty == false ? rendered : nil) ?? MessageLinks.spokenText(plainText)
            if !label.isEmpty {
                webView.accessibilityLabel = label
                webView.accessibilityValue = label
            }
            measuredWidth = webView.bounds.width
        }

        private static func kind(_ type: WKNavigationType) -> HTMLNavigation.Kind {
            switch type {
            case .linkActivated: .linkActivated
            case .formSubmitted: .formSubmitted
            case .formResubmitted: .formResubmitted
            case .backForward: .backForward
            case .reload: .reload
            case .other: .other
            @unknown default: .other
            }
        }

        /// A nil target frame is `target=_blank`. Anything that is not the main frame is a subframe.
        private static func frame(_ action: WKNavigationAction) -> HTMLNavigation.Frame {
            guard let target = action.targetFrame else { return .blank }
            return target.isMainFrame ? .main : .sub
        }

        private static func cancelled(_ error: Error) -> Bool {
            let ns = error as NSError
            return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
        }

        private static func points(_ value: Any?) -> CGFloat? {
            if let number = value as? NSNumber { return CGFloat(truncating: number) }
            if let double = value as? Double { return CGFloat(double) }
            if let int = value as? Int { return CGFloat(int) }
            return nil
        }
    }
}
