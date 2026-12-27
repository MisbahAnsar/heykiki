import Foundation
import NudgeCore

/// Answers local weather and currency queries via free, no-key public APIs with in-memory caching.
/// Returns nil on any network failure so the request seamlessly falls back to OpenAI chat.
actor DailyInfoService {
    static let shared = DailyInfoService()

    private struct RateCache { let rates: [String: Double]; let at: Date }
    private struct WeatherCache { let text: String; let at: Date }
    private struct GeoPlace { let lat: Double; let lon: Double; let name: String }

    private var rateCache: [String: RateCache] = [:]
    private var weatherCache: [String: WeatherCache] = [:]
    private var ipPlace: GeoPlace?

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 3.5
        cfg.timeoutIntervalForResource = 4.0
        return URLSession(configuration: cfg)
    }()

    func currentLocation() async -> (name: String, lat: Double, lon: Double)? {
        guard let place = await resolvePlace(city: nil) else { return nil }
        return (name: place.name, lat: place.lat, lon: place.lon)
    }

    func answer(_ query: DailyInfoQuery) async -> String? {
        switch query {
        case .currency(let amount, let from, let to):
            return await fetchCurrency(amount: amount, from: from, to: to)
        case .weather(let city, let tomorrow):
            return await fetchWeather(city: city, tomorrow: tomorrow)
        }
    }

    private func fetchCurrency(amount: Double, from: String, to: String) async -> String? {
        let now = Date()
        if let hit = rateCache[from], now.timeIntervalSince(hit.at) < 1800, let rate = hit.rates[to] {
            return DailyInfoQuery.formatCurrency(amount: amount, from: from, to: to, rate: rate)
        }
        guard let url = URL(string: "https://open.er-api.com/v6/latest/\(from)") else { return nil }
        guard let (data, resp) = try? await session.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rates = json["rates"] as? [String: Double],
              let rate = rates[to] else { return nil }
        rateCache[from] = RateCache(rates: rates, at: now)
        return DailyInfoQuery.formatCurrency(amount: amount, from: from, to: to, rate: rate)
    }

    private func fetchWeather(city: String?, tomorrow: Bool) async -> String? {
        let key = "\(city?.lowercased() ?? "here")|\(tomorrow ? "1" : "0")"
        let now = Date()
        if let hit = weatherCache[key], now.timeIntervalSince(hit.at) < 600 {
            return hit.text
        }
        guard let place = await resolvePlace(city: city) else { return nil }
        let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=\(place.lat)&longitude=\(place.lon)&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,weather_code&timezone=auto&forecast_days=2"
        guard let url = URL(string: urlStr),
              let (data, resp) = try? await session.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let text: String
        if tomorrow,
           let daily = json["daily"] as? [String: Any],
           let highs = daily["temperature_2m_max"] as? [Double], highs.count > 1,
           let lows = daily["temperature_2m_min"] as? [Double], lows.count > 1,
           let codes = daily["weather_code"] as? [Int], codes.count > 1 {
            let desc = DailyInfoQuery.weatherDescription(wmoCode: codes[1])
            text = "Tomorrow in \(place.name): \(desc), high of \(Int(round(highs[1])))°C and low of \(Int(round(lows[1])))°C."
        } else if let current = json["current"] as? [String: Any],
                  let temp = current["temperature_2m"] as? Double,
                  let code = current["weather_code"] as? Int {
            let desc = DailyInfoQuery.weatherDescription(wmoCode: code)
            text = "It's currently \(Int(round(temp)))°C and \(desc) in \(place.name)."
        } else {
            return nil
        }

        weatherCache[key] = WeatherCache(text: text, at: now)
        return text
    }

    private func resolvePlace(city: String?) async -> GeoPlace? {
        if let city, !city.isEmpty {
            guard let encoded = city.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=1&language=en&format=json"),
                  let (data, resp) = try? await session.data(from: url),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]],
                  let first = results.first,
                  let lat = first["latitude"] as? Double,
                  let lon = first["longitude"] as? Double,
                  let name = first["name"] as? String else { return nil }
            return GeoPlace(lat: lat, lon: lon, name: name)
        }
        if let ipPlace { return ipPlace }
        guard let url = URL(string: "https://ipwho.is/"),
              let (data, resp) = try? await session.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["success"] as? Bool) == true,
              let lat = json["latitude"] as? Double,
              let lon = json["longitude"] as? Double,
              let name = json["city"] as? String, !name.isEmpty else { return nil }
        let place = GeoPlace(lat: lat, lon: lon, name: name)
        ipPlace = place
        return place
    }
}
