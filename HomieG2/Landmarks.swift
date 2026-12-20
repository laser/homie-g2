import Foundation
import CoreLocation
import MapKit

struct LandmarkQuery: Decodable {
    let bearing: Double
    let meters: Double
    let kind: String
    static let kinds = ["building", "tower", "bridge", "stadium", "mountain", "monument", "landmark"]
    static let tool: [String: Any] = [
        "type": "function", "name": "find_landmarks", "strict": true,
        "description": "Only for the current speaker asking to identify a physical landmark they see from here. Require their spoken compass direction and estimated distance. Ask for missing values. Never infer gaze from the phone. Call once before web search.",
        "parameters": ["type": "object", "additionalProperties": false,
            "properties": [
                "bearing": ["type": "number", "description": "Degrees clockwise from true north, east is 90"],
                "meters": ["type": "number", "description": "Estimated distance converted to meters, 50 to 50000"],
                "kind": ["type": "string", "enum": kinds]
            ], "required": ["bearing", "meters", "kind"]] as [String: Any]
    ]

    static func decode(_ arguments: String) -> Self? {
        guard let q = try? JSONDecoder().decode(Self.self, from: Data(arguments.utf8)),
              (0...360).contains(q.bearing), (50...50000).contains(q.meters),
              kinds.contains(q.kind) else { return nil }
        return q
    }

    // Great-circle destination, with longitude wrapped across the date line.
    func target(from origin: CLLocation) -> CLLocation {
        let rad = Double.pi / 180
        let lat = origin.coordinate.latitude * rad
        let d = meters / 6_371_000
        let angle = bearing * rad
        let y = asin(sin(lat)*cos(d) + cos(lat)*sin(d)*cos(angle))
        let x = atan2(sin(angle)*sin(d)*cos(lat), cos(d) - sin(lat)*sin(y))
        let lon = origin.coordinate.longitude + x/rad
        return CLLocation(latitude: y/rad, longitude: (lon + 540).truncatingRemainder(dividingBy: 360) - 180)
    }

    func usable(_ fix: CLLocation) -> Bool {
        CLLocationCoordinate2DIsValid(fix.coordinate) && abs(fix.timestamp.timeIntervalSinceNow) < 30 &&
        (0...min(250, meters * 0.4)).contains(fix.horizontalAccuracy)
    }

