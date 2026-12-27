import Foundation
import NudgeCore

/// Looks up nearby places using cached IP geolocation and OpenStreetMap Nominatim (free, no API key or location prompt).
actor NearbyPlacesService {
    static let shared = NearbyPlacesService()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4.5
        cfg.timeoutIntervalForResource = 6.0
        return URLSession(configuration: cfg)
    }()

    func answer(_ query: NearbyPlaceQuery) async -> String? {
        guard let loc = await DailyInfoService.shared.currentLocation() else { return nil }
        // ~12 km bounding box around the approximate IP location.
        let dLat = 0.11
        let dLon = 0.11 / max(0.25, cos(loc.lat * .pi / 180))
        let left = loc.lon - dLon
        let right = loc.lon + dLon
        let top = loc.lat + dLat
        let bottom = loc.lat - dLat

        var comps = URLComponents(string: "https://nominatim.openstreetmap.org/search")
        comps?.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "q", value: query.searchTerm),
            URLQueryItem(name: "bounded", value: "1"),
            URLQueryItem(name: "viewbox", value: "\(left),\(top),\(right),\(bottom)"),
            URLQueryItem(name: "limit", value: "6"),
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue("HeyKiki/1.0 (https://heykiki.lol)", forHTTPHeaderField: "User-Agent")
        req.setValue("en", forHTTPHeaderField: "Accept-Language")

        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }

        var seen = Set<String>()
        var hits: [(name: String, km: Double)] = []
        for row in rows {
            let rawName = (row["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let display = (row["display_name"] as? String)?.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            let name = (rawName?.isEmpty == false ? rawName : display) ?? ""
            guard !name.isEmpty,
                  let latStr = row["lat"] as? String, let lat = Double(latStr),
                  let lonStr = row["lon"] as? String, let lon = Double(lonStr) else { continue }
            let key = name.lowercased()
            if seen.insert(key).inserted {
                let km = NearbyPlaceQuery.distanceKm(lat1: loc.lat, lon1: loc.lon, lat2: lat, lon2: lon)
                hits.append((name: name, km: km))
            }
        }
        hits.sort { $0.km < $1.km }
        return NearbyPlaceQuery.formatAnswer(area: loc.name, hits: hits)
    }
}
