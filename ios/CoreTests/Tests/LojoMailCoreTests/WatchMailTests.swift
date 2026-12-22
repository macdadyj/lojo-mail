import Foundation
import XCTest
@testable import LojoMailCore

final class WatchMailTests: XCTestCase {
    func testMailboxesMatchThePhoneFoldersAppleMailShowsOnWatch() {
        XCTAssertEqual(WatchMailbox.allCases.map(\.title), ["Inbox", "Unread", "Flagged", "Archive", "Trash"])
        XCTAssertEqual(WatchMailbox.unread.sourceFolder, .inbox)
        XCTAssertEqual(WatchMailbox.flagged.sourceFolder, .inbox)
        XCTAssertEqual(WatchMailbox.archive.sourceFolder, .archive)
        XCTAssertEqual(WatchMailbox.trash.sourceFolder, .trash)
        XCTAssertEqual(WatchMailbox.inbox.identifier, "watch.mailbox.inbox")
    }

    func testRowsFilterUnreadAndFlaggedAndKeepSenderPreviewAndTime() throws {
        var store = try WatchUITestFixture.store()
        let inbox = store.snapshot(mailbox: .inbox, state: .ready)
        XCTAssertFalse(inbox.rows.isEmpty)
        let gate = try XCTUnwrap(inbox.rows.first { $0.id == UITestFixtures.messageId })
        XCTAssertEqual(gate.sender, "Ada")
        XCTAssertEqual(gate.subject, "Gate sensor")
        XCTAssertTrue(gate.preview.contains("north gate"))
        XCTAssertTrue(gate.unread)
        XCTAssertTrue(gate.flagged)
        XCTAssertFalse(WatchMailChrome.timestamp(gate.date).isEmpty)

        let unread = store.snapshot(mailbox: .unread, state: .ready)
        XCTAssertTrue(unread.rows.allSatisfy(\.unread))
        XCTAssertTrue(unread.rows.contains { $0.id == UITestFixtures.messageId })

        let flagged = store.snapshot(mailbox: .flagged, state: .ready)
        XCTAssertEqual(flagged.rows.map(\.id), [UITestFixtures.messageId])

        XCTAssertEqual(store.snapshot(mailbox: .archive, state: .ready).rows.map(\.id), ["msg_uitest_archive"])
        XCTAssertEqual(store.snapshot(mailbox: .trash, state: .ready).rows.map(\.id), ["msg_uitest_trash"])
        XCTAssertGreaterThan(inbox.unreadCount, 0)
        _ = store.apply(.markRead, to: UITestFixtures.messageId)
        XCTAssertEqual(store.snapshot(mailbox: .unread, state: .ready).rows.contains { $0.id == UITestFixtures.messageId }, false)
    }

    func testHTMLBodyBecomesReadableWatchText() throws {
        let store = try WatchUITestFixture.store()
        let message = try XCTUnwrap(store.message(id: UITestFixtures.htmlMessageId))
        let body = WatchMailBody.readable(message: message, body: store.bodies[message.id])
        XCTAssertTrue(body.text.contains("Holy Family Combat Rosary"))
        XCTAssertFalse(body.text.contains("<html"))
        XCTAssertFalse(body.text.contains("<script"))
        XCTAssertFalse(body.text.contains("&shy;"))
        XCTAssertEqual(body.sender, "Roman Catholic Gear")
        XCTAssertFalse(body.to.isEmpty)
    }

    func testPlainTextBodyStaysPlain() throws {
        let store = try WatchUITestFixture.store()
        let message = try XCTUnwrap(store.message(id: UITestFixtures.messageId))
        let body = WatchMailBody.readable(message: message, body: store.bodies[message.id])
        XCTAssertEqual(body.text, "The north gate is back online. No action needed.")
        XCTAssertTrue(body.to.contains("bea@example.com") || body.to.contains("lojo@cyberphysical.us"))
    }

