import LojoMailCore
import SwiftUI

/// The approval queue: drafts from SI, assistants, rules and Jon's desktop mail client, plus his own.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var path = NavigationPath()
    @State private var showDone = false
    @State private var appliedLaunch = false

    private var open: [DraftView] { model.drafts.filter { $0.draft.status.editable } }
    private var waiting: [DraftView] { open.filter { $0.draft.status == .pendingApproval } }
    private var bots: [DraftView] { open.filter { $0.draft.status != .pendingApproval && $0.draft.origin.isBot } }
    private var mine: [DraftView] { open.filter { $0.draft.status != .pendingApproval && !$0.draft.origin.isBot } }
    private var done: [DraftView] { model.drafts.filter { !$0.draft.status.editable } }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Text(AppChrome.reviewExplanation)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("review.explanation")
                }
                if !model.online {
                    Banner(text: "Offline", systemImage: "wifi.slash", tint: Theme.warning).listRowSeparator(.hidden)
                }
                section("Waiting for your approval", waiting, systemImage: "hourglass")
                section("Written by SI and assistants", bots, systemImage: "sparkles")
                section("Your drafts", mine, systemImage: "doc")
                if !done.isEmpty {
                    Section {
                        DisclosureGroup("Sent and discarded (\(done.count))", isExpanded: $showDone) {
                            ForEach(done) { view in row(view) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .lojoScreen()
            .mailToastInset()
            .aboveDock()
            .navigationTitle(AppChrome.reviewTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("review.done")
                }
            }
            .navigationDestination(for: DraftView.self) { view in
                ComposeView(request: .draft(view), presentedAsSheet: false)
            }
            .refreshable { await model.refreshDrafts() }
            .overlay {
                if model.drafts.isEmpty {
                    if model.draftsLoading {
                        ProgressView(ListStates.loading(.approval))
                    } else if let error = model.draftsError {
                        let notice = ListStates.failed(.approval)
                        StateView(title: notice.title, systemImage: "exclamationmark.icloud", message: error, actionTitle: ListStates.tryAgain) {
                            Task { await model.refreshDrafts() }
                        }
                    } else {
                        let notice = ListStates.empty(.approval)
                        StateView(title: notice.title, systemImage: "tray", message: notice.message)
                    }
                }
            }
            .task {
                await model.refreshDrafts()
                applyLaunch()
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [DraftView], systemImage: String) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { view in
                    row(view)
                        .swipeActions {
                            Button(role: .destructive) {
                                Task {
                                    do {
                                        _ = try await model.call { try await $0.discard(view.id) }
                                        model.toast = Toast(text: "Draft discarded", systemImage: "trash")
                                    } catch {
                                        model.toast = Toast(text: "Couldn't discard: \(error.localizedDescription)", systemImage: "exclamationmark.triangle.fill")
                                    }
                                    await model.refreshDrafts()
                                }
                            } label: { Label("Discard", systemImage: "trash") }
                        }
                }
            } header: {
                Label("\(title) (\(items.count))", systemImage: systemImage)
            }
        }
    }

    private func row(_ view: DraftView) -> some View {
        NavigationLink(value: view) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Chip(text: view.draft.origin.chip, systemImage: view.draft.origin.isBot ? "sparkles" : "person", tint: view.draft.origin.isBot ? Theme.si : Theme.accent)
                    Chip(text: view.draft.status.label, tint: view.draft.status == .pendingApproval ? Theme.warning : Theme.secondaryText)
                    Spacer()
                    Text(ISODate.parse(view.draft.updatedAt)?.mailListStamp ?? "").font(.caption).foregroundStyle(.secondary)
                }
                Text(view.draft.to.isEmpty ? "No recipients yet" : "To: \(view.draft.to.map(\.email).joined(separator: ", "))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(view.draft.to.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(view.draft.subject.isEmpty ? "(no subject)" : view.draft.subject).font(.subheadline).lineLimit(1)
                    if let files = view.draft.attachments, !files.isEmpty {
                        Label("\(files.count)", systemImage: "paperclip")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(files.count == 1 ? "1 attachment" : "\(files.count) attachments")
                    }
                }
                if let text = view.text?.nonEmptyTrimmed {
                    Text(text).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("review.row.\(view.id)")
        }
    }

    private func applyLaunch() {
        guard !appliedLaunch else { return }
        appliedLaunch = true
        guard model.launch.screen == .draft else { return }
        let target = model.launch.draft.flatMap { id in model.drafts.first { $0.id == id } } ?? open.first
        if let target { path.append(target) }
    }
}

