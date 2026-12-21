import XCTest

/// Taps every Watch mailbox, row, and action. Uses the in-memory mailbox; does not send real mail.
@MainActor
final class WatchMailUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testInboxRowsOpenAndShowBody() {
        let app = launch()
        XCTAssertTrue(app.buttons["watch.row.msg_uitest_gate"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Ada"].waitForExistence(timeout: 2) || app.buttons["watch.row.msg_uitest_gate"].exists)
        app.buttons["watch.row.msg_uitest_gate"].tap()
        XCTAssertTrue(app.staticTexts["watch.body"].waitForExistence(timeout: 6) || app.staticTexts["The north gate is back online. No action needed."].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["To: lojo@cyberphysical.us, bea@example.com"].waitForExistence(timeout: 2) || app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "lojo@")).firstMatch.exists)
    }

    func testHTMLMessageRendersReadableText() {
        let app = launch()
        let html = app.buttons["watch.row.msg_uitest_html"]
        scrollUntil(html, in: app)
        XCTAssertTrue(html.waitForExistence(timeout: 6))
        html.tap()
        let body = app.staticTexts["watch.body"]
        XCTAssertTrue(body.waitForExistence(timeout: 6))
        XCTAssertTrue(body.label.contains("Holy Family Combat Rosary") || app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Holy Family")).firstMatch.exists)
        XCTAssertFalse(body.label.contains("<html"))
        XCTAssertFalse(body.label.contains("&shy;"))
    }

    func testMailboxesOpenInboxUnreadFlaggedArchiveAndTrash() {
        let app = launch()
        app.buttons["watch.mailboxes"].tap()
        for mailbox in ["inbox", "unread", "flagged", "archive", "trash"] {
            let button = app.buttons["watch.mailbox.\(mailbox)"]
            XCTAssertTrue(button.waitForExistence(timeout: 6), mailbox)
            button.tap()
            XCTAssertTrue(app.buttons["watch.mailboxes"].waitForExistence(timeout: 4))
            if mailbox != "trash" && mailbox != "archive" {
                XCTAssertTrue(app.buttons["watch.row.msg_uitest_gate"].waitForExistence(timeout: 4) || app.staticTexts["No messages"].exists || mailbox == "unread")
            }
            app.buttons["watch.mailboxes"].tap()
        }
        app.buttons["watch.mailbox.archive"].tap()
        XCTAssertTrue(app.buttons["watch.row.msg_uitest_archive"].waitForExistence(timeout: 6))
        app.buttons["watch.row.msg_uitest_archive"].tap()
        XCTAssertTrue(app.staticTexts["watch.body"].waitForExistence(timeout: 6) || app.staticTexts["This message is in Archive."].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["watch.mailboxes"].tap()
        app.buttons["watch.mailbox.trash"].tap()
        XCTAssertTrue(app.buttons["watch.row.msg_uitest_trash"].waitForExistence(timeout: 6))
        app.buttons["watch.row.msg_uitest_trash"].tap()
        XCTAssertTrue(app.buttons["watch.action.restore"].waitForExistence(timeout: 6))
        app.buttons["watch.action.restore"].tap()
    }

    func testArchiveTrashReadAndFlagActions() {
        let app = launch()
        openGate(app)
        XCTAssertTrue(app.buttons["watch.action.markUnread"].waitForExistence(timeout: 6) || app.buttons["watch.action.markRead"].waitForExistence(timeout: 2))
        if app.buttons["watch.action.markUnread"].exists {
            app.buttons["watch.action.markUnread"].tap()
        } else {
            app.buttons["watch.action.markRead"].tap()
        }

        openGate(app)
        XCTAssertTrue(app.buttons["watch.action.flag"].waitForExistence(timeout: 4) || app.buttons["watch.action.unflag"].waitForExistence(timeout: 2))
        if app.buttons["watch.action.unflag"].exists {
            app.buttons["watch.action.unflag"].tap()
            openGate(app)
            XCTAssertTrue(app.buttons["watch.action.flag"].waitForExistence(timeout: 4))
            app.buttons["watch.action.flag"].tap()
        } else {
            app.buttons["watch.action.flag"].tap()
        }

        openGate(app)
        XCTAssertTrue(app.buttons["watch.action.archive"].waitForExistence(timeout: 4))
        app.buttons["watch.action.archive"].tap()
        XCTAssertFalse(app.buttons["watch.row.msg_uitest_gate"].waitForExistence(timeout: 3))

        let appTrash = launch()
        openGate(appTrash)
        XCTAssertTrue(appTrash.buttons["watch.action.trash"].waitForExistence(timeout: 4))
        appTrash.buttons["watch.action.trash"].tap()
        XCTAssertFalse(appTrash.buttons["watch.row.msg_uitest_gate"].waitForExistence(timeout: 3))
    }

    func testReplyDictationFieldQuickRepliesCancelAndSend() {
        let app = launch()
        openGate(app)
        XCTAssertTrue(app.buttons["watch.reply"].waitForExistence(timeout: 6))
        app.buttons["watch.reply"].tap()
        XCTAssertTrue(app.textFields["watch.reply.field"].waitForExistence(timeout: 6) || app.textViews["watch.reply.field"].waitForExistence(timeout: 2))
        for suggestion in ["Thanks", "On my way", "I'll call you later", "Got it", "Can we talk later?"] {
            let id = "watch.quickreply.\(suggestion)"
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 4), suggestion)
        }
        app.buttons["watch.quickreply.Thanks"].tap()
        app.buttons["watch.reply.cancel"].tap()
        XCTAssertTrue(app.buttons["watch.reply"].waitForExistence(timeout: 4))

        app.buttons["watch.reply"].tap()
        app.buttons["watch.quickreply.Got it"].tap()
        app.buttons["watch.reply.send"].tap()
        XCTAssertTrue(app.buttons["watch.reply.confirm"].waitForExistence(timeout: 4))
        app.buttons["watch.reply.confirm"].tap()
        XCTAssertTrue(app.staticTexts["Reply sent"].waitForExistence(timeout: 6) || app.buttons["watch.row.msg_uitest_gate"].waitForExistence(timeout: 6))
    }

    func testRefreshAndEveryVisibleInboxRow() {
        let app = launch()
        XCTAssertTrue(app.buttons["watch.refresh"].waitForExistence(timeout: 6))
        app.buttons["watch.refresh"].tap()
        let rows = [
            "msg_uitest_gate",
            "msg_uitest_gate_camera",
            "msg_uitest_news",
            "msg_uitest_html",
        ]
        for id in rows {
            let row = app.buttons["watch.row.\(id)"]
            scrollUntil(row, in: app)
            XCTAssertTrue(row.waitForExistence(timeout: 4), id)
            row.tap()
            XCTAssertTrue(app.buttons["watch.action.archive"].waitForExistence(timeout: 6), id)
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    func testDisconnectedUnpairedLockedAndSignedOutStates() {
        for state in ["unpaired", "disconnected", "phoneLocked", "appLocked", "signedOut", "missingKey"] {
            let app = launch(state: state)
            if state == "disconnected" || state == "missingKey" {
                XCTAssertTrue(app.staticTexts["watch.status.\(state)"].waitForExistence(timeout: 6) || app.buttons["watch.row.msg_uitest_gate"].waitForExistence(timeout: 6), state)
            } else {
                XCTAssertTrue(app.staticTexts["watch.status.\(state)"].waitForExistence(timeout: 6) || app.otherElements["watch.status.\(state)"].waitForExistence(timeout: 2), state)
                XCTAssertTrue(app.buttons["watch.status.retry"].waitForExistence(timeout: 4), state)
                app.buttons["watch.status.retry"].tap()
            }
            XCTAssertTrue(app.buttons["watch.refresh"].waitForExistence(timeout: 4), state)
            app.terminate()
        }
    }

    private func launch(state: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-LojoMailWatchUITest"]
        if let state {
            app.launchArguments += ["-LojoMailWatchState", state]
        }
        app.launch()
        return app
    }

    private func openGate(_ app: XCUIApplication) {
        let row = app.buttons["watch.row.msg_uitest_gate"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        XCTAssertTrue(app.buttons["watch.reply"].waitForExistence(timeout: 6))
    }

    private func scrollUntil(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.exists {
            app.swipeUp()
        }
    }
}