    func testEveryWatchActionUpdatesTheInMemoryMailbox() throws {
        var store = try WatchUITestFixture.store()
        XCTAssertTrue(store.apply(.markRead, to: UITestFixtures.messageId))
        XCTAssertEqual(store.message(id: UITestFixtures.messageId)?.unread, false)
        XCTAssertTrue(store.apply(.markUnread, to: UITestFixtures.messageId))
        XCTAssertEqual(store.message(id: UITestFixtures.messageId)?.unread, true)
        XCTAssertTrue(store.apply(.unflag, to: UITestFixtures.messageId))
        XCTAssertEqual(store.message(id: UITestFixtures.messageId)?.starred, false)
        XCTAssertTrue(store.apply(.flag, to: UITestFixtures.messageId))
        XCTAssertEqual(store.message(id: UITestFixtures.messageId)?.starred, true)
        XCTAssertTrue(store.apply(.archive, to: UITestFixtures.messageId))
        XCTAssertNil(store.inbox.first { $0.id == UITestFixtures.messageId })
        XCTAssertEqual(store.archive.first?.id, UITestFixtures.messageId)
        XCTAssertTrue(store.apply(.trash, to: "msg_uitest_archive"))
        XCTAssertEqual(store.trash.first?.id, "msg_uitest_archive")
        XCTAssertTrue(store.apply(.restore, to: "msg_uitest_trash"))
        XCTAssertEqual(store.inbox.first?.id, "msg_uitest_trash")
        XCTAssertFalse(store.apply(.archive, to: "missing"))
    }

    func testReplyAndNotificationActions() throws {
        var store = try WatchUITestFixture.store()
        XCTAssertFalse(store.reply(to: UITestFixtures.messageId, text: "   "))
        XCTAssertTrue(store.reply(to: UITestFixtures.messageId, text: "Thanks"))
        XCTAssertEqual(store.lastReply?.text, "Thanks")
        XCTAssertEqual(store.message(id: UITestFixtures.messageId)?.unread, false)
        XCTAssertTrue(store.applyNotification(.markRead, to: "msg_uitest_gate_camera", reply: nil))
        XCTAssertTrue(store.applyNotification(.archive, to: "msg_uitest_news", reply: nil))
        XCTAssertTrue(store.applyNotification(.reply, to: UITestFixtures.htmlMessageId, reply: "On my way"))
        XCTAssertEqual(store.lastReply?.text, "On my way")
        XCTAssertEqual(WatchQuickReply.suggestions.count, 5)
        XCTAssertEqual(WatchNotificationAction.from(identifier: "WATCH_ARCHIVE"), .archive)
        XCTAssertEqual(WatchNotificationAction.from(identifier: "WATCH_REPLY"), .reply)
        XCTAssertEqual(WatchNotificationAction.from(identifier: "WATCH_MARK_READ"), .markRead)
        XCTAssertNil(WatchNotificationAction.from(identifier: "OTHER"))
        XCTAssertEqual(WatchNotificationAction.category, "LOJO_MAIL_NEW")
    }

    func testWatchConnectivityPayloadsRoundTripAndNeverCarrySecrets() throws {
        let store = try WatchUITestFixture.store()
        let snapshot = store.snapshot(mailbox: .inbox, state: .ready)
        let context = try WatchMailChrome.context(from: snapshot)
        XCTAssertFalse(WatchMailChrome.payloadContainsSecret(context))
        XCTAssertEqual(WatchMailChrome.snapshot(from: context)?.unreadCount, snapshot.unreadCount)
        XCTAssertEqual(WatchMailChrome.snapshot(from: context)?.rows.count, snapshot.rows.count)

        let requests: [WatchRequest] = [
            .refresh(mailbox: "inbox"),
            .open(messageId: UITestFixtures.messageId, mailbox: "inbox"),
            .act(messageId: UITestFixtures.messageId, action: .archive, mailbox: "archive"),
            .act(messageId: UITestFixtures.messageId, action: .trash, mailbox: "trash"),
            .act(messageId: UITestFixtures.messageId, action: .markRead, mailbox: "inbox"),
            .act(messageId: UITestFixtures.messageId, action: .markUnread, mailbox: "unread"),
            .act(messageId: UITestFixtures.messageId, action: .flag, mailbox: "flagged"),
            .act(messageId: UITestFixtures.messageId, action: .unflag, mailbox: "flagged"),
            .act(messageId: UITestFixtures.messageId, action: .restore, mailbox: "trash"),
            .reply(messageId: UITestFixtures.messageId, text: "Thanks", mailbox: "inbox"),
            .notification(messageId: UITestFixtures.messageId, action: .reply, reply: "Got it", mailbox: "inbox"),
        ]
        for request in requests {
            let encoded = try WatchMailChrome.encode(request)
            XCTAssertFalse(WatchMailChrome.payloadContainsSecret(encoded))
            XCTAssertEqual(WatchMailChrome.decodeRequest(encoded), request)
        }

        let body = WatchMailBody.readable(message: try XCTUnwrap(store.message(id: UITestFixtures.messageId)), body: store.bodies[UITestFixtures.messageId])
        for reply in [WatchReplyPayload.snapshot(snapshot), .body(body), .ack("Reply sent"), .failure("iPhone unavailable")] {
            let encoded = try WatchMailChrome.encode(reply)
            let decoded = try XCTUnwrap(WatchMailChrome.decodeReply(encoded))
            switch (decoded, reply) {
            case (.snapshot(let got), .snapshot(let want)):
                XCTAssertEqual(got.state, want.state)
                XCTAssertEqual(got.mailbox, want.mailbox)
                XCTAssertEqual(got.unreadCount, want.unreadCount)
                XCTAssertEqual(got.rows, want.rows)
            default:
                XCTAssertEqual(decoded, reply)
            }
        }
        XCTAssertTrue(WatchMailChrome.payloadContainsSecret(["sessionToken": "nope"]))
        XCTAssertTrue(WatchMailChrome.payloadContainsSecret(["note": "hs_secret"]))
    }

