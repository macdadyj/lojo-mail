import LojoMailCore
import SwiftUI

struct ThreadRoute: Hashable {
    var threadId: String
    var folder: Folder
}

struct MailboxView: View {
    @Environment(AppModel.self) private var model
    @State private var folder: Folder = .inbox
    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var results: [Message]?
    @State private var searching = false
    @State private var searchError: String?
    @State private var compose: ComposeRequest?
    @State private var showKeySetup = false
    @State private var appliedLaunch = false
    @State private var selecting = false
    @State private var selectedThreads: Set<String> = []
    @State private var siFilter: SiFilterRequest?
    @State private var messageFilter: SiMessageFilterRequest?
    @State private var labelFilter: String?
    @State private var recentSearches: [String] = []
    @State private var searchPresented = false
    @State private var shareSession: ShareSession?
    @State private var sharePrompt: Conversation?
    @State private var sharingInFlight = false
    @Environment(\.openReview) private var openReview

    private var state: FolderState { model.state(folder) }

    private var visible: [Conversation] {
        let conversations = state.conversations
        let labeled = labelFilter.map { label in
            conversations.filter { $0.messages.contains { $0.labels.contains(label) } }
        } ?? conversations
        let parsed = MailSearchQuery(query)
        guard !parsed.isEmpty, results == nil else { return labeled }
        return labeled.filter { conversation in
            conversation.messages.contains { message in
                MailSearch.matches(
                    subject: message.subject,
                    senderName: message.from.name ?? "",
                    senderEmail: message.from.email,
                    snippet: message.snippet.map(MailText.displaySnippet),
                    labels: message.labels,
                    query: parsed
                )
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            list
                .navigationTitle(results == nil ? (labelFilter.map(SiLabels.title) ?? folder.title) : "Search")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { folderMenu }
                    ToolbarItem(placement: .topBarTrailing) { moreMenu }
                    ToolbarItem(placement: .topBarTrailing) { filterButton }
                    ToolbarItem(placement: .primaryAction) {
                        Button { compose = .new(to: nil) } label: { Image(systemName: "square.and.pencil") }
                            .accessibilityLabel("New message")
                            .accessibilityIdentifier("mail.compose")
                    }
                }
                .searchable(text: $query, isPresented: $searchPresented, placement: .navigationBarDrawer(displayMode: .automatic), prompt: MailSearch.prompt)
                .onSubmit(of: .search) { Task { await runSearch() } }
                .onChange(of: query) { _, value in if value.isEmpty { results = nil; searchError = nil } }
                .onAppear {
                    guard !LaunchOptions.current.uiTest else { return }
                    recentSearches = UserDefaults.standard.stringArray(forKey: MailSearch.recentDefaultsKey) ?? []
                }
                .navigationDestination(for: ThreadRoute.self) { route in
                    ThreadView(threadId: route.threadId, folder: route.folder)
                }
                .refreshable { await model.refresh(folder) }
                .task(id: folder) {
                    if model.state(folder).updatedAt == nil || model.state(folder).fromCache { await model.refresh(folder) }
                }
        }
        .sheet(item: $compose) { request in
            NavigationStack { ComposeView(request: request, presentedAsSheet: true) }
        }
        .sheet(item: $siFilter) { request in
            NavigationStack { SiFilterView(request: request) }
        }
        .sheet(item: $messageFilter) { request in
            NavigationStack { SiMessageFilterView(request: request, existingLabels: model.mailLabels) }
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showKeySetup) { KeySetupView() }
        .onChange(of: model.openThreadRequest) { _, id in
            guard let id else { return }
            model.openThreadRequest = nil
            path.append(ThreadRoute(threadId: id, folder: .inbox))
        }
        .task { await applyLaunch() }
        .shareAnchor(session: shareSession) { id in
            guard shareSession?.id == id else { return }
            let files = shareSession?.temporaryFiles ?? []
            shareSession = nil
            for file in files { AttachmentFiles.remove(file) }
        }
        .confirmationDialog(
            MessageShare.title,
            isPresented: Binding(get: { sharePrompt != nil }, set: { if !$0 { sharePrompt = nil } }),
            titleVisibility: .visible,
            presenting: sharePrompt
        ) { conversation in
            ForEach(MessageShare.choices(body: model.shareBodySource(conversation.latest), selection: ""), id: \.self) { choice in
                Button {
                    Task { await commitListShare(conversation.latest, choice: choice) }
                } label: {
                    Text(MessageShare.title(choice, verbose: false))
                }
                .accessibilityIdentifier(MessageShare.identifier(choice, inContextMenu: false))
            }
        } message: { _ in
            Text("Choose what to share from this message.")
        }
    }

