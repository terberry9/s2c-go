import SwiftUI
import UniformTypeIdentifiers

struct SetupSheetView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var tunnelManager: TunnelManager
    @Environment(\.dismiss) private var dismiss
    @State private var showPairingImporter = false
    @State private var remotePairingURL = ""
    @State private var isDownloadingPairing = false

    var body: some View {
        NavigationStack {
            List {
                // Brand Banner
                Section {
                    HStack(spacing: 14) {
                        Image("S2CLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            #if ZERO_PC_DIRECT
                            Text("S2C Go Zero-PC Standalone")
                                .font(.headline)
                            Text("100% standalone on-device GPS simulation via CLSimulationManager. Zero PC, zero cable, zero pairing file, zero VPN.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            #else
                            Text("S2C Go Standalone Engine")
                                .font(.headline)
                            Text("On-device iOS 17/18/26+ CoreDevice DVT & Lockdown GPS simulation without PC/Mac.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            #endif
                        }
                    }
                    .padding(.vertical, 4)
                }

                #if ZERO_PC_DIRECT
                Section("Zero-PC Direct Engine Status") {
                    HStack {
                        Image(systemName: appState.connectionStatus.isConnected ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(appState.connectionStatus.isConnected ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(appState.connectionStatus.label)
                                .font(.subheadline.bold())
                            Text("Install via TrollStore (.tipa) or Jailbroken iOS so locationd accepts com.apple.locationd.simulation directly on-device.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        Task { await appState.resetToRealLocation() }
                    } label: {
                        Label("Restore Real iPhone GPS", systemImage: "arrow.counterclockwise")
                    }
                }
                #else
                // Step 1: Pairing File
                Section("1. Pairing File (.mobiledevicepairing)") {
                    HStack {
                        Image(systemName: appState.hasPairingFile ? "checkmark.seal.fill" : "doc.badge.plus")
                            .foregroundStyle(appState.hasPairingFile ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(appState.hasPairingFile ? (appState.pairingFileName ?? "Imported") : "No Pairing File")
                                .font(.subheadline.bold())
                            Text(appState.hasPairingFile ? "Stored securely in app container" : "Generate once using S2C Go Desktop Companion or idevice_pair")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    Button {
                        showPairingImporter = true
                    } label: {
                        Label(appState.hasPairingFile ? "Replace Pairing File" : "Import Pairing File (.mobiledevicepairing / .plist)", systemImage: "square.and.arrow.down")
                    }

                    HStack(spacing: 8) {
                        TextField("http://PC-IP:3478/pairings/...", text: $remotePairingURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .font(.system(size: 12, design: .monospaced))
                        Button(isDownloadingPairing ? "..." : "Fetch") {
                            Task {
                                isDownloadingPairing = true
                                await appState.importPairingFromRemoteURL(remotePairingURL)
                                isDownloadingPairing = false
                            }
                        }
                        .disabled(remotePairingURL.trimmingCharacters(in: .whitespaces).isEmpty || isDownloadingPairing)
                    }

                    if appState.hasPairingFile {
                        Button(role: .destructive) {
                            appState.removePairingFile()
                        } label: {
                            Label("Remove Pairing File", systemImage: "trash")
                        }
                    }
                }

                // Step 2: Local Loopback VPN
                Section("2. Local Loopback VPN (10.7.0.1)") {
                    HStack {
                        Text("Target Device IP")
                        Spacer()
                        TextField("10.7.0.1", text: $appState.targetIP)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numbersAndPunctuation)
                            .font(.system(.body, design: .monospaced))
                    }

                    #if BUILTIN_TUNNEL
                    Button {
                        Task { await tunnelManager.toggleBuiltInTunnel() }
                    } label: {
                        Label(
                            tunnelManager.builtInTunnelActive ? "Stop Built-In Loopback VPN" : "Start Built-In Loopback VPN",
                            systemImage: tunnelManager.builtInTunnelActive ? "shield.slash.fill" : "shield.lefthalf.filled"
                        )
                    }
                    #else
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Free Apple ID Build")
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                        Text("Install free LocalDevVPN or StosVPN from the App Store and switch it ON before connecting. No PC/Mac needed afterward.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    #endif

                    Button {
                        Task { _ = await tunnelManager.probeTarget(ip: appState.targetIP) }
                    } label: {
                        Label("Test Loopback Reachability", systemImage: "network")
                    }

                    Text(tunnelManager.tunnelStatusMessage)
                        .font(.caption)
                        .foregroundStyle(tunnelManager.isLocalTunnelReachable ? .green : .secondary)
                }

                // Step 3: Connection Control
                Section("3. Developer Service Connection") {
                    HStack {
                        Text("Status")
                        Spacer()
                        Text(appState.connectionStatus.label)
                            .font(.caption.bold())
                            .foregroundStyle(appState.connectionStatus.isConnected ? .green : .secondary)
                            .multilineTextAlignment(.trailing)
                    }

                    if appState.connectionStatus.isConnected {
                        Button(role: .destructive) {
                            Task { await appState.disconnect() }
                        } label: {
                            Label("Disconnect Engine", systemImage: "bolt.slash.fill")
                        }
                    } else {
                        Button {
                            Task { await appState.connect() }
                        } label: {
                            Label("Connect to iOS Location Service", systemImage: "bolt.fill")
                                .font(.headline)
                        }
                    }
                }
                #endif

                // Simulation Settings
                Section("Simulation Preferences") {
                    Toggle("Realistic Speed & GPS Drift", isOn: $appState.realisticJitter)
                    Toggle("Cooldown Timer Helper", isOn: $appState.cooldownEnabled)
                }

                // Live Diagnostic Log
                Section("Diagnostic Log") {
                    if appState.logs.isEmpty {
                        Text("No log entries yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(appState.logs.prefix(20)) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(entry.level.rawValue)
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(colorForLevel(entry.level))
                                    Text(entry.timestamp, style: .time)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Text(entry.message)
                                    .font(.system(size: 11, design: .monospaced))
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("S2C Go Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showPairingImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    appState.importPairingFile(from: first)
                }
            }
        }
    }

    private func colorForLevel(_ level: DiagnosticLogEntry.Level) -> Color {
        switch level {
        case .info: return .blue
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }
}
