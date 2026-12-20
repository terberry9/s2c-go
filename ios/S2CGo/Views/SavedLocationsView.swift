import SwiftUI
import UniformTypeIdentifiers

struct SavedLocationsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: Int = 0
    @State private var showGPXImporter = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Category", selection: $selectedTab) {
                    Text("Favorites").tag(0)
                    Text("History").tag(1)
                    Text("GPX Routes").tag(2)
                }
                .pickerStyle(.segmented)
                .padding()

                if selectedTab == 0 {
                    locationList(appState.favorites, emptyMessage: "No favorite locations yet. Tap the star icon on the map panel to save one.")
                } else if selectedTab == 1 {
                    locationList(appState.history, emptyMessage: "No teleport history yet.")
                } else {
                    gpxView
                }
            }
            .navigationTitle("Saved & GPX")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showGPXImporter,
                allowedContentTypes: [.xml, .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    appState.importGPX(from: first)
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private func locationList(_ items: [SavedLocation], emptyMessage: String) -> some View {
        if items.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "mappin.slash")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("Empty")
                    .font(.headline)
                Text(emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(items) { item in
                    Button {
                        appState.selectedCoordinate = item.coordinate
                        appState.centerMap(on: item.coordinate, spanDelta: 0.01)
                        Task { await appState.teleport(to: item.coordinate, label: item.name) }
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(item.formattedCoordinates)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "paperplane.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Color(red: 0.85, green: 0.18, blue: 0.17))
                        }
                    }
                }
            }
        }
    }

    private var gpxView: some View {
        List {
            Section("GPX Import & Export") {
                Button {
                    showGPXImporter = true
                } label: {
                    Label("Import .gpx Route File", systemImage: "square.and.arrow.down")
                }

                if let exportURL = appState.exportCurrentRouteGPX() {
                    ShareLink(item: exportURL) {
                        Label("Export Current Route (\(appState.routeWaypoints.count) pts)", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Text("Add waypoints in Multi-Spot mode to export a GPX route.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Quick Sample Presets") {
                samplePresetRow(name: "Jakarta - Monas to Bundaran HI", points: [
                    GeoPoint(latitude: -6.175392, longitude: 106.827153, name: "Monas"),
                    GeoPoint(latitude: -6.186486, longitude: 106.823568, name: "Sarinah"),
                    GeoPoint(latitude: -6.195026, longitude: 106.823015, name: "Bundaran HI")
                ])
                samplePresetRow(name: "Tokyo - Shibuya Crossing Loop", points: [
                    GeoPoint(latitude: 35.659494, longitude: 139.700553, name: "Shibuya Crossing"),
                    GeoPoint(latitude: 35.661970, longitude: 139.698700, name: "Center Gai"),
                    GeoPoint(latitude: 35.664595, longitude: 139.698710, name: "Yoyogi Park")
                ])
                samplePresetRow(name: "San Francisco - Pier 39", points: [
                    GeoPoint(latitude: 37.808673, longitude: -122.409821, name: "Pier 39"),
                    GeoPoint(latitude: 37.806053, longitude: -122.410331, name: "Fisherman's Wharf"),
                    GeoPoint(latitude: 37.805860, longitude: -122.422940, name: "Aquatic Park")
                ])
            }
        }
    }

    private func samplePresetRow(name: String, points: [GeoPoint]) -> some View {
        Button {
            appState.routeWaypoints = points
            appState.mode = .multiSpot
            if let first = points.first {
                appState.selectedCoordinate = first.coordinate
                appState.centerMap(on: first.coordinate, spanDelta: 0.015)
            }
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(name).foregroundStyle(.primary)
                    Text("\(points.count) waypoints").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.right.circle.fill")
                    .foregroundStyle(Color(red: 0.85, green: 0.18, blue: 0.17))
            }
        }
    }
}
