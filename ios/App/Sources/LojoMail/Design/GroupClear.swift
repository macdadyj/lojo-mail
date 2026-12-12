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
            if enabled, shift > 36 {
                ClearHitButton(identifier: clearIdentifier, action: commit)
                    .frame(width: 76, height: 76)
                    .padding(.trailing, 4)
            }
        }
        .background(GroupPanHost(checkIsShown: shift > 36, onChange: { traveled in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { drag = traveled }
        }, onEnd: { traveled in
            guard traveled > 28 else { return }
            finish(traveled)
        }))
        .accessibilityAction(named: Text(InboxGestures.clearGroup)) {
            guard enabled else { return }
            commit()
        }
        .highPriorityGesture(clearDrag)
    }

    /// A drag that starts on the message. The list’s pan does not see those touches.
    private var clearDrag: some Gesture {
        DragGesture(minimumDistance: 18, coordinateSpace: .local)
            .onChanged { value in
                guard enabled, abs(value.translation.width) > abs(value.translation.height) else { return }
                let traveled = min(max(-value.translation.width, 0), travel)
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { drag = traveled }
            }
            .onEnded { value in
                finish(max(-value.translation.width, 0))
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
        } else if resting > 28 {
            settle(resting)
        } else {
            settle(0)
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

/// A pan on the group’s own view, so a simulator drag reaches the clear gesture
/// even while the list can still scroll.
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

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var checkIsShown = false
        var onChange: (CGFloat) -> Void
        var onEnd: (CGFloat) -> Void
        weak var anchor: AnchorView?
        let pan = UIPanGestureRecognizer()
        private var armed = false

        init(onChange: @escaping (CGFloat) -> Void, onEnd: @escaping (CGFloat) -> Void) {
            self.onChange = onChange
            self.onEnd = onEnd
            super.init()
            pan.addTarget(self, action: #selector(panned(_:)))
            pan.delegate = self
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
        }

        private func startedHere(_ gesture: UIPanGestureRecognizer) -> Bool {
            guard let anchor, let host = gesture.view, anchor.bounds.width > 20 else { return false }
            let point = gesture.location(in: host)
            let frame = anchor.convert(anchor.bounds, to: host)
            return frame.insetBy(dx: -12, dy: -8).contains(point)
        }

        @objc func panned(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began:
                armed = startedHere(gesture)
            case .changed:
                guard armed else { return }
                let translation = gesture.translation(in: gesture.view)
                guard abs(translation.x) > abs(translation.y) else { return }
                onChange(max(0, -translation.x))
            case .ended, .cancelled, .failed:
                let translation = gesture.translation(in: gesture.view)
                let traveled = armed ? max(0, -translation.x) : 0
                armed = false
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
            let velocity = gesture.velocity(in: gesture.view)
            let translation = gesture.translation(in: gesture.view)
            let left = velocity.x < -20 || translation.x < -8
            let horizontal = abs(velocity.x) >= abs(velocity.y) || abs(translation.x) > abs(translation.y)
            guard left && horizontal else { return false }
            return startedHere(gesture)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            false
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
            guard let coordinator, coordinator.pan.view == nil else { return }
            coordinator.anchor = self
            var view: UIView? = self
            while let current = view {
                if current is UIScrollView {
                    current.addGestureRecognizer(coordinator.pan)
                    return
                }
                view = current.superview
            }
            window?.addGestureRecognizer(coordinator.pan)
        }
    }
}
