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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var state: FolderState { model.state(folder) }

    /// Local search with nothing left in this folder. The greeting stays out of the way so
    /// "No matches" sits under the banners, in the space above the Undo notice.
    private var searchMiss: Bool {
        results == nil && visible.isEmpty && !query.isEmpty
    }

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
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Theme.canvas, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { folderMenu }
                    ToolbarItem(placement: .topBarTrailing) { moreMenu }
                    ToolbarItem(placement: .topBarTrailing) { filterButton }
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
        .onAppear {
            model.visibleFolder = folder
            applyDock()
        }
        .onChange(of: folder) { _, value in model.visibleFolder = value }
        .onChange(of: model.dockToken) { _, _ in applyDock() }
        .onChange(of: model.composeNonce) { _, nonce in
            guard nonce > 0 else { return }
            compose = .new(to: nil)
        }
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

    private var canClearGroup: Bool {
        results == nil && folder != .archive && folder != .trash
    }

    @ViewBuilder
    private var list: some View {
        List {
            if results == nil, !searchMiss {
                inboxHeader.mailListRow()
            }
            notices.mailListRow()
            if searchMiss {
                searchEmpty.mailListRow()
            }
            if let results {
                searchResults(results)
            } else {
                if searchPresented {
                    suggestions.mailListRow()
                }
                if !visible.isEmpty || query.isEmpty {
                    daySections(visible, showFolder: false)
                }
            }
            Color.clear
                .frame(height: 36)
                .mailListRow()
                .accessibilityHidden(true)
        }
        .listStyle(.plain)
        .listSectionSeparator(.hidden)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .refreshable { await model.refresh(folder) }
        .mailToastInset()
        .aboveDock()
        .background(LojoBackground())
        .overlay { overlay }
        .font(LojoType.body)
    }

    @ViewBuilder
    private var notices: some View {
        VStack(spacing: 8) {
            if !model.online {
                Banner(text: offlineText, systemImage: "wifi.slash", tint: Theme.warning)
            }
            if model.sendTestMode {
                Button { model.sendTestMode = false } label: {
                    Banner(text: "Test mode is on. Sending only goes to \(AppModel.testAddress). Tap to turn it off.", systemImage: "testtube.2", tint: Theme.warning)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("testmode.off")
            }
            if model.keyMismatch {
                Button { showKeySetup = true } label: {
                    Banner(text: "The key on this iPhone doesn't match this mailbox, so mail won't open. Tap to replace it.", systemImage: "exclamationmark.lock.fill", tint: Theme.danger)
                }
                .buttonStyle(.plain)
            } else if model.key == nil && model.keyReadUnavailable {
                Button { model.restoreAfterForeground() } label: {
                    Banner(text: "Your envelope key is still in the Keychain. Unlock this iPhone and tap to try again.", systemImage: "lock.fill", tint: Theme.warning)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("unlock.retry-keychain")
            } else if model.key == nil {
                Button { showKeySetup = true } label: {
                    Banner(text: "Bodies are sealed. Tap to load your envelope key.", systemImage: "key.fill", tint: Theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mail.banner.sealed")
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
            }
            if folder == .trash, !visible.isEmpty {
                Text("Mail in Trash is kept \(model.rules?.rules.trashRetentionDays ?? 30) days, then purged. Open a message to restore it.")
                    .font(LojoType.footnoteRegular)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func daySections(_ conversations: [Conversation], showFolder: Bool) -> some View {
        let sections = InboxSections.days(from: conversations, me: model.mailbox)
        ForEach(sections) { day in
            Section {
                dayHeader(day).mailListRow()
                ForEach(Array(day.groups.enumerated()), id: \.element.id) { index, group in
                    let ink = AvatarInk.alternating(index)
                    // One list row per conversation. Several NavigationLinks in one row
                    // make List push the wrong thread, and Back lands on another push.
                    ForEach(Array(group.conversations.enumerated()), id: \.element.id) { offset, conversation in
                        conversationCard(conversation, showFolder: showFolder, ink: ink)
                            .accessibilityAction(named: Text(InboxGestures.clearGroup)) {
                                clearGroup(group)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if canClearGroup {
                                    Button {
                                        clearGroup(group)
                                    } label: {
                                        Label(InboxGestures.clearGroup, systemImage: "checkmark")
                                    }
                                    .tint(Theme.accent)
                                    .accessibilityIdentifier(group.clearID)
                                }
                            }
                            .listRowInsets(conversationRowInsets(position: offset, count: group.conversations.count))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                }
            }
        }
    }

    /// Matches the old grouped stack: 6pt outside the group, 10pt between its cards.
    private func conversationRowInsets(position: Int, count: Int) -> EdgeInsets {
        let top: CGFloat = position == 0 ? 6 : 5
        let bottom: CGFloat = position == count - 1 ? 6 : 5
        return EdgeInsets(top: top, leading: 16, bottom: bottom, trailing: 16)
    }

    /// Archives every conversation in the day-and-sender group. The model keeps the messages so Undo can put the group back.
    private func clearGroup(_ group: InboxSections.Group) {
        guard canClearGroup else { return }
        let messages = group.messages
        guard !messages.isEmpty else { return }
        Task { await model.archive(messages, from: folder) }
    }

    private var accountMark: some View {
        let local = model.mailbox.split(separator: "@").first.map(String.init) ?? ""
        return Avatar(
            address: Address(name: local.isEmpty ? nil : local, email: model.mailbox),
            spokenName: "Account",
            account: true
        )
        .accessibilityIdentifier("mail.account")
    }

    private var headerTitle: String {
        if let labelFilter { return SiLabels.title(labelFilter) }
        if folder == .inbox { return InboxGreeting.title(at: Date()) }
        return folder.title
    }

    private var headerSubtitle: String {
        if folder == .inbox, labelFilter == nil {
            return InboxGreeting.summary(conversations: visible).subtitle
        }
        let count = visible.count
        if count == 1 { return "1 conversation" }
        return "\(count) conversations"
    }

    private var inboxHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(headerTitle)
                        .font(LojoType.greeting)
                        .foregroundStyle(Theme.bodyText)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                        .minimumScaleFactor(0.65)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(headerSubtitle)
                        .font(LojoType.greetingSub)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(headerTitle). \(headerSubtitle)")
                .accessibilityIdentifier(folder == .inbox && labelFilter == nil ? "mail.greeting" : "mail.folder.header")
                accountMark
            }
            if folder == .inbox {
                filterChips
            }
        }
        .padding(.top, 4)
        .background(alignment: .topLeading) {
            let name = colorScheme == .dark ? "dark" : "light"
            Color.clear
                .frame(width: 8, height: 8)
                .accessibilityElement()
                .accessibilityIdentifier("mail.theme")
                .accessibilityLabel("Color scheme, \(name)")
                .accessibilityHidden(false)
        }
    }

    private var filterChipModels: [MailFilterChip] {
        InboxFilters.chips(
            mailboxLabels: model.mailLabels,
            messageLabels: state.messages.flatMap(\.labels)
        )
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filterChipModels) { chip in
                    let selected = chip.label == labelFilter
                    Button {
                        labelFilter = chip.label
                    } label: {
                        Text(chip.title)
                            .font(LojoType.chip)
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .foregroundStyle(selected ? Theme.onAccent : Theme.secondaryText)
                            .background(selected ? Theme.accent : Theme.card, in: Capsule())
                            .overlay {
                                if !selected {
                                    Capsule().strokeBorder(Theme.line, lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(chip.identifier)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .padding(.horizontal, -16)
        .safeAreaPadding(.horizontal, 16)
        .frame(minHeight: 44)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func dayHeader(_ day: InboxSections.Day) -> some View {
        Text(day.sectionLabel)
            .font(LojoType.section)
            .tracking(1.6)
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityLabel(day.sectionLabel == "TODAY" || day.sectionLabel == "YESTERDAY" ? "\(day.sectionLabel.capitalized), \(day.stamp)" : "\(day.weekday), \(day.stamp)")
            .accessibilityIdentifier("mail.day.\(day.id)")
    }

    private func conversationCard(_ conversation: Conversation, showFolder: Bool, ink: AvatarInk) -> some View {
        let routeFolder = showFolder ? (conversation.latest.folderValue ?? folder) : folder
        return HStack(spacing: 8) {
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
            Button {
                path.append(ThreadRoute(threadId: conversation.id, folder: routeFolder))
            } label: {
                ConversationRow(
                    conversation: conversation,
                    me: model.mailbox,
                    showFolder: showFolder,
                    ink: ink,
                    voiceOver: folder == .inbox ? inboxVoiceOver(conversation) : nil,
                    onShare: { startListShare(conversation) }
                )
            }
            .buttonStyle(.plain)
            .accessibilityValue(conversation.subject)
        }
        .padding(16)
        .lojoTile()
        .contextMenu { contextActions(conversation) }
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
                    let weekday = Date.now.formatted(.dateTime.weekday(.wide))
                    StillInbox(title: InboxAtmosphere.calmTitle(weekday: weekday), message: notice.message)
                } else {
                    StateView(title: emptyTitle, systemImage: folder.systemImage, message: emptyMessage)
                }
            }
        }
    }

    /// Sits in the list under the banners. A centered overlay was painting over them and over Undo.
    private var searchEmpty: some View {
        let notice = ListStates.empty(.search)
        return VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(LojoType.title2)
                .foregroundStyle(Theme.secondaryText)
            Text(notice.title)
                .font(LojoType.bodyBold)
                .foregroundStyle(Theme.bodyText)
            Text(notice.message)
                .font(LojoType.footnote)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: 160, alignment: .top)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mail.empty.search")
        .accessibilityLabel("\(notice.title). \(notice.message)")
    }

    @ViewBuilder
    private func searchResults(_ messages: [Message]) -> some View {
        Text(MailSearch.resultsTitle(count: messages.count))
            .font(LojoType.subheadlineBold)
            .foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .mailListRow()
        if messages.isEmpty {
            searchEmpty.mailListRow()
        } else {
            daySections(Conversation.group(messages), showFolder: true)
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
                .accessibilityIdentifier("mail.folder.\(item.rawValue)")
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
        case .inbox: InboxAtmosphere.calmTitle(weekday: Date.now.formatted(.dateTime.weekday(.wide)))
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

    private func applyDock() {
        if let requested = model.dockFolder {
            results = nil
            labelFilter = nil
            query = ""
            searchError = nil
            searchPresented = false
            folder = requested
            model.dockFolder = nil
        }
        if model.dockSearch {
            results = nil
            searchError = nil
            searchPresented = true
            model.dockSearch = false
        }
        if model.dockFilter {
            model.dockFilter = false
            openFilter(selectedOnly: false)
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
    var ink: AvatarInk = .accent
    var voiceOver: InboxRowActions?
    var onShare: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var unreadDot: CGFloat = 9

    var body: some View {
        let latest = conversation.latest
        let reading = typeSize.isAccessibilitySize
        let who = conversation.latest.origin == "sent" ? (conversation.latest.to.first ?? conversation.latest.from) : conversation.latest.from
        HStack(alignment: .top, spacing: 12) {
            Avatar(address: who, ink: ink)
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
                    .font(LojoType.subject)
                    .foregroundStyle(Theme.bodyText)
                    .lineLimit(MailReading.subjectLineLimit(accessibilitySize: reading))
                if let snippet = latest.snippet.map(MailText.displaySnippet), !snippet.isEmpty {
                    Text(snippet)
                        .font(LojoType.preview)
                        .foregroundStyle(Theme.secondaryText)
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
        HStack(alignment: .center, spacing: 6) {
            if conversation.unread {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: unreadDot, height: unreadDot)
                    .accessibilityHidden(true)
            }
            Text(conversation.participants(me: me))
                .font(LojoType.sender)
                .foregroundStyle(Theme.bodyText)
            if conversation.count > 1 {
                Text("\(conversation.count)").font(LojoType.captionRegular).foregroundStyle(Theme.secondaryText).accessibilityLabel("\(conversation.count) messages")
            }
        }
    }

    @ViewBuilder
    private var markers: some View {
        if conversation.starred {
            Image(systemName: "star.fill").font(LojoType.caption).foregroundStyle(Theme.star).accessibilityLabel("Starred")
        }
        if conversation.hasAttachments {
            Image(systemName: "paperclip").font(LojoType.caption).foregroundStyle(Theme.secondaryText).accessibilityLabel("Has attachments")
        }
    }

    private var stamp: some View {
        Text(conversation.date?.mailListStamp ?? "")
            .font(LojoType.captionRegular)
            .foregroundStyle(Theme.secondaryText)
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

private extension View {
    func mailListRow() -> some View {
        listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
