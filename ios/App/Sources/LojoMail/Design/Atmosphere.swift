import SwiftUI

/// Warm ink (or cream) wash behind the mail. The lighter stop is at the top, where the day header sits.
struct LojoBackground: View {
    var body: some View {
        LinearGradient(colors: [Theme.canvas, Theme.canvasDeep], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

extension View {
    func lojoScreen() -> some View {
        scrollContentBackground(.hidden)
            .background(LojoBackground())
    }

    /// Lifts content above the floating dock. A navigation stack does not pick up the dock's own inset.
    func aboveDock() -> some View {
        modifier(AboveDock())
    }
}

private struct DockClearanceKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var dockClearance: CGFloat {
        get { self[DockClearanceKey.self] }
        set { self[DockClearanceKey.self] = newValue }
    }
}

private struct AboveDock: ViewModifier {
    @Environment(\.dockClearance) private var clearance

    func body(content: Content) -> some View {
        content.safeAreaPadding(.bottom, clearance)
    }
}

/// Faint specks behind the dock. They drift until Reduce Motion is on, then they hold still.
struct ParticleField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if reduceMotion {
                specks(time: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
                    specks(time: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func specks(time: TimeInterval) -> some View {
        Canvas { context, size in
            guard size.width > 1, size.height > 1 else { return }
            for index in 0..<16 {
                let seed = Double(index)
                let x = size.width * (0.06 + 0.88 * (0.5 + 0.5 * sin(seed * 1.7)))
                let speed = 14.0 + (seed.truncatingRemainder(dividingBy: 5)) * 3.5
                let travel = reduceMotion ? seed / 16.0 : (seed / 16.0 + time / speed).truncatingRemainder(dividingBy: 1)
                let y = size.height * (1 - travel)
                let radius = 1.1 + CGFloat(index % 3) * 0.45
                let rect = CGRect(x: x, y: y, width: radius, height: radius)
                context.fill(Path(ellipseIn: rect), with: .color(Theme.accent.opacity(0.35)))
            }
        }
    }
}

/// The LOJO envelope: cream (or ink) paper and a teal flap. It turns slowly inside the compose button.
struct LojoMark: View {
    var paper: Color
    var flap: Color

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let rect = CGRect(x: side * 0.08, y: side * 0.22, width: side * 0.84, height: side * 0.56)
            let paperPath = Path(roundedRect: rect, cornerRadius: side * 0.08)
            context.fill(paperPath, with: .color(paper))
            var flapPath = Path()
            flapPath.move(to: CGPoint(x: rect.minX + side * 0.08, y: rect.minY + side * 0.08))
            flapPath.addLine(to: CGPoint(x: rect.midX, y: rect.midY + side * 0.02))
            flapPath.addLine(to: CGPoint(x: rect.maxX - side * 0.08, y: rect.minY + side * 0.08))
            context.stroke(flapPath, with: .color(flap), style: StrokeStyle(lineWidth: max(1.5, side * 0.07), lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

struct ComposeMarkButton: View {
    var action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var angle = 0.0

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Theme.accent)
                LojoMark(
                    paper: Theme.onAccent,
                    flap: colorScheme == .dark ? Theme.accent : Theme.bodyText
                )
                .rotationEffect(.degrees(reduceMotion ? 0 : angle))
                .padding(14)
            }
            .frame(width: 60, height: 60)
            .shadow(color: Theme.accent.opacity(0.28), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New message")
        .accessibilityIdentifier("mail.compose")
        .onAppear {
            guard !reduceMotion, angle == 0 else { return }
            withAnimation(.linear(duration: 28).repeatForever(autoreverses: false)) {
                angle = 360
            }
        }
    }
}

/// Serif weekday, sans date, and a line of explanation. Used when a folder has nothing in it.
struct StillInbox: View {
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(.largeTitle, design: .serif))
                .foregroundStyle(Theme.bodyText)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
            Text(message)
                .font(.body)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mail.empty")
    }
}
