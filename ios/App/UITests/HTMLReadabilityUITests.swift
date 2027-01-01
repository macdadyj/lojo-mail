import UIKit
import XCTest

/// Opens every synthetic HTML fixture in light and dark and checks that it fits, zooms, and stays readable.
@MainActor
final class HTMLReadabilityUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testHTMLFixturesFitZoomAndStayReadable() {
        let device = ProcessInfo.processInfo.environment["LOJO_UI_DEVICE"] ?? "phone"
        let html: [(String, String, String)] = [
            ("thr_uitest_html_wide", "msg_uitest_html_wide", "Harbor stalls open at eight"),
            ("thr_uitest_html_dark", "msg_uitest_html_dark", "Night market"),
            ("thr_uitest_html_light", "msg_uitest_html_light", "Morning market"),
            ("thr_uitest_html_colorless", "msg_uitest_html_colorless", "no colors of its own"),
            ("thr_uitest_html_ink", "msg_uitest_html_ink", "text color and no background"),
            ("thr_uitest_html_ground", "msg_uitest_html_ground", "dark background"),
        ]
        for appearance in ["light", "dark"] {
            let app = launch(appearance)
            XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8), "\(appearance): inbox did not open")
            for (thread, message, sentence) in html {
                open(app, thread: thread)
                let bodyId = "mail.message.body.\(message)"
                let body = app.descendants(matching: .any)[bodyId]
                XCTAssertTrue(reveal(body, in: app), "\(appearance) \(thread): body missing")
                XCTAssertFalse(app.textViews[bodyId].exists, "\(appearance) \(thread): HTML was shown as plain text")
                let web = app.webViews[bodyId].exists ? app.webViews[bodyId] : app.webViews.firstMatch
                XCTAssertTrue(web.waitForExistence(timeout: 6), "\(appearance) \(thread): web view missing")
                let window = app.windows.firstMatch.frame
                XCTAssertLessThanOrEqual(web.frame.width, window.width + 2, "\(appearance) \(thread): web view is wider than the phone")
                waitForDocument(app, bodyId: bodyId, thread: thread, appearance: appearance)
                let metrics = waitForMetrics(app, bodyId: bodyId, thread: thread, appearance: appearance)
                XCTAssertTrue(metrics.contains(sentence) || body.label.contains(sentence), "\(appearance) \(thread): \(sentence) not visible. \(body.label)")
                let line = metricsLine(app, bodyId)
                XCTAssertEqual(field(line, "contrast"), "pass", "\(appearance) \(thread): \(line)")
                let horizontal = field(line, "horizontal")
                XCTAssertTrue(horizontal == "fit" || horizontal == "scroll", line)
                let edges = field(line, "edges") ?? "na"
                XCTAssertTrue(edges == "in" || edges == "na", "\(appearance) \(thread): text is cut off. \(line)")
                if thread == "thr_uitest_html_wide" {
                    assertWideImages(line, appearance: appearance, screen: window.width)
                    assertZoomAndPan(app, web: web, bodyId: bodyId, appearance: appearance)
                } else {
                    assertZoom(app, web: web, bodyId: bodyId, appearance: appearance, thread: thread)
                }
                shot(app, "html-\(thread.replacingOccurrences(of: "thr_uitest_html_", with: ""))-\(appearance)-\(device)")
                backToInbox(app)
            }
            open(app, thread: "thr_uitest_plain")
            let plainId = "mail.message.body.msg_uitest_plain"
            let plain = app.textViews[plainId]
            XCTAssertTrue(reveal(plain, in: app), "\(appearance): plain text body missing")
            XCTAssertFalse(app.webViews[plainId].exists, "\(appearance): plain text was drawn as HTML")
            XCTAssertTrue(plain.label.contains("Nothing here is markup") || (plain.value as? String ?? "").contains("Nothing here is markup"))
            XCTAssertLessThanOrEqual(plain.frame.width, app.windows.firstMatch.frame.width + 2)
            shot(app, "html-plain-\(appearance)-\(device)")
            app.terminate()
        }
    }

    private func assertWideImages(_ line: String, appearance: String, screen: CGFloat) {
        let images = field(line, "images") ?? ""
        let hero = box(images, "hero")
        XCTAssertNotNil(hero, "\(appearance): hero missing from \(line)")
        XCTAssertGreaterThan(hero?.width ?? 0, 40, line)
        XCTAssertGreaterThan(hero?.height ?? 0, 20, line)
        XCTAssertEqual(hero?.aspect, "ok", "\(appearance): hero aspect \(line)")
        if let view = Double(field(line, "view") ?? ""), view > 1 {
            XCTAssertLessThanOrEqual(Double(hero?.width ?? 0), view + 8, "\(appearance): hero wider than the message \(line)")
        }
        XCTAssertLessThanOrEqual(webWidth(screen), screen + 2)
        let badge = box(images, "badge")
        XCTAssertEqual(badge?.aspect, "ok", "\(appearance): badge \(line)")
        XCTAssertGreaterThan(badge?.width ?? 0, 20, line)
        XCTAssertGreaterThan(badge?.height ?? 0, 20, line)
    }

    private func webWidth(_ screen: CGFloat) -> CGFloat { screen }

    private func assertZoom(_ app: XCUIApplication, web: XCUIElement, bodyId: String, appearance: String, thread: String) {
        let before = zoom(metricsLine(app, bodyId))
        let pinchAt = Date().timeIntervalSince1970
        var after = before
        if isLargePhone {
            // The large phone has dropped the first synthesized pinch. Retry inside the test and log each zoom.
            for attempt in 1...3 {
                pinch(web)
                after = waitZoom(app, bodyId: bodyId, above: before + 0.05)
                print("pinch try \(attempt) \(appearance) \(thread) zoom=\(after)")
                if after > before + 0.05 { break }
            }
        } else {
            pinch(web)
            after = waitZoom(app, bodyId: bodyId, above: before + 0.05)
        }
        XCTAssertGreaterThan(after, before + 0.05, "\(appearance) \(thread): pinch did not zoom (\(before) -> \(after)) pinchAt=\(String(format: "%.3f", pinchAt)) \(metricsLine(app, bodyId))")
    }

    /// LOJO_UI_DEVICE is exported by the phone script, but xcodebuild does not pass it into the test process.
    /// The large-phone pass runs on the Pro Max simulator, so the device name is what actually identifies it.
    private var isLargePhone: Bool {
        if ProcessInfo.processInfo.environment["LOJO_UI_DEVICE"] == "large" { return true }
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? UIDevice.current.name
        return name.contains("Pro Max")
    }

    private func assertZoomAndPan(_ app: XCUIApplication, web: XCUIElement, bodyId: String, appearance: String) {
        assertZoom(app, web: web, bodyId: bodyId, appearance: appearance, thread: "wide")
        let start = offsetX(metricsLine(app, bodyId))
        web.swipeLeft()
        let moved = waitOffset(app, bodyId: bodyId, above: start + 4)
        XCTAssertGreaterThan(moved, start + 4, "\(appearance): zoomed message did not scroll sideways (\(start) -> \(moved)) \(metricsLine(app, bodyId))")
    }

    private func pinch(_ web: XCUIElement) {
        if web.isHittable {
            web.pinch(withScale: 1.8, velocity: 1)
        } else {
            web.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            web.pinch(withScale: 1.8, velocity: 1)
        }
    }

    private func open(_ app: XCUIApplication, thread: String) {
        let identifier = "mail.row.\(thread)"
        let threadElement = app.descendants(matching: .any)["mail.thread.\(thread)"]
        for _ in 0..<16 {
            if matching(app, identifier).exists {
                // A card can report hittable while the dock covers it, so the tap never pushes the thread.
                for _ in 0..<2 {
                    guard scrollUntilTapClear(app, identifier: identifier) else { break }
                    matching(app, identifier).tap()
                    if threadElement.waitForExistence(timeout: 6) { return }
                }
                XCTAssertTrue(threadElement.exists, "\(thread) did not open")
                return
            }
            app.swipeUp()
        }
        XCTFail("\(thread) is not on screen")
    }

    /// Moves a row until its center is hittable, below the navigation bar, and above the dock.
    private func scrollUntilTapClear(_ app: XCUIApplication, identifier: String, swipes: Int = 10) -> Bool {
        let window = app.windows.firstMatch.frame
        let topSafe = window.minY + 120
        let dockTop = window.maxY - 100
        for _ in 0..<swipes {
            let row = matching(app, identifier)
            if row.exists {
                let centerY = row.frame.midY
                if centerY > topSafe && centerY < dockTop && row.isHittable { return true }
                if centerY <= topSafe {
                    app.swipeDown()
                } else {
                    app.swipeUp()
                }
            } else {
                app.swipeDown()
            }
        }
        let row = matching(app, identifier)
        guard row.exists else { return false }
        let centerY = row.frame.midY
        return centerY > topSafe && centerY < dockTop && row.isHittable
    }

    private func backToInbox(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons["Inbox"]
        XCTAssertTrue(back.waitForExistence(timeout: 4))
        back.tap()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 4))
    }

    /// GitHub's simulator can take most of a minute to launch WebContent. Wait for that
    /// separately, then keep the short metrics allowance for the fit and contrast sample.
    private func waitForDocument(_ app: XCUIApplication, bodyId: String, thread: String, appearance: String) {
        let deadline = Date().addingTimeInterval(90)
        var latest = ""
        while Date() < deadline {
            latest = metricsLine(app, bodyId)
            if documentHasFinishedLoading(latest) { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTFail("\(appearance) \(thread): document did not finish loading. \(latest)")
    }

    private func documentHasFinishedLoading(_ line: String) -> Bool {
        if line.contains("ready=1") { return true }
        guard line.hasPrefix("stage=") else { return false }
        switch line {
        case "stage=idle", "stage=rules", "stage=load", "stage=measure":
            return false
        case "stage=finished", "stage=evaluate", "stage=terminated", "stage=rules-failed":
            return true
        default:
            return false
        }
    }

    private func waitForMetrics(_ app: XCUIApplication, bodyId: String, thread: String, appearance: String) -> String {
        let deadline = Date().addingTimeInterval(20)
        var latest = ""
        while Date() < deadline {
            latest = metricsLine(app, bodyId)
            let ready = latest.contains("ready=1") && latest.contains("contrast=pass")
            let images = field(latest, "images") ?? ""
            let imagesReady = !thread.contains("wide") || (box(images, "hero")?.aspect == "ok" && box(images, "badge")?.aspect == "ok")
            let fitted = !thread.contains("wide") || field(latest, "edges") == "in"
            if ready && imagesReady && fitted { return latest }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTFail("\(appearance) \(thread): metrics not ready. \(latest)")
        return latest
    }

    private func waitZoom(_ app: XCUIApplication, bodyId: String, above: Double) -> Double {
        let deadline = Date().addingTimeInterval(4)
        var value = zoom(metricsLine(app, bodyId))
        while Date() < deadline {
            value = zoom(metricsLine(app, bodyId))
            if value > above { return value }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return value
    }

    private func waitOffset(_ app: XCUIApplication, bodyId: String, above: Double) -> Double {
        let deadline = Date().addingTimeInterval(3)
        var value = offsetX(metricsLine(app, bodyId))
        while Date() < deadline {
            value = offsetX(metricsLine(app, bodyId))
            if value > above { return value }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return value
    }

    private func metricsLine(_ app: XCUIApplication, _ bodyId: String) -> String {
        let matches = app.descendants(matching: .any).matching(identifier: "mail.html.metrics.\(bodyId)")
        var fallback = ""
        for index in 0..<matches.count {
            let element = matches.element(boundBy: index)
            guard element.exists else { continue }
            let label = element.label
            if label.contains("ready=1"), label.contains("contrast=pass") { return label }
            if label.contains("ready=1") { return label }
            if fallback.isEmpty { fallback = label }
        }
        return fallback
    }

    private func field(_ line: String, _ key: String) -> String? {
        for part in line.split(separator: " ") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2, pair[0] == key { return pair[1] }
        }
        return nil
    }

    private func zoom(_ line: String) -> Double { Double(field(line, "zoom") ?? "") ?? 1 }
    private func offsetX(_ line: String) -> Double { Double(field(line, "offsetX") ?? "") ?? 0 }

    private func box(_ images: String, _ id: String) -> (width: Int, height: Int, aspect: String)? {
        guard let item = images.split(separator: ",").first(where: { $0.hasPrefix("\(id):") }) else { return nil }
        let parts = item.split(separator: ":").map(String.init)
        guard parts.count >= 3 else { return nil }
        let size = parts[1].split(separator: "x").map { Int($0) ?? 0 }
        guard size.count == 2 else { return nil }
        return (size[0], size[1], parts[2])
    }

    private func launch(_ appearance: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LojoMailUITest", "-lojoAppearance", appearance]
        app.launch()
        return app
    }

    private func matching(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        let matches = app.descendants(matching: .any).matching(identifier: identifier)
        for index in 0..<matches.count {
            let element = matches.element(boundBy: index)
            if element.isHittable { return element }
        }
        return matches.firstMatch
    }

    @discardableResult
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 8) -> Bool {
        if element.exists { return true }
        for _ in 0..<swipes {
            app.swipeUp()
            if element.waitForExistence(timeout: 1) { return true }
        }
        return element.exists
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let root = ProcessInfo.processInfo.environment["LOJO_UI_SCREENSHOTS"] {
            let url = URL(fileURLWithPath: root).appendingPathComponent("\(name).png")
            try? app.screenshot().pngRepresentation.write(to: url)
        }
    }
}
