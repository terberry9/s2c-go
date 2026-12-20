import Darwin
import Foundation
import Network
import NetworkExtension

/// Detects active local loopback VPNs (LocalDevVPN / StosVPN / S2C Go Built-In Tunnel)
/// and optionally controls the built-in `S2CGoTunnelExtension` when compiled with `BUILTIN_TUNNEL`.
@MainActor
final class TunnelManager: ObservableObject {
    @Published var isLocalTunnelReachable: Bool = false
    @Published var builtInTunnelSupported: Bool = false
    @Published var builtInTunnelActive: Bool = false
    @Published var tunnelStatusMessage: String = "Checking local tunnel..."

    private var tunnelProviderManager: NETunnelProviderManager?

    init() {
        #if BUILTIN_TUNNEL
        builtInTunnelSupported = true
        Task { await loadBuiltInTunnelManager() }
        #else
        builtInTunnelSupported = false
        #endif
    }

    /// Probes whether TCP port 62078 (lockdownd) is reachable on `targetIP` (default 10.7.0.1).
    func probeTarget(ip: String, port: UInt16 = 62078) async -> Bool {
        let reachable = await withCheckedContinuation { continuation in
            let host = NWEndpoint.Host(ip)
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                continuation.resume(returning: false)
                return
            }
            let conn = NWConnection(host: host, port: nwPort, using: .tcp)
            let queue = DispatchQueue(label: "com.s2cgo.tunnel.probe")
            var resolved = false

            let finish: (Bool) -> Void = { result in
                guard !resolved else { return }
                resolved = true
                conn.cancel()
                continuation.resume(returning: result)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(true)
                case .failed, .cancelled:
                    finish(false)
                default:
                    break
                }
            }

            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 2.5) {
                finish(false)
            }
        }

        isLocalTunnelReachable = reachable
        if reachable {
            tunnelStatusMessage = "Local loopback tunnel reachable (\(ip):\(port))"
        } else {
            tunnelStatusMessage = "Tunnel not detected at \(ip):\(port). Enable LocalDevVPN / StosVPN or built-in tunnel."
        }
        return reachable
    }

    #if BUILTIN_TUNNEL
    func loadBuiltInTunnelManager() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            let mainBundleId = Bundle.main.bundleIdentifier ?? "com.s2cgo.app"
            let expectedTunnelId = "\(mainBundleId).tunnel"
            if let existing = managers.first(where: {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == expectedTunnelId
            }) {
                self.tunnelProviderManager = existing
                self.builtInTunnelActive = existing.connection.status == .connected
            }
        } catch {
            tunnelStatusMessage = "Built-in tunnel preferences unavailable: \(error.localizedDescription)"
        }
    }

    func toggleBuiltInTunnel() async {
        if builtInTunnelActive {
            tunnelProviderManager?.connection.stopVPNTunnel()
            builtInTunnelActive = false
            tunnelStatusMessage = "Built-in local tunnel stopped."
            return
        }

        do {
            let manager = tunnelProviderManager ?? NETunnelProviderManager()
            let proto = NETunnelProviderProtocol()
            let mainBundleId = Bundle.main.bundleIdentifier ?? "com.s2cgo.app"
            proto.providerBundleIdentifier = "\(mainBundleId).tunnel"
            proto.serverAddress = "10.7.0.1"
            proto.providerConfiguration = [
                "TunnelIfaceIP": "10.7.1.1",
                "TunnelPeerIP": "10.7.0.1"
            ]
            manager.protocolConfiguration = proto
            manager.localizedDescription = "S2C Go Local Loopback"
            manager.isEnabled = true

            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
            try manager.connection.startVPNTunnel()

            self.tunnelProviderManager = manager
            self.builtInTunnelActive = true
            self.tunnelStatusMessage = "Built-in S2C Go local tunnel started (10.7.0.1)."
        } catch {
            self.builtInTunnelActive = false
            self.tunnelStatusMessage = "Failed to start built-in tunnel: \(error.localizedDescription)"
        }
    }
    #endif
}
