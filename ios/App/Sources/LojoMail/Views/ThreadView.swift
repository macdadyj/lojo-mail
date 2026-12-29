import LojoMailCore
import QuickLook
import SwiftUI
import UIKit

struct ThreadView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var threadId: String
    var folder: Folder

    @State private var messages: [Message] = []
    @State private var loading = true
    @State private var error: String?
    @State private var expanded: Set<String> = []
    @State private var compose: ComposeRequest?
    @State private var preview: URL?
    @State private var shareSession: ShareSession?
    @State private var selections: [String: String] = [:]
    @State private var sharingInFlight = false
    @State private var saving: URL?
    @State private var opening: String?
    @State private var showKeySetup = false
    @State private var confirmTrash = false
    @State private var siReply: SiReplyRequest?
    @State private var messageFilter: SiMessageFilterRequest?
    @State private var pendingSiDraft: DraftView?

    private var latest: Message? { messages.last }
    private var replyTarget: Message? { messages.last(where: { $0.origin != "sent" }) ?? messages.last }
    private var starred: Bool { messages.contains(where: \.starred) }
    private var inTrash: Bool { messages.contains { $0.folder == Folder.trash.rawValue } }

    private var trashedByText: String {
        switch messages.compactMap(\.trashedBy).first {
        case "human": "Trashed by you"
        case "bridge": "Trashed from your mail client"
        case let actor? where actor.hasPrefix("agent:"): "Trashed by agent \(actor.dropFirst(6))"
        default: "In Trash"
        }
    }

    var body: some View {
        Group {
            if loading && messages.isEmpty {
                ProgressView("Opening…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error, messages.isEmpty {
                StateView(title: "Couldn't open this conversation", systemImage: "exclamationmark.bubble", message: error, actionTitle: "Try again") {
                    Task { await load() }
                }
            } else {
                content
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { topToolbar }
        .mailToastInset()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !messages.isEmpty { actionBar }
        }
        .aboveDock()
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $compose) { request in
            NavigationStack { ComposeView(request: request, presentedAsSheet: true) }
        }
        .sheet(item: $siReply, onDismiss: {
            if let pendingSiDraft {
                compose = .draft(pendingSiDraft)
                self.pendingSiDraft = nil
            }
        }) { request in
            NavigationStack {
                SiReplyView(message: request.message, threadText: threadContext(except: request.message), replyAll: request.replyAll) { pendingSiDraft = $0 }
            }
        }
        .sheet(item: $messageFilter) { request in
            NavigationStack { SiMessageFilterView(request: request, existingLabels: model.mailLabels) }
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showKeySetup, onDismiss: { Task { await model.openBodies(messages) } }) { KeySetupView() }
        .quickLookPreview($preview)
        .onChange(of: preview) { old, new in
            if new == nil, let old { AttachmentFiles.remove(old) }
        }
        .shareAnchor(session: shareSession) { id in
            guard shareSession?.id == id else { return }
            let files = shareSession?.temporaryFiles ?? []
            shareSession = nil
            for file in files { AttachmentFiles.remove(file) }
        }
        .fileMover(isPresented: Binding(get: { saving != nil }, set: { if !$0 { cleanUpSaving() } }), file: saving) { result in
            switch result {
            case .success: model.toast = Toast(text: "Saved to Files", systemImage: "folder")
            case .failure(let failure as CocoaError) where failure.code == .userCancelled: break
            case .failure(let failure): error = failure.localizedDescription
            }
            cleanUpSaving()
        }
    }

    private var content: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 14) {
                Text(messages.first?.subject.nonEmptyTrimmed ?? "(no subject)")
                    .font(.title2.weight(.semibold))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("mail.thread.subject")
                    .background(alignment: .topLeading) {
                        Color.clear
                            .frame(width: 4, height: 4)
                            .accessibilityElement()
                            .accessibilityIdentifier("mail.thread.\(threadId)")
                            .accessibilityLabel("Opened conversation")
                    }
                if inTrash, let keep = messages.compactMap(\.keepUntil).compactMap(ISODate.parse).min() {
                    Banner(text: "\(trashedByText) · kept until \(keep.formatted(date: .abbreviated, time: .omitted))", systemImage: "trash", tint: Theme.secondaryText)
                }
                if let phish = messages.first(where: \.looksPhishy) { phishingCard(phish) }
                summaryCard
                ForEach(messages) { message in
                    MessageCard(
                        message: message,
                        bodyState: model.bodies[message.id],
                        text: model.bodyText(message),
                        html: model.bodyHTML(message),
                        parts: model.bodyParts(message),
                        linksOpenDirectly: model.linksOpenDirectly(message),
                        expanded: expanded.contains(message.id) || message.id == latest?.id,
                        opening: opening,
                        bodyIdentifier: MessageShare.bodyIdentifier(message.id),
                        selectedText: selectionBinding(message.id),
                        onToggle: { toggle(message) },
                        onUnlock: { showKeySetup = true },
                        onAttachment: { attachment, action in Task { await open(attachment, of: message, for: action) } },
                        loadInlineImages: { await model.inlineImages(for: message) },
                        messageMenu: { messageActions(message) }
                    )
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.danger)
                }
            }
            .padding()
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(LojoBackground())
    }

    @ViewBuilder
    private var summaryCard: some View {
        let opened = messages.compactMap { message -> SealedBody? in
            if case .opened(let body) = model.bodies[message.id] { return body }
            return nil
        }
        let summary = opened.compactMap { $0.ai?.threadSummary?.nonEmptyTrimmed }.last ?? opened.compactMap { $0.ai?.summary?.nonEmptyTrimmed }.last
        let items = opened.flatMap { $0.ai?.actionItems ?? [] }
        if let summary {
            VStack(alignment: .leading, spacing: 8) {
                Label("SI summary", systemImage: "sparkles").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.si)
                Text(summary)
                    .font(.body)
                    .foregroundStyle(Theme.bodyText)
                    .lineSpacing(MailReading.bodyLineSpacing)
                if !items.isEmpty {
                    ForEach(Array(Set(items.map(\.text))).sorted(), id: \.self) { item in
                        Label(item, systemImage: "checkmark.circle").font(.subheadline)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.si.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    private func phishingCard(_ message: Message) -> some View {
        let reasons: [String] = {
            if case .opened(let body) = model.bodies[message.id] { return body.ai?.phishingReasons ?? [] }
            return []
        }()
        return VStack(alignment: .leading, spacing: 6) {
            Label("Possible phishing (score \(Int(message.phishingScore)))", systemImage: "exclamationmark.shield.fill")
                .font(.subheadline.weight(.semibold))
            Text(reasons.isEmpty ? "Don't open links or attachments unless you expected this." : reasons.joined(separator: " "))
                .font(.footnote)
        }
        .foregroundStyle(Theme.danger)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.danger.opacity(MailPalette.alertOpacity), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ToolbarContentBuilder
    private var topToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let message = latest {
                Menu {
                    shareButtons(for: message, verbose: false)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel(MessageShare.title)
                .accessibilityHint("Shares this message")
                .accessibilityIdentifier(MessageShare.toolbarIdentifier)
                .disabled(sharingInFlight)
            }
            Button {
                Task {
                    await model.setStar(messages, !starred)
                    await reloadQuietly()
                }
            } label: {
                Image(systemName: starred ? "star.fill" : "star").foregroundStyle(starred ? Theme.star : Color.accentColor)
            }
            .accessibilityLabel(starred ? "Unstar" : "Star")
            Menu {
                Button {
                    Task {
                        await model.setUnread(messages, true)
                        dismiss()
                    }
                } label: { Label("Mark as unread", systemImage: "envelope.badge") }
                if let target = replyTarget {
                    Button { compose = .reply(target, all: false) } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
                    Button { compose = .reply(target, all: true) } label: { Label(SiEntry.replyAllTitle, systemImage: "arrowshape.turn.up.left.2") }
                    Button {
                        siReply = SiReplyRequest(message: target, replyAll: false)
                    } label: { Label(SiEntry.replyTitle, systemImage: SiEntry.icon) }
                    Button {
                        siReply = SiReplyRequest(message: target, replyAll: true)
                    } label: { Label(SiEntry.replyAllWithSiTitle, systemImage: SiEntry.icon) }
                }
                Menu("Move to") {
                    ForEach(Folder.moveTargets.filter { $0.rawValue != latest?.folder }) { target in
                        Button {
                            Task {
                                await model.move(messages, from: folder, to: target)
                                dismiss()
                            }
                        } label: { Label(target.title, systemImage: target.systemImage) }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More actions")
        }
    }

    private var actionBar: some View {
        VStack(spacing: 0) {
            Divider()
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top, spacing: 6) { mailActions }
                if replyTarget != nil {
                    HStack(alignment: .top, spacing: 6) { siActions }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thread.action-bar")
    }

    @ViewBuilder
    private var mailActions: some View {
        if inTrash {
            barButton("Restore", "arrow.uturn.backward", tint: .accentColor) {
                Task {
                    await model.restore(messages)
                    dismiss()
                }
            }
        } else {
            barButton("Trash", "trash", tint: Theme.danger) { confirmTrash = true }
                .confirmationDialog("Move this conversation to Trash?", isPresented: $confirmTrash, titleVisibility: .visible) {
                    Button("Move to Trash", role: .destructive) {
                        Task {
                            await model.trash(messages, from: folder)
                            dismiss()
                        }
                    }
                } message: {
                    Text("You can restore it from Trash for \(model.rules?.rules.trashRetentionDays ?? 30) days.")
                }
            if folder != .archive {
                barButton("Archive", "archivebox", tint: .accentColor) {
                    Task {
                        await model.archive(messages, from: folder)
                        dismiss()
                    }
                }
            }
        }
        if let target = replyTarget {
            barButton("Reply", "arrowshape.turn.up.left", tint: .accentColor, identifier: "thread.reply") {
                compose = .reply(target, all: false)
            }
            .contextMenu {
                Button { compose = .forward(latest ?? target) } label: { Label("Forward", systemImage: "arrowshape.turn.up.right") }
            }
            barButton(SiEntry.replyAllTitle, "arrowshape.turn.up.left.2", tint: .accentColor, identifier: "thread.reply-all") {
                compose = .reply(target, all: true)
            }
        }
    }

    @ViewBuilder
    private var siActions: some View {
        if let target = replyTarget {
            barButton(SiEntry.replyTitle, SiEntry.icon, tint: Theme.si, identifier: "si.reply", prominent: true) {
                siReply = SiReplyRequest(message: target, replyAll: false)
            }
            barButton(SiEntry.replyAllWithSiTitle, SiEntry.icon, tint: Theme.si, identifier: "si.reply-all", prominent: true) {
                siReply = SiReplyRequest(message: target, replyAll: true)
            }
            barButton(SiEntry.filterTitle, SiEntry.icon, tint: Theme.si, identifier: "si.filter.message", prominent: true) { openMessageFilter() }
        }
    }

    private func barButton(_ title: String, _ systemImage: String, tint: Color, identifier: String? = nil, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage).font(.body.weight(prominent ? .semibold : .regular))
                Text(title)
                    .font(.caption2.weight(prominent ? .semibold : .regular))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(minWidth: prominent ? 96 : 68)
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
            .foregroundStyle(tint)
            .background(prominent ? tint.opacity(MailPalette.bannerOpacity) : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier ?? title)
    }

    @ViewBuilder
    private func messageActions(_ message: Message) -> some View {
        Button { compose = .reply(message, all: false) } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
        Button { compose = .reply(message, all: true) } label: { Label(SiEntry.replyAllTitle, systemImage: "arrowshape.turn.up.left.2") }
        Button {
            siReply = SiReplyRequest(message: message, replyAll: false)
        } label: { Label(SiEntry.replyTitle, systemImage: SiEntry.icon) }
        Button {
            siReply = SiReplyRequest(message: message, replyAll: true)
        } label: { Label(SiEntry.replyAllWithSiTitle, systemImage: SiEntry.icon) }
        shareButtons(for: message, verbose: true)
    }

    @ViewBuilder
    private func shareButtons(for message: Message, verbose: Bool) -> some View {
        let choices = choices(for: message)
        if choices.contains(.fullMessage) {
            Button {
                Task { await commitShare(message, choice: .fullMessage) }
            } label: {
                Label(MessageShare.title(.fullMessage, verbose: verbose), systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier(MessageShare.identifier(.fullMessage, inContextMenu: verbose))
        }
        if let portion = highlightedSelection(in: choices) {
            Button {
                Task { await commitShare(message, choice: .selection(portion)) }
            } label: {
                Label(MessageShare.title(.selection(portion), verbose: verbose), systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier(MessageShare.identifier(.selection(portion), inContextMenu: verbose))
        }
        if choices.contains(.visibleCard) {
            Button {
                Task { await commitShare(message, choice: .visibleCard) }
            } label: {
                Label(MessageShare.title(.visibleCard, verbose: verbose), systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier(MessageShare.identifier(.visibleCard, inContextMenu: verbose))
        }
    }

    private func highlightedSelection(in choices: [MessageShare.Choice]) -> String? {
        for choice in choices {
            if case .selection(let text) = choice { return text }
        }
        return nil
    }

    private func choices(for message: Message) -> [MessageShare.Choice] {
        MessageShare.choices(body: model.shareBodySource(message), selection: selections[message.id] ?? "")
    }

    private func selectionBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { selections[id] ?? "" },
            set: { selections[id] = $0 }
        )
    }

    private func commitShare(_ message: Message, choice: MessageShare.Choice) async {
        guard !sharingInFlight else { return }
        sharingInFlight = true
        defer { sharingInFlight = false }
        guard let built = await model.sharePayload(for: message, choice: choice) else { return }
        if !built.skipped.isEmpty {
            model.toast = Toast(text: "\(built.skipped.joined(separator: ", ")) not included", systemImage: "paperclip")
        }
        presentShare(ShareActivity.prepare(built.payload))
    }

    private func presentShare(_ prepared: ShareActivity.Prepared) {
        guard !prepared.items.isEmpty else { return }
        shareSession = ShareSession(items: prepared.items, temporaryFiles: prepared.temporaryFiles)
    }

    private func threadContext(except target: Message) -> String {
        messages.filter { $0.id != target.id }.compactMap { message -> String? in
            guard let text = model.bodyText(message), !text.isEmpty else { return nil }
            return "From: \(message.from.email)\nSubject: \(message.subject)\n\(text)"
        }.joined(separator: "\n\n")
    }

    private func openMessageFilter() {
        guard let target = replyTarget else { return }
        let email = target.from.email
        messageFilter = SiMessageFilterRequest(
            messageIds: messages.map(\.id),
            from: email,
            domain: email.split(separator: "@").last.map(String.init) ?? "",
            subject: target.subject,
            texts: model.siTexts(for: messages)
        )
    }

    private func toggle(_ message: Message) {
        if expanded.contains(message.id) {
            expanded.remove(message.id)
            selections[message.id] = ""
        } else {
            expanded.insert(message.id)
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            messages = try await model.loadThread(threadId)
            error = nil
            if let unread = messages.first(where: \.unread) { expanded.insert(unread.id) }
            if model.launch.screen == .attachment, preview == nil,
               let message = messages.last(where: { !$0.attachments.isEmpty }), let attachment = message.attachments.first {
                await open(attachment, of: message)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func reloadQuietly() async {
        if let fresh = try? await model.call({ try await $0.thread(threadId) }) {
            messages = fresh.messages.sorted { ($0.sentDate ?? .distantPast) < ($1.sentDate ?? .distantPast) }
        }
    }

    private func open(_ attachment: AttachmentMeta, of message: Message, for action: AttachmentAction = .preview) async {
        opening = attachment.id
        defer { opening = nil }
        do {
            error = nil
            switch action {
            case .preview:
                preview = try await model.openAttachment(attachment, of: message)
            case .save:
                saving = try await model.openAttachment(attachment, of: message)
            case .share:
                let data = try await model.attachmentData(attachment, of: message)
                guard let payload = MessageShare.attachmentPayload(filename: attachment.filename, contentType: attachment.contentType, data: data) else { return }
                presentShare(ShareActivity.prepare(payload))
            }
        } catch {
            self.error = "\(attachment.filename): \(error.localizedDescription)"
        }
    }

    private func cleanUpSaving() {
        if let saving { AttachmentFiles.remove(saving) }
        saving = nil
    }
}

enum AttachmentAction { case preview, share, save }

struct MessageCard<MessageMenu: View>: View {
    var message: Message
    var bodyState: BodyState?
    var text: String?
    var html: String?
    var parts: [MessagePart]?
    var linksOpenDirectly: Bool
    var expanded: Bool
    var opening: String?
    var bodyIdentifier: String
    var selectedText: Binding<String>
    var onToggle: () -> Void
    var onUnlock: () -> Void
    var onAttachment: (AttachmentMeta, AttachmentAction) -> Void
    var loadInlineImages: () async -> [HTMLInlineImage] = { [] }
    @ViewBuilder var messageMenu: () -> MessageMenu

    @State private var pendingLink: GuardedLink?
    @State private var htmlFailed = false
    @State private var inlineImages: [HTMLInlineImage] = []

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onToggle) { header }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "" : "Shows the full message")
                .contextMenu { messageMenu() }
            if expanded {
                recipients
                bodyView
                if !message.attachments.isEmpty { attachments }
            } else if let snippet = message.snippet.map(MailText.displaySnippet), !snippet.isEmpty {
                Text(snippet)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(MailReading.snippetLineLimit(accessibilitySize: typeSize.isAccessibilitySize))
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .task(id: html ?? "") {
            inlineImages = await loadInlineImages()
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.05)))
        .confirmationDialog(
            pendingLink?.domain ?? "Open link?",
            isPresented: Binding(get: { pendingLink != nil }, set: { if !$0 { pendingLink = nil } }),
            titleVisibility: .visible,
            presenting: pendingLink
        ) { link in
            Button("Open in Safari") { UIApplication.shared.open(link.url) }
                .accessibilityIdentifier("mail.link.open")
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("mail.link.cancel")
        } message: { link in
            Text(MessageLinks.confirmationDetail(for: link.url))
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Avatar(address: message.from)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(message.from.display).font(.body.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    if message.origin == "sent" { Chip(text: "You", tint: Theme.accent) }
                    Spacer()
                    Text(message.sentDate?.mailListStamp ?? "").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Text(message.from.email).font(.caption).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var recipients: some View {
        let to = message.to.map(\.display).joined(separator: ", ")
        let cc = (message.cc ?? []).map(\.display).joined(separator: ", ")
        VStack(alignment: .leading, spacing: 4) {
            if !to.isEmpty { Text("To: \(to)").font(.caption).foregroundStyle(.secondary) }
            if !cc.isEmpty { Text("Cc: \(cc)").font(.caption).foregroundStyle(.secondary) }
            FlowLayout {
                if let verdicts = message.verdicts { authChip(verdicts) }
                if message.pgpEncrypted == true { Chip(text: "OpenPGP", systemImage: "lock.fill", tint: Theme.success) }
                if message.locked { Chip(text: "Sealed to your key", systemImage: "lock.shield", tint: Theme.accent) }
                ForEach(message.labels.filter { $0 != Message.starLabel }, id: \.self) { label in
                    Chip(text: label, systemImage: "tag", tint: Theme.secondaryText)
                }
            }
        }
    }

    private func authChip(_ verdicts: Verdicts) -> some View {
        let pass = verdicts.dmarc?.lowercased() == "pass"
        let failed = [verdicts.dmarc, verdicts.spf, verdicts.dkim].contains { $0?.lowercased() == "fail" }
        return Chip(
            text: pass ? "Verified sender" : failed ? "Sender not verified" : "Unverified",
            systemImage: pass ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
            tint: pass ? Theme.success : failed ? Theme.danger : Theme.warning
        )
        .accessibilityLabel("SPF \(verdicts.spf ?? "none"), DKIM \(verdicts.dkim ?? "none"), DMARC \(verdicts.dmarc ?? "none")")
    }

    @ViewBuilder
    private var bodyView: some View {
        switch bodyState {
        case .opened:
            if let html, !htmlFailed {
                HTMLMessageView(html: html, plainText: text ?? "", identifier: bodyIdentifier, inlineImages: inlineImages, onLink: openHTMLLink) {
                    htmlFailed = true
                }
                messageLinks
            } else if let rendered = fallbackParts, !rendered.isEmpty {
                selectable(messageAttributedString(rendered, direct: linksOpenDirectly))
            } else {
                readable(Text("(no text)").foregroundStyle(Theme.secondaryText))
            }
        case .locked:
            Button(action: onUnlock) {
                Label("Sealed. Load your envelope key to read this message on this iPhone.", systemImage: "key.fill")
                    .font(.subheadline)
            }
        case .failed(let reason):
            Label(reason, systemImage: "exclamationmark.lock").font(.subheadline).foregroundStyle(Theme.danger)
        case nil:
            HStack(spacing: 8) {
                ProgressView()
                Text("Decrypting…").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    /// Anchors from the HTML, listed under the web view. A row uses the same activation as a finger tap.
    private var htmlLinks: [MessageLink] {
        (parts ?? []).compactMap { part in
            if case .link(let link) = part { return link }
            return nil
        }
    }

    @ViewBuilder
    private var messageLinks: some View {
        let links = htmlLinks
        if !links.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Links in this message")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                    let host = MessageLinks.shortenedDisplay(domain: link.domain)
                    Button {
                        if let url = URL(string: link.href) {
                            openMessageLink(url, allowDirectOpen: true)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.text)
                                .font(.body)
                                .foregroundStyle(Theme.accent)
                                .multilineTextAlignment(.leading)
                            Text(host)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("mail.message.link")
                    .accessibilityLabel("\(link.text), \(host)")
                }
            }
            .padding(.top, 8)
        }
    }

    /// Parts for the plain-text reader. HTML that failed to draw uses the text/plain part, not a data
    /// detector over the raw tracking URLs.
    private var fallbackParts: [MessagePart]? {
        if html == nil, let parts, !parts.isEmpty { return parts }
        let fromText = MessageLinks.messageParts(text: text, html: nil)
        if !fromText.isEmpty { return fromText }
        return parts
    }

    private func readable(_ text: Text) -> some View {
        text
            .font(.body)
            .foregroundStyle(Theme.bodyText)
            .lineSpacing(MailReading.bodyLineSpacing)
            .textSelection(.enabled)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private func selectable(_ text: AttributedString) -> some View {
        SelectableMessageBody(attributed: text, accessibilityIdentifier: bodyIdentifier, onSelection: { next in
            if selectedText.wrappedValue != next { selectedText.wrappedValue = next }
        }, onLink: { openMessageLink($0) })
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
    }

    /// Plain text is a real tap, so a verified trusted sender may open immediately.
    private func openMessageLink(_ url: URL) {
        openMessageLink(url, allowDirectOpen: true)
    }

    /// HTML from the web view. `allowDirectOpen` is true only for `navigationType == .linkActivated`.
    /// VoiceOver and the UI test arrive as `.other` and always ask, even for a trusted sender.
    private func openHTMLLink(_ url: URL, _ allowDirectOpen: Bool) {
        openMessageLink(url, allowDirectOpen: allowDirectOpen)
    }

    /// Plain text hands over a confirm-marker. HTML mail hands over the raw href. Both go through
    /// `MessageLinks.activation`, so an untrusted sender confirms and http(s) is unwrapped and limited
    /// to a public host before Safari or Mail can open it.
    private func openMessageLink(_ url: URL, allowDirectOpen: Bool) {
        let direct = linksOpenDirectly && allowDirectOpen
        guard let activation = MessageLinks.activation(for: url, linksOpenDirectly: direct) else { return }
        switch activation {
        case .confirm(let destination):
            if let guarded = GuardedLink(marker: url) ?? GuardedLink(url: destination) {
                pendingLink = guarded
            }
        case .open(let destination):
            UIApplication.shared.open(destination)
        }
    }

    private var attachments: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(message.attachments) { attachment in
                let name = attachment.filename.isEmpty ? "attachment" : attachment.filename
                HStack(spacing: 4) {
                    Button { onAttachment(attachment, .preview) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: AttachmentImport.systemImage(forContentType: attachment.contentType))
                                .font(.title3)
                                .frame(width: 30)
                                .foregroundStyle(Theme.accent)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(name).font(.subheadline.weight(.medium)).lineLimit(2).truncationMode(.middle)
                                Text("\(ByteSize.format(attachment.size)) · \(attachment.contentType)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if opening == attachment.id { ProgressView() }
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(name), \(ByteSize.format(attachment.size))")
                    .accessibilityHint("Decrypts and previews the attachment")
                    Button { onAttachment(attachment, .share) } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body)
                            .foregroundStyle(Theme.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share \(name)")
                    .accessibilityHint("Shares this attachment")
                    .accessibilityIdentifier(MessageShare.attachmentIdentifier(attachment.id))
                    Menu {
                        actions(for: attachment)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Actions for \(name)")
                }
                .padding(.leading, 10)
                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(MessageShare.attachmentRowIdentifier(attachment.id))
                .contextMenu { actions(for: attachment) }
                .disabled(opening != nil)
            }
        }
    }

    @ViewBuilder
    private func actions(for attachment: AttachmentMeta) -> some View {
        Button { onAttachment(attachment, .preview) } label: { Label("Preview", systemImage: "eye") }
        Button { onAttachment(attachment, .share) } label: { Label("Share…", systemImage: "square.and.arrow.up") }
            .accessibilityIdentifier(MessageShare.attachmentMenuIdentifier(attachment.id))
        Button { onAttachment(attachment, .save) } label: { Label("Save to Files", systemImage: "folder") }
    }
}

/// Carries reply-all with the presented message so the SI sheet title cannot read a stale flag.
private struct SiReplyRequest: Identifiable {
    var message: Message
    var replyAll: Bool
    var id: String { "\(message.id)-\(replyAll ? "all" : "one")" }
}
