import XCTest

/// Walks every screen and the buttons Jon would tap. Does not turn on test mode and does not remove the key.
@MainActor
final class MailUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testAssistantAddedRecipientsWarnAndCancelStaysTheDismissal() {
        let app = XCUIApplication()
        app.launchArguments = ["-LojoMailUITest", "-LojoMailUITestScreen", "draft"]
        app.launchEnvironment = ["LOJO_DRAFT": "drf_uitest_added"]
        app.launch()

        let banners = identified(app, "compose.assistant-recipients")
        XCTAssertTrue(banners.firstMatch.waitForExistence(timeout: 8), "The warning banner did not appear when the draft opened")
        XCTAssertEqual(banners.count, 1, "VoiceOver should land on one banner element")
        let spoken = banners.firstMatch.label
        XCTAssertTrue(spoken.contains("quoted-spy@outside.example"))
        XCTAssertTrue(spoken.contains("blind-spy@outside.example"))
        XCTAssertTrue(spoken.contains("not on the original thread"))
        let sentences = identified(app, "compose.assistant-recipients.text")
        XCTAssertLessThanOrEqual(sentences.count, 1, "The banner sentence must not also be the icon")
        if sentences.count == 1 {
            XCTAssertTrue(sentences.firstMatch.label.contains("quoted-spy@outside.example"))
        }
        XCTAssertEqual(app.images.matching(identifier: "compose.assistant-recipients").count, 0)
        XCTAssertEqual(app.images.matching(identifier: "compose.assistant-recipients.text").count, 0)
        XCTAssertEqual(composeValue(app, "compose.cc"), "quoted-spy@outside.example")
        XCTAssertEqual(composeValue(app, "compose.bcc"), "blind-spy@outside.example")

