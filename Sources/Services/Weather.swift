import AppKit
import Combine
import MapKit

private let hourly: TimeInterval = 3_600

/// Apple Weather first, where the build is allowed to use it. Then the Central Weather Administration for Taiwan,
/// and Open-Meteo for everywhere else.
/// Places are looked up with Apple Maps.
@MainActor
final class WeatherStore: ObservableObject {
    struct Place: Codable, Equatable, Identifiable {
        let name: String
        let region: String
        let latitude: Double
        let longitude: Double
        var id: String { "\(latitude),\(longitude)" }
        var fullName: String { region + name }
        /// Taiwan's forecast is looked up by Chinese names. This is the one to show in another language.
        var display: String?
        var shownName: String { AppLanguage.isChinese ? name : display ?? localizedName(name) }
    }

    struct Day: Codable, Equatable, Identifiable {
        let date: Date
        let high: Double
        let low: Double
        let rain: Int?
        let summary: String
        let symbol: String
        var id: Date { date }
    }

    struct Report: Codable, Equatable {
        let temperature: Double
        let high: Double?
        let low: Double?
        let rain: Int?
        let summary: String
        let symbol: String
        /// Who measured it, as shown to the user.
        let source: String
        let fetched: Date
        /// Up to seven days, starting today. Optional, because readings saved by earlier versions have none.
        var days: [Day]?

        /// When this was read, once it is older than a normal refresh. Includes the date if that was not today.
        func age(at now: Date) -> String? {
            guard now.timeIntervalSince(fetched) > hourly + 300 else { return nil }
            let time = WeatherStore.clock(fetched)
            if Calendar.current.isDate(fetched, inSameDayAs: now) { return time }
            return fetched.formatted(.dateTime.month(.defaultDigits).day().locale(AppLanguage.locale)) + " " + time
        }
    }

    static let counties = ["臺北市", "新北市", "基隆市", "桃園市", "新竹市", "新竹縣", "苗栗縣", "臺中市", "彰化縣", "南投縣", "雲林縣",
                           "嘉義市", "嘉義縣", "臺南市", "高雄市", "屏東縣", "宜蘭縣", "花蓮縣", "臺東縣", "澎湖縣", "金門縣", "連江縣"]

    @Published private(set) var place: Place?
    @Published private(set) var report: Report?
    @Published private(set) var error: String?
    @Published private(set) var refreshing = false
    private var lastAttempt: Date?
    private static let key = "daydeck.weather.place"
    private static let lastKey = "daydeck.weather.last"

    init() {
        place = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
        // The last reading stays until a newer one arrives. Its time is shown once it is no longer fresh.
        if place != nil { report = UserDefaults.standard.data(forKey: Self.lastKey).flatMap { try? JSONDecoder().decode(Report.self, from: $0) } }
    }

