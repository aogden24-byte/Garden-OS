import SwiftUI
import MapKit

struct SettingsView: View {
    @Environment(WeatherService.self) private var weather
    @AppStorage("homeAddress") private var address = Home.defaultAddress
    @AppStorage("homeLat") private var lat = Home.defaultLat
    @AppStorage("homeLon") private var lon = Home.defaultLon
    @State private var status = ""

    var body: some View {
        Form {
            Section("Garden location") {
                TextField("Address", text: $address)
                HStack {
                    Button("Look up address") { Task { await lookup() } }
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
                TextField("Latitude", value: $lat, format: .number.precision(.fractionLength(6)))
                TextField("Longitude", value: $lon, format: .number.precision(.fractionLength(6)))
                Button("Reset to 4341 Benedictine Cir") {
                    address = Home.defaultAddress; lat = Home.defaultLat; lon = Home.defaultLon
                }
            }
            Section {
                Text("Weather: Open-Meteo (free, no key). Rain and FAO-56 reference evapotranspiration for your coordinates.")
                Text("Planting windows: UF/IFAS Florida Vegetable Gardening Guide (Central region) and Old Farmer's Almanac frost-based dates for Orlando.")
                Text("Sun: NOAA solar position algorithm with your traced trees and buildings.")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding()
    }

    private func lookup() async {
        status = "Searching…"
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = address
        do {
            let res = try await MKLocalSearch(request: req).start()
            guard let item = res.mapItems.first else { status = "Not found"; return }
            let c: CLLocationCoordinate2D
            if #available(macOS 26.0, *) { c = item.location.coordinate } else { c = item.placemark.coordinate }
            lat = c.latitude; lon = c.longitude
            status = "Found \(String(format: "%.5f, %.5f", lat, lon))"
            await weather.refresh(latitude: lat, longitude: lon)
        } catch {
            status = error.localizedDescription
        }
    }
}