struct RulesView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmRelease = false
    @State private var confirmResume = false
    @State private var confirmSendRelease = false
    @State private var working = false

    private var doc: RulesDocument? { model.rules?.rules }
    private var serverAllows: Bool { model.rules?.autoSendEnabled ?? false }
    private var armedRules: [Rule] { (doc?.rules ?? []).filter { $0.enabled && $0.autoSends } }

    var body: some View {
        NavigationStack {
            List {
                if let doc {
                    Section { killSwitchCard(doc) }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    Section { sendKillSwitchRow(doc) } footer: {
                        Text("Blocks every send from the mailbox, including mail you approve here. Anyone with a token can engage it; only your signed-in session can release it.")
                    }
                    Section {
                        Toggle(isOn: Binding(get: { !doc.paused }, set: { on in
                            if on { confirmResume = true } else { Task { await model.setPaused(true) } }
                        })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Rules engine")
                                Text(doc.paused ? "Paused: no rule runs on new mail." : "Running on every new message.").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } footer: {
                        Text("Pausing is always allowed; only your signed-in session can resume.")
                    }
                    Section("Rules (\(doc.rules.count))") {
                        if doc.rules.isEmpty {
                            Text("No rules yet. Rules are written as JSON on your desktop (`npm run rules -- push`), which signs in as you.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(doc.rules) { rule in
                            ruleRow(rule)
                                .swipeActions {
                                    if rule.enabled {
                                        Button("Disable") { Task { await model.disableRule(rule.id) } }.tint(Theme.warning)
                                    }
                                }
                        }
                    }
                    Section {
                        LabeledContent("Trash retention", value: "\(doc.trashRetentionDays ?? 30) days")
                        LabeledContent("Auto-send limit", value: "\(doc.maxAutoSendPerDay ?? 0) per day")
                        if let updated = doc.updatedAt.flatMap(ISODate.parse) {
                            LabeledContent("Last change", value: "\(updated.formatted(date: .abbreviated, time: .shortened)) by \(doc.updatedBy == "human" ? "you" : doc.updatedBy ?? "?")")
                        }
                    }
                }
            }
            .lojoScreen()
            .mailToastInset()
            .aboveDock()
            .navigationTitle("Rules")
            .refreshable { await model.refreshRules() }
            .overlay {
                if doc == nil {
                    if let error = model.rulesError {
                        StateView(title: "Couldn't load rules", systemImage: "exclamationmark.icloud", message: error, actionTitle: "Try again") {
                            Task { await model.refreshRules() }
                        }
                    } else {
                        ProgressView()
                    }
                }
            }
            .task { await model.refreshRules() }
            .confirmationDialog("Release the kill switch?", isPresented: $confirmRelease, titleVisibility: .visible) {
                Button("Release kill switch", role: .destructive) { Task { await model.setKillSwitch(false) } }
            } message: {
                Text(serverAllows
                    ? "Auto-send rules you wrote (\(armedRules.count) enabled) may send replies on their own again, within their allowlists and limits."
                    : "The server has auto-send turned off, so rules still only write drafts.")
            }
            .confirmationDialog("Allow sending again?", isPresented: $confirmSendRelease, titleVisibility: .visible) {
                Button("Allow sending", role: .destructive) { Task { await model.setSendKillSwitch(false) } }
            } message: {
                Text("Approved drafts can be sent again. The autonomous kill switch above is separate.")
            }
            .confirmationDialog("Resume all rules?", isPresented: $confirmResume, titleVisibility: .visible) {
                Button("Resume rules") { Task { await model.setPaused(false) } }
            }
        }
    }

    private func killSwitchCard(_ doc: RulesDocument) -> some View {
        let stopped = doc.killSwitch || !serverAllows
        let tint: Color = stopped ? Theme.success : Theme.warning
        let headline: String = {
            if doc.killSwitch { return "Autonomous sending is stopped" }
            if !serverAllows { return "Autonomous sending is off at the server" }
            return armedRules.isEmpty ? "Autonomous sending is allowed" : "Armed: \(armedRules.count) auto-send rule\(armedRules.count == 1 ? "" : "s")"
        }()
        let detail: String = {
            if !serverAllows { return "The deployment has auto_send_enabled off. Rules and bots can only write drafts for you to approve." + (doc.killSwitch ? " The kill switch is also engaged." : "") }
            if doc.killSwitch { return "Every reply falls back to a draft for your approval until you release it." }
            return "Auto-send rules may reply on their own, fenced by allowlists, DMARC, loop checks and rate limits."
        }()
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: stopped ? "hand.raised.fill" : "exclamationmark.triangle.fill")
                    .font(.title)
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if doc.killSwitch {
                Button { confirmRelease = true } label: {
                    Text("Release kill switch").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            } else {
                Button {
                    Haptics.warning()
                    Task { await model.setKillSwitch(true) }
                } label: {
                    Label("Stop all autonomous sending", systemImage: "hand.raised.fill")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.dangerFill)
                .controlSize(.large)
                .accessibilityIdentifier("rules.kill-switch")
                .accessibilityHint("Engages the kill switch. Replies fall back to drafts.")
            }
        }
        .padding(16)
        .background(tint.opacity(MailPalette.alertOpacity), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func sendKillSwitchRow(_ doc: RulesDocument) -> some View {
        let stopped = doc.sendKillSwitch ?? false
        return Toggle(isOn: Binding(get: { stopped }, set: { on in
            if on {
                Haptics.warning()
                Task { await model.setSendKillSwitch(true) }
            } else {
                confirmSendRelease = true
            }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Stop all sending", systemImage: "xmark.octagon.fill")
                    .foregroundStyle(stopped ? Theme.danger : .primary)
                Text(stopped ? "Nothing leaves the mailbox." : "Approved mail can be sent.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(Theme.danger)
    }

    private func ruleRow(_ rule: Rule) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(rule.name).font(.body.weight(.semibold))
                Spacer()
                Chip(text: rule.enabled ? "On" : "Off", tint: rule.enabled ? Theme.success : Theme.secondaryText)
            }
            Text(rule.actions.map(\.summary).joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
            FlowLayout {
                if rule.autoSends { Chip(text: "Auto-send", systemImage: "paperplane", tint: Theme.warning) }
                if rule.createdBy == "human" { Chip(text: "Written by you", systemImage: "person", tint: Theme.accent) }
                if rule.stop == true { Chip(text: "Stops later rules", tint: Theme.secondaryText) }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
