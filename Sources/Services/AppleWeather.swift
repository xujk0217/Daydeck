import CoreLocation
import Security
import WeatherKit

/// Apple Weather. Needs a build whose provisioning profile allows WeatherKit. Others skip it and use the next source.
enum AppleWeather {
    static let legal = URL(string: "https://developer.apple.com/weatherkit/data-source-attribution/")!

    /// Asking without the entitlement only produces an error after a delay, so look first.
    static let isAllowed: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.weatherkit" as CFString, nil) as? Bool == true
    }()

    static func report(latitude: Double, longitude: Double) async throws -> WeatherStore.Report {
        let (current, daily) = try await WeatherService.shared.weather(for: CLLocation(latitude: latitude, longitude: longitude), including: .current, .daily)
        let days = daily.forecast.prefix(7).map { day in
            WeatherStore.Day(date: localDay(day.date, longitude: longitude), high: day.highTemperature.converted(to: .celsius).value,
                             low: day.lowTemperature.converted(to: .celsius).value, rain: Int((day.precipitationChance * 100).rounded()),
                             summary: day.condition.description, symbol: WeatherSymbol.filled(day.symbolName))
        }
        guard let today = days.first else { throw URLError(.cannotParseResponse) }
        return .init(temperature: current.temperature.converted(to: .celsius).value, high: today.high, low: today.low, rain: today.rain,
                     summary: current.condition.description, symbol: WeatherSymbol.filled(current.symbolName), source: L("Apple 天氣"), fetched: Date(), days: days)
    }

    /// Days start at midnight of the place. Noon there, shifted by its longitude, falls on the right date wherever this Mac is.
    static func localDay(_ midnight: Date, longitude: Double) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let parts = utc.dateComponents([.year, .month, .day], from: midnight.addingTimeInterval(43_200 + (longitude / 15).rounded() * 3600))
        return Calendar.current.date(from: parts) ?? midnight
    }
}