    func select(_ value: Place?) {
        // Choosing the same place again is no reason to ask sooner.
        guard value != place else { return reload() }
        place = value
        report = nil
        error = nil
        lastAttempt = nil
        UserDefaults.standard.removeObject(forKey: Self.lastKey)
        UserDefaults.standard.set(value.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
        Task { await refresh() }
    }

    nonisolated static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "en_GB")))
    }

    /// Asks again on the user's behalf, at most every half hour.
    func reload() { Task { await refresh(manual: true) } }

    /// A reading saved by an earlier version has no forecast, so it does not hold back the first request.
    private var lastRead: Date? { report?.days == nil && lastAttempt == nil ? nil : report?.fetched }

    /// When the user may ask again. Nil when that is now.
    func nextReload(at now: Date) -> Date? {
        Self.wait(read: lastRead, attempt: lastAttempt, failed: error != nil, manual: true, now: now)
    }

    /// Nil when a request may go out. The saved reading counts too, so reopening the app does not ask sooner.
    nonisolated static func wait(read: Date?, attempt: Date?, failed: Bool, manual: Bool, now: Date) -> Date? {
        var next = Date.distantPast
        if let read, read <= now { next = read.addingTimeInterval(manual ? 1_800 : hourly) }
        // A failed request brought nothing, so it may be repeated sooner.
        if failed, let attempt, attempt <= now { next = max(manual ? .distantPast : next, attempt.addingTimeInterval(120)) }
        return next > now ? next : nil
    }

    /// Safe to call often. Asks once an hour, or every 2 minutes after a failure.
    func refresh(manual: Bool = false) async {
        guard let place, !refreshing else { return }
        guard Self.wait(read: lastRead, attempt: lastAttempt, failed: error != nil, manual: manual, now: Date()) == nil else { return }
        lastAttempt = Date()
        refreshing = true
        defer {
            refreshing = false
            // The place changed while this was loading, so fetch again for the new one.
            if place != self.place { Task { await refresh() } }
        }
        if AppleWeather.isAllowed, let next = try? await AppleWeather.report(latitude: place.latitude, longitude: place.longitude) {
            if place == self.place { show(next) }
            return
        }
        // Either service may be unreachable from some networks, so one failing is not the end.
        if let next = try? await CWAWeather.report(for: place.fullName) {
            if place == self.place { show(next) }
            return
        }
        do {
            let next = try await Self.report(for: place)
            guard place == self.place else { return }
            show(next)
        } catch {
            guard place == self.place else { return }
            self.error = L("暫時無法取得天氣。")
        }
    }

    private func show(_ next: Report) {
        report = next
        error = nil
        if let data = try? JSONEncoder().encode(next) { UserDefaults.standard.set(data, forKey: Self.lastKey) }
    }

    /// Finds counties, towns and districts. Names are kept in Traditional Chinese, which Taiwan's forecast needs.
    static func search(_ name: String) async throws -> [Place] {
        var found: [Place] = []
        func add(_ mark: CLPlacemark, display: String? = nil) {
            guard let spot = mark.location?.coordinate else { return }
            let place = Place(name: title(mark, joined: "") ?? mark.name ?? name, region: mark.country ?? "", latitude: spot.latitude, longitude: spot.longitude,
                              display: display)
            if !found.contains(where: { $0.fullName == place.fullName }) { found.append(place) }
        }
        var failure: Error?
        do {
            for mark in try await CLGeocoder().geocodeAddressString(name, in: nil, preferredLocale: Locale(identifier: "zh_TW")) {
                var display: String?
                if !AppLanguage.isChinese, let spot = mark.location {
                    let local = try? await CLGeocoder().reverseGeocodeLocation(spot, preferredLocale: AppLanguage.locale).first
                    // A reverse lookup is always as detailed as it can be. Leave out the town when only a county was asked for.
                    display = local.flatMap { title($0, joined: ", ", detailed: mark.locality != nil && mark.locality != mark.administrativeArea) }
                }
                add(mark, display: display)
            }
        } catch { if (error as? CLError)?.code != .geocodeFoundNoResult { failure = error } }
        if AppLanguage.isChinese {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = name
            request.resultTypes = .address
            for item in (try? await MKLocalSearch(request: request).start())?.mapItems.prefix(5) ?? [] { add(item.placemark) }
        }
        if found.isEmpty, let failure { throw failure }
        return found
    }

    /// County first in Chinese, town first in other languages.
    private static func title(_ mark: CLPlacemark, joined separator: String, detailed: Bool = true) -> String? {
        var parts: [String] = []
        for part in (detailed ? [mark.administrativeArea, mark.locality, mark.subLocality] : [mark.administrativeArea]).compactMap({ $0 }) where !parts.contains(part) { parts.append(part) }
        return parts.isEmpty ? nil : (separator.isEmpty ? parts : parts.reversed()).joined(separator: separator)
    }

    private static func report(for place: Place) async throws -> Report {
        struct Reply: Decodable {
            struct Current: Decodable { let temperature_2m: Double; let weather_code: Int; let is_day: Int }
            struct Daily: Decodable {
                let time: [String]; let weather_code: [Int]
                let temperature_2m_max: [Double]; let temperature_2m_min: [Double]; let precipitation_probability_max: [Int?]
            }
            let current: Current
            let daily: Daily
        }
        let reply: Reply = try await get("https://api.open-meteo.com/v1/forecast", [
            "latitude": String(format: "%.2f", place.latitude), "longitude": String(format: "%.2f", place.longitude),
            "current": "temperature_2m,weather_code,is_day",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
            "timezone": "auto", "forecast_days": "7"
        ])
        let daily = reply.daily
        let count = [daily.time.count, daily.weather_code.count, daily.temperature_2m_max.count, daily.temperature_2m_min.count, daily.precipitation_probability_max.count].min() ?? 0
        let days = (0..<count).compactMap { index in
            TaskDate.day(daily.time[index]).map { date in
                Day(date: date, high: daily.temperature_2m_max[index], low: daily.temperature_2m_min[index], rain: daily.precipitation_probability_max[index],
                    summary: summary(daily.weather_code[index]), symbol: symbol(daily.weather_code[index], day: true))
            }
        }
        guard let today = days.first else { throw URLError(.cannotParseResponse) }
        return Report(temperature: reply.current.temperature_2m, high: today.high, low: today.low, rain: today.rain, summary: summary(reply.current.weather_code),
                      symbol: symbol(reply.current.weather_code, day: reply.current.is_day == 1), source: "Open-Meteo", fetched: Date(), days: days)
    }

    private static func summary(_ code: Int) -> String {
        switch code {
        case 0: L("晴")
        case 1, 2: L("多雲時晴")
        case 3: L("陰")
        case 45, 48: L("霧")
        case 51...57: L("毛毛雨")
        case 61...67: L("雨")
        case 71...77, 85, 86: L("雪")
        case 80...82: L("陣雨")
        case 95...99: L("雷雨")
        default: L("天氣")
        }
    }

    private static func symbol(_ code: Int, day: Bool) -> String {
        switch code {
        case 0: day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 80...82: "cloud.heavyrain.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    private static func get<Reply: Decodable>(_ address: String, _ query: [String: String]) async throws -> Reply {
        var parts = URLComponents(string: address)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: parts.url!)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Reply.self, from: data)
    }

    static func openAppleWeather() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.weather") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}
