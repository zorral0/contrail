import FlightCore
import Foundation
import SwiftUI

/// Forecast for an airport at a given time, from Open-Meteo. Sends only the airport's location.
struct Forecast: Equatable {
    let celsius: Double, text: String, icon: String

    static func fetch(_ a: Airport, at date: Date) async -> Forecast? {
        guard (-3600...(14 * 86_400)).contains(date.timeIntervalSinceNow) else { return nil }
        var u = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        u.queryItems = [.init(name: "latitude", value: String(a.latitude)), .init(name: "longitude", value: String(a.longitude)), .init(name: "hourly", value: "temperature_2m,weather_code,is_day"), .init(name: "timeformat", value: "unixtime"), .init(name: "forecast_days", value: "16")]
        struct Reply: Decodable { struct Hourly: Decodable { let time: [Double]; let temperature_2m: [Double?]; let weather_code: [Int?]; let is_day: [Int?] }; let hourly: Hourly }
        guard let (data, r) = try? await URLSession.shared.data(from: u.url!), (r as? HTTPURLResponse)?.statusCode == 200, let h = try? JSONDecoder().decode(Reply.self, from: data).hourly else { return nil }
        let t = date.timeIntervalSince1970
        guard let i = h.time.indices.min(by: { abs(h.time[$0] - t) < abs(h.time[$1] - t) }), abs(h.time[i] - t) < 5400, i < h.temperature_2m.count, i < h.weather_code.count, let c = h.temperature_2m[i], let code = h.weather_code[i] else { return nil }
        let day = i < h.is_day.count ? h.is_day[i] != 0 : true
        let (text, icon): (String, String) = switch code {
        case 0: ("Clear", day ? "sun.max.fill" : "moon.stars.fill")
        case 1, 2: ("Partly cloudy", day ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: ("Cloudy", "cloud.fill")
        case 45, 48: ("Fog", "cloud.fog.fill")
        case 51...57: ("Drizzle", "cloud.drizzle.fill")
        case 61...67, 80...82: ("Rain", "cloud.rain.fill")
        case 71...77, 85, 86: ("Snow", "cloud.snow.fill")
        case 95...: ("Thunderstorms", "cloud.bolt.rain.fill")
        default: ("Cloudy", "cloud.fill")
        }
        return Forecast(celsius: c, text: text, icon: icon)
    }
    var temperature: String { Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(.measurement(width: .narrow, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0)))).replacingOccurrences(of: #"^[-−]0(?=\D)"#, with: "0", options: .regularExpression) }
}

struct WeatherIcon: View {
    let name: String, size: CGFloat
    var body: some View {
        let cloud = Color(0x9AA5B4, 0xEFEFF2), sun = Color(0xF0A000, 0xFFC02E), moon = Color(0x6E6AB8, 0xC9C6F2), rain = Color(0x2F86E0, 0x6FB4FF)
        Image(systemName: name).symbolRenderingMode(.palette).font(.system(size: size))
            .foregroundStyle(name.hasPrefix("sun") ? sun : name.hasPrefix("moon") ? moon : cloud, name.contains("sun") ? sun : name.contains("moon") ? moon : name.contains("bolt") ? sun : rain, rain)
    }
}
