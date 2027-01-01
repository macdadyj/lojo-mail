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
        metrics.frame = CGRect(x: 0, y: 0, width: 4, height: 4)
    }
}

private struct HTMLWebRepresentable: UIViewRepresentable {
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
        context.coordinator.startObserving(webView)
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
        context.coordinator.uiTest = ProcessInfo.processInfo.arguments.contains("-LojoMailUITest")
        host.metrics.isAccessibilityElement = context.coordinator.uiTest
        host.metrics.accessibilityIdentifier = "mail.html.metrics.\(identifier)"
        context.coordinator.attachMetrics(host.metrics)
        if context.coordinator.uiTest, context.coordinator.publishedLine == nil {
            host.metrics.accessibilityLabel = context.coordinator.stageLine
        }
        view.overrideUserInterfaceStyle = interfaceStyle
        view.scrollView.pinchGestureRecognizer?.isEnabled = true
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
            context.coordinator.loadedKey = nil
            context.coordinator.publishedLine = nil
            context.coordinator.lastFitAt = 0
        }
        if view.bounds.width > 1,
           context.coordinator.loadedKey == key,
           abs(view.bounds.width - context.coordinator.measuredWidth) > 1 {
            context.coordinator.measuredWidth = view.bounds.width
            context.coordinator.scheduleMeasure(view)
        }
        guard context.coordinator.loadedKey != key else {
            // SwiftUI can recreate the host after the first fit. The new metrics
            // label starts empty, and returning here used to leave it at ready=0.
            if context.coordinator.publishedLine == nil, !view.isLoading {
                if context.coordinator.allowedDocumentLoad {
                    context.coordinator.scheduleMeasure(view)
                } else if context.coordinator.rulesReady {
                    context.coordinator.retryCancelledLoad(view)
                }
            }
            return
        }
        context.coordinator.loadedKey = key
        context.coordinator.publishedLine = nil
        context.coordinator.lastFitAt = 0
        context.coordinator.refits = 0
        context.coordinator.allowedDocumentLoad = false
        context.coordinator.loadRetries = 0
        context.coordinator.rulesReady = false
        context.coordinator.terminationReloads = 0
        let document = HTMLDocument.document(wrapping: html, appearance: scheme, inlineImages: inlineImages)
        context.coordinator.pendingDocument = document
        context.coordinator.noteStage("rules")
        let coordinator = context.coordinator
        // Load only after the blocking rules are on this web view. A lookup uses
        // an identifier fingerprinted from the current rule JSON.
        HTMLRuleList.prepare { list in
            guard coordinator.loadedKey == key else { return }
            guard let list else {
                coordinator.noteStage("rules-failed")
                coordinator.onFailure()
                return
            }
            view.configuration.userContentController.removeAllContentRuleLists()
            view.configuration.userContentController.add(list)
            coordinator.rulesReady = true
            coordinator.noteStage("load")
            view.loadHTMLString(document, baseURL: nil)
        }
    }

    static func dismantleUIView(_ host: HTMLHostView, coordinator: Coordinator) {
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
        var pendingDocument: String?
        var loadRetries = 0
        var rulesReady = false
        var terminationReloads = 0
        var stageLine = "stage=idle"
        private var measureGeneration = 0
        var measuredWidth: CGFloat = 0
        var refits = 0
        var uiTest = false
        weak var metricsLabel: UILabel?
        weak var webView: WKWebView?
        private var observing = false
        private var measureTask: Task<Void, Never>?
        private var measuring = false
        private var measureQueued = false
        private var lastJSON: [String: Any]?
        private var pinchWaitStarted: Date?
        var lastFitAt: TimeInterval = 0
        var publishedLine: String?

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

        func attachMetrics(_ label: UILabel) {
            metricsLabel = label
            if let publishedLine {
                label.accessibilityLabel = publishedLine
            } else if uiTest {
                label.accessibilityLabel = stageLine
            }
        }

        func noteStage(_ stage: String) {
            stageLine = "stage=\(stage)"
            guard uiTest, publishedLine == nil, let metricsLabel else { return }
            metricsLabel.accessibilityLabel = stageLine
        }

        func stopObserving() {
            measureGeneration += 1
            measureTask?.cancel()
            measureTask = nil
            measuring = false
            measureQueued = false
            guard observing, let webView else { return }
            webView.scrollView.removeObserver(self, forKeyPath: "contentSize")
            webView.scrollView.removeObserver(self, forKeyPath: "contentOffset")
            observing = false
        }

        nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
            let key = keyPath
            Task { @MainActor in
                guard key == "contentSize" || key == "contentOffset", let webView = self.webView else { return }
                self.scheduleMeasure(webView)
            }
        }

        func scheduleMeasure(_ webView: WKWebView) {
            measureQueued = true
            // Layout can change before WebKit has launched the content process.
            // Evaluating then times out after 5 seconds and leaves stage=evaluate,
            // even though the document has not finished loading. didFinish starts
            // the measure once the process is ready.
            guard allowedDocumentLoad else { return }
            // Keep the earlier stage. Overwriting it with measure hides whether
            // the load started or the script evaluation failed.
            if publishedLine == nil, stageLine == "stage=idle" { noteStage("measure") }
            // Content size changes can arrive faster than the 80 ms delay.
            // Cancelling the pending task on each change means the measure never starts.
            guard !measuring, measureTask == nil else { return }
            measureGeneration += 1
            let generation = measureGeneration
            measureTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 80_000_000)
                guard !Task.isCancelled else {
                    if measureGeneration == generation { measureTask = nil }
                    return
                }
                // Fitting or resizing while the reader is pinching cancels the zoom.
                // Wait until the touch ends, then measure. The wait is capped so a
                // stuck flag cannot leave the metrics label empty.
                if Self.readerInteracting(webView) {
                    let started = pinchWaitStarted ?? Date()
                    pinchWaitStarted = started
                    if Date().timeIntervalSince(started) < 4 {
                        if measureGeneration == generation { measureTask = nil }
                        scheduleMeasure(webView)
                        return
                    }
                }
                pinchWaitStarted = nil
                measuring = true
                measureQueued = false
                defer { measuring = false }
                await measure(webView)
                if measureGeneration == generation { measureTask = nil }
                if measureQueued {
                    scheduleMeasure(webView)
                }
            }
        }

        private static func pinchActive(_ webView: WKWebView) -> Bool {
            guard let state = webView.scrollView.pinchGestureRecognizer?.state else { return false }
            switch state {
            case .began, .changed:
                return true
            case .possible, .ended, .cancelled, .failed:
                return false
            @unknown default:
                return false
            }
        }

        /// A pinch can be in flight before zoomScale moves. Fitting then rewrites the page and drops the zoom.
        private static func readerInteracting(_ webView: WKWebView) -> Bool {
            let scroll = webView.scrollView
            if scroll.isTracking || scroll.isDragging || scroll.isZooming { return true }
            return pinchActive(webView)
        }

        private static func evaluate(_ script: String, in webView: WKWebView) async -> String? {
            // Stay on the main actor. A task-group child marked @MainActor fails the
            // Swift 6 region isolation checker, and evaluateJavaScript must run here.
            await withCheckedContinuation { continuation in
                let once = ScriptOnce(continuation)
                webView.evaluateJavaScript(script) { value, _ in
                    once.finish(Self.text(from: value))
                }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    once.finish(nil)
                }
            }
        }

        private static func text(from value: Any?) -> String? {
            if let text = value as? String { return text }
            if let text = value as? NSString { return text as String }
            return nil
        }

        private static func pinchName(_ webView: WKWebView) -> String {
            guard let state = webView.scrollView.pinchGestureRecognizer?.state else { return "none" }
            switch state {
            case .possible: return "possible"
            case .began: return "began"
            case .changed: return "changed"
            case .ended: return "ended"
            case .cancelled: return "cancelled"
            case .failed: return "failed"
            @unknown default: return "unknown"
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
                // loadHTMLString navigates to about:blank with the message HTML.
                // WebKit can deliver that policy check twice. Marking the document
                // loaded here made the second check cancel the load, and the
                // cancelled error was ignored, so the body stayed blank.
                decisionHandler(.allow)
            case .reader(let url, let allowDirectOpen):
                onLink(url, allowDirectOpen)
                decisionHandler(.cancel)
            case .ignore:
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            allowedDocumentLoad = true
            noteStage("finished")
            scheduleMeasure(webView)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            allowedDocumentLoad = false
            publishedLine = nil
            noteStage("terminated")
            guard rulesReady, terminationReloads < 1, let pendingDocument else {
                onFailure()
                return
            }
            terminationReloads += 1
            noteStage("load")
            webView.loadHTMLString(pendingDocument, baseURL: nil)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if Self.cancelled(error) {
                retryCancelledLoad(webView)
                return
            }
            onFailure()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if Self.cancelled(error) {
                retryCancelledLoad(webView)
                return
            }
            onFailure()
        }

        /// A cancelled first load leaves the card blank. Retry only after the blocking rules are installed.
        fileprivate func retryCancelledLoad(_ webView: WKWebView) {
            guard rulesReady, !allowedDocumentLoad, loadRetries < 1, let pendingDocument else { return }
            loadRetries += 1
            noteStage("load")
            webView.loadHTMLString(pendingDocument, baseURL: nil)
        }

        fileprivate func measure(_ webView: WKWebView) async {
            guard allowedDocumentLoad else { return }
            let zoomed = abs(webView.scrollView.zoomScale - 1) >= 0.05
            // The first fit has to run even if the scroll view still looks busy.
            // After that, stay read-only while the finger is down so fitScript cannot drop the pinch.
            if lastFitAt > 0, zoomed || Self.readerInteracting(webView) {
                let sample = await Self.evaluate(HTMLDocument.metricsScript, in: webView)
                if sample == nil { noteStage("evaluate") }
                let json = Self.object(sample) ?? lastJSON
                // A wide message can zoom before the first height lands. Keep the pinch, but
                // do not leave the web view at the 44pt placeholder once the document has a height.
                if height.wrappedValue <= 44, let measured = Self.points(json?["height"]), measured > 44 {
                    height.wrappedValue = measured
                }
                publish(json, webView: webView, keepImages: true)
                return
            }
            let value = await Self.evaluate(HTMLDocument.fitScript, in: webView)
            guard value != nil else {
                noteStage("evaluate")
                scheduleMeasure(webView)
                return
            }
            lastFitAt = Date().timeIntervalSince1970
            let json = Self.object(value)
            if Self.readerInteracting(webView) {
                lastJSON = json ?? lastJSON
                publish(lastJSON, webView: webView, keepImages: false)
                scheduleMeasure(webView)
                return
            }
            let textValue = await Self.evaluate("document.body ? document.body.innerText : ''", in: webView)
            if Self.readerInteracting(webView) {
                lastJSON = json ?? lastJSON
                publish(lastJSON, webView: webView, keepImages: false)
                scheduleMeasure(webView)
                return
            }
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
            if fitted >= 1, refits < 3 {
                refits += 1
                scheduleMeasure(webView)
            }
        }

        private func applyHeight(_ measured: CGFloat, webView: WKWebView) {
            let zoomed = abs(webView.scrollView.zoomScale - 1) >= 0.05
            // Pinching should not resize an already measured message. The placeholder height still has to grow.
            if zoomed && height.wrappedValue > 44 { return }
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
            let edges = (json?["edges"] as? String) ?? (lastJSON?["edges"] as? String) ?? "na"
            let images = Self.imageSummary(keepImages ? lastJSON?["images"] : json?["images"])
            let viewWidth = Self.points(json?["viewWidth"]) ?? boundsW
            let line = String(
                format: "ready=1 horizontal=%@ zoom=%.3f offsetX=%.1f contrast=%@ edges=%@ view=%.0f min=%.3f max=%.3f loading=%d tracking=%d zooming=%d pinch=%@ fitAt=%.3f images=%@",
                horizontal,
                zoom,
                offsetX,
                contrast,
                edges,
                viewWidth,
                webView.scrollView.minimumZoomScale,
                webView.scrollView.maximumZoomScale,
                webView.isLoading ? 1 : 0,
                webView.scrollView.isTracking ? 1 : 0,
                webView.scrollView.isZooming ? 1 : 0,
                Self.pinchName(webView),
                lastFitAt,
                images
            )
            publishedLine = line
            metricsLabel.accessibilityLabel = line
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

        private static func points(_ value: Any?) -> CGFloat? {
            if let number = value as? NSNumber { return CGFloat(truncating: number) }
            if let double = value as? Double { return CGFloat(double) }
            if let int = value as? Int { return CGFloat(int) }
            return nil
        }
    }
}

