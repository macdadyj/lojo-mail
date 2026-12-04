import LojoMailCore
import SwiftUI
import UIKit

/// Turns a share payload into activity items. Message text and decoded images stay in memory.
/// Other files use the same protected temporary directory as Quick Look, and the caller deletes them
/// when the sheet closes.
@MainActor
enum ShareActivity {
    struct Prepared {
        var items: [Any]
        var temporaryFiles: [URL]
    }

    static func prepare(_ payload: MessageShare.Payload) -> Prepared {
        var items: [Any] = []
        var files: [URL] = []
        for item in payload.items {
            switch MessageShare.delivery(of: item) {
            case .memoryText(let text):
                items.append(text)
            case .memoryImage(let data, let filename):
                if let image = UIImage(data: data) {
                    items.append(image)
                } else if let url = writeProtected(data, filename: filename) {
                    items.append(url)
                    files.append(url)
                }
            case .protectedTemporaryFile(let data, let filename):
                if let url = writeProtected(data, filename: filename) {
                    items.append(url)
                    files.append(url)
                }
            }
        }
        return Prepared(items: items, temporaryFiles: files)
    }

    private static func writeProtected(_ data: Data, filename: String) -> URL? {
        try? AttachmentFiles.write(data, filename: filename)
    }
}

/// One presentation of the system share sheet. Holds the activity items until the sheet closes.
@MainActor
final class ShareSession: Identifiable {
    let id = UUID()
    let items: [Any]
    let temporaryFiles: [URL]

    init(items: [Any], temporaryFiles: [URL]) {
        self.items = items
        self.temporaryFiles = temporaryFiles
    }
}

/// Presents `UIActivityViewController` from a real source view so iPhone gets a sheet and iPad gets a popover.
struct ShareAnchor: UIViewControllerRepresentable {
    var session: ShareSession?
    var onDismiss: (UUID) -> Void

    func makeUIViewController(context: Context) -> ShareAnchorController {
        let controller = ShareAnchorController()
        controller.view.backgroundColor = .clear
        controller.view.accessibilityElementsHidden = true
        return controller
    }

    func updateUIViewController(_ controller: ShareAnchorController, context: Context) {
        controller.sync(session, onDismiss: onDismiss)
    }
}

/// Lets the system share sheet, which calls back from a sendable closure, hop back to the main actor.
private final class ShareFinish: @unchecked Sendable {
    var run: (@MainActor () -> Void)?
}

@MainActor
final class ShareAnchorController: UIViewController {
    private var session: ShareSession?
    private var onDismiss: ((UUID) -> Void)?
    private var presentedID: UUID?
    private var waiting = false

    func sync(_ session: ShareSession?, onDismiss: @escaping (UUID) -> Void) {
        self.onDismiss = onDismiss
        self.session = session
        guard let session, presentedID != session.id else { return }
        schedule()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let session, presentedID != session.id else { return }
        schedule()
    }

    private func schedule() {
        guard !waiting else { return }
        waiting = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.waiting = false
            self.presentIfNeeded()
        }
    }

    private func presentIfNeeded() {
        guard view.window != nil, let session, presentedID != session.id, presentedViewController == nil else { return }
        guard !session.items.isEmpty else { return }
        let activity = UIActivityViewController(activityItems: session.items, applicationActivities: nil)
        activity.view.accessibilityIdentifier = MessageShare.sheetIdentifier
        if let popover = activity.popoverPresentationController {
            popover.sourceView = view
            let bounds = view.bounds
            popover.sourceRect = bounds.width < 1 || bounds.height < 1
                ? CGRect(x: 0, y: 0, width: 1, height: 1)
                : bounds
            popover.permittedArrowDirections = .any
            popover.canOverlapSourceViewRect = true
        }
        let sessionID = session.id
        let finish = ShareFinish()
        finish.run = { [weak self] in
            guard let self else { return }
            if self.presentedID == sessionID { self.presentedID = nil }
            self.onDismiss?(sessionID)
        }
        activity.completionWithItemsHandler = { _, _, _, _ in
            let finish = finish
            Task { @MainActor in finish.run?() }
        }
        presentedID = sessionID
        present(activity, animated: true) {
            activity.view.accessibilityIdentifier = MessageShare.sheetIdentifier
        }
    }
}

extension View {
    /// Behind the content, so it cannot cover the toolbar. iPad uses this view as the popover source.
    func shareAnchor(session: ShareSession?, onDismiss: @escaping (UUID) -> Void) -> some View {
        background(alignment: .topTrailing) {
            ShareAnchor(session: session, onDismiss: onDismiss)
                .frame(width: 44, height: 44)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
