import AppKit
import Combine
import MapKit

/// Reads Apple Weather through a shortcut the user adds, because WeatherKit itself needs a paid developer signature.
/// Otherwise Taiwan comes from the Central Weather Administration and everywhere else from Open-Meteo.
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

        /// When this was read, once it is older than a normal refresh. Includes the date if that was not today.
        func age(at now: Date) -> String? {
            guard now.timeIntervalSince(fetched) > 1_500 else { return nil }
            let time = fetched.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "en_GB")))
            if Calendar.current.isDate(fetched, inSameDayAs: now) { return time }
            return fetched.formatted(.dateTime.month(.defaultDigits).day().locale(AppLanguage.locale)) + " " + time
        }
    }

    static let counties = ["臺北市", "新北市", "基隆市", "桃園市", "新竹市", "新竹縣", "苗栗縣", "臺中市", "彰化縣", "南投縣", "雲林縣",
                           "嘉義市", "嘉義縣", "臺南市", "高雄市", "屏東縣", "宜蘭縣", "花蓮縣", "臺東縣", "澎湖縣", "金門縣", "連江縣"]

    @Published private(set) var place: Place?
    @Published private(set) var report: Report?
    @Published private(set) var error: String?
    /// Set once the user asks for Apple Weather. The other sources still cover a failed reading.
    @Published private(set) var usesApple = UserDefaults.standard.bool(forKey: "daydeck.weather.apple")
    @Published private(set) var appleNote: String?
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
        place = value
        report = nil
        error = nil
        lastAttempt = nil
        UserDefaults.standard.removeObject(forKey: Self.lastKey)
        UserDefaults.standard.set(value.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
        Task { await refresh() }
    }

    func useApple(_ on: Bool) {
        usesApple = on
        appleNote = nil
        UserDefaults.standard.set(on, forKey: "daydeck.weather.apple")
        reload()
    }

    func reload() {
        lastAttempt = nil
        Task { await refresh() }
    }

    /// Signs the bundled shortcut with the user's own iCloud account and hands it to Shortcuts, which asks before adding it.
    func addAppleShortcut() async {
        appleNote = L("正在準備捷徑…")
        guard let source = Bundle.main.url(forResource: "AppleWeather", withExtension: "shortcut") else { appleNote = L("App 裡找不到捷徑檔。"); return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let signed = folder.appendingPathComponent("\(AppleWeather.shortcut).shortcut")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let result = await AppleWeather.command(["sign", "--mode", "anyone", "--input", source.path, "--output", signed.path], timeout: 60)
        guard result.ok, FileManager.default.fileExists(atPath: signed.path) else {
            appleNote = L("無法簽署捷徑。請確認已登入 iCloud。\(result.message)")
            return
        }
        NSWorkspace.shared.open(signed)
        appleNote = L("請在「捷徑」按「加入捷徑」，再回來按「測試」。")
    }

    /// Safe to call often. Fetches at most every 15 minutes, or every 2 minutes after a failure.
    func refresh() async {
        guard let place, !refreshing else { return }
        if let lastAttempt, Date().timeIntervalSince(lastAttempt) < (error == nil ? 900 : 120) { return }
        lastAttempt = Date()
        refreshing = true
        defer {
            refreshing = false
            // The place changed while this was loading, so fetch again for the new one.
            if place != self.place { reload() }
        }
        if usesApple {
            switch await AppleWeather.report(for: place.fullName) {
            case .success(let next):
                guard place == self.place else { return }
                show(next)
                appleNote = nil
                return
            case .failure(let problem):
                appleNote = problem.localizedDescription
            }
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
                let temperature_2m_max: [Double]; let temperature_2m_min: [Double]; let precipitation_probability_max: [Int?]
            }
            let current: Current
            let daily: Daily
        }
        let reply: Reply = try await get("https://api.open-meteo.com/v1/forecast", [
            "latitude": String(format: "%.2f", place.latitude), "longitude": String(format: "%.2f", place.longitude),
            "current": "temperature_2m,weather_code,is_day",
            "daily": "temperature_2m_max,temperature_2m_min,precipitation_probability_max",
            "timezone": "auto", "forecast_days": "1"
        ])
        guard let high = reply.daily.temperature_2m_max.first, let low = reply.daily.temperature_2m_min.first else {
            throw URLError(.cannotParseResponse)
        }
        return Report(temperature: reply.current.temperature_2m, high: high, low: low,
                      rain: reply.daily.precipitation_probability_max.first ?? nil,
                      summary: Self.summary(reply.current.weather_code),
                      symbol: Self.symbol(reply.current.weather_code, day: reply.current.is_day == 1), source: "Open-Meteo", fetched: Date())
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