    func testLinkStatesCoverUnpairedDisconnectedLockedAndSignedOut() {
        XCTAssertEqual(WatchMailChrome.linkState(paired: false, reachable: false, phoneLocked: false, appLocked: false, signedIn: true, hasKey: true, hasCache: false), .unpaired)
        XCTAssertEqual(WatchMailChrome.linkState(paired: true, reachable: false, phoneLocked: false, appLocked: false, signedIn: true, hasKey: true, hasCache: true), .disconnected)
        XCTAssertEqual(WatchMailChrome.linkState(paired: true, reachable: true, phoneLocked: true, appLocked: false, signedIn: true, hasKey: true, hasCache: true), .phoneLocked)
        XCTAssertEqual(WatchMailChrome.linkState(paired: true, reachable: true, phoneLocked: false, appLocked: true, signedIn: true, hasKey: true, hasCache: true), .appLocked)
        XCTAssertEqual(WatchMailChrome.linkState(paired: true, reachable: true, phoneLocked: false, appLocked: false, signedIn: false, hasKey: true, hasCache: false), .signedOut)
        XCTAssertEqual(WatchMailChrome.linkState(paired: true, reachable: true, phoneLocked: false, appLocked: false, signedIn: true, hasKey: false, hasCache: true), .missingKey)
        XCTAssertEqual(WatchMailChrome.linkState(paired: true, reachable: true, phoneLocked: false, appLocked: false, signedIn: true, hasKey: true, hasCache: true), .ready)
        for state in [WatchLinkState.unpaired, .disconnected, .phoneLocked, .appLocked, .signedOut, .missingKey, .ready] {
            XCTAssertFalse(state.title.isEmpty)
            XCTAssertFalse(state.detail.isEmpty)
            XCTAssertEqual(state.identifier, "watch.status.\(state.rawValue)")
        }
        XCTAssertTrue(WatchLinkState.ready.showsMail)
        XCTAssertTrue(WatchLinkState.disconnected.showsMail)
        XCTAssertFalse(WatchLinkState.unpaired.showsMail)
        XCTAssertFalse(WatchLinkState.appLocked.showsMail)
        XCTAssertEqual(WatchLinkState.appLocked.publishedUnreadCount(4), 0)
        XCTAssertEqual(WatchLinkState.signedOut.publishedUnreadCount(4), 0)
        XCTAssertEqual(WatchLinkState.phoneLocked.publishedUnreadCount(4), 0)
        XCTAssertEqual(WatchLinkState.ready.publishedUnreadCount(4), 4)
        XCTAssertTrue(WatchLinkState.phoneLocked.detail.contains("envelope key"))
        XCTAssertTrue(WatchLinkState.missingKey.detail.contains("never receives"))
        XCTAssertEqual(WatchMailChrome.watchBundleId, "com.lojo.Mail.watchkitapp")
        XCTAssertEqual(WatchMailChrome.widgetsBundleId, "com.lojo.Mail.watchkitapp.widgets")
        XCTAssertEqual(WatchMailChrome.appGroup, "group.com.lojo.Mail")
        XCTAssertEqual(WatchMessageAction.allCases.map(\.identifier), [
            "watch.action.archive", "watch.action.trash", "watch.action.markRead", "watch.action.markUnread",
            "watch.action.flag", "watch.action.unflag", "watch.action.restore",
        ])
    }

