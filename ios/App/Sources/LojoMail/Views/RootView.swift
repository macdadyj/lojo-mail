import LocalAuthentication
import LojoMailCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var pane: Pane = .mail
    @State private var locked = false
    @State private var obscured = false
    @State private var showReview = false
    /// Copied from the model so the notice updates even when the dock’s animation drops the model write.
    @State private var shownToast: Toast?

    private enum Pane: Hashable { case mail, rules, settings }

    var body: some View {
        ZStack {
            switch model.phase {
            case .launching:
                ProgressView().controlSize(.large)
            case .signedOut:
                SignInView()
            case .ready:
                tabs
            }
            if locked || (obscured && model.appLockEnabled) {
                LockView(locked: locked) { Task { await unlock() } }
                    .transition(.opacity)
            }
        }
        .animation(Theme.spring, value: model.phase)
        .onChange(of: scenePhase) { _, phase in
            obscured = phase != .active
            if phase == .background && model.appLockEnabled { locked = true }
            if phase == .active {
                model.restoreAfterForeground()
                if locked { Task { await unlock() } }
            }
        }
        .onAppear {
            if model.appLockEnabled { locked = true; Task { await unlock() } }
            applyLaunchTab()
        }
        .onChange(of: model.openThreadRequest) { _, id in if id != nil { pane = .mail } }
        .onChange(of: model.openReviewRequest) { _, on in
            if on {
                pane = .mail
                showReview = true
                model.openReviewRequest = false
            }
        }
        .sheet(isPresented: $showReview) {
            ReviewView()
        }
        .onOpenURL { model.receive(openedURL: $0) }
        .alert(incomingKeyTitle, isPresented: incomingKeyShown, presenting: model.incomingKey) { incoming in
            Button(incoming.replacesKey ? "Replace key" : "Save to Keychain") { model.accept(incoming) }
            Button("Cancel", role: .cancel) { model.incomingKey = nil }
        } message: { incoming in
            Text("Fingerprint \(incoming.key.fingerprint)\(model.serverSettings?.envelopeKeyFingerprint == incoming.key.fingerprint ? ", matches this mailbox" : ""). It is stored in this iPhone's Keychain only, and the file copy is already deleted."
                + (incoming.replacesKey ? " The key on this iPhone now will be replaced." : ""))
        }
        .alert("Couldn't use that file", isPresented: keyImportErrorShown) {
            Button("OK", role: .cancel) { model.keyImportError = nil }
        } message: {
            Text(model.keyImportError ?? "")
        }
        .onChange(of: model.toast?.id, initial: true) { _, _ in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { shownToast = model.toast }
        }
        .overlay(alignment: .bottom) {
            if let toast = shownToast {
                ToastView(toast: toast) {
                    if let undo = toast.undo { Task { await model.perform(undo) } }
                }
                .padding(.bottom, 112)
                .transaction { $0.disablesAnimations = true }
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(toast.undo == nil ? 4 : 12))
                    if model.toast?.id == toast.id { model.toast = nil }
                }
            }
        }
    }

    private var incomingKeyTitle: String {
        model.incomingKey?.replacesKey == true ? "Replace your envelope key?" : "Use this envelope key?"
    }

    /// Held back while the Face ID lock is up, so nobody can swap the key on a locked app.
    private var incomingKeyShown: Binding<Bool> {
        Binding(get: { model.incomingKey != nil && !locked }, set: { if !$0 { model.incomingKey = nil } })
    }

    private var keyImportErrorShown: Binding<Bool> {
        Binding(get: { model.keyImportError != nil && !locked }, set: { if !$0 { model.keyImportError = nil } })
    }

    private var tabs: some View {
        ZStack {
            LojoBackground()
            switch pane {
            case .mail:
                MailboxView()
            case .rules:
                RulesView()
            case .settings:
                SettingsView()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            dockBar
        }
        .environment(\.dockClearance, 88)
        .font(LojoType.body)
        .environment(\.openReview, { showReview = true })
    }

    private var dockBar: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 14) {
                pill
                Spacer(minLength: 0)
                if pane == .mail {
                    ComposeMarkButton { model.requestCompose() }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 6)
            .background(alignment: .top) {
                dockFade
            }
        }
    }

    /// Fades the plaster up over the last line of mail so the dock never sits on readable text.
    private var dockFade: some View {
        ZStack(alignment: .top) {
            Theme.canvas
                .ignoresSafeArea(edges: .bottom)
            LinearGradient(
                colors: [Theme.canvas.opacity(0), Theme.canvas],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 28)
            .offset(y: -28)
            ParticleField()
                .frame(height: 64)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .mask(
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .center)
                )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var pill: some View {
        HStack(spacing: 2) {
            dockButton(.home) {
                pane = .mail
                model.requestDock(folder: .inbox)
            }
            dockButton(.archive) {
                pane = .mail
                model.requestDock(folder: .archive)
            }
            dockButton(.search) {
                pane = .mail
                model.requestDock(search: true)
            }
            sparkMenu
        }
        .padding(4)
        .background(Theme.dock, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
        .shadow(color: Theme.tileShadow.opacity(0.16), radius: 16, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nav.pill")
    }

    private func dockButton(_ item: MailDock, action: @escaping () -> Void) -> some View {
        let selected = dockSelected(item)
        return Button(action: action) {
            dockIcon(item, selected: selected)
        }
        .buttonStyle(.plain)
        .frame(width: MailDock.hitSize, height: MailDock.hitSize)
        .contentShape(Rectangle())
        .accessibilityLabel(item.title)
        .accessibilityIdentifier(item.identifier)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dockIcon(_ item: MailDock, selected: Bool) -> some View {
        Image(systemName: item.systemImage)
            .font(.system(size: item.iconPointSize, weight: .semibold))
            .frame(width: MailDock.hitSize, height: 34)
            .foregroundStyle(selected ? Theme.onAccent : Theme.bodyText)
            .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.clear), in: Capsule())
            .frame(width: MailDock.hitSize, height: MailDock.hitSize)
    }

    private func dockSelected(_ item: MailDock) -> Bool {
        switch item {
        case .home:
            pane == .mail && model.visibleFolder == .inbox
        case .archive:
            pane == .mail && model.visibleFolder == .archive
        case .search, .spark:
            false
        }
    }

    private var sparkMenu: some View {
        Menu {
            Button {
                pane = .mail
                model.requestDock(filter: true)
            } label: {
                Label(SparkMenu.filter.title, systemImage: SiEntry.icon)
            }
            .accessibilityIdentifier(SparkMenu.filter.identifier)
            Button {
                pane = .rules
            } label: {
                Label(SparkMenu.rules.title, systemImage: "slider.horizontal.3")
            }
            .accessibilityIdentifier(SparkMenu.rules.identifier)
            Button {
                pane = .settings
            } label: {
                Label(SparkMenu.settings.title, systemImage: "gearshape")
            }
            .accessibilityIdentifier(SparkMenu.settings.identifier)
        } label: {
            dockIcon(.spark, selected: false)
        }
        .buttonStyle(.plain)
        .frame(width: MailDock.hitSize, height: MailDock.hitSize)
        .contentShape(Rectangle())
        .accessibilityLabel(MailDock.spark.title)
        .accessibilityIdentifier(MailDock.spark.identifier)
    }

    private func applyLaunchTab() {
        switch model.launch.screen {
        case .review, .draft:
            pane = .mail
            showReview = true
        case .rules:
            pane = .rules
        case .settings, .key:
            pane = .settings
        case .inbox, .thread, .attachment, .compose, .sendconfirm, .search, .folder, .signin, .empty, nil:
            pane = .mail
        }
    }

    private func unlock() async {
        guard model.appLockEnabled else { locked = false; return }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { locked = false; return }
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock LOJO Mail")) == true {
            withAnimation(Theme.spring) { locked = false }
        }
    }
}

private struct OpenReviewKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

extension EnvironmentValues {
    var openReview: @MainActor @Sendable () -> Void {
        get { self[OpenReviewKey.self] }
        set { self[OpenReviewKey.self] = newValue }
    }
}

private struct LockView: View {
    var locked: Bool
    var unlock: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 48
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThickMaterial).ignoresSafeArea()
            VStack(spacing: 18) {
                lockIcon
                    .accessibilityHidden(true)
                Text("LOJO Mail is locked").font(LojoType.title2).foregroundStyle(Theme.bodyText)
                if locked {
                    Button(action: unlock) { Label("Unlock with Face ID", systemImage: "faceid") }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var lockIcon: some View {
        let icon = Image(systemName: "lock.fill")
            .font(.system(size: iconSize, weight: .medium, design: .rounded))
            .foregroundStyle(Theme.accent)
        if reduceMotion {
            icon
        } else {
            icon.symbolEffect(.bounce, value: locked)
        }
    }
}
