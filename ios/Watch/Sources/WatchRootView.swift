import SwiftUI

struct WatchRootView: View {
    @Environment(WatchMailModel.self) private var model

    var body: some View {
        NavigationStack {
            Group {
                if model.showMailboxes {
                    mailboxList
                } else if model.state.showsMail {
                    messageList
                } else {
                    status
                }
            }
            .navigationTitle(model.showMailboxes ? "Mailboxes" : model.mailbox.title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if model.state.showsMail || model.showMailboxes {
                        Button(model.showMailboxes ? "Inbox" : "Mailboxes") {
                            if model.showMailboxes {
                                model.openMailbox(.inbox)
                            } else {
                                model.showMailboxes = true
                            }
                        }
                        .accessibilityIdentifier(WatchMailChrome.mailboxesIdentifier)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Refresh") {
                        Task { await model.refresh() }
                    }
                    .accessibilityIdentifier(WatchMailChrome.refreshIdentifier)
                }
            }
            .navigationDestination(isPresented: openedBinding) {
                if let opened = model.opened {
                    WatchMessageView(message: opened)
                }
            }
        }
    }

    private var openedBinding: Binding<Bool> {
        Binding(
            get: { model.opened != nil },
            set: { if !$0 { model.opened = nil } }
        )
    }

    private var mailboxList: some View {
        List(WatchMailbox.allCases) { mailbox in
            Button {
                model.openMailbox(mailbox)
            } label: {
                Label(mailbox.title, systemImage: mailbox.systemImage)
            }
            .accessibilityIdentifier(mailbox.identifier)
        }
    }

    private var messageList: some View {
        List {
            if let statusMessage = model.statusMessage {
                Text(statusMessage)
                    .font(.footnote)
            }
            if model.state == .disconnected || model.state == .missingKey {
                Text(model.state.title)
                    .font(.footnote)
                    .accessibilityIdentifier(model.state.identifier)
            }
            if model.rows.isEmpty {
                Text("No messages")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("watch.empty")
            }
            ForEach(model.rows) { row in
                Button {
                    Task { await model.open(row) }
                } label: {
                    WatchRowView(row: row)
                }
                .accessibilityIdentifier(row.identifier)
                .accessibilityLabel(row.accessibilityLabel)
            }
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.state.title)
                .font(.headline)
                .accessibilityIdentifier(model.state.identifier)
            Button("Try again") {
                Task { await model.refresh() }
            }
            .accessibilityIdentifier(WatchMailChrome.statusRetryIdentifier)
            Text(model.state.detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }
}

struct WatchRowView: View {
    let row: WatchMailRow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                if row.unread {
                    Circle()
                        .fill(.teal)
                        .frame(width: 7, height: 7)
                        .accessibilityIdentifier("watch.unread.\(row.id)")
                }
                Text(row.sender)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(WatchMailChrome.timestamp(row.date))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(row.subject.isEmpty ? "(no subject)" : row.subject)
                .font(.subheadline)
                .lineLimit(1)
            Text(row.preview)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if row.flagged {
                Image(systemName: "flag.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }
}

struct WatchMessageView: View {
    @Environment(WatchMailModel.self) private var model
    let message: WatchMailBody

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(message.sender)
                    .font(.headline)
                Text(message.subject.isEmpty ? "(no subject)" : message.subject)
                    .font(.subheadline)
                Text(WatchMailChrome.timestamp(message.date))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if !message.to.isEmpty {
                    Text("To: \(message.to.joined(separator: ", "))")
                        .font(.caption2)
                }
                if !message.cc.isEmpty {
                    Text("Cc: \(message.cc.joined(separator: ", "))")
                        .font(.caption2)
                }
                Divider()
                if let error = message.error, message.text.isEmpty {
                    Text(error)
                        .font(.footnote)
                } else {
                    Text(message.text.isEmpty ? "(no body)" : message.text)
                        .font(.body)
                        .accessibilityIdentifier(WatchMailChrome.bodyIdentifier)
                }
                actionButtons
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle("Message")
        .sheet(isPresented: composingBinding) {
            WatchReplyView()
        }
    }

    private var composingBinding: Binding<Bool> {
        Binding(get: { model.composing }, set: { if !$0 { model.cancelReply() } })
    }

    @ViewBuilder
    private var actionButtons: some View {
        Button(WatchMessageAction.archive.title) {
            Task { await model.perform(.archive) }
        }
        .accessibilityIdentifier(WatchMessageAction.archive.identifier)

        Button(message.folder == Folder.trash.rawValue ? WatchMessageAction.restore.title : WatchMessageAction.trash.title) {
            Task { await model.perform(message.folder == Folder.trash.rawValue ? .restore : .trash) }
        }
        .accessibilityIdentifier(message.folder == Folder.trash.rawValue ? WatchMessageAction.restore.identifier : WatchMessageAction.trash.identifier)

        Button(message.unread ? WatchMessageAction.markRead.title : WatchMessageAction.markUnread.title) {
            Task { await model.perform(message.unread ? .markRead : .markUnread) }
        }
        .accessibilityIdentifier(message.unread ? WatchMessageAction.markRead.identifier : WatchMessageAction.markUnread.identifier)

        Button(message.flagged ? WatchMessageAction.unflag.title : WatchMessageAction.flag.title) {
            Task { await model.perform(message.flagged ? .unflag : .flag) }
        }
        .accessibilityIdentifier(message.flagged ? WatchMessageAction.unflag.identifier : WatchMessageAction.flag.identifier)

        Button("Reply") {
            model.beginReply()
        }
        .accessibilityIdentifier(WatchMailChrome.replyIdentifier)
    }
}

struct WatchReplyView: View {
    @Environment(WatchMailModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Reply")
                    .font(.headline)
                TextField("Dictate or scribble", text: replyBinding)
                    .accessibilityIdentifier(WatchMailChrome.replyFieldIdentifier)
                ForEach(WatchQuickReply.suggestions, id: \.self) { suggestion in
                    Button(suggestion) {
                        model.chooseQuickReply(suggestion)
                    }
                    .accessibilityIdentifier(WatchQuickReply.identifier(for: suggestion))
                }
                if model.confirmingReply {
                    Text("Send this reply from the iPhone?")
                        .font(.footnote)
                    Button("Send") {
                        Task { await model.sendReply() }
                    }
                    .accessibilityIdentifier(WatchMailChrome.replyConfirmIdentifier)
                } else {
                    Button("Send") {
                        model.askToSendReply()
                    }
                    .accessibilityIdentifier(WatchMailChrome.replySendIdentifier)
                    .disabled(model.replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Button("Cancel") {
                    model.cancelReply()
                }
                .accessibilityIdentifier(WatchMailChrome.replyCancelIdentifier)
            }
        }
    }

    private var replyBinding: Binding<String> {
        Binding(get: { model.replyText }, set: { model.replyText = $0 })
    }
}
