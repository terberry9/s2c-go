import SwiftUI

struct JoystickOverlay: View {
    @EnvironmentObject var appState: AppState
    @State private var knobOffset: CGSize = .zero

    private let outerRadius: CGFloat = 58
    private let knobRadius: CGFloat = 24

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: outerRadius * 2, height: outerRadius * 2)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.85, green: 0.18, blue: 0.17),
                                        Color(red: 0.95, green: 0.76, blue: 0.18)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 2
                            )
                    )

                // Compass cardinal labels
                Text("N").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.65)).offset(y: -outerRadius + 12)
                Text("S").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.65)).offset(y: outerRadius - 12)
                Text("W").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.65)).offset(x: -outerRadius + 12)
                Text("E").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.65)).offset(x: outerRadius - 12)

                // Movable thumb knob
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 0.95, green: 0.76, blue: 0.18),
                                Color(red: 0.80, green: 0.15, blue: 0.15)
                            ],
                            center: .center,
                            startRadius: 2,
                            endRadius: knobRadius
                        )
                    )
                    .frame(width: knobRadius * 2, height: knobRadius * 2)
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
                    .offset(knobOffset)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let maxDist = outerRadius - knobRadius + 4
                                let dx = value.translation.width
                                let dy = value.translation.height
                                let dist = hypot(dx, dy)
                                let clampedDist = min(dist, maxDist)
                                let angle = atan2(dy, dx)
                                let cx = cos(angle) * clampedDist
                                let cy = sin(angle) * clampedDist
                                knobOffset = CGSize(width: cx, height: cy)

                                // Screen Y is inverted vs North (+)
                                let normX = cx / maxDist
                                let normY = -cy / maxDist
                                appState.updateJoystick(vector: CGVector(dx: normX, dy: normY))
                            }
                            .onEnded { _ in
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                                    knobOffset = .zero
                                }
                                appState.updateJoystick(vector: .zero)
                            }
                    )
            }

            HStack(spacing: 8) {
                Button {
                    appState.toggleJoystickAutoWalk()
                } label: {
                    Label(appState.joystickAutoWalk ? "Auto ON" : "Auto Walk", systemImage: appState.joystickAutoWalk ? "lock.fill" : "figure.walk")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            appState.joystickAutoWalk
                                ? Color(red: 0.85, green: 0.18, blue: 0.17)
                                : Color.black.opacity(0.65),
                            in: Capsule()
                        )
                }

                Text("\(Int(appState.joystickLockedHeading))°")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
    }
}
