import CoreLocation
import Foundation

enum SimulationMode: String, CaseIterable, Identifiable, Codable {
    case teleport = "Teleport"
    case singleSpot = "Single-Spot"
    case multiSpot = "Multi-Spot"
    case joystick = "Joystick"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .teleport: return "mappin.and.ellipse"
        case .singleSpot: return "point.topleft.down.to.point.bottomright.curvepath"
        case .multiSpot: return "point.3.connected.trianglepath.dotted"
        case .joystick: return "gamecontroller.fill"
        }
    }

    var shortLabel: String {
        switch self {
        case .teleport: return "Teleport"
        case .singleSpot: return "Route"
        case .multiSpot: return "Multi"
        case .joystick: return "Joystick"
        }
    }
}

enum SpeedPreset: String, CaseIterable, Identifiable, Codable {
    case walk = "Walk"
    case jog = "Jog"
    case cycle = "Cycle"
    case drive = "Drive"

    var id: String { rawValue }

    /// Speed in meters per second
    var metersPerSecond: Double {
        switch self {
        case .walk: return 1.4      // ~5 km/h
        case .jog: return 2.8       // ~10 km/h
        case .cycle: return 5.5     // ~20 km/h
        case .drive: return 13.9    // ~50 km/h
        }
    }

    var systemImage: String {
        switch self {
        case .walk: return "figure.walk"
        case .jog: return "figure.run"
        case .cycle: return "bicycle"
        case .drive: return "car.fill"
        }
    }
}

enum RouteLoopMode: String, CaseIterable, Identifiable, Codable {
    case once = "Once"
    case loop = "Loop"
    case pingPong = "Round-Trip"

    var id: String { rawValue }
}

enum ConnectionBackend: String, Codable {
    case disconnected = "Disconnected"
    case directZeroPC = "Direct On-Device (Zero PC)"
    case coreDeviceDVT = "iOS 17+ CoreDevice (DVT)"
    case lockdownLegacy = "iOS <=16 Lockdown"
}

enum ConnectionStatus: Equatable {
    case disconnected
    case connecting
    case connected(ConnectionBackend)
    case error(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var label: String {
        switch self {
        case .disconnected: return "Disconnected"
        case .connecting: return "Connecting..."
        case .connected(let backend): return backend.rawValue
        case .error(let message): return "Error: \(message)"
        }
    }
}

struct GeoPoint: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var latitude: Double
    var longitude: Double
    var name: String?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(id: UUID = UUID(), latitude: Double, longitude: Double, name: String? = nil) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
    }

    init(coordinate: CLLocationCoordinate2D, name: String? = nil) {
        self.id = UUID()
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.name = name
    }

    var formattedCoordinates: String {
        String(format: "%.6f, %.6f", latitude, longitude)
    }
}

struct SavedLocation: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var latitude: Double
    var longitude: Double
    var createdAt: Date = Date()
    var isFavorite: Bool = false

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var formattedCoordinates: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }
}

struct DiagnosticLogEntry: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let level: Level
    let message: String

    enum Level: String {
        case info = "INFO"
        case success = "OK"
        case warning = "WARN"
        case error = "ERR"
    }
}

enum GeoMath {
    static let earthRadiusMeters: Double = 6_371_000.0

    /// Haversine distance in meters between two WGS-84 coordinates.
    static func distanceMeters(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0
        let dLat = (b.latitude - a.latitude) * .pi / 180.0
        let dLon = (b.longitude - a.longitude) * .pi / 180.0

        let sinDLat = sin(dLat / 2.0)
        let sinDLon = sin(dLon / 2.0)
        let h = sinDLat * sinDLat + cos(lat1) * cos(lat2) * sinDLon * sinDLon
        return 2.0 * earthRadiusMeters * asin(min(1.0, sqrt(h)))
    }

    /// Initial forward azimuth bearing in degrees (0 = North, 90 = East).
    static func bearingDegrees(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0
        let dLon = (b.longitude - a.longitude) * .pi / 180.0

        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let theta = atan2(y, x)
        return (theta * 180.0 / .pi + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    /// Destination coordinate given start coordinate, bearing in degrees, and distance in meters.
    static func destination(
        from start: CLLocationCoordinate2D,
        bearingDegrees: Double,
        distanceMeters: Double
    ) -> CLLocationCoordinate2D {
        let angularDist = distanceMeters / earthRadiusMeters
        let bearing = bearingDegrees * .pi / 180.0
        let lat1 = start.latitude * .pi / 180.0
        let lon1 = start.longitude * .pi / 180.0

        let lat2 = asin(
            sin(lat1) * cos(angularDist) + cos(lat1) * sin(angularDist) * cos(bearing)
        )
        let lon2 = lon1 + atan2(
            sin(bearing) * sin(angularDist) * cos(lat1),
            cos(angularDist) - sin(lat1) * sin(lat2)
        )
        return CLLocationCoordinate2D(
            latitude: lat2 * 180.0 / .pi,
            longitude: lon2 * 180.0 / .pi
        )
    }

    /// Recommended cooldown seconds based on jump distance (useful for location-based apps).
    static func recommendedCooldownSeconds(distanceMeters: Double) -> TimeInterval {
        let km = distanceMeters / 1000.0
        switch km {
        case ..<1: return 30
        case 1..<5: return 120
        case 5..<10: return 420
        case 10..<25: return 660
        case 25..<65: return 1320
        case 65..<100: return 1800
        case 100..<250: return 2700
        case 250..<500: return 3720
        case 500..<1000: return 5400
        default: return 7200
        }
    }
}
