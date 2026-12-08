import Foundation

/// Which confirmation a send control must show. The form button and the toolbar paper plane both use this.
public enum ComposeSendConfirmation: Equatable, Sendable {
    /// No assistant-added address is still on the draft.
    case ordinary
    /// Names the assistant-added addresses. Cancel does not send.
    case assistantAdded
}

/// Copy and checks for a reply draft that includes an address SI or an assistant added.
/// The address stays on the draft. Sending it needs a separate confirmation, and Cancel is the dismissal.
public enum AssistantRecipientNotice {
    public static let confirmButton = "Send to these addresses"
    public static let confirmCancel = "Cancel"

    /// Empty means the ordinary send dialog. Any address still on the draft means the assistant confirmation.
    public static func confirmation(for assistantAdded: [String]) -> ComposeSendConfirmation {
        assistantAdded.isEmpty ? .ordinary : .assistantAdded
    }

    /// The server flag, plus any recipient stored with origin `assistant`. Order follows the flag, then To, Cc, Bcc.
    public static func flagged(_ view: DraftView) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        func add(_ email: String) {
            let key = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty, seen.insert(key).inserted else { return }
            out.append(email.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        for email in view.assistantAddedRecipients ?? [] { add(email) }
        for address in view.draft.to + view.draft.cc + (view.draft.bcc ?? []) where address.origin == .assistant {
            add(address.email)
        }
        return out
    }

    /// Drops an address Jon removed from the fields. What is still typed stays flagged.
    public static func stillPresent(_ flagged: [String], in fields: DraftFields) -> [String] {
        let current = Set(fields.allRecipients.map { $0.lowercased() })
        var seen = Set<String>()
        return flagged.filter { email in
            let key = email.lowercased()
            return current.contains(key) && seen.insert(key).inserted
        }
    }

    public static func banner(_ addresses: [String], writer: String) -> String {
        let names = addresses.joined(separator: ", ")
        if addresses.count == 1 {
            return "\(writer) added \(names). That address was not on the original thread, and you did not type it. It stays on this draft. Confirm before you send."
        }
        return "\(writer) added \(names). Those addresses were not on the original thread, and you did not type them. They stay on this draft. Confirm before you send."
    }

    public static func confirmTitle(_ addresses: [String]) -> String {
        addresses.count == 1 ? "Send to an address that was added for you?" : "Send to addresses that were added for you?"
    }

    /// Names the addresses. Cancel is the other button and does not send.
    public static func confirmMessage(_ addresses: [String], from mailbox: String) -> String {
        "This sends real email from \(mailbox), including \(addresses.joined(separator: ", ")). Cancel leaves the draft unsent."
    }
}
