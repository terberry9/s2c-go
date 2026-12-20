import SwiftUI

struct BrandHeader: View {
    @EnvironmentObject var appState: AppState
    @Binding var mapTypeIndex: Int

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image("S2CLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text("S2C Go")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 7, height: 7)
                        Text(statusShortText)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color(red: 0.85, green: 0.18, blue: 0.17).opacity(0.55), lineWidth: 1)
            )
            .onTapGesture {
                appState.showSetupSheet = true
            }

            Spacer()

            // Map Style Toggle
            Button {
                mapTypeIndex = (mapTypeIndex + 1) % 3
            } label: {
                Image(systemName: mapTypeIndex == 0 ? "map.fill" : (mapTypeIndex == 1 ? "globe.asia.australia.fill" : "square.stack.3d.up.fill"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }

            // Saved Locations & GPX
            Button {
                appState.showSavedSheet = true
            } label: {
                Image(systemName: "star.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(red: 0.95, green: 0.76, blue: 0.18))
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }

            // Setup & Tunnel Settings
            Button {
                appState.showSetupSheet = true
            } label: {
                Image(systemName: appState.connectionStatus.isConnected ? "antenna.radiowaves.left.and.right" : "gearshape.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(appState.connectionStatus.isConnected ? .green : .white)
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
    }

    private var statusColor: Color {
        switch appState.connectionStatus {
        case .connected: return .green
        case .connecting: return .yellow
        case .disconnected: return .gray
        case .error: return .red
        }
    }

    private var statusShortText: String {
        switch appState.connectionStatus {
        case .connected:
            return appState.isSimulating ? "Spoofing Active" : "Connected"
        case .connecting:
            return "Connecting..."
        case .disconnected:
            return appState.hasPairingFile ? "Tap to Connect" : "Setup Required"
        case .error:
            return "Connection Error"
        }
    }
}