    func testLockAndSignOutClearTheOpenMessageAndUnreadCount() throws {
        let store = try WatchUITestFixture.store()
        let rows = store.snapshot(mailbox: .archive, state: .ready).rows
        for state in [WatchLinkState.appLocked, .phoneLocked, .signedOut] {
            let visible = WatchMailChrome.visibleSession(
                state: state,
                mailbox: .archive,
                unreadCount: 3,
                rows: rows,
                openedMessageId: "msg_uitest_archive",
                showMailboxes: true
            )
            XCTAssertEqual(visible.unreadCount, 0, state.rawValue)
            XCTAssertTrue(visible.rows.isEmpty, state.rawValue)
            XCTAssertNil(visible.openedMessageId, state.rawValue)
            XCTAssertFalse(visible.showMailboxes, state.rawValue)
        }
        let ready = WatchMailChrome.visibleSession(
            state: .ready,
            mailbox: .archive,
            unreadCount: 3,
            rows: rows,
            openedMessageId: "msg_uitest_archive",
            showMailboxes: false
        )
        XCTAssertEqual(ready.unreadCount, 3)
        XCTAssertEqual(ready.openedMessageId, "msg_uitest_archive")
        XCTAssertEqual(ready.rows.map(\.id), ["msg_uitest_archive"])
    }

    func testUnreachableRepliesAndMutationsAreNotQueued() {
        let refresh = WatchRequest.refresh(mailbox: "archive")
        XCTAssertTrue(refresh.mayQueueWhenUnreachable)
        XCTAssertTrue(refresh.acceptedFromQueuedTransfer)

        let mutations: [WatchRequest] = [
            .open(messageId: UITestFixtures.messageId, mailbox: "archive"),
            .act(messageId: UITestFixtures.messageId, action: .archive, mailbox: "archive"),
            .act(messageId: UITestFixtures.messageId, action: .trash, mailbox: "trash"),
            .act(messageId: UITestFixtures.messageId, action: .markRead, mailbox: "inbox"),
            .reply(messageId: UITestFixtures.messageId, text: "Thanks", mailbox: "inbox"),
            .notification(messageId: UITestFixtures.messageId, action: .reply, reply: "Got it", mailbox: "inbox"),
            .notification(messageId: UITestFixtures.messageId, action: .archive, reply: nil, mailbox: "inbox"),
        ]
        for request in mutations {
            XCTAssertFalse(request.mayQueueWhenUnreachable, request.kind)
            XCTAssertFalse(request.acceptedFromQueuedTransfer, request.kind)
        }
    }

    func testExplicitMailboxSurvivesAnIPhoneRestart() {
        // After a restart the phone remembers Inbox. The Watch is still on Archive and says so.
        let remembered = WatchMailbox.inbox
        let requested = WatchRequest.act(messageId: "msg_uitest_archive", action: .markRead, mailbox: "archive")
        let updated = WatchMailbox(rawValue: requested.mailbox) ?? remembered
        XCTAssertEqual(updated, .archive)
        XCTAssertEqual(WatchMailChrome.mailboxAfterAction(current: updated), .archive)
        XCTAssertEqual(WatchRequest.refresh(mailbox: "trash").mailbox, "trash")
    }

    func testActionsKeepTheMailboxTheWatchIsShowing() {
        XCTAssertEqual(WatchMailChrome.mailboxAfterAction(current: .archive), .archive)
        XCTAssertEqual(WatchMailChrome.mailboxAfterAction(current: .trash), .trash)
        XCTAssertEqual(WatchMailChrome.mailboxAfterAction(current: .flagged), .flagged)
        XCTAssertEqual(WatchMailChrome.mailboxAfterAction(current: .unread), .unread)
    }

    func testLockedMessageWithoutABodyAsksForTheIPhoneKey() throws {
        let store = try WatchUITestFixture.store()
        var message = try XCTUnwrap(store.message(id: UITestFixtures.htmlMessageId))
        message.locked = true
        let body = WatchMailBody.readable(message: message, body: nil)
        XCTAssertTrue(body.locked)
        XCTAssertEqual(body.text, "")
        XCTAssertEqual(body.error, WatchLinkState.missingKey.detail)
    }
}
