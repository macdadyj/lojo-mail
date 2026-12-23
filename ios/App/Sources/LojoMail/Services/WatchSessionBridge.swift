import Foundation
import LojoMailCore
import WatchConnectivity

/// iPhone side of the Watch companion. Decrypts on the phone and never sends the envelope key or the session.
@MainActor
final class WatchSessionBridge: NSObject, WCSessionDelegate {
    static let shared = WatchSessionBridge()

    private weak var model: AppModel?
    private var started = false
    private var mailbox: WatchMailbox = .inbox

    func attach(_ model: AppModel) {
        self.model = model
        model.onMailChanged = { [weak self] in self?.publish() }
        start()
        publish()
    }

    func start() {
        guard !started, WCSession.isSupported() else { return }
        started = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func handleNotification(messageId: String, action: WatchNotificationAction, reply: String?) async {
        _ = await respond(to: .notification(messageId: messageId, action: action, reply: reply, mailbox: mailbox.rawValue))
    }

    func publish() {
        guard let model, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let snapshot = makeSnapshot(model: model, mailbox: mailbox)
        persistComplication(unread: snapshot.unreadCount)
        guard let context = try? WatchMailChrome.context(from: snapshot) else { return }
        try? session.updateApplicationContext(context)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.publish() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.publish() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        // Decode before hopping actors. `[String: Any]` is not Sendable under Swift 6.
        let request = WatchMailChrome.decodeRequest(message)
        let reply = WatchReplyHandler(replyHandler)
        Task { @MainActor in
            let payload = await self.respond(to: request)
            reply.send(payload)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let request = WatchMailChrome.decodeRequest(message)
        Task { @MainActor in
            _ = await self.respond(to: request)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        // Decode before the actor hop. Queued mutations and replies are dropped; only a refresh may run later.
        let request = WatchMailChrome.decodeRequest(userInfo)
        Task { @MainActor in
            guard let request, request.acceptedFromQueuedTransfer else { return }
            _ = await self.respond(to: request)
            self.publish()
        }
    }

    private func remember(_ mailbox: String) {
        self.mailbox = WatchMailbox(rawValue: mailbox) ?? self.mailbox
    }

    private func respond(to request: WatchRequest?) async -> WatchReplyPayload {
        guard let request else {
            return .failure("The Watch sent a request LOJO Mail did not understand.")
        }
        return await respond(to: request)
    }

    private func respond(to request: WatchRequest) async -> WatchReplyPayload {
        guard let model else { return .failure("LOJO Mail is not ready on the iPhone.") }
        let state = currentState(model)
        if state == .appLocked || state == .phoneLocked || state == .signedOut {
            return .snapshot(makeSnapshot(model: model, mailbox: mailbox, state: state))
        }
        switch request {
        case .refresh(let mailbox):
            let box = WatchMailbox(rawValue: mailbox) ?? .inbox
            self.mailbox = box
            if !model.launch.uiTest {
                await model.refresh(box.sourceFolder)
            }
            publish()
            return .snapshot(makeSnapshot(model: model, mailbox: box, state: currentState(model)))
        case .open(let messageId, let mailbox):
            remember(mailbox)
            return await open(messageId, model: model)
        case .act(let messageId, let action, let mailbox):
            remember(mailbox)
            return await act(messageId, action, model: model)
        case .reply(let messageId, let text, let mailbox):
            remember(mailbox)
            return await reply(messageId, text, model: model)
        case .notification(let messageId, let action, let replyText, let mailbox):
            remember(mailbox)
            switch action {
            case .markRead:
                return await act(messageId, .markRead, model: model)
            case .archive:
                return await act(messageId, .archive, model: model)
            case .reply:
                return await reply(messageId, replyText ?? "", model: model)
            }
        }
    }

    private func open(_ messageId: String, model: AppModel) async -> WatchReplyPayload {
        guard let message = find(messageId, in: model) else { return .failure("That message is no longer in the mailbox.") }
        if model.launch.uiTest {
            return .body(WatchMailBody.readable(message: message, body: UITestFixtures.body(for: message)))
        }
        await model.openBodies([message])
        if case .opened(let body) = model.bodies[message.id] {
            var opened = message
            opened.unread = false
            await model.setUnread([message], false)
            publish()
            return .body(WatchMailBody.readable(message: opened, body: body))
        }
        if case .failed(let error) = model.bodies[message.id] {
            return .body(WatchMailBody.readable(message: message, body: nil).with(error: error))
        }
        return .body(WatchMailBody.readable(message: message, body: nil))
    }

    private func act(_ messageId: String, _ action: WatchMessageAction, model: AppModel) async -> WatchReplyPayload {
        guard let message = find(messageId, in: model) else { return .failure("That message is no longer in the mailbox.") }
        let folder = Folder(rawValue: message.folder) ?? .inbox
        if model.launch.uiTest {
            applyUITest(action, message: message, model: model)
            publish()
            return .snapshot(makeSnapshot(model: model, mailbox: WatchMailChrome.mailboxAfterAction(current: mailbox)))
        }
        switch action {
        case .archive:
            await model.archive([message], from: folder)
        case .trash:
            await model.trash([message], from: folder)
        case .markRead:
            await model.setUnread([message], false)
        case .markUnread:
            await model.setUnread([message], true)
        case .flag:
            await model.setStar([message], true)
        case .unflag:
            await model.setStar([message], false)
        case .restore:
            await model.restore([message])
        }
        publish()
        return .snapshot(makeSnapshot(model: model, mailbox: WatchMailChrome.mailboxAfterAction(current: mailbox)))
    }

    private func reply(_ messageId: String, _ text: String, model: AppModel) async -> WatchReplyPayload {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure("The reply was empty.") }
        guard let message = find(messageId, in: model) else { return .failure("That message is no longer in the mailbox.") }
        if model.rules?.rules.sendKillSwitch == true {
            return .failure("Sending is stopped. Release Stop all sending on the iPhone.")
        }
        if model.sendTestMode, message.from.email.lowercased() != AppModel.testAddress {
            return .failure("Test mode is on. Replies can go only to the test address.")
        }
        if model.launch.uiTest {
            await model.setUnread([message], false)
            publish()
            return .ack("Reply sent")
        }
        do {
            await model.openBodies([message])
            let fields = DraftFields(
                to: message.from.email,
                subject: MailText.replySubject(message.subject),
                text: trimmed
            )
            let created = try await model.call {
                try await $0.createDraft(
                    fields,
                    threadId: message.threadId,
                    inReplyTo: message.rfcMessageId,
                    references: MailText.replyReferences(of: message)
                )
            }
            _ = try await model.call { try await $0.submitForApproval(created.id) }
            let token = try await model.call { try await $0.mintApproval(created.id, reviewed: fields) }
            _ = try await model.call { try await $0.approveAndSend(created.id, approvalToken: token) }
            await model.setUnread([message], false)
            publish()
            return .ack("Reply sent")
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func applyUITest(_ action: WatchMessageAction, message: Message, model: AppModel) {
        var store = WatchMailStore(
            inbox: model.folders[.inbox]?.messages ?? [],
            archive: model.folders[.archive]?.messages ?? [],
            trash: model.folders[.trash]?.messages ?? []
        )
        _ = store.apply(action, to: message.id)
        model.folders[.inbox] = FolderState(messages: store.inbox, updatedAt: Date())
        model.folders[.archive] = FolderState(messages: store.archive, updatedAt: Date())
        model.folders[.trash] = FolderState(messages: store.trash, updatedAt: Date())
    }

    private func find(_ id: String, in model: AppModel) -> Message? {
        for folder in Folder.allCases {
            if let match = model.folders[folder]?.messages.first(where: { $0.id == id }) { return match }
        }
        return nil
    }

    private func currentState(_ model: AppModel) -> WatchLinkState {
        WatchMailChrome.linkState(
            paired: true,
            reachable: true,
            phoneLocked: model.keyReadUnavailable,
            appLocked: model.watchAppLocked,
            signedIn: model.phase == .ready,
            hasKey: model.key != nil || model.launch.uiTest,
            hasCache: !(model.folders[.inbox]?.messages.isEmpty ?? true)
        )
    }

    private func makeSnapshot(model: AppModel, mailbox: WatchMailbox, state: WatchLinkState? = nil) -> WatchSnapshot {
        let resolved = state ?? currentState(model)
        let rows: [WatchMailRow]
        if resolved.showsMail {
            rows = WatchMailChrome.rows(
                for: mailbox,
                inbox: model.folders[.inbox]?.messages ?? [],
                archive: model.folders[.archive]?.messages ?? [],
                trash: model.folders[.trash]?.messages ?? []
            )
        } else {
            rows = []
        }
        let unread = resolved.publishedUnreadCount(WatchMailChrome.unreadCount(in: model.folders[.inbox]?.messages ?? []))
        return WatchSnapshot(
            state: resolved,
            mailbox: mailbox.rawValue,
            unreadCount: unread,
            rows: rows
        )
    }

    private func persistComplication(unread: Int) {
        let defaults = UserDefaults(suiteName: WatchMailChrome.appGroup) ?? .standard
        defaults.set(unread, forKey: WatchMailChrome.unreadDefaultsKey)
    }
}

private extension WatchMailBody {
    func with(error: String) -> WatchMailBody {
        var copy = self
        copy.error = error
        copy.locked = true
        return copy
    }
}

/// WCSession reply handlers are not Sendable. The box lets the main actor answer after decoding.
private final class WatchReplyHandler: @unchecked Sendable {
    private let handler: ([String: Any]) -> Void

    init(_ handler: @escaping ([String: Any]) -> Void) {
        self.handler = handler
    }

    func send(_ payload: WatchReplyPayload) {
        handler((try? WatchMailChrome.encode(payload)) ?? [:])
    }
}
