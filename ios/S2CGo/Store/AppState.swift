import CoreLocation
import Foundation
import MapKit
import SwiftUI

@MainActor
final class AppState: NSObject, ObservableObject, CLLocationManagerDelegate {
    // MARK: - Core Engines
    #if ZERO_PC_DIRECT
    let isZeroPCDirectEdition: Bool = true
    #else
    let isZeroPCDirectEdition: Bool = false
    let bridge = IDeviceBridge()
    #endif
    let tunnelManager = TunnelManager()
    let routeSimulator = RouteSimulator()
    private let locationManager = CLLocationManager()

    // MARK: - Connection & Pairing State
    @Published var connectionStatus: ConnectionStatus = .disconnected
    @Published var targetIP: String {
        didSet { UserDefaults.standard.set(targetIP, forKey: "s2cgo.targetIP") }
    }
    @Published var pairingFileName: String?
    @Published var hasPairingFile: Bool = false
    @Published var logs: [DiagnosticLogEntry] = []

    // MARK: - Simulation State
    @Published var mode: SimulationMode = .teleport
    @Published var speedMetersPerSecond: Double = SpeedPreset.walk.metersPerSecond {
        didSet { routeSimulator.updateSpeed(speedMetersPerSecond) }
    }
    @Published var loopMode: RouteLoopMode = .once
    @Published var realisticJitter: Bool = true
    @Published var isSimulating: Bool = false

