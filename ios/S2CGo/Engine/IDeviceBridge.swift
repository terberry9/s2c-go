#if !ZERO_PC_DIRECT
import Darwin
import Foundation
import IDevice

enum IDeviceBridgeError: LocalizedError {
    case invalidIPAddress(String)
    case missingPairingFile
    case ffiError(stage: String, code: Int32, message: String)
    case notConnected

    var errorDescription: String? {
        switch self {
        case .invalidIPAddress(let ip):
            return "Invalid target IP address: \(ip)"
        case .missingPairingFile:
            return "No pairing file imported. Import a .mobiledevicepairing file in Setup."
        case .ffiError(let stage, let code, let message):
            return "\(stage) failed [\(code)]: \(message)"
        case .notConnected:
            return "Not connected to iOS Developer Location service."
        }
    }
}

/// Thread-safe bridge to jkcoxson/idevice (IDevice.xcframework) for real on-device
/// iOS GPS location simulation over the local loopback tunnel (10.7.0.1:62078).
///
/// Supports:
/// - iOS 17 / 18 / 26+: CoreDeviceProxy -> Software TCP Adapter -> RSD Handshake -> RemoteServer -> DVT LocationSimulation
/// - iOS <= 16 fallback: Lockdown LocationSimulationService
/// - Persistent connection + periodic refresh so iOS never reverts to real GPS while active.
final class IDeviceBridge: @unchecked Sendable {
    private static var loggerInitialized = false
    private let queue = DispatchQueue(label: "com.s2cgo.idevice.bridge", qos: .userInitiated)

    // iOS 17+ CoreDevice/DVT handles (must be freed in reverse order!)
    private var adapterHandle: OpaquePointer?
    private var rsdHandshakeHandle: OpaquePointer?
    private var remoteServerHandle: OpaquePointer?
    private var dvtLocationHandle: OpaquePointer?

    // iOS <= 16 Lockdown fallback handle
    private var lockdownLocationHandle: OpaquePointer?

    private(set) var activeBackend: ConnectionBackend = .disconnected
    private var keepaliveTimer: DispatchSourceTimer?
    private var lastLatitude: Double?
    private var lastLongitude: Double?

    init() {
        Self.initializeLoggerOnce()
    }

    deinit {
        disconnectSync()
    }

    private static func initializeLoggerOnce() {
        guard !loggerInitialized else { return }
        loggerInitialized = true
        idevice_init_logger(Info, Disabled, nil)
        idevice_set_global_timeout(12)
    }

