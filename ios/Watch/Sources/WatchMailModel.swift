import Foundation
import Observation
import WidgetKit

@MainActor
@Observable
final class WatchMailModel {
    var state: WatchLinkState = .disconnected
    var mailbox: WatchMailbox = .inbox
    var rows: [WatchMailRow] = []
    var unreadCount = 0
    var opened: WatchMailBody?
    var statusMessage: String?
    var busy = false
    var showMailboxes = false
    var composing = false
    var confirmingReply = false
    var replyText = ""
    var lastAction: String?

    let uiTest: Bool
    private var store: WatchMailStore
    private let client = WatchSessionClient()
    private let forcedState: WatchLinkState?

    init() {
        let args = ProcessInfo.processInfo.arguments
        uiTest = args.contains(WatchUITestFixture.launchArgument)
        if let index = args.firstIndex(of: WatchUITestFixture.stateArgument), args.indices.contains(index + 1) {
            forcedState = WatchLinkState(rawValue: args[index + 1])
        } else {
            forcedState = nil
        }
        store = (try? WatchUITestFixture.store()) ?? WatchMailStore()
        if uiTest {
            applyFixture()
        }
    }

    func start() {
        if uiTest {
            applyFixture()
            return
        }
        client.onSnapshot = { [weak self] snapshot in
            self?.apply(snapshot)
        }
        client.start()
        client.refreshLink()
        updateLinkState()
        Task { await refresh() }
    }

    func refresh() async {
        if uiTest {
            applyFixture()
            return
        }
        busy = true
        defer { busy = false }
        client.refreshLink()
        updateLinkState()
        guard state.showsMail || state == .ready else { return }
        switch await client.send(.refresh(mailbox: mailbox.rawValue)) {
        case .snapshot(let snapshot):
            apply(snapshot)
        case .failure(let message):
            statusMessage = message
            updateLinkState()
        case .body, .ack:
            break
        }
    }

    func openMailbox(_ mailbox: WatchMailbox) {
        self.mailbox = mailbox
        showMailboxes = false
        opened = nil
        if uiTest {
            rows = store.snapshot(mailbox: mailbox, state: state).rows
            return
        }
        Task { await refresh() }
    }

    func open(_ row: WatchMailRow) async {
        lastAction = "open:\(row.id)"
        if uiTest {
            guard let message = store.message(id: row.id) else { return }
            opened = WatchMailBody.readable(message: message, body: store.bodies[row.id])
            _ = store.apply(.markRead, to: row.id)
            rows = store.snapshot(mailbox: mailbox, state: .ready).rows
            unreadCount = WatchMailChrome.unreadCount(in: store.inbox)
            return
        }
        busy = true
        defer { busy = false }
        switch await client.send(.open(messageId: row.id, mailbox: mailbox.rawValue)) {
        case .body(let body):
            opened = body
        case .failure(let message):
            statusMessage = message
        case .snapshot(let snapshot):
            apply(snapshot)
        case .ack:
            break
        }
    }

    func perform(_ action: WatchMessageAction) async {
        guard let opened else { return }
        lastAction = action.rawValue
        if uiTest {
            _ = store.apply(action, to: opened.id)
            self.opened = nil
            applyFixture()
            return
        }
        busy = true
        defer { busy = false }
        switch await client.send(.act(messageId: opened.id, action: action, mailbox: mailbox.rawValue)) {
        case .snapshot(let snapshot):
            self.opened = nil
            apply(snapshot)
        case .failure(let message):
            statusMessage = message
        case .body, .ack:
            self.opened = nil
        }
    }

    func beginReply() {
        composing = true
        confirmingReply = false
        replyText = ""
        lastAction = "reply"
    }

    func chooseQuickReply(_ suggestion: String) {
        replyText = suggestion
        lastAction = "quick:\(suggestion)"
    }

    func cancelReply() {
        composing = false
        confirmingReply = false
        replyText = ""
        lastAction = "cancelReply"
    }

