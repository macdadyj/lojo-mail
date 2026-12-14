import LojoMailCore
import SwiftUI
import UIKit

/// A horizontal drag reveals a large check. Filling it, or tapping it, archives the whole group.
struct GroupClear<Content: View>: View {
    var enabled: Bool
    var clearIdentifier: String
    var content: () -> Content
    var onClear: () -> Void

    init(enabled: Bool, clearIdentifier: String, @ViewBuilder content: @escaping () -> Content, onClear: @escaping () -> Void) {
        self.enabled = enabled
        self.clearIdentifier = clearIdentifier
        self.content = content
        self.onClear = onClear
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0
    @State private var resting: CGFloat = 0
    @State private var didCommit = false

    /// How far the cards travel before a release archives them. A shorter drag only reveals the check.
    private let travel: CGFloat = 280
    private var shift: CGFloat { min(max(drag, resting), travel) }
    private var fill: CGFloat { min(1, shift / travel) }

    var body: some View {
        ZStack(alignment: .trailing) {
            content()
                .offset(x: -shift)
                .allowsHitTesting(shift < 36)
            clearButton
                .padding(.trailing, 4)
                .opacity(shift > 8 ? 1 : 0)
                .allowsHitTesting(enabled && shift > 36)
                .accessibilityHidden(!enabled || shift < 36)
                .zIndex(1)
        }
        .overlay(alignment: .trailing) {
            if enabled {
                ClearHitButton(identifier: clearIdentifier, action: commit)
                    .frame(width: 76, height: 76)
                    .padding(.trailing, 4)
                    .opacity(shift > 36 ? 1 : 0.01)
                    .allowsHitTesting(shift > 36)
            }
        }
        .background(GroupPanHost(checkIsShown: shift > 36, onChange: { traveled in
            if traveled < 20 { didCommit = false }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { drag = traveled }
        }, onEnd: { traveled in
            guard traveled > 28 else { return }
            finish(traveled)
        }))
        .simultaneousGesture(clearDrag)
        .accessibilityAction(named: Text(InboxGestures.clearGroup)) {
            guard enabled else { return }
            commit()
        }
    }

    /// Tracks a sideways drag that starts on the message. The list pan does not see those touches.
    private var clearDrag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onChanged { value in
                guard enabled else { return }
                let traveled = max(0, -value.translation.width)
                if traveled < 20 { didCommit = false }
                guard traveled > abs(value.translation.height) else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { drag = min(traveled, travel) }
            }
            .onEnded { value in
                let traveled = max(0, -value.translation.width)
                guard traveled > 28 else { return }
                finish(traveled)
            }
    }

    private var clearButton: some View {
        Button(action: commit) {
            ZStack {
                Circle().strokeBorder(Theme.accent, lineWidth: 2.5)
                Circle()
                    .fill(Theme.accent)
                    .scaleEffect(max(fill, 0.001))
                Image(systemName: "checkmark")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(fill > 0.72 ? Theme.onAccent : Theme.accent)
            }
            .frame(width: 68, height: 68)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
    }

    private func finish(_ traveled: CGFloat) {
        drag = 0
        guard enabled else {
            settle(0)
            return
        }
        if traveled >= travel {
            settle(travel)
            commit()
        } else if traveled > 28 {
            settle(travel)
        }
    }

    private func settle(_ next: CGFloat) {
        if reduceMotion {
            resting = next
        } else {
            withAnimation(Theme.spring) { resting = next }
        }
    }

    private func commit() {
        guard !didCommit else { return }
        didCommit = true
        resting = 0
        drag = 0
        Haptics.success()
        onClear()
    }
}

/// The visible check is drawn in SwiftUI. This control sits on top of it so a tap
/// archives the group instead of falling through to the message.
private struct ClearHitButton: UIViewRepresentable {
    var identifier: String
    var action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .custom)
        button.accessibilityIdentifier = identifier
        button.accessibilityLabel = InboxGestures.clearGroup
        button.accessibilityHint = "Archives every conversation in this group"
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        button.accessibilityIdentifier = identifier
        button.accessibilityLabel = InboxGestures.clearGroup
        context.coordinator.action = action
    }

    final class Coordinator: NSObject {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func tapped() {
            action()
        }
    }
}

