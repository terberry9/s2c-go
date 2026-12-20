import Darwin
import NetworkExtension
import os.log

/// Local P2P Loopback Packet Tunnel Provider (compatible with LocalDevVPN / StosVPN protocol).
/// Configures a virtual interface at 10.7.1.1/32 routing 10.7.0.1/32 into the tunnel while
/// keeping all normal internet traffic untouched (`excludedRoutes = [.default()]`).
/// Swaps IPv4 source and destination addresses in-place (preserving 1's-complement checksums)
/// so the iPhone's own lockdownd & CoreDevice services accept connections on 10.7.0.1:62078.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let logger = Logger(subsystem: "com.s2cgo.app.tunnel", category: "LocalTunnel")
    private var isRunning = false

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        let providerConfig = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration
        let ifaceIP = (options?["TunnelIfaceIP"] as? String)
            ?? (providerConfig?["TunnelIfaceIP"] as? String)
            ?? "10.7.1.1"
        let peerIP = (options?["TunnelPeerIP"] as? String)
            ?? (providerConfig?["TunnelPeerIP"] as? String)
            ?? "10.7.0.1"

        let cleanIfaceIP = ifaceIP.components(separatedBy: "/").first ?? "10.7.1.1"
        let cleanPeerIP = peerIP.components(separatedBy: "/").first ?? "10.7.0.1"

        let ipv4 = NEIPv4Settings(addresses: [cleanIfaceIP], subnetMasks: ["255.255.255.255"])
        ipv4.includedRoutes = [
            NEIPv4Route(destinationAddress: cleanPeerIP, subnetMask: "255.255.255.255")
        ]
        ipv4.excludedRoutes = [NEIPv4Route.default()]

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: cleanPeerIP)
        settings.ipv4Settings = ipv4
        settings.mtu = 1500

        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self else {
                completionHandler(error)
                return
            }
            if let error {
                self.logger.error("Failed to configure S2C Go P2P loopback tunnel: \(error.localizedDescription)")
                completionHandler(error)
                return
            }
            self.isRunning = true
            self.logger.info("S2C Go loopback tunnel active: iface=\(cleanIfaceIP) <-> peer=\(cleanPeerIP)")
            self.loopbackPackets()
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

    /// Reads outbound IPv4 packets destined for 10.7.0.1, swaps src/dst IPv4 addresses,
    /// and injects them back into the tunnel so iOS delivers them to its own lockdownd/remoted.
    private func loopbackPackets() {
        packetFlow.readPackets { [weak self] packets, protocols in
            guard let self, self.isRunning else { return }

            var modified = packets
            for i in modified.indices where protocols[i].int32Value == AF_INET && modified[i].count >= 20 {
                modified[i].withUnsafeMutableBytes { rawBuffer in
                    guard let ptr = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt32.self) else { return }
                    let src = ptr[3]
                    let dst = ptr[4]
                    ptr[3] = dst
                    ptr[4] = src
                }
            }

            self.packetFlow.writePackets(modified, withProtocols: protocols)
            self.loopbackPackets()
        }
    }
}