        let sends = revealIdentifier(app, "compose.send")
        XCTAssertEqual(sends.count, 1, "Approve and send should be one button, not a container as well")
        let send = app.buttons["compose.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 4))
        send.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 6), "The confirmation did not appear")
        let confirm = alert.buttons["Send to these addresses"].firstMatch
        let cancel = alert.buttons["Cancel"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 2), "The confirm button did not appear")
        XCTAssertTrue(cancel.waitForExistence(timeout: 2), "Cancel did not appear")
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["You're offline. Showing what was last loaded."].exists)
        XCTAssertFalse(app.staticTexts["Sent"].exists)
        let list = app.collectionViews.firstMatch
        for _ in 0..<6 where !banners.firstMatch.exists {
            if list.exists { list.swipeDown() } else { app.swipeDown() }
        }
        XCTAssertTrue(banners.firstMatch.waitForExistence(timeout: 2), "Cancel removed the warning")

        let sendAgain = revealIdentifier(app, "compose.send")
        XCTAssertEqual(sendAgain.count, 1)
        sendAgain.firstMatch.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 6))
        let confirmAgain = alert.buttons["Send to these addresses"].firstMatch
        XCTAssertTrue(confirmAgain.waitForExistence(timeout: 2))
        confirmAgain.tap()
        // One confirm. The UI-test mailbox cannot reach the server, so that attempt is refused once
        // and the draft stays open. A real send would toast "Sent" and leave this screen.
        XCTAssertTrue(waitUntilGone(app, "Send to these addresses"), "The confirmation stayed up after send")
        XCTAssertTrue(waitForLabel(app, "You're offline. Showing what was last loaded."), "Confirm did not send")
        XCTAssertFalse(anyLabeled(app, "Sent").exists, "Confirm reported more than one send")
        XCTAssertTrue(app.navigationBars["Review draft"].firstMatch.waitForExistence(timeout: 4), "Confirm left the draft")
        shot(app, "after-assistant-recipient-confirm")
    }

    private func anyLabeled(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// The refusal is inserted above Approve and send, which is already scrolled into view.
    private func waitForLabel(_ app: XCUIApplication, _ label: String, timeout: TimeInterval = 8) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var lookedUp = false
        while Date() < deadline {
            if anyLabeled(app, label).exists { return true }
            if !lookedUp {
                let list = app.collectionViews.firstMatch
                if list.exists { list.swipeDown() } else { app.swipeDown() }
                lookedUp = true
            } else {
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            }
        }
        return anyLabeled(app, label).exists
    }

    /// Counts matches instead of waiting on one element, so a nested SwiftUI button does not throw.
    private func waitUntilGone(_ app: XCUIApplication, _ label: String, timeout: TimeInterval = 8) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let query = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
        while Date() < deadline {
            if query.count == 0 { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return query.count == 0
    }

    private func identified(_ app: XCUIApplication, _ identifier: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: identifier)
    }

    /// The form button sits below the message. It is not in the accessibility tree until the list scrolls to it.
    private func revealIdentifier(_ app: XCUIApplication, _ identifier: String) -> XCUIElementQuery {
        var query = identified(app, identifier)
        if query.firstMatch.exists { return query }
        for _ in 0..<8 {
            app.swipeUp()
            query = identified(app, identifier)
            if query.firstMatch.exists { return query }
        }
        return query
    }

    func testTabsDoNotIncludeReview() {
        let app = launch()
        XCTAssertTrue(app.buttons["nav.home"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["nav.home"].label, "Home")
        XCTAssertTrue(app.buttons["nav.archive"].exists)
        XCTAssertEqual(app.buttons["nav.archive"].label, "Archive")
        XCTAssertTrue(app.buttons["nav.search"].exists)
        XCTAssertEqual(app.buttons["nav.search"].label, "Search")
        XCTAssertTrue(app.buttons["nav.spark"].exists)
        XCTAssertEqual(app.buttons["nav.spark"].label, "Spark")
        for identifier in ["nav.home", "nav.archive", "nav.search", "nav.spark"] {
            let item = app.buttons[identifier]
            XCTAssertGreaterThanOrEqual(item.frame.width, 44, "\(identifier) hit target is \(item.frame.width)")
            XCTAssertGreaterThanOrEqual(item.frame.height, 44, "\(identifier) hit target is \(item.frame.height)")
        }
        let accounts = app.descendants(matching: .any).matching(identifier: "mail.account")
        XCTAssertGreaterThan(accounts.count, 0, "The account avatar is missing from the header")
        XCTAssertLessThanOrEqual(accounts.count, 2, "The account avatar is repeated with the days")
        XCTAssertTrue(app.descendants(matching: .any)["nav.pill"].exists)
        XCTAssertEqual(app.tabBars.buttons.count, 0, "The full-width tab bar is gone")
        XCTAssertFalse(app.buttons["Review"].exists, "Review must not be a dock item")
        XCTAssertFalse(app.buttons["AI Rules"].exists, "Rules is not labeled AI")
        shot(app, "after-inbox")
        app.buttons["nav.spark"].tap()
        XCTAssertTrue(app.buttons["nav.rules"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["nav.settings"].exists)
        XCTAssertTrue(app.buttons["nav.filter"].exists)
        XCTAssertFalse(app.buttons["Review"].exists)
        XCTAssertFalse(app.buttons["AI Rules"].exists)
    }

    func testInboxFoldersSearchComposeAndApprovalQueue() {
        let app = launch()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["mail.approval-queue.banner"].waitForExistence(timeout: 4))
        openFolder(app, "Sent")
        XCTAssertTrue(app.navigationBars["Sent"].waitForExistence(timeout: 4))
        openFolder(app, "Drafts")
        XCTAssertTrue(app.navigationBars["Drafts"].waitForExistence(timeout: 4))
        openFolder(app, "Junk")
        XCTAssertTrue(app.navigationBars["Junk"].waitForExistence(timeout: 4))
        openFolder(app, "Archive")
        XCTAssertTrue(app.navigationBars["Archive"].waitForExistence(timeout: 4))
        openFolder(app, "Trash")
        XCTAssertTrue(app.navigationBars["Trash"].waitForExistence(timeout: 4))
        openFolder(app, "Inbox")

        app.buttons["mail.more"].tap()
        XCTAssertTrue(app.buttons["Select messages"].waitForExistence(timeout: 3))
        app.buttons["Select messages"].tap()
        app.buttons["mail.more"].tap()
        if app.buttons["Done selecting"].waitForExistence(timeout: 3) {
            app.buttons["Done selecting"].tap()
        } else if app.buttons["mail.more"].exists {
            app.buttons["mail.more"].tap()
        }

        let compose = composeButton(app)
        XCTAssertTrue(compose.waitForExistence(timeout: 6), "New message is not in the toolbar")
        compose.tap()
        XCTAssertTrue(app.navigationBars["New message"].waitForExistence(timeout: 6) || app.navigationBars.element.waitForExistence(timeout: 6))
        dismissCompose(app)

        app.swipeDown()
        var search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 2) {
            app.buttons["nav.search"].tap()
            search = app.searchFields.firstMatch
        }
        XCTAssertTrue(search.waitForExistence(timeout: 4), "Search field did not appear")
        search.tap()
        search.typeText("Gate")
        XCTAssertTrue(matching(app, "mail.row.thr_uitest_gate").waitForExistence(timeout: 4))
        dismissSearch(app)
        shot(app, "after-compose-closed")

        openApprovalQueue(app)
        XCTAssertTrue(app.navigationBars["Approval queue"].waitForExistence(timeout: 6))
        let explanation = app.descendants(matching: .any)["review.explanation"]
        XCTAssertTrue(explanation.waitForExistence(timeout: 3))
        XCTAssertTrue(explanation.label.contains("Approve and send"))
        XCTAssertFalse(explanation.label.contains("AI"))
        XCTAssertTrue(app.descendants(matching: .any)["review.row.drf_uitest_queue"].waitForExistence(timeout: 4))
        app.descendants(matching: .any)["review.row.drf_uitest_queue"].firstMatch.tap()
        dismissCompose(app)
        XCTAssertTrue(app.buttons["review.done"].waitForExistence(timeout: 4))
        app.buttons["review.done"].tap()
        shot(app, "after-approval-queue")
    }

    func testThreadKeepsSiBesideReply() {
        let app = launch()
        let row = matching(app, "mail.row.thr_uitest_gate")
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["thread.action-bar"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["thread.reply"].waitForExistence(timeout: 4))
        revealBarButton(app, "thread.reply-all")
        XCTAssertEqual(app.buttons["thread.reply-all"].label, "Reply All")
        app.buttons["thread.reply-all"].tap()
        XCTAssertTrue(app.navigationBars["Reply All"].waitForExistence(timeout: 6))
        let toValue = composeValue(app, "compose.to")
        XCTAssertTrue(toValue.contains("ada@example.com"))
        XCTAssertTrue(toValue.contains("bea@example.com"))
        XCTAssertFalse(toValue.localizedCaseInsensitiveContains("lojo@cyberphysical.us"))
        XCTAssertFalse(toValue.localizedCaseInsensitiveContains("copy@example.com"))
        let ccValue = composeValue(app, "compose.cc")
        XCTAssertTrue(ccValue.contains("copy@example.com"))
        XCTAssertFalse(ccValue.localizedCaseInsensitiveContains("ada@example.com"))
        XCTAssertFalse(ccValue.localizedCaseInsensitiveContains("bea@example.com"))
        XCTAssertFalse(ccValue.localizedCaseInsensitiveContains("lojo@cyberphysical.us"))
        XCTAssertEqual(composeValue(app, "compose.subject"), "Re: Gate sensor")
        let quote = composeValue(app, "compose.message")
        XCTAssertTrue(quote.contains("wrote:"))
        XCTAssertTrue(quote.contains("> The north gate is back online."))
        dismissCompose(app)
        revealBarButton(app, "si.reply-all")
        XCTAssertEqual(app.buttons["si.reply-all"].label, "Reply All with SI")
        app.buttons["si.reply-all"].tap()
        XCTAssertTrue(app.navigationBars["Reply All with SI"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["Send"].exists)
        XCTAssertFalse(app.buttons["Approve and send"].exists)
        app.buttons["si.reply.generate"].firstMatch.tap()
        XCTAssertTrue(app.buttons["compose.cancel"].firstMatch.waitForExistence(timeout: 8))
        dismissCompose(app)
        revealBarButton(app, "si.reply")
        revealBarButton(app, "si.filter.message")
        XCTAssertEqual(app.buttons["si.reply"].label, "Reply with SI")
        XCTAssertEqual(app.buttons["si.filter.message"].label, "Filter with SI")
        shot(app, "after-thread")

        app.buttons["si.reply"].tap()
        XCTAssertTrue(app.navigationBars["Reply with SI"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["si.tone.brief"].waitForExistence(timeout: 3))
        app.buttons["si.tone.brief"].tap()
        app.buttons["si.tone.formal"].tap()
        app.buttons["si.tone.warm"].tap()
        app.buttons["si.tone.direct"].tap()
        app.buttons["si.tone.friendly"].tap()
        if app.descendants(matching: .any)["si.reply.instruction"].waitForExistence(timeout: 2) {
            app.descendants(matching: .any)["si.reply.instruction"].tap()
            app.descendants(matching: .any)["si.reply.instruction"].typeText("say yes")
        }
        app.buttons["si.reply.generate"].firstMatch.tap()
        let cancelDraft = app.buttons["compose.cancel"].firstMatch
        XCTAssertTrue(cancelDraft.waitForExistence(timeout: 8))
        cancelDraft.tap()
        if app.buttons["Close without saving"].waitForExistence(timeout: 2) {
            app.buttons["Close without saving"].tap()
        }
        shot(app, "after-si-reply")

        let filterMessage = matching(app, "si.filter.message")
        XCTAssertTrue(filterMessage.waitForExistence(timeout: 6))
        filterMessage.tap()
        XCTAssertTrue(app.descendants(matching: .any)["si.direct.sheet"].firstMatch.waitForExistence(timeout: 8))
        let spam = app.buttons["Filter to Spam"].firstMatch
        if !spam.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(spam.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Block sender"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Move to Trash"].firstMatch.exists)
        app.buttons["si.direct.decide"].tap()
        if app.buttons["Close"].waitForExistence(timeout: 4) {
            app.buttons["Close"].tap()
        }
        if app.buttons["Close"].waitForExistence(timeout: 3) {
            app.buttons["Close"].tap()
        }
        shot(app, "after-si-filter")

        app.buttons["thread.reply"].tap()
        dismissCompose(app)

        if app.buttons["Star"].waitForExistence(timeout: 2) || app.buttons["Unstar"].waitForExistence(timeout: 1) {
            (app.buttons["Star"].exists ? app.buttons["Star"] : app.buttons["Unstar"]).tap()
        }
        if app.buttons["More actions"].waitForExistence(timeout: 3) {
            app.buttons["More actions"].tap()
            if app.buttons["Mark as unread"].waitForExistence(timeout: 2) {
                app.navigationBars.firstMatch.tap()
            }
        }
        app.navigationBars.buttons.firstMatch.tap()
    }

    func testRulesAndSettingsWithoutEnablingTestModeOrRemovingTheKey() {
        let app = launch()
        openSpark(app, "nav.rules", "Rules")
        XCTAssertTrue(app.navigationBars["Rules"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["AI Rules"].exists)
        XCTAssertTrue(app.buttons["rules.kill-switch"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["rules.kill-switch"].label.contains("autonomous"))
        app.buttons["rules.kill-switch"].tap()
        XCTAssertTrue(app.buttons["Release kill switch"].waitForExistence(timeout: 4))
        shot(app, "after-rules")

        openSpark(app, "nav.settings", "Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["settings.approval-queue"].waitForExistence(timeout: 4))
        let loadKey = app.buttons["Load envelope key…"]
        XCTAssertTrue(reveal(loadKey, in: app), "Load envelope key is missing")
        XCTAssertFalse(app.buttons["Replace key…"].exists, "UI tests must not load a key")
        loadKey.tap()
        XCTAssertTrue(app.navigationBars["Unlock your mail"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["unlock.files"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["unlock.paste"].exists)
        XCTAssertTrue(app.buttons["unlock.airdrop"].exists)
        XCTAssertTrue(reveal(app.buttons["unlock.share"], in: app), "Share or Open in is missing")
        XCTAssertTrue(reveal(app.buttons["unlock.usb"], in: app), "USB from Santa Computa is missing")
        XCTAssertTrue(reveal(app.buttons["unlock.save"], in: app), "Save to Keychain is missing")
        app.buttons["Later"].tap()
        XCTAssertFalse(app.alerts["Remove the envelope key?"].exists)

        XCTAssertTrue(revealLabel(app, "Test mode"), "test mode toggle missing")
        XCTAssertTrue(revealLabelPrefix(app, "Test mode is off"), "test mode must stay off")
        XCTAssertFalse(hasLabel(app, "Turn off test mode"))

        let build = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Version '")).firstMatch
        XCTAssertTrue(reveal(build, in: app, swipes: 8), "Settings does not show the build")
        XCTAssertTrue(build.label.contains("build"), "unexpected build line: \(build.label)")
        shot(app, "after-settings")

        XCTAssertTrue(scrollUntilTapClear({ app.buttons["settings.approval-queue"] }, in: app), "Approval queue row is missing")
        app.buttons["settings.approval-queue"].tap()
        XCTAssertTrue(app.navigationBars["Approval queue"].waitForExistence(timeout: 6))
        app.buttons["review.done"].tap()

        XCTAssertTrue(reveal(app.buttons["Blocked"], in: app))
        app.buttons["Blocked"].tap()
        XCTAssertTrue(app.navigationBars["Blocked"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["si.unblock.si-block-sender-news"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(reveal(app.buttons["Saved SI filters"], in: app))
        app.buttons["Saved SI filters"].tap()
        XCTAssertTrue(app.navigationBars["SI filters"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()

        XCTAssertTrue(reveal(app.buttons["Filter the inbox with SI"], in: app))
        app.buttons["Filter the inbox with SI"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.navigationBars["Filter with SI"].exists)
        app.buttons["Close"].tap()

        XCTAssertFalse(hasLabel(app, "Turn off test mode"))
    }

    func testSignInAndKeySetupScreens() {
        let app = launch(extra: ["-LojoMailUITestScreen", "signin"])
        XCTAssertTrue(app.staticTexts["LOJO Mail"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["signin.submit"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["signin.submit"].isEnabled, "Sign in stays disabled with an empty passphrase")
        XCTAssertTrue(app.textFields["Account"].exists)
        shot(app, "after-sign-in")
    }

    func testAppearanceSettingOffersSystemLightAndDark() {
        let app = launch()
        openSpark(app, "nav.settings", "Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 6))
        let picker = app.descendants(matching: .any)["settings.appearance"]
        XCTAssertTrue(picker.waitForExistence(timeout: 4), "Appearance control is missing from Settings")
        XCTAssertTrue(app.buttons["System"].exists)
        XCTAssertTrue(app.buttons["Light"].exists)
        XCTAssertTrue(app.buttons["Dark"].exists)
        shot(app, "settings-appearance")
        app.buttons["Dark"].tap()
        app.buttons["Light"].tap()
        app.buttons["System"].tap()
        XCTAssertTrue(picker.exists, "Appearance disappeared after switching")
    }

    /// Opens the long fixture body and checks that the text is on screen.
    /// The fixture stays off the default inbox so the other phone UI tests keep the same list.
    func testLargeBodyMessageOpensAndRenders() {
        let app = launch(extra: ["-LojoMailUITestScreen", "thread"], environment: ["LOJO_THREAD": "thr_uitest_large_body"])
        XCTAssertTrue(app.descendants(matching: .any)["mail.thread.thr_uitest_large_body"].waitForExistence(timeout: 8))
        let body = app.textViews["mail.message.body.msg_uitest_large_body"]
        XCTAssertTrue(reveal(body, in: app, swipes: 4), "The large message body did not render")
        let shown = body.label + " " + ((body.value as? String) ?? "")
        XCTAssertTrue(shown.contains("LARGEBODY-RENDER-OK"), "Large body text is missing: \(shown.prefix(200))")
        shot(app, "large-body")
        app.terminate()
    }

    func testEmptyInboxIsCalm() {
        let app = launch(extra: ["-LojoMailUITestScreen", "empty"])
        let empty = app.descendants(matching: .any)["mail.empty"]
        XCTAssertTrue(empty.firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(empty.firstMatch.label.contains("A still "))
        XCTAssertFalse(empty.firstMatch.label.localizedCaseInsensitiveContains("slow"))
        shot(app, "inbox-empty")
    }

    func testDockSearchComposeAndGroupClearUndo() {
        let app = launch()
        XCTAssertTrue(app.buttons["nav.home"].waitForExistence(timeout: 8))
        app.buttons["nav.archive"].tap()
        XCTAssertTrue(app.navigationBars["Archive"].waitForExistence(timeout: 4))
        app.buttons["nav.home"].tap()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 4))

        app.buttons["nav.search"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 4), "Search did not open from the dock")
        search.tap()
        search.typeText("Gate")
        XCTAssertTrue(matching(app, "mail.row.thr_uitest_gate").waitForExistence(timeout: 4))
        dismissSearch(app)
        if app.keyboards.firstMatch.exists {
            app.swipeDown()
        }

        let compose = app.buttons["mail.compose"]
        XCTAssertTrue(compose.waitForExistence(timeout: 4))
        compose.tap()
        XCTAssertTrue(app.navigationBars["New message"].waitForExistence(timeout: 6))
        dismissCompose(app)

        let clear = revealAdaClear(app)
        shot(app, "swipe-clear")
        clear.tap()
        assertGroupClearedAndUndo(app, shotName: "group-cleared")
    }

    func testSearchEmptyStateClearsBannersAndUndo() {
        let app = launch()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8))
        app.buttons["nav.search"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 4), "Search did not open")
        search.tap()
        search.typeText("Gate")
        XCTAssertTrue(matching(app, "mail.row.thr_uitest_gate").waitForExistence(timeout: 4))
        let clear = revealAdaClear(app)
        clear.tap()

        let empty = app.descendants(matching: .any)["mail.empty.search"]
        let sealed = app.descendants(matching: .any)["mail.banner.sealed"]
        let queue = app.descendants(matching: .any)["mail.approval-queue.banner"]
        let undo = app.buttons["mail.undo"]
        XCTAssertTrue(empty.waitForExistence(timeout: 6), "No matches did not appear under the banners")
        XCTAssertTrue(sealed.waitForExistence(timeout: 4))
        XCTAssertTrue(queue.waitForExistence(timeout: 4))
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "Undo did not appear")
        let emptyFrame = empty.frame.insetBy(dx: 1, dy: 1)
        XCTAssertFalse(emptyFrame.intersects(sealed.frame), "No matches overlaps the sealed-key banner")
        XCTAssertFalse(emptyFrame.intersects(queue.frame), "No matches overlaps the approval banner")
        XCTAssertFalse(emptyFrame.intersects(undo.frame), "No matches overlaps Undo")
        XCTAssertGreaterThanOrEqual(empty.frame.minY, max(sealed.frame.maxY, queue.frame.maxY) - 1, "No matches is not below the banners")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists, keyboard.frame.height > 40 {
            XCTAssertFalse(emptyFrame.intersects(keyboard.frame), "No matches overlaps the keyboard")
        }
        shot(app, "search-empty-undo")
    }

    /// A tap opens that row only. Back returns to the inbox, including inside a grouped card, after a scroll, and after Undo.
    func testTapOpensTheTappedRowAndBackReturnsToTheInbox() {
        let app = launch()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8))
        assertIndexedRowsOpenThemselves(app)
        openRowAndReturn(app, identifier: "mail.row.thr_uitest_gate")
        openRowAndReturn(app, identifier: "mail.row.thr_uitest_gate_camera")

        for _ in 0..<4 { app.swipeUp() }
        assertIndexedRowsOpenThemselves(app)

        let clear = revealAdaClear(app)
        clear.tap()
        let undo = app.buttons["mail.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "Undo did not appear")
        undo.tap()
        XCTAssertTrue(matching(app, "mail.row.thr_uitest_gate").waitForExistence(timeout: 6), "Undo did not restore the tapped row")
        assertIndexedRowsOpenThemselves(app)
        openRowAndReturn(app, identifier: "mail.row.thr_uitest_gate")
        openRowAndReturn(app, identifier: "mail.row.thr_uitest_gate_camera")
    }

    private func assertIndexedRowsOpenThemselves(_ app: XCUIApplication) {
        let ids = inboxRowIdentifiers(app)
        XCTAssertGreaterThanOrEqual(ids.count, 5, "Inbox did not show five conversations, saw \(ids)")
        let gate = ids.firstIndex(of: "mail.row.thr_uitest_gate")
        let camera = ids.firstIndex(of: "mail.row.thr_uitest_gate_camera")
        XCTAssertEqual(camera, (gate ?? -2) + 1, "South gate camera is not the second card in Ada's group: \(ids)")
        for index in [0, 2, 4] {
            openRowAndReturn(app, identifier: ids[index])
        }
    }

    private func inboxRowIdentifiers(_ app: XCUIApplication) -> [String] {
        for _ in 0..<6 { app.swipeDown() }
        var ordered: [String] = []
        var seen = Set<String>()
        for _ in 0..<12 {
            let window = app.windows.firstMatch.frame
            let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'mail.row.'"))
            var visible: [(CGFloat, String)] = []
            for index in 0..<rows.count {
                let element = rows.element(boundBy: index)
                let frame = element.frame
                guard frame.height > 20, frame.width > 40 else { continue }
                guard frame.minY > window.minY, frame.maxY < window.maxY else { continue }
                let id = element.identifier
                guard id.hasPrefix("mail.row.") else { continue }
                visible.append((frame.minY, id))
            }
            visible.sort { $0.0 < $1.0 }
            for (_, id) in visible where seen.insert(id).inserted {
                ordered.append(id)
            }
            if ordered.count >= 5 { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        return ordered
    }

    private func openRowAndReturn(_ app: XCUIApplication, identifier: String) {
        let row = revealRow(app, identifier)
        XCTAssertTrue(row.waitForExistence(timeout: 6), "\(identifier) is not in the inbox")
        let threadId = String(identifier.dropFirst("mail.row.".count))
        let remembered = row.label
        let spokenValue = row.value as? String
        row.tap()
        let thread = app.descendants(matching: .any)["mail.thread.\(threadId)"]
        XCTAssertTrue(thread.waitForExistence(timeout: 6), "Tap on \(identifier) opened a different conversation")
        let subject = app.descendants(matching: .any)["mail.thread.subject"]
        XCTAssertTrue(subject.waitForExistence(timeout: 6), "The opened conversation has no subject")
        let shown = subject.label
        if let spokenValue, !spokenValue.isEmpty, spokenValue != remembered {
            XCTAssertEqual(shown, spokenValue, "Opened subject does not match the tapped row")
        } else {
            XCTAssertTrue(remembered.contains(shown), "Opened \(shown), not the row \(identifier)")
        }
        let stacked = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'mail.thread.thr_' AND identifier != %@", "mail.thread.\(threadId)"))
        XCTAssertEqual(stacked.count, 0, "Tap pushed more than the tapped conversation")
        let back = app.navigationBars.buttons["Inbox"]
        XCTAssertTrue(back.waitForExistence(timeout: 4), "Back to Inbox is missing")
        back.tap()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 4), "Back did not return to the inbox")
        XCTAssertTrue(thread.waitForNonExistence(timeout: 4), "Back left \(threadId) on the stack")
        let extraBars = app.navigationBars.allElementsBoundByIndex.filter { bar in
            bar.exists && bar.isHittable && bar.identifier != "Inbox"
        }
        XCTAssertEqual(extraBars.count, 0, "Back left an extra screen on the stack")
    }

    private func revealRow(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        func ready() -> XCUIElement? {
            let row = matching(app, identifier)
            guard row.exists else { return nil }
            let window = app.windows.firstMatch.frame
            let frame = row.frame
            if frame.height > 20, frame.midY > window.minY + 80, frame.midY < window.maxY - 160 { return row }
            return nil
        }
        if let row = ready() { return row }
        for _ in 0..<5 {
            app.swipeDown()
            if let row = ready() { return row }
        }
        for _ in 0..<8 {
            app.swipeUp()
            if let row = ready() { return row }
        }
        return matching(app, identifier)
    }

    func testFullSwipeArchivesTheGroup() {
        let app = launch()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8))
        let row = matching(app, "mail.row.thr_uitest_gate")
        XCTAssertTrue(row.waitForExistence(timeout: 8), "Ada's message is not on screen")
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        assertGroupClearedAndUndo(app, shotName: nil)
    }

    func testUndoNoticeSitsAboveTheDock() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8), "\(appearance): inbox did not open")
            let clear = revealAdaClear(app)
            clear.tap()
            let undo = app.buttons["mail.undo"]
            XCTAssertTrue(undo.waitForExistence(timeout: 8), "\(appearance): Undo did not appear after tapping Clear group")
            let window = app.windows.firstMatch.frame
            XCTAssertLessThan(undo.frame.maxY, window.maxY - 88, "\(appearance): Undo overlaps the dock")
            for _ in 0..<6 { app.swipeUp() }
            let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'mail.row.'"))
            var lowest = CGFloat(0)
            var sawRow = false
            for index in 0..<rows.count {
                let frame = rows.element(boundBy: index).frame
                guard frame.height > 20, frame.maxY < window.maxY else { continue }
                sawRow = true
                lowest = max(lowest, frame.maxY)
            }
            XCTAssertTrue(sawRow, "\(appearance): no message card is on screen")
            XCTAssertLessThan(lowest, window.maxY - 96, "\(appearance): a card sits under the dock")
            shot(app, "inbox-undo-\(appearance)")
            app.terminate()
        }
    }

    func testThemeLoadsInLightAndDark() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8), "\(appearance): inbox did not open")
            let theme = app.descendants(matching: .any)["mail.theme"]
            XCTAssertTrue(theme.waitForExistence(timeout: 6), "\(appearance): theme did not load")
            XCTAssertTrue(theme.label.localizedCaseInsensitiveContains(appearance), "\(appearance): loaded \(theme.label)")
            let greeting = app.descendants(matching: .any)["mail.greeting"]
            XCTAssertTrue(greeting.firstMatch.waitForExistence(timeout: 4), "\(appearance): greeting is missing")
            let spoken = greeting.firstMatch.label
            XCTAssertTrue(
                spoken.contains("Good morning") || spoken.contains("Good afternoon") || spoken.contains("Good evening"),
                spoken
            )
            XCTAssertTrue(app.buttons["mail.filter.all"].waitForExistence(timeout: 4), "\(appearance): All mail chip is missing")
            XCTAssertTrue(app.buttons["mail.compose"].exists, "\(appearance): compose button is missing")
            XCTAssertTrue(app.descendants(matching: .any)["nav.pill"].exists, "\(appearance): dock is missing")
            app.terminate()
        }
    }

    func testHtmlMessageRendersInLightAndDark() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8))
            shot(app, "inbox-\(appearance)")
            let row = matching(app, "mail.row.thr_uitest_html")
            XCTAssertTrue(row.waitForExistence(timeout: 6), "HTML fixture is missing from the inbox")
            row.tap()
            let bodyId = "mail.message.body.msg_uitest_html"
            let body = app.descendants(matching: .any)[bodyId]
            XCTAssertTrue(reveal(body, in: app, swipes: 8), "\(appearance): HTML message body is missing")
            XCTAssertFalse(app.textViews[bodyId].exists, "\(appearance): HTML was shown as a text view")
            let web = app.webViews[bodyId]
            if !web.waitForExistence(timeout: 4) {
                _ = app.webViews.firstMatch.waitForExistence(timeout: 4)
            }
            XCTAssertTrue(web.exists || app.webViews.firstMatch.exists, "\(appearance): HTML should render in a web view")
            let promo = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Holy Family Combat Rosary")).firstMatch
            XCTAssertTrue(promo.waitForExistence(timeout: 12), "\(appearance): rosary text was not visible. body=\(body.label)")
            XCTAssertFalse(promo.label.contains("<!DOCTYPE"), promo.label)
            XCTAssertFalse(promo.label.contains("&shy;"), promo.label)
            let source = NSPredicate(format: "label CONTAINS '<!DOCTYPE' OR label CONTAINS '&shy;' OR value CONTAINS '<!DOCTYPE' OR value CONTAINS '&shy;'")
            XCTAssertEqual(app.descendants(matching: .any).matching(source).count, 0)
            shot(app, "html-message-\(appearance)")
            app.terminate()
        }
    }

    /// The Nextdoor notice is verified but not on the trusted list. The message must scroll, and a
    /// row under the HTML asks before opening.
    func testNextdoorMessageScrollsAndLinkRowAsks() {
        let app = launch()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 8))
        // Re-query after each swipe: a dock-clearing scroll can recycle the row.
        var row = matching(app, "mail.row.thr_uitest_nextdoor_html_verified")
        XCTAssertTrue(reveal(row, in: app, swipes: 8), "Nextdoor fixture is missing from the inbox")
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(scrollUntilTapClear({ matching(app, "mail.row.thr_uitest_nextdoor_html_verified") }, in: app), "Nextdoor fixture left the inbox")
        row = matching(app, "mail.row.thr_uitest_nextdoor_html_verified")
        XCTAssertTrue(row.waitForExistence(timeout: 4), "Nextdoor fixture left the inbox")
        row.tap()
        let body = app.descendants(matching: .any)["mail.message.body.msg_uitest_nextdoor_html_verified"]
        if !body.waitForExistence(timeout: 4) {
            if row.exists { row.tap() }
        }
        XCTAssertTrue(body.waitForExistence(timeout: 6))
        _ = waitForNextdoorBody(body, in: app, name: "nextdoor")
        XCTAssertTrue(app.staticTexts["Verified sender"].waitForExistence(timeout: 4))
        XCTAssertLessThanOrEqual(body.frame.width, window.width + 2, "message overflows horizontally")
        let before = body.frame.minY
        let heading = app.staticTexts["Links in this message"]
        var scrolled = false
        for _ in 0..<16 {
            if heading.exists, heading.isHittable { break }
            let y = body.frame.minY
            app.swipeUp()
            if body.frame.minY < y - 8 { scrolled = true }
        }
        XCTAssertTrue(scrolled || body.frame.minY < before - 24, "message did not scroll")
        XCTAssertTrue(heading.waitForExistence(timeout: 4), "Links in this message is missing")
        let link = app.buttons.matching(identifier: "mail.message.link").firstMatch
        if !link.isHittable { _ = reveal(link, in: app, swipes: 4) }
        XCTAssertTrue(link.waitForExistence(timeout: 4))
        link.tap()
        let open = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Open in Safari' OR identifier == 'mail.link.open'")).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5), "link row did not ask before opening")
        let token = NSPredicate(format: "label CONTAINS 'au-to_token' OR label CONTAINS '%%3D'")
        XCTAssertEqual(app.staticTexts.matching(token).count, 0, "sheet showed the raw tracking URL")
        let host = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'nextdoor.com'"))
        XCTAssertGreaterThan(host.count, 0, "sheet did not name the host")
        XCTAssertEqual(app.state, .runningForeground)
        shot(app, "nextdoor-link-sheet")
    }

    func testToolbarFilterWithSI() {
        let app = launch()
        XCTAssertTrue(app.buttons["si.filter"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["si.filter"].label, "Filter with SI")
        app.buttons["si.filter"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.navigationBars["Filter with SI"].exists)
        XCTAssertTrue(app.buttons["si.apply-all"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Weekly notes"].waitForExistence(timeout: 3))
        app.buttons["Close"].tap()
    }

    func testShareFromTheMessageList() {
        let app = launch()
        let row = matching(app, "mail.row.thr_uitest_gate")
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.press(forDuration: 1.1)
        tapListShare(app)
        XCTAssertTrue(shareChoice(app, "mail.share.full", "Full message").waitForExistence(timeout: 4))
        XCTAssertTrue(shareChoice(app, "mail.share.card", "Subject and sender").exists)
        shot(app, "share-list-choices")
        shareChoice(app, "mail.share.full", "Full message").tap()
        assertShareSheet(app)
        shot(app, "share-sheet-list")
        dismissShareSheet(app)
    }

    func testShareFromTheOpenMessage() {
        let app = launch()
        let row = matching(app, "mail.row.thr_uitest_gate")
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        let toolbar = app.buttons["mail.share.toolbar"]
        XCTAssertTrue(toolbar.waitForExistence(timeout: 8))
        XCTAssertEqual(toolbar.label, "Share")
        shot(app, "share-toolbar")
        toolbar.tap()
        XCTAssertTrue(shareChoice(app, "mail.share.full", "Full message").waitForExistence(timeout: 4))
        XCTAssertTrue(shareChoice(app, "mail.share.card", "Subject and sender").exists)
        XCTAssertFalse(shareChoice(app, "mail.share.selection", "Selected text").exists, "Selected text stays hidden until text is highlighted")
        shot(app, "share-toolbar-menu")
        shareChoice(app, "mail.share.card", "Subject and sender").tap()
        assertShareSheet(app)
        dismissShareSheet(app)

        selectMessageText(app)
        toolbar.tap()
        let selected = shareChoice(app, "mail.share.selection", "Selected text")
        if !selected.waitForExistence(timeout: 3) {
            if app.buttons["mail.share.toolbar"].isHittable {
                app.buttons["mail.share.toolbar"].tap()
            }
        }
        XCTAssertTrue(selected.waitForExistence(timeout: 4), "Selected text was not offered after highlighting the message")
        selected.tap()
        assertShareSheet(app)
        dismissShareSheet(app)

        toolbar.tap()
        let full = shareChoice(app, "mail.share.full", "Full message")
        XCTAssertTrue(full.waitForExistence(timeout: 4))
        full.tap()
        assertShareSheet(app)
        shot(app, "share-sheet-message")
        dismissShareSheet(app)

        let sender = app.staticTexts["Ada"].firstMatch
        XCTAssertTrue(sender.waitForExistence(timeout: 4))
        sender.press(forDuration: 1.1)
        let contextFull = shareChoice(app, "mail.share.context.full", "Share full message")
        XCTAssertTrue(contextFull.waitForExistence(timeout: 4))
        XCTAssertTrue(shareChoice(app, "mail.share.context.card", "Share subject and sender").exists)
        contextFull.tap()
        assertShareSheet(app)
        dismissShareSheet(app)
    }

    func testShareAnAttachmentFromTheIconTheMenuAndALongPress() {
        let app = launch()
        let row = matching(app, "mail.row.thr_uitest_gate")
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        XCTAssertTrue(app.buttons["mail.share.toolbar"].waitForExistence(timeout: 8))

        let imageShare = app.buttons["mail.share.attachment.att_uitest"]
        XCTAssertTrue(reveal(imageShare, in: app), "Share icon for the image is missing")
        shot(app, "share-attachment-icon")
        imageShare.tap()
        assertShareSheet(app)
        shot(app, "share-sheet-attachment")
        dismissShareSheet(app)

        let notesActions = app.buttons["Actions for Gate notes.txt"]
        XCTAssertTrue(reveal(notesActions, in: app), "Attachment actions for the notes file are missing")
        if !notesActions.isHittable {
            dismissShareSheet(app)
        }
        XCTAssertTrue(notesActions.isHittable, "Share sheet was still covering the attachment actions")
        notesActions.tap()
        let menuShare = app.buttons["mail.share.attachment.menu.att_uitest_notes"]
        if menuShare.waitForExistence(timeout: 3) {
            menuShare.tap()
        } else {
            XCTAssertTrue(app.buttons["Share…"].waitForExistence(timeout: 3))
            app.buttons["Share…"].tap()
        }
        assertShareSheet(app)
        dismissShareSheet(app)

        let attachmentRow = app.descendants(matching: .any)["mail.attachment.row.att_uitest"]
        XCTAssertTrue(reveal(attachmentRow, in: app) || attachmentRow.waitForExistence(timeout: 2))
        attachmentRow.press(forDuration: 1.1)
        let longPressShare = app.buttons["mail.share.attachment.menu.att_uitest"]
        if longPressShare.waitForExistence(timeout: 3) {
            longPressShare.tap()
        } else {
            XCTAssertTrue(app.buttons["Share…"].waitForExistence(timeout: 3), "Long-press did not show Share…")
            app.buttons["Share…"].tap()
        }
        assertShareSheet(app)
        dismissShareSheet(app)
    }

    /// A short native swipe on the visible list row reveals Clear group. A full swipe is a separate test.
    private func revealAdaClear(_ app: XCUIApplication) -> XCUIElement {
        let window = app.windows.firstMatch.frame
        func visibleCell() -> XCUIElement? {
            let cells = app.cells.containing(.button, identifier: "mail.row.thr_uitest_gate")
            for index in 0..<cells.count {
                let cell = cells.element(boundBy: index)
                let frame = cell.frame
                guard frame.width > 40, frame.height > 40 else { continue }
                // A cell that only peeks in from above the screen still reports an intersecting frame.
                guard frame.minY > window.minY + 8, frame.maxY < window.maxY - 24 else { continue }
                guard frame.midY > window.minY + 40, frame.midY < window.maxY - 80 else { continue }
                return cell
            }
            return nil
        }
        XCTAssertTrue(matching(app, "mail.row.thr_uitest_gate").waitForExistence(timeout: 8), "Ada's message is not on screen")
        for _ in 0..<3 { app.swipeDown() }
        var target = visibleCell()
        for _ in 0..<6 where target == nil {
            let cells = app.cells.containing(.button, identifier: "mail.row.thr_uitest_gate")
            var goUp = true
            var closest = CGFloat.greatestFiniteMagnitude
            for index in 0..<cells.count {
                let frame = cells.element(boundBy: index).frame
                guard frame.height > 40 else { continue }
                let distance = abs(frame.midY - window.midY)
                if distance < closest {
                    closest = distance
                    goUp = frame.midY > window.midY
                }
            }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: goUp ? 0.72 : 0.42))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: goUp ? 0.48 : 0.68))
            start.press(forDuration: 0.05, thenDragTo: end)
            target = visibleCell()
        }
        let swipeTarget = target ?? matching(app, "mail.row.thr_uitest_gate")
        swipeTarget.swipeLeft()
        let identified = app.buttons["mail.group.clear.2026-10-15-ada-at-example-com"]
        if identified.waitForExistence(timeout: 2) { return identified }
        let start = swipeTarget.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        let end = swipeTarget.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
        start.press(forDuration: 0.15, thenDragTo: end)
        if identified.waitForExistence(timeout: 3) { return identified }
        let labeled = app.buttons["Clear group"].firstMatch
        XCTAssertTrue(labeled.waitForExistence(timeout: 2), "Swipe did not reveal Clear group")
        return labeled
    }

    private func assertGroupClearedAndUndo(_ app: XCUIApplication, shotName: String?) {
        let row = matching(app, "mail.row.thr_uitest_gate")
        XCTAssertTrue(row.waitForNonExistence(timeout: 4), "Clear group left the conversation on screen")
        if let shotName { shot(app, shotName) }
        let undo = app.buttons["mail.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "Undo did not appear")
        undo.tap()
        let restored = matching(app, "mail.row.thr_uitest_gate")
        let back = restored.waitForExistence(timeout: 2) || findRestoredGate(app)
        XCTAssertTrue(back, "Undo did not bring the conversation back")
    }

    /// A long clear swipe can leave the restored card off the screen. Look for it, both ways.
    private func findRestoredGate(_ app: XCUIApplication) -> Bool {
        let row = matching(app, "mail.row.thr_uitest_gate")
        for _ in 0..<4 {
            if row.exists { return true }
            app.swipeDown()
        }
        for _ in 0..<6 {
            if row.exists { return true }
            app.swipeUp()
        }
        return row.waitForExistence(timeout: 2)
    }

    private func launch(extra: [String] = [], appearance: String? = nil, environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-LojoMailUITest"] + extra
        if let appearance { args += ["-lojoAppearance", appearance] }
        app.launchArguments = args
        // A previous test's LOJO_THREAD or LOJO_DRAFT must not leak into this launch.
        app.launchEnvironment = environment
        app.launch()
        return app
    }

    private func openFolder(_ app: XCUIApplication, _ title: String) {
        XCTAssertTrue(app.buttons["mail.folders"].waitForExistence(timeout: 4))
        app.buttons["mail.folders"].tap()
        let inMenu = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'mail.folder.' AND (label == %@ OR label BEGINSWITH %@)",
            title,
            title + " "
        ))
        if inMenu.firstMatch.waitForExistence(timeout: 3) {
            inMenu.firstMatch.tap()
            return
        }
        let labeled = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, title))
        for index in 0..<labeled.count {
            let button = labeled.element(boundBy: index)
            if button.identifier.hasPrefix("nav.") { continue }
            button.tap()
            return
        }
        XCTFail("Folder \(title) is missing")
    }

    @discardableResult
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 5) -> Bool {
        scroll(element, in: app, swipes: swipes, down: false)
    }

    @discardableResult
    private func revealUp(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 6) -> Bool {
        scroll(element, in: app, swipes: swipes, down: true)
    }

    /// Moves a row until its center is hittable, below the navigation bar, and above the dock.
    /// A swipe that overshoots is reversed so the row is not scrolled off the list.
    private func scrollUntilTapClear(_ element: () -> XCUIElement, in app: XCUIApplication, swipes: Int = 10) -> Bool {
        let window = app.windows.firstMatch.frame
        let topSafe = window.minY + 120
        let dockTop = window.maxY - 100
        for _ in 0..<swipes {
            let row = element()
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
        let row = element()
        guard row.exists else { return false }
        let centerY = row.frame.midY
        return centerY > topSafe && centerY < dockTop && row.isHittable
    }

    private func hasLabel(_ app: XCUIApplication, _ label: String) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label == %@", label)).count > 0
            || app.buttons.matching(NSPredicate(format: "label == %@", label)).count > 0
    }

    private func revealLabelPrefix(_ app: XCUIApplication, _ prefix: String, swipes: Int = 4) -> Bool {
        let query = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
        if query.count > 0 { return true }
        for _ in 0..<swipes {
            app.swipeUp()
            if query.count > 0 { return true }
        }
        return query.count > 0
    }

    private func revealLabel(_ app: XCUIApplication, _ label: String, swipes: Int = 6) -> Bool {
        if hasLabel(app, label) { return true }
        for _ in 0..<swipes {
            app.swipeUp()
            if hasLabel(app, label) { return true }
        }
        return hasLabel(app, label)
    }

    private func scroll(_ element: XCUIElement, in app: XCUIApplication, swipes: Int, down: Bool) -> Bool {
        if element.exists { return true }
        for _ in 0..<swipes {
            if down { app.swipeDown() } else { app.swipeUp() }
            if element.waitForExistence(timeout: 1) { return true }
        }
        return element.exists
    }

    /// A filled multiline field keeps its identifier. Its accessibility label may be the text itself.
    private func composeValue(_ app: XCUIApplication, _ identifier: String) -> String {
        let element = app.descendants(matching: .any)[identifier]
        XCTAssertTrue(element.waitForExistence(timeout: 6), "\(identifier) is missing")
        if let value = element.value as? String, !value.isEmpty { return value }
        let nested = element.textViews.firstMatch
        if nested.exists, let value = nested.value as? String, !value.isEmpty { return value }
        let nestedField = element.textFields.firstMatch
        if nestedField.exists, let value = nestedField.value as? String, !value.isEmpty { return value }
        return ""
    }

    /// Scrolls the action bar until the button's center is on screen. Asking `isHittable` for a button still off the bar fails the test.
    private func revealBarButton(_ app: XCUIApplication, _ identifier: String) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 4), "\(identifier) is missing from the action bar")
        let bar = app.descendants(matching: .any)["thread.action-bar"]
        let screen = app.windows.firstMatch.frame.insetBy(dx: 8, dy: 0)
        for _ in 0..<8 {
            let frame = button.frame
            if frame.width > 1, frame.height > 1, screen.contains(CGPoint(x: frame.midX, y: frame.midY)) { return }
            if frame.midX < screen.minX { bar.swipeRight() } else { bar.swipeLeft() }
        }
        XCTFail("\(identifier) is off the action bar")
    }

    private func dismissSearch(_ app: XCUIApplication) {
        let search = app.searchFields.firstMatch
        guard search.exists else { return }
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.waitForExistence(timeout: 2), cancel.isHittable {
            cancel.tap()
            return
        }
        if app.buttons["nav.search"].exists {
            app.swipeDown()
        }
    }

    private func openSpark(_ app: XCUIApplication, _ identifier: String, _ label: String) {
        let item = app.buttons[identifier]
        if !item.exists {
            let spark = app.buttons["nav.spark"]
            XCTAssertTrue(spark.waitForExistence(timeout: 6), "Spark is missing from the dock")
            spark.tap()
        }
        if item.waitForExistence(timeout: 4) {
            item.tap()
            return
        }
        let labeled = app.buttons[label]
        XCTAssertTrue(labeled.waitForExistence(timeout: 3), "\(label) is missing from Spark")
        labeled.tap()
    }

    private func composeButton(_ app: XCUIApplication) -> XCUIElement {
        let identified = app.buttons["mail.compose"].firstMatch
        if identified.exists { return identified }
        return app.buttons["New message"].firstMatch
    }

    /// The first hittable element with this identifier. SwiftUI often exposes the same id twice.
    private func matching(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        let matches = app.descendants(matching: .any).matching(identifier: identifier)
        for index in 0..<matches.count {
            let element = matches.element(boundBy: index)
            if element.isHittable { return element }
        }
        return matches.firstMatch
    }

    private func dismissCompose(_ app: XCUIApplication) {
        if app.buttons["compose.cancel"].waitForExistence(timeout: 4) {
            app.buttons["compose.cancel"].tap()
        } else if app.buttons["Cancel"].waitForExistence(timeout: 2) {
            app.buttons["Cancel"].tap()
        } else if app.buttons["Close"].waitForExistence(timeout: 2) {
            app.buttons["Close"].tap()
        } else if app.buttons["Done"].waitForExistence(timeout: 2) {
            app.buttons["Done"].tap()
        }
        if app.buttons["Close without saving"].waitForExistence(timeout: 2) {
            app.buttons["Close without saving"].tap()
        }
    }

    private func openApprovalQueue(_ app: XCUIApplication) {
        if app.buttons["mail.approval-queue.banner"].waitForExistence(timeout: 3) {
            app.buttons["mail.approval-queue.banner"].tap()
            return
        }
        app.buttons["mail.more"].tap()
        let item = app.descendants(matching: .any)["mail.approval-queue"]
        if item.waitForExistence(timeout: 3) {
            item.tap()
            return
        }
        if app.buttons["Approval queue"].waitForExistence(timeout: 2) {
            app.buttons["Approval queue"].tap()
        }
    }

    private func tapListShare(_ app: XCUIApplication) {
        let identified = app.buttons["mail.share.list"]
        if identified.waitForExistence(timeout: 3) {
            identified.tap()
            return
        }
        let labeled = app.buttons["Share"]
        XCTAssertTrue(labeled.waitForExistence(timeout: 3), "Share is missing from the list")
        labeled.tap()
    }

    /// SwiftUI draws the same menu button twice. `firstMatch` is the one XCTest can tap.
    private func shareChoice(_ app: XCUIApplication, _ identifier: String, _ label: String) -> XCUIElement {
        let identified = app.buttons.matching(identifier: identifier).firstMatch
        if identified.exists { return identified }
        return app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// A double tap selects one word. A long press on the body used to open the message menu and never went idle.
    private func selectMessageText(_ app: XCUIApplication) {
        let body = app.textViews["mail.message.body.msg_uitest_gate"]
        XCTAssertTrue(body.waitForExistence(timeout: 6), "Message text is not on screen")
        body.doubleTap()
        let selectAll = app.menuItems["Select All"].firstMatch
        if selectAll.waitForExistence(timeout: 1) {
            selectAll.tap()
            return
        }
        let selectAllButton = app.buttons["Select All"].firstMatch
        if selectAllButton.waitForExistence(timeout: 1) {
            selectAllButton.tap()
        }
    }

    private func assertShareSheet(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let sheet = app.descendants(matching: .any)["mail.share.sheet"]
        let copy = app.buttons["Copy"]
        let activity = app.otherElements["ActivityListView"]
        let collection = app.collectionViews["activityCollectionView"]
        let appeared = sheet.waitForExistence(timeout: 8)
            || copy.waitForExistence(timeout: 2)
            || activity.waitForExistence(timeout: 1)
            || collection.waitForExistence(timeout: 1)
        XCTAssertTrue(appeared, "Share sheet did not appear", file: file, line: line)
    }

    private func shareSheetIsUp(_ app: XCUIApplication) -> Bool {
        app.descendants(matching: .any)["mail.share.sheet"].exists
            || app.buttons["Copy"].exists
            || app.otherElements["ActivityListView"].exists
            || app.collectionViews["activityCollectionView"].exists
    }

    private func dismissShareSheet(_ app: XCUIApplication) {
        for _ in 0..<6 {
            if !shareSheetIsUp(app) { return }
            let close = app.buttons["Close"].firstMatch
            let sheet = app.descendants(matching: .any)["mail.share.sheet"]
            // A short swipeDown on the share sheet can scroll the activity list and leave the sheet up.
            if close.waitForExistence(timeout: 1) {
                if close.isHittable {
                    close.tap()
                } else {
                    close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                }
            } else if sheet.exists {
                let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
                let end = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
                start.press(forDuration: 0.05, thenDragTo: end)
            } else {
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            }
            if !shareSheetIsUp(app) { return }
            _ = sheet.waitForNonExistence(timeout: 2)
        }
        if shareSheetIsUp(app) {
            let close = app.buttons["Close"].firstMatch
            if close.exists {
                close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            } else {
                app.swipeDown()
            }
            _ = app.descendants(matching: .any)["mail.share.sheet"].waitForNonExistence(timeout: 3)
        }
    }

    private func waitForNextdoorBody(_ body: XCUIElement, in app: XCUIApplication, name: String) -> String {
        let start = Date()
        var shown = ""
        while Date().timeIntervalSince(start) < 12 {
            shown = body.label + " " + ((body.value as? String) ?? "")
            let endOnScreen = app.staticTexts["End of Nextdoor notice"].exists
            if (shown.contains("End of Nextdoor notice") || endOnScreen), body.frame.height > 400 { return shown }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTFail("\(name) did not grow into a tall message. height=\(body.frame.height) label=\(shown)")
        return shown
    }

    private func scrollMessageToTop(_ body: XCUIElement, in app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        for _ in 0..<16 {
            if body.frame.minY >= window.minY, body.frame.minY < window.midY { return }
            app.swipeDown()
        }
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