/// A pan on the card itself, so a drag that starts on the message reaches the clear gesture.
private struct GroupPanHost: UIViewRepresentable {
    var checkIsShown: Bool
    var onChange: (CGFloat) -> Void
    var onEnd: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange, onEnd: onEnd)
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        context.coordinator.checkIsShown = checkIsShown
        context.coordinator.onChange = onChange
        context.coordinator.onEnd = onEnd
        view.coordinator = context.coordinator
        view.attachIfNeeded()
    }

    @MainActor
    final class Track {
        let pan = UIPanGestureRecognizer()
        var armed = false
        var peak: CGFloat = 0
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var checkIsShown = false
        var onChange: (CGFloat) -> Void
        var onEnd: (CGFloat) -> Void
        weak var anchor: AnchorView?
        private var tracks: [Track] = []

        init(onChange: @escaping (CGFloat) -> Void, onEnd: @escaping (CGFloat) -> Void) {
            self.onChange = onChange
            self.onEnd = onEnd
            super.init()
        }

        func attach(to hosts: [UIView]) {
            let wanted = Set(hosts.map { ObjectIdentifier($0) })
            tracks.removeAll { track in
                guard let view = track.pan.view else { return true }
                if wanted.contains(ObjectIdentifier(view)) { return false }
                view.removeGestureRecognizer(track.pan)
                return true
            }
            let attached = Set(tracks.compactMap { $0.pan.view }.map { ObjectIdentifier($0) })
            for host in hosts where !attached.contains(ObjectIdentifier(host)) {
                let track = Track()
                track.pan.addTarget(self, action: #selector(panned(_:)))
                track.pan.delegate = self
                track.pan.cancelsTouchesInView = true
                track.pan.delaysTouchesBegan = true
                host.addGestureRecognizer(track.pan)
                tracks.append(track)
            }
        }

        private func track(for gesture: UIPanGestureRecognizer) -> Track? {
            tracks.first { $0.pan === gesture }
        }

        private func startedHere(_ gesture: UIPanGestureRecognizer) -> Bool {
            guard let anchor, let host = gesture.view else { return false }
            if anchor.bounds.width <= 20 { return true }
            let point = gesture.location(in: host)
            let frame = anchor.convert(anchor.bounds, to: host)
            return frame.insetBy(dx: -24, dy: -16).contains(point)
        }

        @objc func panned(_ gesture: UIPanGestureRecognizer) {
            guard let track = track(for: gesture) else { return }
            switch gesture.state {
            case .began:
                track.armed = startedHere(gesture)
                track.peak = 0
            case .changed:
                guard track.armed else { return }
                let translation = gesture.translation(in: gesture.view)
                let traveled = max(0, -translation.x)
                guard traveled > abs(translation.y) else { return }
                track.peak = max(track.peak, traveled)
                onChange(traveled)
            case .ended, .cancelled, .failed:
                let translation = gesture.translation(in: gesture.view)
                let traveled = track.armed ? max(track.peak, max(0, -translation.x)) : 0
                track.armed = false
                track.peak = 0
                guard traveled > 0 else { return }
                onEnd(traveled)
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard checkIsShown, let anchor, let host = gestureRecognizer.view else { return true }
            let point = touch.location(in: host)
            let frame = anchor.convert(anchor.bounds, to: host)
            let check = CGRect(x: frame.maxX - 96, y: frame.minY - 8, width: 108, height: frame.height + 16)
            return !check.contains(point)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let gesture = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            guard startedHere(gesture) else { return false }
            let velocity = gesture.velocity(in: gesture.view)
            let translation = gesture.translation(in: gesture.view)
            let clearlyVertical = abs(velocity.y) > max(abs(velocity.x), 24) && abs(translation.y) > abs(translation.x)
            let clearlyRight = velocity.x > 40 && translation.x > 8
            return !clearlyVertical && !clearlyRight
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView
        }
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachIfNeeded()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard let coordinator, bounds.width > 20 else { return }
            coordinator.anchor = self
            guard let root = cardRoot() else { return }
            let cards = controls(in: root, overlapping: self)
            coordinator.attach(to: cards.isEmpty ? [root] : cards)
        }

        /// The group's own container, stopping before the scrolling list.
        private func cardRoot() -> UIView? {
            var candidate = superview
            var view = superview
            while let parent = view?.superview, !(parent is UIScrollView) {
                candidate = parent
                view = parent
            }
            return candidate
        }

        private func controls(in root: UIView, overlapping anchor: UIView) -> [UIView] {
            let box = anchor.convert(anchor.bounds, to: nil).insetBy(dx: -8, dy: -8)
            var found: [UIView] = []
            func walk(_ view: UIView) {
                if view is UIControl {
                    let frame = view.convert(view.bounds, to: nil)
                    if frame.width > 20, box.intersects(frame) {
                        found.append(view)
                    }
                }
                for subview in view.subviews {
                    walk(subview)
                }
            }
            walk(root)
            return found
        }
    }
}
