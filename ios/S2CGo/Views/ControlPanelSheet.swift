import SwiftUI

struct ControlPanelSheet: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var routeSimulator: RouteSimulator
    @State private var showFavoritePrompt = false
    @State private var favoriteNameInput = ""

    var body: some View {
        VStack(spacing: 12) {
            // Mode Switcher Bar
            HStack(spacing: 6) {
                ForEach(SimulationMode.allCases) { m in
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.mode = m
                            if m != .joystick {
                                appState.stopJoystickLoop()
                            }
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: m.systemImage)
                                .font(.system(size: 14, weight: .semibold))
                            Text(m.shortLabel)
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .foregroundStyle(appState.mode == m ? .white : .white.opacity(0.65))
                        .background(
                            appState.mode == m
                                ? Color(red: 0.85, green: 0.18, blue: 0.17)
                                : Color.white.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }
                }
            }

            // Coordinate readout + favorite button
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(appState.isSimulating ? "SIMULATED GPS" : "SELECTED TARGET")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(appState.isSimulating ? Color(red: 0.95, green: 0.76, blue: 0.18) : .white.opacity(0.55))
                    let coord = appState.simulatedCoordinate ?? appState.selectedCoordinate
                    Text(String(format: "%.6f, %.6f", coord.latitude, coord.longitude))
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                }

                Spacer()

                Button {
                    favoriteNameInput = ""
                    showFavoritePrompt = true
                } label: {
                    Image(systemName: "star")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(red: 0.95, green: 0.76, blue: 0.18))
                        .padding(8)
                        .background(Color.white.opacity(0.1), in: Circle())
                }

                if let real = appState.realCoordinate {
                    Button {
                        appState.centerMap(on: real, spanDelta: 0.012)
                    } label: {
                        Image(systemName: "location.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(8)
                            .background(Color.white.opacity(0.1), in: Circle())
                    }
                }
            }

            // Speed controls for route / joystick modes
            if appState.mode != .teleport {
                VStack(spacing: 6) {
                    HStack {
                        ForEach(SpeedPreset.allCases) { preset in
                            Button {
                                appState.speedMetersPerSecond = preset.metersPerSecond
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: preset.systemImage)
                                        .font(.system(size: 11))
                                    Text(preset.rawValue)
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .foregroundStyle(.white)
                                .background(
                                    abs(appState.speedMetersPerSecond - preset.metersPerSecond) < 0.3
                                        ? Color(red: 0.92, green: 0.72, blue: 0.16).opacity(0.35)
                                        : Color.white.opacity(0.08),
                                    in: Capsule()
                                )
                            }
                        }
                        Spacer()
                        Text(String(format: "%.1f km/h", appState.speedMetersPerSecond * 3.6))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(red: 0.95, green: 0.76, blue: 0.18))
                    }

                    Slider(value: $appState.speedMetersPerSecond, in: 0.5...35.0, step: 0.1)
                        .tint(Color(red: 0.85, green: 0.18, blue: 0.17))
                }
            }

            // Route progress / waypoint controls
            if appState.mode == .singleSpot || appState.mode == .multiSpot {
                HStack(spacing: 8) {
                    Text("\(appState.routeWaypoints.count) pts · \(formatDistance(RouteSimulator.computeTotalDistance(appState.routeWaypoints.map(\.coordinate))))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))

                    Spacer()

                    Picker("Loop", selection: $appState.loopMode) {
                        ForEach(RouteLoopMode.allCases) { lm in
                            Text(lm.rawValue).tag(lm)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Color(red: 0.95, green: 0.76, blue: 0.18))

                    if !appState.routeWaypoints.isEmpty {
                        Button("Clear") {
                            appState.clearRoute()
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.red)
                    }
                }
            }

            // Primary Action Row
            HStack(spacing: 10) {
                if appState.mode == .teleport {
                    Button {
                        Task { await appState.teleport(to: appState.selectedCoordinate) }
                    } label: {
                        Label("Start Teleport", systemImage: "paperplane.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.85, green: 0.18, blue: 0.17),
                                        Color(red: 0.65, green: 0.10, blue: 0.12)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                    }
                } else if appState.mode == .singleSpot || appState.mode == .multiSpot {
                    if routeSimulator.isPlaying {
                        Button {
                            routeSimulator.togglePause()
                        } label: {
                            Label(routeSimulator.isPaused ? "Resume" : "Pause",
                                  systemImage: routeSimulator.isPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.orange, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        Button {
                            routeSimulator.stop()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(Color.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    } else {
                        Button {
                            Task { await appState.startRouteSimulation() }
                        } label: {
                            Label("Start Route", systemImage: "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 0.85, green: 0.18, blue: 0.17),
                                            Color(red: 0.65, green: 0.10, blue: 0.12)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                        }
                    }
                } else {
                    // Joystick mode quick teleport anchor
                    Button {
                        Task { await appState.teleport(to: appState.selectedCoordinate) }
                    } label: {
                        Label("Set Anchor Here", systemImage: "scope")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(red: 0.85, green: 0.18, blue: 0.17), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                if appState.isSimulating {
                    Button {
                        Task { await appState.resetToRealLocation() }
                    } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
        .alert("Save Favorite Location", isPresented: $showFavoritePrompt) {
            TextField("Location name", text: $favoriteNameInput)
            Button("Save") {
                let coord = appState.simulatedCoordinate ?? appState.selectedCoordinate
                let title = favoriteNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                appState.toggleFavorite(
                    name: title.isEmpty ? String(format: "%.4f, %.4f", coord.latitude, coord.longitude) : title,
                    coordinate: coord
                )
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func formatDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.2f km", meters / 1000.0)
        }
        return String(format: "%.0f m", meters)
    }
}
