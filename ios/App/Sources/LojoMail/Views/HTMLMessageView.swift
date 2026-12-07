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
        let view = HTMLWebView(frame: .zero, configuration: config)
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
        private var linkControls: [HTMLLinkControl] = []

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
            let boxes = Self.linkBoxes(try? await webView.evaluateJavaScript(Self.linkScript))
            installLinks(boxes, on: webView, summary: label)
        }

        /// WebKit's own link elements do not navigate when JavaScript is off, so a VoiceOver or UI-test
        /// tap never reaches the reader. These controls sit on the anchors and use the same callback.
        /// A finger tap here is a real tap, so a trusted sender may still open immediately.
        private func installLinks(_ boxes: [LinkBox], on webView: WKWebView, summary: String) {
            linkControls.forEach { $0.removeFromSuperview() }
            linkControls = boxes.compactMap { box in
                guard let url = URL(string: box.href), Self.tappable(url) else { return nil }
                let control = HTMLLinkControl(frame: box.rect)
                control.accessibilityLabel = box.text.isEmpty ? (url.host ?? url.absoluteString) : box.text
                control.onTap = { [weak self] url in
                    self?.onLink(url, true)
                }
                webView.addSubview(control)
                return control
            }
            let text = UIAccessibilityElement(accessibilityContainer: webView)
            text.accessibilityLabel = summary
            text.accessibilityValue = summary
            text.accessibilityFrameInContainerSpace = CGRect(origin: .zero, size: webView.bounds.size)
            // Links stay the hittable elements. The summary is the message text for VoiceOver.
            var elements: [Any] = linkControls
            if !summary.isEmpty { elements.append(text) }
            webView.accessibilityElements = elements
        }

        private static func tappable(_ url: URL) -> Bool {
            switch url.scheme?.lowercased() {
            case "http", "https", "mailto": true
            default: false
            }
        }

        private static let linkScript = """
        (function() {
          var nodes = document.querySelectorAll('a[href]');
          var out = [];
          for (var i = 0; i < nodes.length; i++) {
            var link = nodes[i];
            var rect = link.getBoundingClientRect();
            if (rect.width < 1 || rect.height < 1) continue;
            var text = (link.innerText || '').replace(/\\s+/g, ' ').trim();
            out.push({href: link.getAttribute('href') || '', text: text, x: rect.left, y: rect.top, w: rect.width, h: rect.height});
          }
          return JSON.stringify(out);
        })()
        """

        private static func linkBoxes(_ value: Any?) -> [LinkBox] {
            let raw: String?
            if let string = value as? String {
                raw = string
            } else if let string = value as? NSString {
                raw = string as String
            } else {
                raw = nil
            }
            guard let raw, let data = raw.data(using: .utf8),
                  let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            return rows.compactMap { row in
                guard let href = row["href"] as? String, !href.isEmpty else { return nil }
                let text = row["text"] as? String ?? ""
                func number(_ key: String) -> CGFloat {
                    if let number = row[key] as? NSNumber { return CGFloat(truncating: number) }
                    if let double = row[key] as? Double { return CGFloat(double) }
                    return 0
                }
                let width = number("w")
                let height = number("h")
                guard width > 1, height > 1 else { return nil }
                return LinkBox(href: href, text: text, rect: CGRect(x: number("x"), y: number("y"), width: width, height: max(height, 22)))
            }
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

private struct LinkBox {
    var href: String
    var text: String
    var rect: CGRect
}

/// A clear control over one anchor. WebKit does not turn an accessibility tap into a navigation
/// while page JavaScript is off, so the tap is handled here and still goes through the link guard.
/// WKWebView's own hit testing can ignore controls placed over the page. These anchors have to win
/// so a tap reaches the link guard while page JavaScript stays off.
private final class HTMLWebView: WKWebView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        for subview in subviews.reversed() {
            guard let control = subview as? HTMLLinkControl, control.isUserInteractionEnabled, !control.isHidden else { continue }
            let local = control.convert(point, from: self)
            if control.point(inside: local, with: event) {
                return control
            }
        }
        return super.hitTest(point, with: event)
    }
}

private final class HTMLLinkControl: UIControl {
    var url: URL?
    var onTap: ((URL) -> Void)?
    private let tap = UITapGestureRecognizer()
    private let longPress = UILongPressGestureRecognizer()
    private var startInWindow: CGPoint?
    private var beganAt: TimeInterval = 0
    private var moved = false
    private var armed = false
    /// A finger that travels farther than this is a scroll, not a tap.
    private let maxTravel: CGFloat = 12
    /// At least this long is a long press, which must not open the link.
    private let maxTapDuration: TimeInterval = 0.4

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .link
        backgroundColor = .clear
        isUserInteractionEnabled = true
        tap.addTarget(self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        longPress.minimumPressDuration = maxTapDuration
        longPress.allowableMovement = maxTravel
        longPress.cancelsTouchesInView = false
        // The tap waits until a hold fails. It does not wait on the scroll pan: that pan
        // stays possible through a stationary tap and would swallow every one. Movement
        // still fails the tap, and a pan is free to scroll because neither recognizer cancels touches.
        tap.require(toFail: longPress)
        addGestureRecognizer(longPress)
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let web = superview as? WKWebView, web.scrollView.panGestureRecognizer.isEnabled else { return }
        tap.require(toFail: web.scrollView.panGestureRecognizer)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        startInWindow = touches.first?.location(in: nil)
        beganAt = touches.first?.timestamp ?? 0
        moved = false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        guard let start = startInWindow, let point = touches.first?.location(in: nil) else { return }
        if hypot(point.x - start.x, point.y - start.y) > maxTravel { moved = true }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        let duration = (touches.first?.timestamp ?? beganAt) - beganAt
        let inside = touches.first.map { bounds.contains($0.location(in: self)) } ?? false
        // Touch-up inside, after little or no movement, and not a long press.
        // touchesCancelled (the scroll view took the pan) does not reach here.
        if !moved, inside, duration >= 0, duration < maxTapDuration {
            fire()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        moved = true
    }

    override func accessibilityActivate() -> Bool {
        fire()
        return true
    }

    @objc private func tapped() {
        fire()
    }

    private func fire() {
        guard !armed, let url else { return }
        armed = true
        onTap?(url)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.armed = false
        }
    }
}
