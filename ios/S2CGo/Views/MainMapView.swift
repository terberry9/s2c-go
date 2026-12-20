import MapKit
import SwiftUI

struct MainMapView: View {
    @EnvironmentObject var appState: AppState
    @State private var searchText: String = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching: Bool = false
    @State private var mapTypeIndex: Int = 0

    var body: some View {
        ZStack {
            InteractiveMKMapView(
                selectedCoordinate: appState.selectedCoordinate,
                simulatedCoordinate: appState.simulatedCoordinate,
                routeWaypoints: appState.routeWaypoints,
                regionRequest: $appState.mapRegionRequest,
                mapTypeIndex: mapTypeIndex,
                onTapCoordinate: { coord in
                    appState.handleMapTap(at: coord)
                }
            )
            .ignoresSafeArea()

            VStack(spacing: 10) {
                BrandHeader(mapTypeIndex: $mapTypeIndex)
                    .padding(.horizontal, 14)
                    .padding(.top, 6)

                searchBar
                    .padding(.horizontal, 14)

                if !searchResults.isEmpty {
                    searchResultsDropdown
                        .padding(.horizontal, 14)
                }

                // Cooldown pill if active
                if appState.cooldownRemainingSeconds > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "timer")
                            .foregroundStyle(.orange)
                        Text("Cooldown: \(formatCooldown(appState.cooldownRemainingSeconds))")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                }

                Spacer()

                if appState.mode == .joystick {
                    HStack {
                        JoystickOverlay()
                            .padding(.leading, 16)
                        Spacer()
                    }
                    .padding(.bottom, 6)
                }

                ControlPanelSheet(routeSimulator: appState.routeSimulator)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }

            if let toast = appState.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.85), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(Color(red: 0.92, green: 0.72, blue: 0.16).opacity(0.6), lineWidth: 1)
                        )
                        .padding(.bottom, 210)
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $appState.showSetupSheet) {
            SetupSheetView(tunnelManager: appState.tunnelManager)
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showSavedSheet) {
            SavedLocationsView()
                .environmentObject(appState)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(0.7))

            TextField("Search place or lat, lon...", text: $searchText)
                .textFieldStyle(.plain)
                .foregroundStyle(.white)
                .submitLabel(.search)
                .onSubmit { performSearch() }

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    searchResults = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
    }

    private var searchResultsDropdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(searchResults.prefix(5).enumerated()), id: \.offset) { idx, item in
                Button {
                    let coord = item.placemark.coordinate
                    appState.selectedCoordinate = coord
                    appState.centerMap(on: coord, spanDelta: 0.01)
                    if appState.mode != .teleport {
                        appState.handleMapTap(at: coord)
                    }
                    searchResults = []
                    searchText = item.name ?? ""
                } label: {
                    HStack {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundStyle(Color(red: 0.85, green: 0.18, blue: 0.17))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? "Unknown Place")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                            if let subtitle = item.placemark.title {
                                Text(subtitle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.7))
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                if idx < min(searchResults.count, 5) - 1 {
                    Divider().background(.white.opacity(0.12))
                }
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func performSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        // Direct "lat, lon" parser
        let parts = query.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, let lat = Double(parts[0]), let lon = Double(parts[1]),
           (-90...90).contains(lat), (-180...180).contains(lon) {
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            appState.selectedCoordinate = coord
            appState.centerMap(on: coord, spanDelta: 0.01)
            searchResults = []
            return
        }

        isSearching = true
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = query
        MKLocalSearch(request: req).start { response, _ in
            Task { @MainActor in
                isSearching = false
                searchResults = response?.mapItems ?? []
            }
        }
    }

    private func formatCooldown(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - Interactive MKMapView Wrapper
struct InteractiveMKMapView: UIViewRepresentable {
    var selectedCoordinate: CLLocationCoordinate2D
    var simulatedCoordinate: CLLocationCoordinate2D?
    var routeWaypoints: [GeoPoint]
    @Binding var regionRequest: MKCoordinateRegion?
    var mapTypeIndex: Int
    var onTapCoordinate: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTapCoordinate: onTapCoordinate)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.overrideUserInterfaceStyle = .dark

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        mapView.addGestureRecognizer(tap)

        let initialRegion = MKCoordinateRegion(
            center: selectedCoordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        )
        mapView.setRegion(initialRegion, animated: false)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.onTapCoordinate = onTapCoordinate

        switch mapTypeIndex {
        case 1: mapView.mapType = .hybrid
        case 2: mapView.mapType = .satellite
        default: mapView.mapType = .standard
        }

        if let region = regionRequest {
            mapView.setRegion(region, animated: true)
            DispatchQueue.main.async {
                self.regionRequest = nil
            }
        }

        // Refresh annotations
        let nonUserAnnotations = mapView.annotations.filter { !($0 is MKUserLocation) }
        mapView.removeAnnotations(nonUserAnnotations)

        let targetPin = S2CAnnotation(coordinate: selectedCoordinate, title: "Target", kind: .target)
        mapView.addAnnotation(targetPin)

        if let sim = simulatedCoordinate {
            let simPin = S2CAnnotation(coordinate: sim, title: "S2C Go GPS", kind: .simulated)
            mapView.addAnnotation(simPin)
        }

        for (index, wp) in routeWaypoints.enumerated() {
            let wpPin = S2CAnnotation(coordinate: wp.coordinate, title: wp.name ?? "Stop \(index + 1)", kind: .waypoint)
            mapView.addAnnotation(wpPin)
        }

        // Refresh route polyline
        mapView.removeOverlays(mapView.overlays)
        if routeWaypoints.count >= 2 {
            let coords = routeWaypoints.map(\.coordinate)
            let polyline = MKPolyline(coordinates: coords, count: coords.count)
            mapView.addOverlay(polyline)
        }
    }

    final class S2CAnnotation: NSObject, MKAnnotation {
        enum Kind { case target, simulated, waypoint }
        dynamic var coordinate: CLLocationCoordinate2D
        var title: String?
        let kind: Kind

        init(coordinate: CLLocationCoordinate2D, title: String?, kind: Kind) {
            self.coordinate = coordinate
            self.title = title
            self.kind = kind
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var onTapCoordinate: (CLLocationCoordinate2D) -> Void

        init(onTapCoordinate: @escaping (CLLocationCoordinate2D) -> Void) {
            self.onTapCoordinate = onTapCoordinate
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let mapView = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: mapView)
            let coord = mapView.convert(point, toCoordinateFrom: mapView)
            onTapCoordinate(coord)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let s2c = annotation as? S2CAnnotation else { return nil }
            let identifier = "s2c-\(s2c.kind)"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView
                ?? MKMarkerAnnotationView(annotation: s2c, reuseIdentifier: identifier)
            view.annotation = s2c
            view.canShowCallout = true
            switch s2c.kind {
            case .target:
                view.markerTintColor = UIColor(red: 0.85, green: 0.18, blue: 0.17, alpha: 1.0)
                view.glyphImage = UIImage(systemName: "scope")
            case .simulated:
                view.markerTintColor = UIColor(red: 0.92, green: 0.72, blue: 0.16, alpha: 1.0)
                view.glyphImage = UIImage(systemName: "location.north.fill")
            case .waypoint:
                view.markerTintColor = UIColor.systemBlue
                view.glyphImage = UIImage(systemName: "flag.fill")
            }
            return view
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = UIColor(red: 0.92, green: 0.24, blue: 0.20, alpha: 0.92)
                renderer.lineWidth = 4.5
                renderer.lineDashPattern = [8, 4]
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}
