import Foundation

/// Taiwan's Central Weather Administration. Reads the same public files its own website shows:
/// the current temperature of one town and the county's forecast for the present period.
enum CWAWeather {
    /// County code and the town its website uses to stand for the whole county.
    private static let counties: [String: (code: String, town: String)] = [
        "基隆市": ("10017", "1001701"), "臺北市": ("63", "6300200"), "新北市": ("65", "6500100"), "桃園市": ("68", "6800100"),
        "新竹市": ("10018", "1001802"), "新竹縣": ("10004", "1000401"), "苗栗縣": ("10005", "1000501"), "臺中市": ("66", "6600400"),
        "彰化縣": ("10007", "1000701"), "南投縣": ("10008", "1000801"), "雲林縣": ("10009", "1000901"), "嘉義市": ("10020", "1002001"),
        "嘉義縣": ("10010", "1001001"), "臺南市": ("67", "6703600"), "高雄市": ("64", "6400800"), "屏東縣": ("10013", "1001301"),
        "宜蘭縣": ("10002", "1000201"), "花蓮縣": ("10015", "1001501"), "臺東縣": ("10014", "1001401"), "澎湖縣": ("10016", "1001601"),
        "金門縣": ("09020", "0902001"), "連江縣": ("09007", "0900701")
    ]

    static func county(of place: String) -> String? {
        let name = place.replacingOccurrences(of: "台", with: "臺")
        return counties.keys.first { name.contains($0) }
    }

    /// Nil for places outside Taiwan.
    static func report(for place: String) async throws -> WeatherStore.Report? {
        guard let name = county(of: place), let county = counties[name] else { return nil }
        async let current = text("GT/TableData_GT_T_\(county.code).js")
        async let forecast = text("TableData_36hr_County_\(AppLanguage.isChinese ? "C" : "E").js")
        async let towns = text("info/Info_Town.js")
        async let week = text("week/TableData_Week_County_\(AppLanguage.isChinese ? "C" : "E").js")
        let rest = place.replacingOccurrences(of: "台", with: "臺").components(separatedBy: name).last ?? ""
        let town = (try? await towns).flatMap { self.town(named: rest, county: county.code, in: $0) } ?? county.town
        var report = try await parse(current: current, forecast: forecast, county: county.code, town: town, now: Date())
        // The week is a bonus. Today's weather still shows without it.
        report.days = (try? await week).map { days(in: $0, county: county.code) }
        return report
    }

    static func town(named name: String, county: String, in text: String) -> String? {
        guard !name.isEmpty, let block = capture("'\(county)':\\s*\\[(.*?)\\n\\s*\\]", in: text) else { return nil }
        return capture("'ID':'(\\d+)','Name':\\{'C':'\(NSRegularExpression.escapedPattern(for: name))'", in: block)
    }

    static func parse(current: String, forecast: String, county: String, town: String, now: Date) throws -> WeatherStore.Report {
        guard let row = capture("'\(town)':\\s*\\{([^}]*)\\}", in: current), let temperature = field("C_T", in: row).flatMap(Double.init),
              let block = capture("'\(county)':\\s*\\[(.*?)\\n\\s*\\]", in: forecast),
              let period = block.split(separator: "\n").first(where: { $0.contains("'Wx'") }).map(String.init),
              let condition = field("Wx", in: period), !condition.isEmpty else { throw URLError(.cannotParseResponse) }
        let range = capture("'C':\\{([^}]*)\\}", in: period) ?? ""
        let clock = Calendar.current.dateComponents([.hour, .minute], from: now)
        let minute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        func minutes(_ key: String, _ fallback: Int) -> Int {
            let parts = (field(key, in: row) ?? "").split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 ? parts[0] * 60 + parts[1] : fallback
        }
        let day = (minutes("Sunrise", 360)..<max(minutes("Sunset", 1080), 361)).contains(minute)
        // The measured temperature may already lie outside the forecast range.
        let high = field("H", in: range).flatMap(Double.init).map { max($0, temperature) }
        let low = field("L", in: range).flatMap(Double.init).map { min($0, temperature) }
        return .init(temperature: temperature, high: high, low: low, rain: field("PoP", in: period).flatMap { Int($0) },
                     summary: condition, symbol: WeatherSymbol.named(condition, day: day), source: L("中央氣象署"), fetched: now)
    }

    /// Two rows a day, for daytime and night. The daytime one names the day, and both give its range.
    static func days(in text: String, county: String) -> [WeatherStore.Day] {
        guard let block = capture("'\(county)':\\s*\\[(.*?)\\n\\s*\\]", in: text) else { return [] }
        var order: [String] = []
        var found: [String: (high: Double, low: Double, summary: String)] = [:]
        for line in block.split(separator: "\n").map(String.init) {
            guard let date = field("date", in: line), let summary = field("Wx", in: line), let range = capture("'C':\\{([^}]*)\\}", in: line),
                  let high = field("H", in: range).flatMap(Double.init), let low = field("L", in: range).flatMap(Double.init) else { continue }
            if let earlier = found[date] {
                found[date] = (max(earlier.high, high), min(earlier.low, low), earlier.summary)
            } else {
                order.append(date)
                found[date] = (high, low, summary)
            }
        }
        return order.prefix(7).compactMap { key in
            guard let date = TaskDate.day(key.replacingOccurrences(of: "/", with: "-")), let day = found[key] else { return nil }
            return .init(date: date, high: day.high, low: day.low, rain: nil, summary: day.summary, symbol: WeatherSymbol.named(day.summary, day: true))
        }
    }

    private static func field(_ key: String, in text: String) -> String? { capture("'\(key)':'([^']*)'", in: text) }

    private static func capture(_ pattern: String, in text: String) -> String? {
        guard let search = try? NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators),
              let match = search.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func text(_ path: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://www.cwa.gov.tw/Data/js/\(path)")!)
        request.timeoutInterval = 12
        request.cachePolicy = path.hasPrefix("info/") ? .returnCacheDataElseLoad : .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000 else { throw URLError(.badServerResponse) }
        return String(decoding: data, as: UTF8.self)
    }
}
