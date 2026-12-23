import SwiftUI
import MapKit

/// Settings → Location.
struct SettingsView: View {
    @Environment(WeatherService.self) private var weather
    @AppStorage("homeAddress") private var address = Home.defaultAddress
    @AppStorage("homeLat") private var lat = Home.defaultLat
    @AppStorage("homeLon") private var lon = Home.defaultLon
    @State private var refreshTask: Task<Void, Never>?

    private var isOriginal: Bool { address == Home.defaultAddress && lat == Home.defaultLat && lon == Home.defaultLon }

    var body: some View {
        Form {
            LocationFields(address: $address, latitude: $lat, longitude: $lon)
            Section {
                Button("Reset to Original Address") {
                    address = Home.defaultAddress; lat = Home.defaultLat; lon = Home.defaultLon
                }
                .disabled(isOriginal)
                .help("Go back to \(Home.defaultAddress)")
            }
            Section("Where the Numbers Come From") {
                LabeledContent("Weather and rain", value: "Open-Meteo, a free weather service, for this exact spot")
                LabeledContent("Planting dates", value: "University of Florida's Central Florida guide and the Old Farmer's Almanac")
                LabeledContent("Sun and shade", value: "The sun's path over this spot, plus the trees and buildings you traced")
            }
        }
        .formStyle(.grouped)
        // A new spot means new weather. Waits a moment so typing coordinates doesn't fetch on every keystroke.
        .onChange(of: [lat, lon]) {
            refreshTask?.cancel()
            refreshTask = Task {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                await weather.refresh(latitude: lat, longitude: lon)
            }
        }
    }
}

/// Address box, Find Address and a satellite preview. Shared by Settings and guided setup so the two can't drift apart.
struct LocationFields: View {
    @Binding var address: String
    @Binding var latitude: Double
    @Binding var longitude: Double
    @State private var status = ""
    @State private var failed = false
    @State private var searching = false
    @State private var camera: MapCameraPosition = .automatic
    @State private var showCoordinates = false

    private var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    var body: some View {
        Section {
            TextField("Address", text: $address, prompt: Text("Street, city, state"))
                .onSubmit { Task { await find() } }
            HStack(spacing: 8) {
                Button("Find Address") { Task { await find() } }
                    .disabled(searching || address.trimmingCharacters(in: .whitespaces).isEmpty)
                if searching { ProgressView().controlSize(.small) }
                if !status.isEmpty {
                    Label(status, systemImage: failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.callout).foregroundStyle(failed ? Color.orange : Color.secondary)
                }
            }
            Map(position: $camera) {
                Marker("Garden", coordinate: coordinate)
            }
            .mapStyle(.imagery)
            .frame(height: 200)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityLabel("Satellite photo with a pin on the garden")
        } header: {
            Text("Garden Location")
        } footer: {
            Text("Check that the pin sits on your house. Weather, sun angles and the Sun Map all use this spot.")
        }
        Section {
            DisclosureGroup("Set the Pin by Coordinates", isExpanded: $showCoordinates) {
                NumberField("Latitude", value: $latitude, in: -90...90, decimals: 6)
                NumberField("Longitude", value: $longitude, in: -180...180, decimals: 6)
                Text("Latitude and longitude are the map numbers for a point on Earth. Use these only if Find Address puts the pin in the wrong place; the address above then stays as a label.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { recenter() }
        .onChange(of: latitude) { recenter() }
        .onChange(of: longitude) { recenter() }
    }

    private func recenter() { camera = .camera(MapCamera(centerCoordinate: coordinate, distance: 260)) }

    private func find() async {
        let query = address.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, !searching else { return }
        searching = true; status = ""; failed = false
        defer { searching = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        do {
            let result = try await MKLocalSearch(request: request).start()
            guard let item = result.mapItems.first else { failed = true; status = "No place found for that address"; return }
            let c: CLLocationCoordinate2D
            if #available(macOS 26.0, *) { c = item.location.coordinate } else { c = item.placemark.coordinate }
            latitude = c.latitude; longitude = c.longitude
            status = "Pin moved"
        } catch {
            failed = true
            status = "Couldn't look that up. Check the address and your internet connection."
        }
    }
}
