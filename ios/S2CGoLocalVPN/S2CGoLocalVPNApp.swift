import NetworkExtension
import SwiftUI

@main
struct S2CGoLocalVPNApp: App {
    var body: some Scene {
        WindowGroup {
            LocalVPNHomeView()
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
final class LocalVPNViewModel: ObservableObject {
    @Published var status: NEVPNStatus = .disconnected
    @Published var ifaceIP: String = "10.7.1.1"
    @Published var peerIP: String = "10.7.0.1"
    @Published var autoConnect: Bool = false {
        didSet { UserDefaults.standard.set(autoConnect, forKey: "s2cgo.localvpn.autoconnect") }
    }
    @Published var errorMessage: String?

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?

    private var tunnelBundleId: String {
        let base = Bundle.main.bundleIdentifier ?? "com.s2cgo.localvpn"
        return "\(base).tunnel"
    }

    init() {
        autoConnect = UserDefaults.standard.bool(forKey: "s2cgo.localvpn.autoconnect")
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncStatus()
            }
        }
        Task {
            await loadManager()
            if autoConnect && status == .disconnected {
                await toggleVPN()
            }
        }
    }

    deinit {
        if let obs = statusObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func loadManager() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            if let existing = managers.first(where: {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == tunnelBundleId
            }) {
                self.manager = existing
                syncStatus()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleVPN() async {
        errorMessage = nil
        if status == .connected || status == .connecting {
            manager?.connection.stopVPNTunnel()
            syncStatus()
            return
        }

        do {
            let mgr = manager ?? NETunnelProviderManager()
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = tunnelBundleId
            proto.serverAddress = peerIP
            proto.providerConfiguration = [
                "TunnelIfaceIP": ifaceIP,
                "TunnelPeerIP": peerIP
            ]
            mgr.protocolConfiguration = proto
            mgr.localizedDescription = "S2C Go LocalDevVPN"
            mgr.isEnabled = true

            try await mgr.saveToPreferences()
            try await mgr.loadFromPreferences()
            try mgr.connection.startVPNTunnel(options: [
                "TunnelIfaceIP": ifaceIP as NSString,
                "TunnelPeerIP": peerIP as NSString
            ])
            self.manager = mgr
            syncStatus()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func syncStatus() {
        status = manager?.connection.status ?? .disconnected
    }

    var isActive: Bool {
        status == .connected || status == .connecting
    }

    var statusLabel: String {
        switch status {
        case .connected: return "Connected"
        case .connecting: return "Connecting..."
        case .disconnecting: return "Disconnecting..."
        case .reasserting: return "Reconnecting..."
        case .invalid: return "Invalid Config"
        case .disconnected: return "Disconnected"
        @unknown default: return "Unknown"
        }
    }
}

struct LocalVPNHomeView: View {
    @StateObject private var vm = LocalVPNViewModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    // Header Brand
                    VStack(spacing: 10) {
                        Image("S2CLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 72, height: 72)

                        Text("S2C Go LocalVPN")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        Text("On-device P2P loopback tunnel for S2C Go, SideStore & StikDebug")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    .padding(.top, 16)

                    // Giant Connect Button
                    Button {
                        Task { await vm.toggleVPN() }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: vm.status == .connected
                                            ? [Color.green.opacity(0.35), Color.green.opacity(0.08)]
                                            : [Color(red: 0.85, green: 0.18, blue: 0.17).opacity(0.35), Color.black.opacity(0.2)],
                                        center: .center,
                                        startRadius: 20,
                                        endRadius: 88
                                    )
                                )
                                .frame(width: 172, height: 172)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            vm.status == .connected ? Color.green : Color(red: 0.85, green: 0.18, blue: 0.17),
                                            lineWidth: 3
                                        )
                                )

                            VStack(spacing: 8) {
                                Image(systemName: vm.isActive ? "power" : "shield.lefthalf.filled")
                                    .font(.system(size: 40, weight: .bold))
                                    .foregroundStyle(vm.status == .connected ? .green : .white)
                                Text(vm.statusLabel)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                    }

                    if let err = vm.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(12)
                            .frame(maxWidth: .infinity)
                            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }

                    // Network Config Card
                    VStack(spacing: 12) {
                        HStack {
                            Text("Device Interface IP")
                                .foregroundStyle(.secondary)
                            Spacer()
                            TextField("10.7.1.1", text: $vm.ifaceIP)
                                .multilineTextAlignment(.trailing)
                                .font(.system(.body, design: .monospaced))
                                .disabled(vm.isActive)
                        }
                        Divider()
                        HStack {
                            Text("Peer Loopback IP")
                                .foregroundStyle(.secondary)
                            Spacer()
                            TextField("10.7.0.1", text: $vm.peerIP)
                                .multilineTextAlignment(.trailing)
                                .font(.system(.body, design: .monospaced))
                                .disabled(vm.isActive)
                        }
                        Divider()
                        Toggle("Auto-Connect on Launch", isOn: $vm.autoConnect)
                    }
                    .padding(16)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))

                    Text("All traffic stays strictly on-device. Normal Wi-Fi and cellular internet traffic bypasses this tunnel.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .background(Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea())
            .navigationBarHidden(true)
        }
    }
}
