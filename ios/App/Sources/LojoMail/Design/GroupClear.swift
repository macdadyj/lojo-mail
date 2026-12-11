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

    /// How far the cards travel before the check is full and a release archives them.
    private let travel: CGFloat = 156
    private var shift: CGFloat { min(max(drag, resting), travel) }
    private var fill: CGFloat { min(1, shift / travel) }

    var body: some View {
        ZStack(alignment: .trailing) {
            clearButton
                .padding(.trailing, 4)
                .opacity(shift > 8 ? 1 : 0)
                .allowsHitTesting(enabled && shift > 36)
                .accessibilityHidden(!enabled || shift < 36)
            content()
                .offset(x: -shift)
        }
        .background(GroupPanHost(onChange: { traveled in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { drag = traveled }
        }, onEnd: { traveled in
            drag = 0
            guard enabled else {
                settle(0)
                return
            }
            if traveled >= travel {
                settle(travel)
                commit()
            } else if traveled > 32 {
                settle(travel)
            } else {
                settle(0)
            }
        }))
        .accessibilityAction(named: Text(InboxGestures.clearGroup)) {
            guard enabled else { return }
            commit()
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
        .accessibilityLabel(InboxGestures.clearGroup)
        .accessibilityIdentifier(clearIdentifier)
        .accessibilityHint("Archives every conversation in this group")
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

/// A pan on the group’s own view, so a simulator drag reaches the clear gesture
/// even while the list can still scroll.
private struct GroupPanHost: UIViewRepresentable {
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
        context.coordinator.onChange = onChange
        context.coordinator.onEnd = onEnd
        view.coordinator = context.coordinator
        view.attachIfNeeded()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChange: (CGFloat) -> Void
        var onEnd: (CGFloat) -> Void
        let pan = UIPanGestureRecognizer()

        init(onChange: @escaping (CGFloat) -> Void, onEnd: @escaping (CGFloat) -> Void) {
            self.onChange = onChange
            self.onEnd = onEnd
            super.init()
            pan.addTarget(self, action: #selector(panned(_:)))
            pan.delegate = self
            pan.cancelsTouchesInView = false
        }

        @objc func panned(_ gesture: UIPanGestureRecognizer) {
            let translation = gesture.translation(in: gesture.view)
            guard abs(translation.x) > abs(translation.y) || gesture.state != .changed else { return }
            let traveled = max(0, -translation.x)
            switch gesture.state {
            case .changed:
                onChange(traveled)
            case .ended, .cancelled, .failed:
                onEnd(traveled)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let velocity = pan.velocity(in: pan.view)
            return velocity.x < -40 && abs(velocity.x) > abs(velocity.y) * 1.3
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            false
        }

        /// A leftward drag claims the touch before the list scroll does.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other !== pan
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
            guard let coordinator, coordinator.pan.view == nil, let host = superview, host.bounds.width > 40 else { return }
            host.addGestureRecognizer(coordinator.pan)
        }
    }
}