/// Compiles the mail content rule list once. Later messages look the compiled list up.
@MainActor
private enum HTMLRuleList {
    private static var cached: WKContentRuleList?
    private static var waiting: [(WKContentRuleList?) -> Void] = []
    private static var loading = false

    static func prepare(_ completion: @escaping (WKContentRuleList?) -> Void) {
        if let cached {
            completion(cached)
            return
        }
        waiting.append(completion)
        guard !loading else { return }
        loading = true
        guard let store = WKContentRuleListStore.default() else {
            finish(nil)
            return
        }
        store.lookUpContentRuleList(forIdentifier: HTMLDocument.ruleListIdentifier) { list, _ in
            Task { @MainActor in
                if let list {
                    finish(list)
                    return
                }
                store.compileContentRuleList(
                    forIdentifier: HTMLDocument.ruleListIdentifier,
                    encodedContentRuleList: HTMLDocument.contentRuleList
                ) { compiled, _ in
                    Task { @MainActor in
                        finish(compiled)
                    }
                }
            }
        }
    }

    private static func finish(_ list: WKContentRuleList?) {
        cached = list
        loading = false
        let callbacks = waiting
        waiting = []
        for callback in callbacks {
            callback(list)
        }
    }
}

/// Completes a JavaScript evaluation once, whether the script returns or the timeout wins.
private final class ScriptOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String?, Never>?

    init(_ continuation: CheckedContinuation<String?, Never>) {
        self.continuation = continuation
    }

    func finish(_ value: String?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