    /// Connect to the iPhone's local developer services over `deviceIP:62078` using the imported pairing record.
    func connect(deviceIP: String, pairingFileData: Data) async throws -> ConnectionBackend {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: IDeviceBridgeError.notConnected)
                    return
                }
                do {
                    let backend = try self.connectSync(deviceIP: deviceIP, pairingFileData: pairingFileData)
                    continuation.resume(returning: backend)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Simulate a GPS coordinate (latitude, longitude).
    func setLocation(latitude: Double, longitude: Double) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: IDeviceBridgeError.notConnected)
                    return
                }
                do {
                    try self.setLocationSync(latitude: latitude, longitude: longitude)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Restore the device's real GPS location.
    func clearLocation() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: IDeviceBridgeError.notConnected)
                    return
                }
                do {
                    try self.clearLocationSync()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Gracefully close all active FFI handles.
    func disconnect() async {
        await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                self?.disconnectSync()
                continuation.resume()
            }
        }
    }

    // MARK: - Private Synchronous FFI Implementation (runs on serial `queue`)

    private func connectSync(deviceIP: String, pairingFileData: Data) throws -> ConnectionBackend {
        disconnectSync()

        guard !pairingFileData.isEmpty else {
            throw IDeviceBridgeError.missingPairingFile
        }

        // Attempt iOS 17+ CoreDevice / RSD / DVT pipeline first
        let providerForCoreDevice = try makeTCPProvider(deviceIP: deviceIP, pairingFileData: pairingFileData)

        var coreDevicePtr: OpaquePointer?
        let coreDeviceErr = core_device_proxy_connect(providerForCoreDevice, &coreDevicePtr)
        idevice_provider_free(providerForCoreDevice)

        if coreDeviceErr == nil, let coreDevice = coreDevicePtr {
            var rsdPort: UInt16 = 0
            if let err = core_device_proxy_get_server_rsd_port(coreDevice, &rsdPort) {
                core_device_proxy_free(coreDevice)
                throw consumeError(err, stage: "Get RSD Port")
            }

            // core_device_proxy_create_tcp_adapter consumes `coreDevice`!
            var adapterPtr: OpaquePointer?
            if let err = core_device_proxy_create_tcp_adapter(coreDevice, &adapterPtr) {
                throw consumeError(err, stage: "Create Software TCP Tunnel")
            }
            guard let adapter = adapterPtr else {
                throw IDeviceBridgeError.ffiError(stage: "Create Software TCP Tunnel", code: -1, message: "Null adapter handle")
            }

            var streamPtr: OpaquePointer?
            if let err = adapter_connect(adapter, rsdPort, &streamPtr) {
                adapter_close(adapter)
                adapter_free(adapter)
                throw consumeError(err, stage: "Connect RSD Port \(rsdPort)")
            }
            guard let stream = streamPtr else {
                adapter_close(adapter)
                adapter_free(adapter)
                throw IDeviceBridgeError.ffiError(stage: "Connect RSD Port", code: -1, message: "Null stream handle")
            }

            // rsd_handshake_new consumes `stream`
            var handshakePtr: OpaquePointer?
            if let err = rsd_handshake_new(stream, &handshakePtr) {
                adapter_close(adapter)
                adapter_free(adapter)
                throw consumeError(err, stage: "RSD Handshake")
            }
            guard let handshake = handshakePtr else {
                adapter_close(adapter)
                adapter_free(adapter)
                throw IDeviceBridgeError.ffiError(stage: "RSD Handshake", code: -1, message: "Null handshake handle")
            }

            var remoteServerPtr: OpaquePointer?
            if let err = remote_server_connect_rsd(adapter, handshake, &remoteServerPtr) {
                rsd_handshake_free(handshake)
                adapter_close(adapter)
                adapter_free(adapter)
                throw consumeError(err, stage: "Connect DVT RemoteServer")
            }
            guard let remoteServer = remoteServerPtr else {
                rsd_handshake_free(handshake)
                adapter_close(adapter)
                adapter_free(adapter)
                throw IDeviceBridgeError.ffiError(stage: "Connect DVT RemoteServer", code: -1, message: "Null remote server handle")
            }

            var locationSimPtr: OpaquePointer?
            if let err = location_simulation_new(remoteServer, &locationSimPtr) {
                remote_server_free(remoteServer)
                rsd_handshake_free(handshake)
                adapter_close(adapter)
                adapter_free(adapter)
                throw consumeError(err, stage: "Open DVT LocationSimulation Channel")
            }
            guard let locationSim = locationSimPtr else {
                remote_server_free(remoteServer)
                rsd_handshake_free(handshake)
                adapter_close(adapter)
                adapter_free(adapter)
                throw IDeviceBridgeError.ffiError(stage: "Open DVT LocationSimulation Channel", code: -1, message: "Null location simulation handle")
            }

            self.adapterHandle = adapter
            self.rsdHandshakeHandle = handshake
            self.remoteServerHandle = remoteServer
            self.dvtLocationHandle = locationSim
            self.activeBackend = .coreDeviceDVT
            startKeepaliveTimer()
            return .coreDeviceDVT
        }

        // Capture CoreDevice error in case legacy Lockdown also fails
        let coreDeviceErrorText: String = {
            if let err = coreDeviceErr {
                let parsed = consumeError(err, stage: "CoreDeviceProxy")
                return parsed.localizedDescription
            }
            return "CoreDeviceProxy unavailable"
        }()

        // Fallback to iOS <= 16 Lockdown SimulateLocation service
        let providerForLockdown = try makeTCPProvider(deviceIP: deviceIP, pairingFileData: pairingFileData)
        var lockdownSimPtr: OpaquePointer?
        let lockdownErr = lockdown_location_simulation_connect(providerForLockdown, &lockdownSimPtr)
        idevice_provider_free(providerForLockdown)

        if let err = lockdownErr {
            let lockdownParsed = consumeError(err, stage: "Lockdown SimulateLocation")
            throw IDeviceBridgeError.ffiError(
                stage: "Connect",
                code: -2,
                message: "\(coreDeviceErrorText) | Legacy fallback: \(lockdownParsed.localizedDescription)"
            )
        }

        guard let lockdownSim = lockdownSimPtr else {
            throw IDeviceBridgeError.ffiError(stage: "Lockdown SimulateLocation", code: -1, message: "Null lockdown simulation handle")
        }

        self.lockdownLocationHandle = lockdownSim
        self.activeBackend = .lockdownLegacy
        return .lockdownLegacy
    }

    private func setLocationSync(latitude: Double, longitude: Double) throws {
        switch activeBackend {
        case .coreDeviceDVT:
            guard let handle = dvtLocationHandle else {
                throw IDeviceBridgeError.notConnected
            }
            if let err = location_simulation_set(handle, latitude, longitude) {
                throw consumeError(err, stage: "Set DVT Location")
            }
            lastLatitude = latitude
            lastLongitude = longitude

        case .lockdownLegacy:
            guard let handle = lockdownLocationHandle else {
                throw IDeviceBridgeError.notConnected
            }
            let latStr = String(format: "%.7f", latitude)
            let lonStr = String(format: "%.7f", longitude)
            let err: UnsafeMutablePointer<IdeviceFfiError>? = latStr.withCString { cLat in
                lonStr.withCString { cLon in
                    lockdown_location_simulation_set(handle, cLat, cLon)
                }
            }
            if let err {
                throw consumeError(err, stage: "Set Lockdown Location")
            }
            lastLatitude = latitude
            lastLongitude = longitude

        case .disconnected, .directZeroPC:
            throw IDeviceBridgeError.notConnected
        }
    }

    private func clearLocationSync() throws {
        lastLatitude = nil
        lastLongitude = nil

        switch activeBackend {
        case .coreDeviceDVT:
            guard let handle = dvtLocationHandle else {
                throw IDeviceBridgeError.notConnected
            }
            if let err = location_simulation_clear(handle) {
                throw consumeError(err, stage: "Clear DVT Location")
            }

        case .lockdownLegacy:
            guard let handle = lockdownLocationHandle else {
                throw IDeviceBridgeError.notConnected
            }
            if let err = lockdown_location_simulation_clear(handle) {
                throw consumeError(err, stage: "Clear Lockdown Location")
            }

        case .disconnected, .directZeroPC:
            throw IDeviceBridgeError.notConnected
        }
    }

    private func disconnectSync() {
        stopKeepaliveTimer()
        lastLatitude = nil
        lastLongitude = nil

        if let handle = dvtLocationHandle {
            location_simulation_free(handle)
            dvtLocationHandle = nil
        }
        if let handle = remoteServerHandle {
            remote_server_free(handle)
            remoteServerHandle = nil
        }
        if let handle = rsdHandshakeHandle {
            rsd_handshake_free(handle)
            rsdHandshakeHandle = nil
        }
        if let handle = adapterHandle {
            if let err = adapter_close(handle) {
                idevice_error_free(err)
            }
            adapter_free(handle)
            adapterHandle = nil
        }
        if let handle = lockdownLocationHandle {
            lockdown_location_simulation_free(handle)
            lockdownLocationHandle = nil
        }
        activeBackend = .disconnected
    }

    private func startKeepaliveTimer() {
        stopKeepaliveTimer()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 8.0, repeating: 8.0)
        timer.setEventHandler { [weak self] in
            guard let self,
                  self.activeBackend == .coreDeviceDVT,
                  let handle = self.dvtLocationHandle,
                  let lat = self.lastLatitude,
                  let lon = self.lastLongitude else { return }
            if let err = location_simulation_set(handle, lat, lon) {
                idevice_error_free(err)
            }
        }
        timer.resume()
        keepaliveTimer = timer
    }

    private func stopKeepaliveTimer() {
        keepaliveTimer?.cancel()
        keepaliveTimer = nil
    }

    private func makeTCPProvider(deviceIP: String, pairingFileData: Data) throws -> OpaquePointer {
        var pairingPtr: OpaquePointer?
        let readErr: UnsafeMutablePointer<IdeviceFfiError>? = pairingFileData.withUnsafeBytes { (rawBuffer) -> UnsafeMutablePointer<IdeviceFfiError>? in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return nil
            }
            return idevice_pairing_file_from_bytes(base, UInt(pairingFileData.count), &pairingPtr)
        }
        if let readErr {
            throw consumeError(readErr, stage: "Parse Pairing File")
        }
        guard let pairing = pairingPtr else {
            throw IDeviceBridgeError.missingPairingFile
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(LOCKDOWN_PORT).bigEndian

        let ptonResult = deviceIP.withCString { cIP in
            inet_pton(AF_INET, cIP, &addr.sin_addr)
        }
        guard ptonResult == 1 else {
            idevice_pairing_file_free(pairing)
            throw IDeviceBridgeError.invalidIPAddress(deviceIP)
        }

        var providerPtr: OpaquePointer?
        // idevice_tcp_provider_new consumes `pairing`!
        let providerErr: UnsafeMutablePointer<IdeviceFfiError>? = withUnsafePointer(to: &addr) { addrPtr in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                "S2CGo".withCString { labelPtr in
                    idevice_tcp_provider_new(sockPtr, pairing, labelPtr, &providerPtr)
                }
            }
        }
        if let providerErr {
            throw consumeError(providerErr, stage: "Create TCP Provider")
        }
        guard let provider = providerPtr else {
            throw IDeviceBridgeError.ffiError(stage: "Create TCP Provider", code: -1, message: "Null provider handle")
        }
        return provider
    }

    private func consumeError(_ err: UnsafeMutablePointer<IdeviceFfiError>, stage: String) -> IDeviceBridgeError {
        let code = err.pointee.code
        let message: String
        if let msgPtr = err.pointee.message {
            message = String(cString: msgPtr)
        } else {
            message = "Unknown FFI error"
        }
        idevice_error_free(err)
        return IDeviceBridgeError.ffiError(stage: stage, code: code, message: message)
    }
}
#endif
