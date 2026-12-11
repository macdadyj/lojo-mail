import LojoMailCore
import SwiftUI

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
        .gesture(dragGesture)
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

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .local)
            .onChanged { value in
                guard enabled, abs(value.translation.width) > abs(value.translation.height) else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    drag = max(0, -value.translation.width)
                }
            }
            .onEnded { value in
                let traveled = max(0, -value.translation.width)
                drag = 0
                guard enabled else {
                    settle(0)
                    return
                }
                if traveled >= travel {
                    settle(travel)
                    commit()
                } else if traveled > 48 {
                    settle(travel)
                } else {
                    settle(0)
                }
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
