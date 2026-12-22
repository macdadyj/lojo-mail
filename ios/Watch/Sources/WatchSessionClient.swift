import Foundation
import WatchConnectivity

/// Watch side of WatchConnectivity. UI tests skip the session and use the in-memory mailbox.
@MainActor
final class WatchSessionClient: NSObject, WCSessionDelegate {
    var onSnapshot: ((WatchSnapshot) -> Void)?
    private(set) var paired = false
    private(set) var reachable = false
    private(set) var activated = false

    func start() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func refreshLink() {
        guard WCSession.isSupported() else {
            paired = false
            reachable = false
            return
        }
        let session = WCSession.default
        paired = session.isCompanionAppInstalled || session.activationState == .activated
        reachable = session.isReachable
        if let snapshot = WatchMailChrome.snapshot(from: session.receivedApplicationContext) {
            onSnapshot?(snapshot)
        }
    }

    func send(_ request: WatchRequest) async -> WatchReplyPayload {
        guard WCSession.isSupported() else { return .failure(WatchLinkState.unpaired.detail) }
        let session = WCSession.default
        guard session.activationState == .activated else { return .failure(WatchLinkState.disconnected.detail) }
        guard let payload = try? WatchMailChrome.encode(request) else {
            return .failure("Could not encode the Watch request.")
        }
        if !session.isReachable {
            // Replies and mutations must not be queued. A later delivery could send or archive after the Watch already showed a failure.
            if request.mayQueueWhenUnreachable {
                session.transferUserInfo(payload)
            }
            return .failure("iPhone unreachable")
        }
        return await withCheckedContinuation { continuation in
            session.sendMessage(payload, replyHandler: { reply in
                let decoded = WatchMailChrome.decodeReply(reply) ?? .failure("The iPhone sent a reply the Watch did not understand.")
                continuation.resume(returning: decoded)
            }, errorHandler: { error in
                continuation.resume(returning: .failure(error.localizedDescription))
            })
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.activated = activationState == .activated
            self.refreshLink()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refreshLink() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        // Decode before hopping actors. `[String: Any]` is not Sendable under Swift 6.
        let snapshot = WatchMailChrome.snapshot(from: applicationContext)
        Task { @MainActor in
            if let snapshot {
                self.onSnapshot?(snapshot)
            }
        }
    }

    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Task { @MainActor in self.refreshLink() }
    }
}
