import LojoMailCore
import SwiftUI
import UIKit
@preconcurrency import WebKit

/// HTML mail inside the message scroll view. JavaScript in the message stays off.
/// Remote https images and inline cid pictures are shown. A tapped link is handed to the reader.
struct HTMLMessageView: View {
    var html: String
    var plainText: String
    var identifier: String
    var inlineImages: [HTMLInlineImage] = []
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
            inlineImages: inlineImages,
            height: $height,
            onLink: onLink,
            onFailure: onFailure
        )
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .frame(height: max(height, 1))
        .clipped()
    }
}

private final class HTMLHostView: UIView {
    let webView: WKWebView
    let metrics = UILabel()
    var onLayout: ((CGFloat) -> Void)?

    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: .zero)
        metrics.isUserInteractionEnabled = false
        metrics.font = .systemFont(ofSize: 1)
        metrics.textColor = .clear
        metrics.numberOfLines = 1
        addSubview(webView)
        addSubview(metrics)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        webView.frame = bounds
        // A 4pt label is dropped from the accessibility tree, and on a tall phone
        // it sits above the visible part of the message. Keep a strip the tree can see.
        let strip = min(max(bounds.height, 44), 44)
        metrics.frame = CGRect(x: 0, y: 0, width: max(bounds.width, 44), height: strip)
        onLayout?(bounds.width)
    }
}

private struct HTMLWebRepresentable: UIViewRepresentable {
    /// The content-rule compile is async. Waiting on it for every message leaves the
    /// metrics strip at its placeholder when the callback is slow.
    private static var cachedRuleList: WKContentRuleList?