    func askToSendReply() {
        guard !replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        confirmingReply = true
    }

    func sendReply() async {
        guard let opened else { return }
        let text = replyText
        lastAction = "sendReply"
        if uiTest {
            _ = store.reply(to: opened.id, text: text)
            composing = false
            confirmingReply = false
            replyText = ""
            statusMessage = "Reply sent"
            self.opened = nil
            applyFixture()
            return
        }
        busy = true
        defer { busy = false }
        switch await client.send(.reply(messageId: opened.id, text: text, mailbox: mailbox.rawValue)) {
        case .ack(let message):
            statusMessage = message
            composing = false
            confirmingReply = false
            replyText = ""
        case .failure(let message):
            statusMessage = message
        case .snapshot(let snapshot):
            apply(snapshot)
        case .body:
            break
        }
    }

    func handleNotification(messageId: String, action: WatchNotificationAction, reply: String?) async {
        if uiTest {
            _ = store.applyNotification(action, to: messageId, reply: reply)
            applyFixture()
            return
        }
        _ = await client.send(.notification(messageId: messageId, action: action, reply: reply, mailbox: mailbox.rawValue))
        await refresh()
    }

    private func applyFixture() {
        let resolved = forcedState ?? .ready
        state = resolved
        let snapshot = store.snapshot(mailbox: mailbox, state: resolved)
        let visible = WatchMailChrome.visibleSession(
            state: resolved,
            mailbox: mailbox,
            unreadCount: snapshot.unreadCount,
            rows: snapshot.rows,
            openedMessageId: opened?.id,
            showMailboxes: showMailboxes
        )
        rows = visible.rows
        unreadCount = visible.unreadCount
        if visible.openedMessageId == nil { opened = nil }
        showMailboxes = visible.showMailboxes
        if !resolved.showsMail {
            composing = false
            confirmingReply = false
            replyText = ""
        }
        persistComplication()
    }

    private func apply(_ snapshot: WatchSnapshot) {
        state = forcedState ?? snapshot.state
        let incoming = WatchMailbox(rawValue: snapshot.mailbox) ?? mailbox
        // Keep the mailbox the user is viewing. An action reply used to force Inbox.
        // After an iPhone restart the phone may publish Inbox while this Watch is elsewhere. Ask again for the mailbox on screen.
        if incoming != mailbox && state.showsMail {
            Task { await refresh() }
            return
        }
        if incoming == mailbox || !state.showsMail {
            let visible = WatchMailChrome.visibleSession(
                state: state,
                mailbox: mailbox,
                unreadCount: snapshot.unreadCount,
                rows: incoming == mailbox ? snapshot.rows : rows,
                openedMessageId: opened?.id,
                showMailboxes: showMailboxes
            )
            rows = visible.rows
            unreadCount = visible.unreadCount
            if visible.openedMessageId == nil { opened = nil }
            showMailboxes = visible.showMailboxes
            if !state.showsMail {
                composing = false
                confirmingReply = false
                replyText = ""
            }
        }
        persistComplication()
    }

    private func updateLinkState() {
        if let forcedState {
            state = forcedState
            return
        }
        client.refreshLink()
        state = WatchMailChrome.linkState(
            paired: client.paired || client.activated,
            reachable: client.reachable,
            phoneLocked: false,
            appLocked: false,
            signedIn: true,
            hasKey: true,
            hasCache: !rows.isEmpty
        )
        if !client.paired && !client.activated {
            state = .unpaired
        } else if !client.reachable && rows.isEmpty {
            state = .disconnected
        }
    }

    private func persistComplication() {
        let defaults = UserDefaults(suiteName: WatchMailChrome.appGroup) ?? .standard
        defaults.set(unreadCount, forKey: WatchMailChrome.unreadDefaultsKey)
        WidgetCenter.shared.reloadTimelines(ofKind: WatchMailChrome.complicationKind)
    }
}