    @ViewBuilder
    private var list: some View {
        List {
            if !model.online {
                Banner(text: offlineText, systemImage: "wifi.slash", tint: Theme.warning)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            }
            if model.sendTestMode {
                Button { model.sendTestMode = false } label: {
                    Banner(text: "Test mode is on. Sending only goes to \(AppModel.testAddress). Tap to turn it off.", systemImage: "testtube.2", tint: Theme.warning)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("testmode.off")
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            }
            if model.keyMismatch {
                Button { showKeySetup = true } label: {
                    Banner(text: "The key on this iPhone doesn't match this mailbox, so mail won't open. Tap to replace it.", systemImage: "exclamationmark.lock.fill", tint: Theme.danger)
                }
                .buttonStyle(.plain)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            } else if model.key == nil && model.keyReadUnavailable {
                Button { model.restoreAfterForeground() } label: {
                    Banner(text: "Your envelope key is still in the Keychain. Unlock this iPhone and tap to try again.", systemImage: "lock.fill", tint: Theme.warning)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("unlock.retry-keychain")
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            } else if model.key == nil {
                Button { showKeySetup = true } label: {
                    Banner(text: "Bodies are sealed. Tap to load your envelope key.", systemImage: "key.fill", tint: Theme.accent)
                }
                .buttonStyle(.plain)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            }
            if folder == .inbox, model.reviewCount > 0, results == nil {
                Button {
                    openReview()
                } label: {
                    Banner(
                        text: AppChrome.reviewBanner(waiting: model.reviewCount),
                        systemImage: "tray.full",
                        tint: Theme.accent
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mail.approval-queue.banner")
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 2, trailing: 16))
            }
            if folder == .trash, !visible.isEmpty {
                Text("Mail in Trash is kept \(model.rules?.rules.trashRetentionDays ?? 30) days, then purged. Swipe to restore.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            if let results {
                searchResults(results)
            } else {
                if searchPresented {
                    suggestions
                }
                ForEach(visible) { conversation in
                    HStack(spacing: 8) {
                        if selecting {
                            Button {
                                if selectedThreads.contains(conversation.id) { selectedThreads.remove(conversation.id) } else { selectedThreads.insert(conversation.id) }
                            } label: {
                                Image(systemName: selectedThreads.contains(conversation.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Theme.accent)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(selectedThreads.contains(conversation.id) ? "Deselect" : "Select")
                        }
                        NavigationLink(value: ThreadRoute(threadId: conversation.id, folder: folder)) {
                            ConversationRow(
                                conversation: conversation,
                                me: model.mailbox,
                                voiceOver: folder == .inbox ? inboxVoiceOver(conversation) : nil,
                                onShare: { startListShare(conversation) }
                            )
                        }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) { leadingActions(conversation) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: folder != .trash) { trailingActions(conversation) }
                    .contextMenu { contextActions(conversation) }
                    .listRowBackground(Color(.secondarySystemGroupedBackground))
                }
            }
        }
        .listStyle(.plain)
        .listRowSpacing(CGFloat(MailReading.listRowSpacing))
        .scrollContentBackground(.hidden)
        .background(Color(.systemGroupedBackground))
        .overlay { overlay }
    }

    @ViewBuilder
    private var overlay: some View {
        if results != nil {
            if searching {
                ProgressView(ListStates.loading(.search))
            } else if searchError != nil {
                let notice = ListStates.failed(.search)
                StateView(title: notice.title, systemImage: "exclamationmark.magnifyingglass", message: searchError, actionTitle: ListStates.tryAgain) {
                    Task { await runSearch() }
                }
            } else if results?.isEmpty == true {
                let notice = ListStates.empty(.search)
                StateView(title: notice.title, systemImage: "magnifyingglass", message: notice.message)
            }
        } else if state.messages.isEmpty {
            if state.loading {
                ProgressView(folder == .inbox ? ListStates.loading(.inbox) : "Loading \(folder.title)…")
            } else if let error = state.error {
                if folder == .inbox, model.online {
                    let notice = ListStates.failed(.inbox)
                    StateView(title: notice.title, systemImage: "exclamationmark.icloud", message: error, actionTitle: ListStates.tryAgain) {
                        Task { await model.refresh(folder) }
                    }
                } else {
                    StateView(title: model.online ? "Couldn't load \(folder.title)" : "You're offline", systemImage: model.online ? "exclamationmark.icloud" : "wifi.slash", message: error, actionTitle: ListStates.tryAgain) {
                        Task { await model.refresh(folder) }
                    }
                }
            } else if state.updatedAt != nil {
                if folder == .inbox {
                    let notice = ListStates.empty(.inbox, mailbox: model.mailbox)
                    StateView(title: notice.title, systemImage: folder.systemImage, message: notice.message)
                } else {
                    StateView(title: emptyTitle, systemImage: folder.systemImage, message: emptyMessage)
                }
            }
        } else if visible.isEmpty && !query.isEmpty {
            let notice = ListStates.empty(.search)
            StateView(title: notice.title, systemImage: "magnifyingglass", message: notice.message)
        }
    }

    @ViewBuilder
    private func searchResults(_ messages: [Message]) -> some View {
        Section {
            ForEach(Conversation.group(messages)) { conversation in
                NavigationLink(value: ThreadRoute(threadId: conversation.id, folder: conversation.latest.folderValue ?? .inbox)) {
                    ConversationRow(conversation: conversation, me: model.mailbox, showFolder: true, onShare: { startListShare(conversation) })
                }
                .contextMenu { listShareButton(conversation) }
                .listRowBackground(Color(.secondarySystemGroupedBackground))
            }
        } header: {
            Text(MailSearch.resultsTitle(count: messages.count))
                .font(.caption)
                .textCase(nil)
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private var suggestions: some View {
        let parsed = MailSearchQuery(query)
        if !parsed.isEmpty {
            Button {
                Task { await runSearch() }
            } label: {
                Label(MailSearch.allMailSuggestion(parsed.text), systemImage: "magnifyingglass")
            }
            .accessibilityIdentifier("mail.search.all")
        } else {
            ForEach(recentSearches, id: \.self) { term in
                Button {
                    query = term
                    Task { await runSearch() }
                } label: {
                    Label(term, systemImage: "clock")
                }
                .accessibilityLabel("Recent search \(term)")
            }
        }
    }

    private var folderMenu: some View {
        Menu {
            ForEach(Folder.allCases) { item in
                Button {
                    results = nil
                    labelFilter = nil
                    folder = item
                } label: {
                    let unread = model.state(item).unreadCount
                    Label(unread > 0 && item != .trash ? "\(item.title) (\(unread))" : item.title, systemImage: item.systemImage)
                }
            }
            if !model.mailLabels.isEmpty {
                Divider()
                ForEach(model.mailLabels, id: \.self) { label in
                    Button {
                        results = nil
                        labelFilter = label
                    } label: {
                        Label(SiLabels.menuTitle(label), systemImage: labelFilter == label ? "folder.fill" : "folder")
                    }
                }
            }
        } label: {
            Label("Folders", systemImage: "tray.2")
        }
        .accessibilityLabel("Folders")
        .accessibilityIdentifier("mail.folders")
    }

    private var filterButton: some View {
        Button {
            openFilter(selectedOnly: selecting && !selectedThreads.isEmpty)
        } label: {
            Image(systemName: SiEntry.icon)
        }
        .accessibilityLabel(SiEntry.filterTitle)
        .accessibilityIdentifier("si.filter")
    }

    private var moreMenu: some View {
        Menu {
            Button(selecting ? "Done selecting" : "Select messages", systemImage: selecting ? "checkmark.circle.fill" : "checklist") {
                selecting.toggle()
                if !selecting { selectedThreads = [] }
            }
            Button(AppChrome.reviewMenuLabel(waiting: model.reviewCount), systemImage: "tray.full") {
                openReview()
            }
            .accessibilityIdentifier("mail.approval-queue")
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("mail.more")
    }

    private func inboxVoiceOver(_ conversation: Conversation) -> InboxRowActions {
        InboxRowActions(
            markRead: InboxGestures.markRead(unread: conversation.unread),
            archive: InboxGestures.archive,
            onMarkRead: { Task { await model.setUnread(conversation.messages, !conversation.unread) } },
            onArchive: { Task { await model.archive(conversation.messages, from: .inbox) } }
        )
    }

    private func openMessageFilter(_ conversation: Conversation) {
        let messages = conversation.messages
        guard let target = messages.last(where: { $0.origin != "sent" }) ?? messages.last else { return }
        let email = target.from.email
        messageFilter = SiMessageFilterRequest(
            messageIds: messages.map(\.id),
            from: email,
            domain: email.split(separator: "@").last.map(String.init) ?? "",
            subject: target.subject,
            texts: model.siTexts(for: messages)
        )
    }

    private func openFilter(selectedOnly: Bool) {
        let conversations = selectedOnly ? visible.filter { selectedThreads.contains($0.id) } : visible
        let messages = conversations.flatMap(\.messages)
        if messages.isEmpty && !selectedOnly {
            siFilter = SiFilterRequest(messageIds: [], folder: folder.rawValue, texts: [:])
            return
        }
        let payload = SiToolbarFilter.request(messages: messages, texts: model.siTexts(for: messages))
        siFilter = SiFilterRequest(messageIds: payload.messageIds, folder: nil, texts: payload.texts, capped: payload.truncated)
    }

    @ViewBuilder
    private func leadingActions(_ conversation: Conversation) -> some View {
        Button {
            Task { await model.setUnread(conversation.messages, !conversation.unread) }
        } label: {
            Label(InboxGestures.markRead(unread: conversation.unread), systemImage: conversation.unread ? "envelope.open" : "envelope.badge")
        }
        .tint(Theme.unread)
        Button {
            Task { await model.setStar(conversation.messages, !conversation.starred) }
        } label: {
            Label(conversation.starred ? "Unstar" : "Star", systemImage: conversation.starred ? "star.slash" : "star")
        }
        .tint(Theme.star)
        listShareButton(conversation)
    }

    private func listShareButton(_ conversation: Conversation) -> some View {
        Button {
            startListShare(conversation)
        } label: {
            Label(MessageShare.title, systemImage: "square.and.arrow.up")
        }
        .tint(.teal)
        .accessibilityIdentifier(MessageShare.listIdentifier)
        .accessibilityHint("Shares the subject, sender, and preview")
    }

    private func startListShare(_ conversation: Conversation) {
        let message = conversation.latest
        let choices = MessageShare.choices(body: model.shareBodySource(message), selection: "")
        if choices.count == 1, let only = choices.first {
            Task { await commitListShare(message, choice: only) }
            return
        }
        sharePrompt = conversation
    }

    private func commitListShare(_ message: Message, choice: MessageShare.Choice) async {
        guard !sharingInFlight else { return }
        sharingInFlight = true
        defer { sharingInFlight = false }
        guard let built = await model.sharePayload(for: message, choice: choice) else { return }
        if !built.skipped.isEmpty {
            model.toast = Toast(text: "\(built.skipped.joined(separator: ", ")) not included", systemImage: "paperclip")
        }
        let prepared = ShareActivity.prepare(built.payload)
        guard !prepared.items.isEmpty else { return }
        shareSession = ShareSession(items: prepared.items, temporaryFiles: prepared.temporaryFiles)
    }

    @ViewBuilder
    private func trailingActions(_ conversation: Conversation) -> some View {
        if folder == .trash {
            Button {
                Task { await model.restore(conversation.messages) }
            } label: {
                Label("Restore", systemImage: "arrow.uturn.backward")
            }
            .tint(Theme.successFill)
            Button {
                openMessageFilter(conversation)
            } label: {
                Label(SiEntry.filterTitle, systemImage: SiEntry.icon)
            }
            .tint(Theme.si)
            .accessibilityIdentifier("si.filter.swipe")
            replyAllSwipe(conversation)
        } else {
            Button(role: .destructive) {
                Task { await model.trash(conversation.messages, from: folder) }
            } label: {
                Label("Trash", systemImage: "trash")
            }
            Button {
                openMessageFilter(conversation)
            } label: {
                Label(SiEntry.filterTitle, systemImage: SiEntry.icon)
            }
            .tint(Theme.si)
            .accessibilityIdentifier("si.filter.swipe")
            if folder != .archive {
                Button {
                    Task { await model.archive(conversation.messages, from: folder) }
                } label: {
                    Label(InboxGestures.archive, systemImage: "archivebox")
                }
                .tint(.indigo)
            }
            replyAllSwipe(conversation)
        }
    }

    @ViewBuilder
    private func replyAllSwipe(_ conversation: Conversation) -> some View {
        if let message = replyMessage(conversation) {
            Button {
                compose = .reply(message, all: true)
            } label: {
                Label(SiEntry.replyAllTitle, systemImage: "arrowshape.turn.up.left.2")
            }
            .tint(.blue)
            .accessibilityIdentifier("mail.reply-all.swipe")
        }
    }

    private func replyMessage(_ conversation: Conversation) -> Message? {
        conversation.messages.last(where: { $0.origin != "sent" }) ?? conversation.messages.last
    }

    @ViewBuilder
    private func contextActions(_ conversation: Conversation) -> some View {
        leadingActions(conversation)
        if let message = replyMessage(conversation) {
            Button { compose = .reply(message, all: false) } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
        }
        Button {
            openMessageFilter(conversation)
        } label: {
            Label(SiEntry.filterTitle, systemImage: SiEntry.icon)
        }
        Menu("Move to") {
            ForEach(Folder.moveTargets.filter { $0 != folder }) { target in
                Button {
                    Task { await model.move(conversation.messages, from: folder, to: target) }
                } label: {
                    Label(target.title, systemImage: target.systemImage)
                }
            }
        }
        trailingActions(conversation)
    }

    private var offlineText: String {
        if let updated = state.updatedAt { return "Offline · showing mail from \(updated.formatted(date: .omitted, time: .shortened))" }
        return "Offline"
    }

    private var emptyTitle: String {
        switch folder {
        case .inbox: "Inbox zero"
        case .trash: "Trash is empty"
        case .spam: "No junk"
        default: "Nothing in \(folder.title)"
        }
    }

    private var emptyMessage: String? {
        switch folder {
        case .inbox: "New mail to \(model.mailbox) shows up here."
        case .drafts: "Drafts live in the Approval queue (Mail menu or Settings)."
        case .trash: "Deleted mail stays here for \(model.rules?.rules.trashRetentionDays ?? 30) days and can be restored."
        default: nil
        }
    }

    private func runSearch() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        searchError = nil
        results = []
        defer { searching = false }
        do {
            results = try await model.search(q)
            recentSearches = MailSearch.remember(q, recent: recentSearches)
            if !model.launch.uiTest {
                UserDefaults.standard.set(recentSearches, forKey: MailSearch.recentDefaultsKey)
            }
        } catch {
            searchError = error.localizedDescription
        }
    }

    private func applyLaunch() async {
        guard !appliedLaunch else { return }
        appliedLaunch = true
        let launch = model.launch
        if let target = launch.folder { folder = target }
        switch launch.screen {
        case .thread, .attachment:
            if model.state(folder).messages.isEmpty { await model.refresh(folder) }
            let id = launch.thread ?? model.state(folder).conversations.first(where: { $0.hasAttachments })?.id ?? model.state(folder).conversations.first?.id
            if let id { path.append(ThreadRoute(threadId: id, folder: folder)) }
        case .compose, .sendconfirm:
            compose = .new(to: launch.composeTo)
        case .search:
            if let q = launch.search {
                query = q
                await runSearch()
            }
        default:
            break
        }
    }
}

struct InboxRowActions {
    var markRead: String
    var archive: String
    var onMarkRead: () -> Void
    var onArchive: () -> Void
}

private struct InboxVoiceOverActions: ViewModifier {
    var actions: InboxRowActions?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let actions {
            content
                .accessibilityAction(named: Text(actions.markRead)) { actions.onMarkRead() }
                .accessibilityAction(named: Text(actions.archive)) { actions.onArchive() }
        } else {
            content
        }
    }
}

struct ConversationRow: View {
    var conversation: Conversation
    var me: String
    var showFolder = false
    var voiceOver: InboxRowActions?
    var onShare: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let latest = conversation.latest
        let reading = typeSize.isAccessibilitySize
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .topLeading) {
                Avatar(address: conversation.latest.origin == "sent" ? (conversation.latest.to.first ?? conversation.latest.from) : conversation.latest.from)
                Circle()
                    .fill(conversation.unread ? Theme.unread : .clear)
                    .frame(width: 10, height: 10)
                    .offset(x: -2, y: -1)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                if typeSize.isAccessibilitySize {
                    sender.lineLimit(2)
                    HStack(spacing: 6) { markers; stamp }
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        sender.lineLimit(1)
                        Spacer(minLength: 6)
                        markers
                        stamp
                    }
                }
                Text(conversation.subject)
                    .font(.body.weight(conversation.unread ? .semibold : .regular))
                    .foregroundStyle(conversation.unread ? .primary : .secondary)
                    .lineLimit(MailReading.subjectLineLimit(accessibilitySize: reading))
                if let snippet = latest.snippet.map(MailText.displaySnippet), !snippet.isEmpty {
                    Text(snippet)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(MailReading.snippetLineLimit(accessibilitySize: reading))
                }
                chips
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MailReading.rowLabel(
            unread: conversation.unread,
            sender: conversation.participants(me: me),
            count: conversation.count,
            subject: conversation.subject,
            snippet: latest.snippet.map(MailText.displaySnippet),
            starred: conversation.starred,
            attachments: conversation.hasAttachments
        ))
        .accessibilityHint("Opens the conversation")
        .accessibilityIdentifier("mail.row.\(conversation.id)")
        .accessibilityAction(named: Text(MessageShare.title)) { onShare() }
        .modifier(InboxVoiceOverActions(actions: voiceOver))
    }

    private var sender: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(conversation.participants(me: me))
                .font(.body.weight(conversation.unread ? .semibold : .regular))
            if conversation.count > 1 {
                Text("\(conversation.count)").font(.caption).foregroundStyle(.secondary).accessibilityLabel("\(conversation.count) messages")
            }
        }
    }

    @ViewBuilder
    private var markers: some View {
        if conversation.starred {
            Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.star).accessibilityLabel("Starred")
        }
        if conversation.hasAttachments {
            Image(systemName: "paperclip").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Has attachments")
        }
    }

    private var stamp: some View {
        Text(conversation.date?.mailListStamp ?? "")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var chips: some View {
        let latest = conversation.latest
        let priority = latest.ai?.priority
        if conversation.phishy || priority == "now" || showFolder || latest.bulk == true || latest.pgpEncrypted == true {
            FlowLayout {
                if conversation.phishy { Chip(text: "Possible phishing", systemImage: "exclamationmark.shield.fill", tint: Theme.danger) }
                if priority == "now" { Chip(text: "Now", systemImage: "bolt.fill", tint: Theme.warning) }
                if latest.pgpEncrypted == true { Chip(text: "OpenPGP", systemImage: "lock.fill", tint: Theme.success) }
                if latest.bulk == true { Chip(text: "Bulk", systemImage: "megaphone", tint: Theme.secondaryText) }
                if showFolder, let folder = latest.folderValue { Chip(text: folder.title, systemImage: folder.systemImage, tint: Theme.accent) }
            }
            .padding(.top, 2)
        }
    }
}