    var html: String
    var scheme: MailPalette.Scheme
    var plainText: String
    var identifier: String
    var inlineImages: [HTMLInlineImage]
    @Binding var height: CGFloat
    var onLink: (URL, Bool) -> Void
    var onFailure: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(height: $height, onLink: onLink, onFailure: onFailure)
    }

    func makeUIView(context: Context) -> HTMLHostView {
        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = false
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences = preferences
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = true
        webView.scrollView.bounces = true
        webView.scrollView.bouncesZoom = true
        webView.scrollView.alwaysBounceHorizontal = false
        webView.scrollView.alwaysBounceVertical = false
        webView.scrollView.showsHorizontalScrollIndicator = true
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.isDirectionalLockEnabled = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.pinchGestureRecognizer?.isEnabled = true
        webView.clipsToBounds = true
        webView.allowsLinkPreview = false
        webView.isAccessibilityElement = false
        webView.accessibilityLabel = "Loading message"
        webView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        webView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let host = HTMLHostView(webView: webView)
        host.clipsToBounds = true
        host.backgroundColor = .clear
        let coordinator = context.coordinator
        host.onLayout = { [weak coordinator] width in
            coordinator?.noteWidth(width)
        }
        coordinator.startObserving(webView)
        return host
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: HTMLHostView, context: Context) -> CGSize? {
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

    func updateUIView(_ host: HTMLHostView, context: Context) {
        let view = host.webView
        context.coordinator.height = $height
        context.coordinator.onLink = onLink
        context.coordinator.onFailure = onFailure
        context.coordinator.plainText = plainText
        context.coordinator.metricsLabel = host.metrics
        context.coordinator.uiTest = ProcessInfo.processInfo.arguments.contains("-LojoMailUITest")
        host.metrics.isAccessibilityElement = context.coordinator.uiTest
        host.metrics.accessibilityIdentifier = "mail.html.metrics.\(identifier)"
        // SwiftUI can hand this representable a new label after the page was
        // already measured. Put the published line back, or the test keeps
        // reading the placeholder.
        context.coordinator.republishMetrics()
        view.overrideUserInterfaceStyle = interfaceStyle
        view.accessibilityIdentifier = identifier
        let spoken = MessageLinks.spokenText(plainText)
        if view.accessibilityLabel == "Loading message", !spoken.isEmpty {
            view.accessibilityLabel = spoken
            view.accessibilityValue = spoken
        }
        let imageKey = inlineImages.map { "\($0.contentId):\($0.base64.count)" }.joined(separator: "|")
        let key = "\(scheme.rawValue)\n\(imageKey)\n\(html)"
        if context.coordinator.webView !== view {
            context.coordinator.stopObserving()
            context.coordinator.startObserving(view)
            view.navigationDelegate = context.coordinator
            context.coordinator.loadedKey = nil
        }
        if view.bounds.width > 1,
           context.coordinator.loadedKey == key,
           abs(view.bounds.width - context.coordinator.measuredWidth) > 1 {
            context.coordinator.measuredWidth = view.bounds.width
            context.coordinator.scheduleMeasure(view)
        }
        if context.coordinator.uiTest,
           context.coordinator.loadedKey == key,
           context.coordinator.publishedLine == nil {
            context.coordinator.scheduleMeasure(view)
        }
        guard context.coordinator.loadedKey != key else { return }
        context.coordinator.loadedKey = key
        context.coordinator.refits = 0
        context.coordinator.publishedLine = nil
        context.coordinator.lastContrast = "pending"
        context.coordinator.allowedDocumentLoad = false
        context.coordinator.republishMetrics()
        let document = HTMLDocument.document(wrapping: html, appearance: scheme, inlineImages: inlineImages)
        let coordinator = context.coordinator
        if let list = Self.cachedRuleList {
            view.configuration.userContentController.removeAllContentRuleLists()
            view.configuration.userContentController.add(list)
            view.loadHTMLString(document, baseURL: nil)
            return
        }
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: HTMLDocument.ruleListIdentifier,
            encodedContentRuleList: HTMLDocument.contentRuleList
        ) { list, _ in
            Task { @MainActor in
                guard coordinator.loadedKey == key else { return }
                if let list {
                    Self.cachedRuleList = list
                    view.configuration.userContentController.removeAllContentRuleLists()
                    view.configuration.userContentController.add(list)
                }
                view.loadHTMLString(document, baseURL: nil)
            }
        }
    }

    static func dismantleUIView(_ host: HTMLHostView, coordinator: Coordinator) {
        host.onLayout = nil
        coordinator.cancelMeasure()
        coordinator.stopObserving()
    }

    private var interfaceStyle: UIUserInterfaceStyle {
        let policy = HTMLDocument.colorPolicy(for: html, appearance: scheme)
        return policy.prefersDarkInterface ? .dark : .light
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
        var refits = 0
        var uiTest = false
        var lastContrast = "pending"
        var publishedLine: String?
        private var lastMeasureAt = Date.distantPast
        weak var metricsLabel: UILabel?
        private(set) weak var webView: WKWebView?
        private var observing = false
        private var measureTask: Task<Void, Never>?
        private var needsMeasure = false
        private var lastJSON: [String: Any]?

        init(height: Binding<CGFloat>, onLink: @escaping (URL, Bool) -> Void, onFailure: @escaping () -> Void) {
            self.height = height
            self.onLink = onLink
            self.onFailure = onFailure
        }

        func startObserving(_ webView: WKWebView) {
            if observing, self.webView === webView { return }
            if observing { stopObserving() }
            self.webView = webView
            webView.scrollView.addObserver(self, forKeyPath: "contentSize", options: .new, context: nil)
            webView.scrollView.addObserver(self, forKeyPath: "contentOffset", options: .new, context: nil)
            observing = true
        }

        func stopObserving() {
            guard observing, let webView else {
                observing = false
                return
            }
            webView.scrollView.removeObserver(self, forKeyPath: "contentSize")
            webView.scrollView.removeObserver(self, forKeyPath: "contentOffset")
            observing = false
        }

        func cancelMeasure() {
            measureTask?.cancel()
            measureTask = nil
            needsMeasure = false
        }

        func republishMetrics() {
            guard uiTest, let metricsLabel else { return }
            let line = publishedLine ?? "ready=0 contrast=pending"
            metricsLabel.accessibilityLabel = line
            metricsLabel.accessibilityValue = line
            metricsLabel.text = line
        }

        nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
            let key = keyPath
            Task { @MainActor in
                guard key == "contentSize" || key == "contentOffset", let webView = self.webView else { return }
                self.scheduleMeasure(webView)
            }
        }

        func noteWidth(_ width: CGFloat) {
            guard uiTest, width > 1, let webView else { return }
            if lastContrast == "pass", abs(width - measuredWidth) <= 1 { return }
            // Layout runs many times a second. Cancelling the queued measure
            // here means it never starts, and the test stays on ready=0.
            scheduleMeasure(webView)
        }

        func scheduleMeasure(_ webView: WKWebView) {
            // Content size changes every frame while the page lays out. Cancelling
            // the queued measure on each of those changes means it never runs.
            // A request that arrives during a measure has to run afterward:
            // measure() asks for another pass before this task clears measureTask.
            if measureTask != nil {
                needsMeasure = true
                return
            }
            measureTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 80_000_000)
                guard !Task.isCancelled else {
                    measureTask = nil
                    return
                }
                needsMeasure = false
                await measure(webView)
                measureTask = nil
                let waiting = uiTest && publishedLine == nil
                if needsMeasure || waiting, refits < 16 {
                    refits += 1
                    scheduleMeasure(webView)
                }
            }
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
            scheduleMeasure(webView)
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
            lastMeasureAt = Date()
            if abs(webView.scrollView.zoomScale - 1) >= 0.05 {
                let zoomed = await evaluate(webView, HTMLDocument.metricsScript)
                publish(Self.object(zoomed) ?? lastJSON, webView: webView, keepImages: true)
                // A pan can finish after this sample. Measure once more so the offset catches up.
                if uiTest, zoomed == nil || needsMeasure {
                    scheduleMeasure(webView)
                }
                return
            }
            let value = await evaluate(webView, HTMLDocument.fitScript)
            let json = Self.object(value)
            let textValue = await evaluate(webView, "document.body ? document.body.innerText : ''")
            if let measured = Self.points(json?["height"]), measured > 1 {
                applyHeight(measured, webView: webView)
            } else if webView.scrollView.contentSize.height > 1 {
                applyHeight(webView.scrollView.contentSize.height, webView: webView)
            }
            let rendered = textValue?
                .replacingOccurrences(of: "\u{00AD}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let label = (rendered?.isEmpty == false ? rendered : nil) ?? MessageLinks.spokenText(plainText)
            if !label.isEmpty {
                webView.accessibilityLabel = label
                webView.accessibilityValue = label
            }
            lastJSON = json ?? lastJSON
            publish(lastJSON, webView: webView, keepImages: false)
            measuredWidth = webView.bounds.width
            let fitted = Self.points(json?["fitted"]) ?? 0
            let settled = webView.bounds.width > 1 && lastContrast == "pass" && fitted >= 1
            if !settled, refits < 12 {
                refits += 1
                scheduleMeasure(webView)
            }
        }

        private func applyHeight(_ measured: CGFloat, webView: WKWebView) {
            guard abs(webView.scrollView.zoomScale - 1) < 0.05 else { return }
            guard abs(measured - height.wrappedValue) > 1 else { return }
            height.wrappedValue = measured
        }

        private func publish(_ json: [String: Any]?, webView: WKWebView, keepImages: Bool) {
            guard uiTest, let metricsLabel else { return }
            let scriptZoom = Self.points(json?["scale"]) ?? 1
            let zoom = max(webView.scrollView.zoomScale, scriptZoom)
            let scriptOffset = Self.points(json?["offsetLeft"]) ?? 0
            let offsetX = max(webView.scrollView.contentOffset.x, scriptOffset)
            let contentW = webView.scrollView.contentSize.width
            let boundsW = webView.scrollView.bounds.width
            let horizontal = contentW > boundsW + 2 ? "scroll" : "fit"
            let contrast = (json?["contrast"] as? String) ?? (lastJSON?["contrast"] as? String) ?? "pending"
            lastContrast = contrast
            let edges = (json?["edges"] as? String) ?? (lastJSON?["edges"] as? String) ?? "na"
            let images = Self.imageSummary(keepImages ? lastJSON?["images"] : json?["images"])
            let viewWidth = Self.points(json?["viewWidth"]) ?? boundsW
            let line = String(
                format: "ready=1 horizontal=%@ zoom=%.3f offsetX=%.1f contrast=%@ edges=%@ view=%.0f images=%@",
                horizontal, zoom, offsetX, contrast, edges, viewWidth, images
            )
            publishedLine = line
            metricsLabel.accessibilityLabel = line
            metricsLabel.accessibilityValue = line
            metricsLabel.text = line
        }

        /// A stuck evaluation leaves the metrics strip on its placeholder until the job times out.
        /// The scripts return strings. Passing the raw JavaScript value across the continuation is a data race under Swift 6.
        private func evaluate(_ webView: WKWebView, _ script: String) async -> String? {
            await withCheckedContinuation { continuation in
                let box = ResumeBox(continuation)
                webView.evaluateJavaScript(script) { value, _ in
                    if let text = value as? String {
                        box.resume(text)
                    } else if let text = value as? NSString {
                        box.resume(text as String)
                    } else {
                        box.resume(nil)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    box.resume(nil)
                }
            }
        }

        private static func imageSummary(_ value: Any?) -> String {
            let list: [[String: Any]]
            if let typed = value as? [[String: Any]] {
                list = typed
            } else if let raw = value as? [Any] {
                list = raw.compactMap { $0 as? [String: Any] }
            } else {
                list = []
            }
            guard !list.isEmpty else { return "-" }
            return list.map { item in
                let id = item["id"] as? String ?? "?"
                let w = Int(points(item["w"]) ?? 0)
                let h = Int(points(item["h"]) ?? 0)
                let nw = points(item["nw"]) ?? 0
                let nh = points(item["nh"]) ?? 0
                let aspect: String
                if nw > 0, nh > 0, w > 0, h > 0 {
                    let expected = nw / nh
                    let actual = Double(w) / Double(h)
                    aspect = abs(actual - expected) < 0.15 ? "ok" : "bad"
                } else {
                    aspect = "wait"
                }
                return "\(id):\(w)x\(h):\(aspect)"
            }.joined(separator: ",")
        }

        private static func object(_ value: Any?) -> [String: Any]? {
            let data: Data?
            if let text = value as? String {
                data = Data(text.utf8)
            } else if let text = value as? NSString {
                data = Data((text as String).utf8)
            } else {
                data = nil
            }
            guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return json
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

        private final class ResumeBox: @unchecked Sendable {
            private var continuation: CheckedContinuation<String?, Never>?
            private let lock = NSLock()

            init(_ continuation: CheckedContinuation<String?, Never>) {
                self.continuation = continuation
            }

            func resume(_ value: String?) {
                lock.lock()
                let pending = continuation
                continuation = nil
                lock.unlock()
                pending?.resume(returning: value)
            }
        }

        private static func points(_ value: Any?) -> CGFloat? {
            if let number = value as? NSNumber { return CGFloat(truncating: number) }
            if let double = value as? Double { return CGFloat(double) }
            if let int = value as? Int { return CGFloat(int) }
            return nil
        }
    }
}