    // Coordinates
    @Published var realCoordinate: CLLocationCoordinate2D?
    @Published var simulatedCoordinate: CLLocationCoordinate2D?
    @Published var selectedCoordinate: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: -6.2088, longitude: 106.8456) // Jakarta default
    @Published var routeWaypoints: [GeoPoint] = []
    @Published var mapRegionRequest: MKCoordinateRegion?

    // Cooldown safety timer
    @Published var cooldownRemainingSeconds: TimeInterval = 0
    @Published var cooldownEnabled: Bool = true
    private var cooldownTimer: Timer?

    // Joystick loop
    @Published var joystickVector: CGVector = .zero
    @Published var joystickAutoWalk: Bool = false
    @Published var joystickLockedHeading: Double = 0
    private var joystickTask: Task<Void, Never>?

    // Saved Locations
    @Published var favorites: [SavedLocation] = []
    @Published var history: [SavedLocation] = []

    // UI Sheets & Alerts
    @Published var showSetupSheet: Bool = false
    @Published var showSavedSheet: Bool = false
    @Published var toastMessage: String?

    private var pairingFileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("s2cgo.mobiledevicepairing")
    }

    override init() {
        self.targetIP = UserDefaults.standard.string(forKey: "s2cgo.targetIP") ?? "10.7.0.1"
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()

        loadSavedLocations()
        #if ZERO_PC_DIRECT
        if S2CDirectLocationBridge.shared().isAvailable {
            connectionStatus = .connected(.directZeroPC)
            log(.success, "S2C Go Zero-PC Direct Engine active (CLSimulationManager). No PC, cable, pairing file, or VPN required.")
        } else {
            connectionStatus = .error("CLSimulationManager unavailable")
            log(.error, "CLSimulationManager is not available on this device.")
        }
        #else
        checkExistingPairingFile()
        log(.info, "S2C Go initialized. Ready for standalone iOS GPS simulation.")
        #endif
    }

    // MARK: - CLLocationManagerDelegate
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            let firstFix = self.realCoordinate == nil
            self.realCoordinate = loc.coordinate
            if firstFix && !self.isSimulating {
                self.selectedCoordinate = loc.coordinate
                self.centerMap(on: loc.coordinate, spanDelta: 0.015)
            }
        }
    }

    // MARK: - Logging & Toast
    func log(_ level: DiagnosticLogEntry.Level, _ message: String) {
        logs.insert(DiagnosticLogEntry(level: level, message: message), at: 0)
        if logs.count > 120 {
            logs.removeLast(logs.count - 120)
        }
    }

    func showToast(_ text: String) {
        toastMessage = text
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.toastMessage == text {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - Pairing File Management
    func checkExistingPairingFile() {
        if FileManager.default.fileExists(atPath: pairingFileURL.path) {
            hasPairingFile = true
            pairingFileName = UserDefaults.standard.string(forKey: "s2cgo.pairingFileName") ?? "s2cgo.mobiledevicepairing"
        } else {
            hasPairingFile = false
            pairingFileName = nil
        }
    }

    func importPairingFile(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url)
            try savePairingData(data, displayName: url.lastPathComponent)
        } catch {
            log(.error, "Failed to import pairing file: \(error.localizedDescription)")
            showToast("Import failed")
        }
    }

    func importPairingFromRemoteURL(_ urlString: String) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            log(.error, "Invalid pairing URL: \(trimmed)")
            showToast("Invalid URL")
            return
        }
        do {
            log(.info, "Downloading pairing file from \(trimmed)...")
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                log(.error, "HTTP \(http.statusCode) downloading pairing file.")
                showToast("Download error (\(http.statusCode))")
                return
            }
            let name = url.lastPathComponent.isEmpty ? "downloaded.mobiledevicepairing" : url.lastPathComponent
            try savePairingData(data, displayName: name)
        } catch {
            log(.error, "Pairing download failed: \(error.localizedDescription)")
            showToast("Download failed")
        }
    }

    private func savePairingData(_ data: Data, displayName: String) throws {
        guard !data.isEmpty else {
            log(.error, "Selected pairing file is empty.")
            showToast("Pairing file is empty")
            return
        }
        try data.write(to: pairingFileURL, options: .atomic)
        UserDefaults.standard.set(displayName, forKey: "s2cgo.pairingFileName")
        hasPairingFile = true
        pairingFileName = displayName
        log(.success, "Imported pairing file: \(displayName) (\(data.count) bytes)")
        showToast("Pairing file imported")
    }

    func removePairingFile() {
        try? FileManager.default.removeItem(at: pairingFileURL)
        UserDefaults.standard.removeObject(forKey: "s2cgo.pairingFileName")
        hasPairingFile = false
        pairingFileName = nil
        log(.warning, "Pairing file removed.")
    }

    // MARK: - Connection Lifecycle
    func connect() async {
        #if ZERO_PC_DIRECT
        if S2CDirectLocationBridge.shared().isAvailable {
            connectionStatus = .connected(.directZeroPC)
            log(.success, "Direct Zero-PC CLSimulationManager ready.")
            showToast("Zero-PC Engine Ready")
        } else {
            connectionStatus = .error("CLSimulationManager unavailable")
            log(.error, "CLSimulationManager unavailable.")
        }
        return
        #else
        guard hasPairingFile, let data = try? Data(contentsOf: pairingFileURL) else {
            connectionStatus = .error("Missing pairing file")
            log(.warning, "Cannot connect: no pairing file imported yet.")
            showSetupSheet = true
            return
        }

        connectionStatus = .connecting
        log(.info, "Probing local tunnel at \(targetIP):62078...")
        let reachable = await tunnelManager.probeTarget(ip: targetIP)
        if !reachable {
            log(.warning, "Port 62078 probe timed out on \(targetIP); attempting direct FFI handshake anyway...")
        } else {
            log(.success, "Local loopback tunnel reachable at \(targetIP):62078")
        }

        do {
            let backend = try await bridge.connect(deviceIP: targetIP, pairingFileData: data)
            connectionStatus = .connected(backend)
            log(.success, "Connected via \(backend.rawValue)")
            showToast("Connected: \(backend.rawValue)")
        } catch {
            connectionStatus = .error(error.localizedDescription)
            log(.error, error.localizedDescription)
            showToast("Connection failed")
        }
        #endif
    }

    func disconnect() async {
        routeSimulator.stop()
        stopJoystickLoop()
        #if ZERO_PC_DIRECT
        try? S2CDirectLocationBridge.shared().clearLocation()
        isSimulating = false
        simulatedCoordinate = nil
        log(.info, "Cleared direct simulated location.")
        #else
        await bridge.disconnect()
        connectionStatus = .disconnected
        isSimulating = false
        log(.info, "Disconnected from iOS developer service.")
        #endif
    }

    private func sendLocationToEngine(latitude: Double, longitude: Double, speed: Double = 0, course: Double = 0) async throws {
        #if ZERO_PC_DIRECT
        try S2CDirectLocationBridge.shared().setLatitude(
            latitude,
            longitude: longitude,
            altitude: 10.0,
            speed: speed,
            course: course
        )
        #else
        try await bridge.setLocation(latitude: latitude, longitude: longitude)
        #endif
    }

    private func clearLocationInEngine() async throws {
        #if ZERO_PC_DIRECT
        try S2CDirectLocationBridge.shared().clearLocation()
        #else
        try await bridge.clearLocation()
        #endif
    }

    // MARK: - Core Location Simulation Actions
    func ensureConnected() async -> Bool {
        if connectionStatus.isConnected { return true }
        await connect()
        return connectionStatus.isConnected
    }

    func teleport(to coordinate: CLLocationCoordinate2D, label: String? = nil) async {
        routeSimulator.stop()
        guard await ensureConnected() else { return }

        let previous = simulatedCoordinate ?? realCoordinate
        do {
            try await sendLocationToEngine(latitude: coordinate.latitude, longitude: coordinate.longitude)
            simulatedCoordinate = coordinate
            selectedCoordinate = coordinate
            isSimulating = true

            if let prev = previous, cooldownEnabled {
                let dist = GeoMath.distanceMeters(from: prev, to: coordinate)
                if dist > 500 {
                    startCooldown(seconds: GeoMath.recommendedCooldownSeconds(distanceMeters: dist))
                }
            }

            let entryName = label ?? String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
            recordHistory(name: entryName, coordinate: coordinate)
            log(.success, "Teleported to \(String(format: "%.6f, %.6f", coordinate.latitude, coordinate.longitude))")
            showToast("Location updated")
        } catch {
            log(.error, "Teleport failed: \(error.localizedDescription)")
            connectionStatus = .error(error.localizedDescription)
            showToast("Failed to set location")
        }
    }

    func resetToRealLocation() async {
        routeSimulator.stop()
        stopJoystickLoop()
        if connectionStatus.isConnected {
            do {
                try await clearLocationInEngine()
                log(.success, "Restored real iPhone GPS location.")
                showToast("Real GPS restored")
            } catch {
                log(.error, "Failed to clear location: \(error.localizedDescription)")
                showToast("Clear failed")
            }
        }
        isSimulating = false
        simulatedCoordinate = nil
    }

    // MARK: - Route Planning & Playback
    func handleMapTap(at coordinate: CLLocationCoordinate2D) {
        selectedCoordinate = coordinate
        switch mode {
        case .teleport:
            break
        case .singleSpot:
            let origin = simulatedCoordinate ?? realCoordinate ?? selectedCoordinate
            routeWaypoints = [
                GeoPoint(coordinate: origin, name: "Start"),
                GeoPoint(coordinate: coordinate, name: "Destination")
            ]
        case .multiSpot:
            if routeWaypoints.isEmpty, let origin = simulatedCoordinate ?? realCoordinate {
                routeWaypoints.append(GeoPoint(coordinate: origin, name: "Start"))
            }
            routeWaypoints.append(GeoPoint(coordinate: coordinate, name: "Stop \(routeWaypoints.count)"))
        case .joystick:
            break
        }
    }

    func startRouteSimulation() async {
        guard routeWaypoints.count >= 2 else {
            showToast("Tap map to add at least 2 route points")
            return
        }
        guard await ensureConnected() else { return }

        stopJoystickLoop()
        let coords = routeWaypoints.map(\.coordinate)
        routeSimulator.configure(
            waypoints: coords,
            speedMetersPerSecond: speedMetersPerSecond,
            loopMode: loopMode,
            realisticJitter: realisticJitter
        )
        isSimulating = true
        log(.info, "Starting route (\(coords.count) pts, \(String(format: "%.1f", speedMetersPerSecond * 3.6)) km/h)")

        routeSimulator.start(
            onCoordinateUpdate: { [weak self] coord, heading in
                guard let self else { return }
                do {
                    try await self.sendLocationToEngine(
                        latitude: coord.latitude,
                        longitude: coord.longitude,
                        speed: self.speedMetersPerSecond,
                        course: heading
                    )
                    self.simulatedCoordinate = coord
                } catch {
                    self.log(.error, "Route update error: \(error.localizedDescription)")
                    self.routeSimulator.stop()
                }
            },
            onFinished: { [weak self] in
                self?.log(.success, "Route simulation finished.")
                self?.showToast("Route completed")
            }
        )
    }

    func clearRoute() {
        routeSimulator.stop()
        routeWaypoints.removeAll()
    }

    // MARK: - Joystick Engine
    func updateJoystick(vector: CGVector) {
        joystickVector = vector
        let magnitude = hypot(vector.dx, vector.dy)
        if magnitude > 0.08 {
            // dx: East (+), dy: North (+)
            let headingRad = atan2(vector.dx, vector.dy)
            joystickLockedHeading = (headingRad * 180.0 / .pi + 360.0).truncatingRemainder(dividingBy: 360.0)
            startJoystickLoopIfNeeded()
        } else if !joystickAutoWalk {
            stopJoystickLoop()
        }
    }

    func toggleJoystickAutoWalk() {
        joystickAutoWalk.toggle()
        if joystickAutoWalk {
            startJoystickLoopIfNeeded()
        } else if hypot(joystickVector.dx, joystickVector.dy) <= 0.08 {
            stopJoystickLoop()
        }
    }

    private func startJoystickLoopIfNeeded() {
        guard joystickTask == nil else { return }
        joystickTask = Task { [weak self] in
            guard let self else { return }
            let connected = await self.ensureConnected()
            guard connected else {
                self.joystickTask = nil
                return
            }

            let tickSeconds: Double = 0.35
            while !Task.isCancelled {
                let mag = min(1.0, hypot(self.joystickVector.dx, self.joystickVector.dy))
                let activeMag: Double = self.joystickAutoWalk ? max(mag, 0.85) : mag
                if activeMag <= 0.08 {
                    break
                }

                let base = self.simulatedCoordinate ?? self.selectedCoordinate
                let step = self.speedMetersPerSecond * tickSeconds * activeMag
                let nextCoord = GeoMath.destination(
                    from: base,
                    bearingDegrees: self.joystickLockedHeading,
                    distanceMeters: step
                )

                do {
                    try await self.sendLocationToEngine(
                        latitude: nextCoord.latitude,
                        longitude: nextCoord.longitude,
                        speed: self.speedMetersPerSecond * activeMag,
                        course: self.joystickLockedHeading
                    )
                    self.simulatedCoordinate = nextCoord
                    self.selectedCoordinate = nextCoord
                    self.isSimulating = true
                } catch {
                    self.log(.error, "Joystick update failed: \(error.localizedDescription)")
                    break
                }

                try? await Task.sleep(nanoseconds: UInt64(tickSeconds * 1_000_000_000))
            }
            self.joystickTask = nil
        }
    }

    func stopJoystickLoop() {
        joystickTask?.cancel()
        joystickTask = nil
        joystickAutoWalk = false
        joystickVector = .zero
    }

    // MARK: - GPX Import / Export
    func importGPX(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url)
            let points = GPXParser.parse(data: data)
            guard !points.isEmpty else {
                showToast("No coordinates found in GPX")
                return
            }
            routeWaypoints = points
            mode = .multiSpot
            if let first = points.first {
                selectedCoordinate = first.coordinate
                centerMap(on: first.coordinate, spanDelta: 0.02)
            }
            log(.success, "Imported GPX with \(points.count) waypoints.")
            showToast("GPX imported (\(points.count) pts)")
        } catch {
            log(.error, "GPX import failed: \(error.localizedDescription)")
            showToast("GPX import failed")
        }
    }

    func exportCurrentRouteGPX() -> URL? {
        guard !routeWaypoints.isEmpty else { return nil }
        let xml = GPXParser.exportGPX(points: routeWaypoints)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("S2CGo-Route.gpx")
        try? xml.write(to: tmp, atomically: true, encoding: .utf8)
        return tmp
    }

    // MARK: - Incoming File URL Handler (Open in S2C Go)
    func handleIncomingURL(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if ext == "gpx" {
            importGPX(from: url)
        } else if ext == "mobiledevicepairing" || ext == "plist" {
            importPairingFile(from: url)
            showSetupSheet = true
        } else {
            // Try pairing file first
            importPairingFile(from: url)
        }
    }

    // MARK: - Map Helper
    func centerMap(on coordinate: CLLocationCoordinate2D, spanDelta: Double = 0.012) {
        mapRegionRequest = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
        )
    }

    // MARK: - Cooldown Timer
    private func startCooldown(seconds: TimeInterval) {
        cooldownRemainingSeconds = seconds
        cooldownTimer?.invalidate()
        cooldownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else {
                    timer.invalidate()
                    return
                }
                if self.cooldownRemainingSeconds > 1 {
                    self.cooldownRemainingSeconds -= 1
                } else {
                    self.cooldownRemainingSeconds = 0
                    timer.invalidate()
                }
            }
        }
    }

    // MARK: - Favorites & History Persistence
    func toggleFavorite(name: String, coordinate: CLLocationCoordinate2D) {
        if let idx = favorites.firstIndex(where: {
            abs($0.latitude - coordinate.latitude) < 0.0001 && abs($0.longitude - coordinate.longitude) < 0.0001
        }) {
            favorites.remove(at: idx)
            showToast("Removed from favorites")
        } else {
            favorites.insert(
                SavedLocation(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude, isFavorite: true),
                at: 0
            )
            showToast("Saved to favorites")
        }
        persistSavedLocations()
    }

    private func recordHistory(name: String, coordinate: CLLocationCoordinate2D) {
        history.insert(
            SavedLocation(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude, isFavorite: false),
            at: 0
        )
        if history.count > 40 {
            history.removeLast(history.count - 40)
        }
        persistSavedLocations()
    }

    private func persistSavedLocations() {
        if let favData = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(favData, forKey: "s2cgo.favorites")
        }
        if let histData = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(histData, forKey: "s2cgo.history")
        }
    }

    private func loadSavedLocations() {
        if let favData = UserDefaults.standard.data(forKey: "s2cgo.favorites"),
           let decoded = try? JSONDecoder().decode([SavedLocation].self, from: favData) {
            favorites = decoded
        }
        if let histData = UserDefaults.standard.data(forKey: "s2cgo.history"),
           let decoded = try? JSONDecoder().decode([SavedLocation].self, from: histData) {
            history = decoded
        }
    }
}
