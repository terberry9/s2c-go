import CoreLocation
import Foundation

/// High-precision geodesic route & joystick simulator.
/// Interpolates coordinates along multi-waypoint paths with optional realistic speed jitter,
/// pause/resume, once/loop/round-trip playback, and continuous bearing updates.
@MainActor
final class RouteSimulator: ObservableObject {
    @Published var isPlaying: Bool = false
    @Published var isPaused: Bool = false
    @Published var progress: Double = 0.0
    @Published var currentHeading: Double = 0.0
    @Published var distanceTraveledMeters: Double = 0.0
    @Published var totalDistanceMeters: Double = 0.0

    private var waypoints: [CLLocationCoordinate2D] = []
    private var currentSegmentIndex: Int = 0
    private var segmentOffsetMeters: Double = 0.0
    private var loopMode: RouteLoopMode = .once
    private var realisticJitter: Bool = true
    private var speedMetersPerSecond: Double = SpeedPreset.walk.metersPerSecond
    private var playbackTask: Task<Void, Never>?

    private var onCoordinateUpdate: ((CLLocationCoordinate2D, Double) async -> Void)?
    private var onFinished: (() -> Void)?

    func configure(
        waypoints: [CLLocationCoordinate2D],
        speedMetersPerSecond: Double,
        loopMode: RouteLoopMode,
        realisticJitter: Bool
    ) {
        self.waypoints = waypoints
        self.speedMetersPerSecond = max(0.3, speedMetersPerSecond)
        self.loopMode = loopMode
        self.realisticJitter = realisticJitter
        self.totalDistanceMeters = Self.computeTotalDistance(waypoints)
    }

    func updateSpeed(_ speedMetersPerSecond: Double) {
        self.speedMetersPerSecond = max(0.3, speedMetersPerSecond)
    }

    func start(
        onCoordinateUpdate: @escaping (CLLocationCoordinate2D, Double) async -> Void,
        onFinished: @escaping () -> Void
    ) {
        guard waypoints.count >= 2 else { return }
        stop()

        self.onCoordinateUpdate = onCoordinateUpdate
        self.onFinished = onFinished
        self.currentSegmentIndex = 0
        self.segmentOffsetMeters = 0.0
        self.distanceTraveledMeters = 0.0
        self.progress = 0.0
        self.isPlaying = true
        self.isPaused = false

        let tickSeconds: Double = 0.45

        playbackTask = Task { [weak self] in
            guard let self else { return }

            // Emit start point immediately
            let initialHeading = GeoMath.bearingDegrees(from: self.waypoints[0], to: self.waypoints[1])
            self.currentHeading = initialHeading
            await self.onCoordinateUpdate?(self.waypoints[0], initialHeading)

            while !Task.isCancelled && self.isPlaying {
                try? await Task.sleep(nanoseconds: UInt64(tickSeconds * 1_000_000_000))
                guard !Task.isCancelled, self.isPlaying else { break }
                if self.isPaused { continue }

                let jitterFactor = self.realisticJitter ? Double.random(in: 0.88...1.12) : 1.0
                var stepMeters = self.speedMetersPerSecond * tickSeconds * jitterFactor

                while stepMeters > 0 && self.currentSegmentIndex < self.waypoints.count - 1 {
                    let start = self.waypoints[self.currentSegmentIndex]
                    let end = self.waypoints[self.currentSegmentIndex + 1]
                    let segLen = max(0.01, GeoMath.distanceMeters(from: start, to: end))
                    let remaining = segLen - self.segmentOffsetMeters

                    if stepMeters < remaining {
                        self.segmentOffsetMeters += stepMeters
                        self.distanceTraveledMeters += stepMeters
                        stepMeters = 0
                    } else {
                        stepMeters -= remaining
                        self.distanceTraveledMeters += remaining
                        self.currentSegmentIndex += 1
                        self.segmentOffsetMeters = 0
                    }
                }

                if self.currentSegmentIndex >= self.waypoints.count - 1 {
                    let finalCoord = self.waypoints[self.waypoints.count - 1]
                    self.progress = 1.0
                    await self.onCoordinateUpdate?(finalCoord, self.currentHeading)

                    switch self.loopMode {
                    case .once:
                        self.isPlaying = false
                        self.isPaused = false
                        self.onFinished?()
                        return
                    case .loop:
                        self.currentSegmentIndex = 0
                        self.segmentOffsetMeters = 0
                        self.distanceTraveledMeters = 0
                        self.progress = 0
                    case .pingPong:
                        self.waypoints.reverse()
                        self.currentSegmentIndex = 0
                        self.segmentOffsetMeters = 0
                        self.distanceTraveledMeters = 0
                        self.progress = 0
                    }
                    continue
                }

                let segStart = self.waypoints[self.currentSegmentIndex]
                let segEnd = self.waypoints[self.currentSegmentIndex + 1]
                let bearing = GeoMath.bearingDegrees(from: segStart, to: segEnd)
                var coord = GeoMath.destination(
                    from: segStart,
                    bearingDegrees: bearing,
                    distanceMeters: self.segmentOffsetMeters
                )

                // Tiny realistic lateral GPS drift (~0.4m) when realistic mode is enabled
                if self.realisticJitter {
                    let driftBearing = Double.random(in: 0..<360)
                    let driftMeters = Double.random(in: 0.0...0.45)
                    coord = GeoMath.destination(from: coord, bearingDegrees: driftBearing, distanceMeters: driftMeters)
                }

                self.currentHeading = bearing
                if self.totalDistanceMeters > 0 {
                    self.progress = min(1.0, self.distanceTraveledMeters / self.totalDistanceMeters)
                }
                await self.onCoordinateUpdate?(coord, bearing)
            }
        }
    }

    func togglePause() {
        guard isPlaying else { return }
        isPaused.toggle()
    }

    func stop() {
        playbackTask?.cancel()
        playbackTask = nil
        isPlaying = false
        isPaused = false
        progress = 0.0
    }

    static func computeTotalDistance(_ points: [CLLocationCoordinate2D]) -> Double {
        guard points.count >= 2 else { return 0 }
        var total = 0.0
        for i in 0..<(points.count - 1) {
            total += GeoMath.distanceMeters(from: points[i], to: points[i + 1])
        }
        return total
    }
}