    func candidates(from origin: CLLocation, places: [(String, CLLocation)]) -> String? {
        let center = target(from: origin)
        let matches = places.filter { !$0.0.isEmpty && $0.1.distance(from: center) <= meters * 0.5 }
            .sorted { $0.1.distance(from: center) < $1.1.distance(from: center) }
        guard !matches.isEmpty else { return nil }
        let rows = matches.prefix(8).map { name, point in
            ["name": String(name.prefix(90)), "distance_m": Int(point.distance(from: origin).rounded()),
             "offset_from_estimate_m": Int(point.distance(from: center).rounded())] as [String: Any]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rows) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum MapQuery {
    case landmark(LandmarkQuery)
    case location(String)

    static let locationTool: [String: Any] = [
        "type": "function", "name": "current_location", "strict": true,
        "description": "Get current iPhone latitude, longitude, accuracy and locality for the user's current location-dependent question. For nearby businesses also search Apple Maps. No city, direction or distance required. Call once before web search.",
        "parameters": ["type": "object", "additionalProperties": false,
            "properties": ["search": ["type": "string", "description": "Short place name or category, e.g. doner kebab. Omit street (match it against results), private details and unrelated text. Empty string for location alone."]],
            "required": ["search"]] as [String: Any]
    ]

    static func decode(name: String, arguments: String) -> Self? {
        switch name {
        case "find_landmarks": return LandmarkQuery.decode(arguments).map(Self.landmark)
        case "current_location":
            guard let args = try? JSONDecoder().decode([String: String].self, from: Data(arguments.utf8)),
                  args.count == 1, let search = args["search"], search.count <= 80,
                  !search.contains(where: { $0.isNewline }) else { return nil }
            return .location(search.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    func usable(_ fix: CLLocation) -> Bool {
        switch self {
        case .landmark(let landmark): return landmark.usable(fix)
        case .location:
            return CLLocationCoordinate2DIsValid(fix.coordinate) &&
                abs(fix.timestamp.timeIntervalSinceNow) < 30 && (0...250).contains(fix.horizontalAccuracy)
        }
    }

    func result(fix: CLLocation, city: String?, places: [(String, CLLocation, String)]) throws -> String {
        var payload: [String: Any] = ["latitude": fix.coordinate.latitude, "longitude": fix.coordinate.longitude,
                                      "accuracy_m": fix.horizontalAccuracy]
        payload["locality"] = city
        switch self {
        case .landmark(let q):
            if let data = q.candidates(from: fix, places: places.map { ($0.0, $0.1) }) {
                payload["candidates"] = try JSONSerialization.jsonObject(with: Data(data.utf8))
            } else { payload["candidates"] = [] as [String] }
        case .location(let search):
            if !search.isEmpty {
                // Preserve Maps relevance order so a farther street match can win.
                payload["candidates"] = places.filter { $0.1.distance(from: fix) <= 15000 }.prefix(15).map {
                    ["name": $0.0, "address": $0.2, "distance_m": Int($0.1.distance(from: fix).rounded())] as [String: Any]
                }
            }
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
    }
}

#if os(iOS)
import UIKit

@MainActor
final class LocationLookup: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var pending: (id: UUID, query: MapQuery, continuation: CheckedContinuation<CLLocation?, Never>)?
    private var timeout: Task<Void, Never>?
    var changed: (() -> Void)?
    var permission: CLAuthorizationStatus { manager.authorizationStatus }
    private(set) var enabled = UserDefaults.standard.bool(forKey: "preciseLocationLookup")
    var allowed: Bool { enabled && (permission == .authorizedAlways || permission == .authorizedWhenInUse) }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    func enable(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: "preciseLocationLookup")
        if value && permission == .notDetermined { manager.requestWhenInUseAuthorization() }
        if !value { finish(nil) }
        changed?()
    }

    func requestBackground() { manager.requestAlwaysAuthorization() }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if !allowed { finish(nil) }
        changed?()
    }

    private func finish(_ fix: CLLocation?) {
        timeout?.cancel()
        timeout = nil
        guard let active = pending else { return }
        pending = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        active.continuation.resume(returning: fix)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let active = pending, let fix = locations.last(where: active.query.usable) else { return }
        finish(fix)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code != .locationUnknown { finish(nil) }
    }

    func search(_ query: MapQuery) async throws -> String {
        guard allowed else { throw LookupFailure("Check location access") }
        guard permission == .authorizedAlways || UIApplication.shared.applicationState == .active else {
            throw LookupFailure("Set location to Always")
        }
        guard pending == nil else { throw LookupFailure("Try again") }
        guard manager.accuracyAuthorization == .fullAccuracy else { throw LookupFailure("Enable Precise Location") }
        let id = UUID()
        let fix = await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { continuation in
                pending = (id, query, continuation)
                timeout = Task {
                    try? await Task.sleep(nanoseconds: 8_000_000_000)
                    if !Task.isCancelled { finish(nil) }
                }
                // Stop on the first usable fix, cancellation, permission loss or timeout.
                manager.allowsBackgroundLocationUpdates = permission == .authorizedAlways
                manager.startUpdatingLocation()
            }
        }, onCancel: {
            Task { @MainActor in
                if self.pending?.id == id { self.finish(nil) }
            }
        })
        try Task.checkCancellation()
        guard allowed else { throw LookupFailure("Check location access") }
        guard let fix else { throw LookupFailure("Need a fresh GPS fix") }
        let request = MKLocalSearch.Request()
        switch query {
        case .landmark(let q):
            request.region = MKCoordinateRegion(center: q.target(from: fix).coordinate,
                                                latitudinalMeters: q.meters, longitudinalMeters: q.meters)
            request.naturalLanguageQuery = q.kind == "building" ? "landmarks" : q.kind
        case .location(let search):
            request.region = MKCoordinateRegion(center: fix.coordinate, latitudinalMeters: 30000, longitudinalMeters: 30000)
            request.resultTypes = .pointOfInterest
            request.naturalLanguageQuery = search
        }
        // A failed map search must not discard a valid location.
        let placemark = try? await CLGeocoder().reverseGeocodeLocation(fix).first
        let city = [placemark?.locality, placemark?.administrativeArea, placemark?.country]
            .compactMap { $0 }.joined(separator: ", ")
        try Task.checkCancellation()
        guard allowed else { throw LookupFailure("Location off") }
        var places: [(String, CLLocation, String)] = []
        if request.naturalLanguageQuery?.isEmpty == false {
            let response = try? await MKLocalSearch(request: request).start()
            places = response?.mapItems.compactMap { item in
                guard let name = item.name, let point = item.placemark.location else { return nil }
                return (name, point, item.placemark.title ?? "")
            } ?? []
        }
        try Task.checkCancellation()
        guard allowed else { throw LookupFailure("Location off") }
        return try query.result(fix: fix, city: city.isEmpty ? nil : city, places: places)
    }
}
#endif

struct LookupFailure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
