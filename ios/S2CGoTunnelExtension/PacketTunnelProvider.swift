import NetworkExtension
import os.log

/// Local loopback Packet Tunnel Provider (10.7.0.1 / 10.7.0.0/24)
/// Creates a local utun interface without routing normal internet traffic,
/// enabling S2C Go to reach the iPhone's own lockdownd & CoreDevice developer
/// services at 10.7.0.1:62078 completely on-device (no PC/Mac required).
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let logger = Logger(subsystem: "com.s2cgo.app.tunnel", category: "LocalTunnel")
    private var isRunning = false

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        let tunnelAddress = (options?["tunnelAddress"] as? String) ?? "10.7.0.1"
        let subnetMask = (options?["subnetMask"] as? String) ?? "255.255.255.0"

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: tunnelAddress)
        let ipv4 = NEIPv4Settings(addresses: [tunnelAddress], subnetMasks: [subnetMask])
        ipv4.includedRoutes = [
            NEIPv4Route(destinationAddress: "10.7.0.0", subnetMask: subnetMask)
        ]
        // Keep all normal internet traffic off the loopback tunnel
        ipv4.excludedRoutes = [NEIPv4Route.default()]
        settings.ipv4Settings = ipv4
        settings.mtu = 1500

        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self else {
                completionHandler(error)
                return
            }
            if let error {
                self.logger.error("Failed to configure S2C Go local tunnel: \(error.localizedDescription)")
                completionHandler(error)
                return
            }
            self.isRunning = true
            self.logger.info("S2C Go local loopback tunnel active on \(tunnelAddress)")
            self.drainPacketFlow()
            completionHandler(nil)
        }
    }

    override func stopTunnel(
        with reason: NEProviderStopReason,
        completionHandler: @escaping () -> Void
    ) {
        isRunning = false
        logger.info("S2C Go local tunnel stopped (reason: \(reason.rawValue))")
        completionHandler()
    }

    private func drainPacketFlow() {
        packetFlow.readPackets { [weak self] _, _ in
            guard let self, self.isRunning else { return }
            self.drainPacketFlow()
        }
    }
}
