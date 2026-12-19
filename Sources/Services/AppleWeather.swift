import Foundation

/// Runs the "Daydeck 天氣" shortcut, which asks Apple Weather about the place it is given.
enum AppleWeather {
    static let shortcut = "Daydeck 天氣"

    struct Problem: LocalizedError { let errorDescription: String? }

    static func report(for place: String) async -> Result<WeatherStore.Report, Error> {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("daydeck-weather-\(UUID().uuidString)")
        let input = folder.appendingPathComponent("place.txt"), output = folder.appendingPathComponent("weather.txt")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try place.write(to: input, atomically: true, encoding: .utf8)
        } catch { return .failure(error) }
        let result = await command(["run", shortcut, "--input-path", input.path, "--output-path", output.path,
                                    "--output-type", "public.utf8-plain-text"], timeout: 45)
        guard result.ok else {
            return .failure(Problem(errorDescription: L("Apple 天氣還沒接上，先用其他來源。\(result.message)")))
        }
        guard let text = try? String(contentsOf: output, encoding: .utf8), let report = parse(text, now: Date()) else {
            return .failure(Problem(errorDescription: L("捷徑有執行，但沒有傳回天氣，先用其他來源。")))
        }
        return .success(report)
    }

    /// The shortcut writes one "key=value" per line, formatted in the user's own language and units.
    static func parse(_ text: String, now: Date) -> WeatherStore.Report? {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let mark = line.firstIndex(of: "=") else { continue }
            values[String(line[..<mark])] = line[line.index(after: mark)...].trimmingCharacters(in: .whitespaces)
        }
        func number(_ key: String) -> Double? {
            guard let value = values[key]?.replacingOccurrences(of: "\u{2212}", with: "-"),
                  let range = value.range(of: #"-?\d+(\.\d+)?"#, options: .regularExpression) else { return nil }
            return Double(value[range])
        }
        guard let temperature = number("temperature") else { return nil }
        let condition = values["condition"] ?? ""
        let rain = number("rain").map { values["rain"]?.contains("%") == true || $0 > 1 ? $0 : $0 * 100 }
        let hour = Calendar.current.component(.hour, from: now)
        return .init(temperature: temperature, high: number("high"), low: number("low"), rain: rain.map { Int($0.rounded()) },
                     summary: condition.isEmpty ? L("天氣") : condition, symbol: symbol(condition, day: (6..<18).contains(hour)),
                     source: L("Apple 天氣"), fetched: now)
    }

    static func symbol(_ condition: String, day: Bool) -> String {
        let text = condition.lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        if has("雷", "thunder", "storm") { return "cloud.bolt.rain.fill" }
        if has("雪", "冰", "霰", "snow", "sleet", "hail", "flurries") { return "cloud.snow.fill" }
        if has("毛毛雨", "細雨", "drizzle") { return "cloud.drizzle.fill" }
        if has("大雨", "豪雨", "heavy rain") { return "cloud.heavyrain.fill" }
        if has("雨", "rain", "showers") { return "cloud.rain.fill" }
        if has("霧", "霾", "fog", "haze", "smoke") { return "cloud.fog.fill" }
        if has("風", "wind", "breez") { return "wind" }
        if has("陰", "overcast") { return "cloud.fill" }
        if has("局部", "時晴", "晴時", "大致晴", "partly", "mostly clear", "mostly sunny") { return day ? "cloud.sun.fill" : "cloud.moon.fill" }
        if has("晴", "clear", "sunny") { return day ? "sun.max.fill" : "moon.stars.fill" }
        return "cloud.fill"
    }

    static func command(_ arguments: [String], timeout: TimeInterval) async -> (ok: Bool, message: String) {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                let errors = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                process.arguments = arguments
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = FileHandle.nullDevice
                process.standardError = errors
                do { try process.run() } catch { done.resume(returning: (false, error.localizedDescription)); return }
                // A permission prompt can keep the shortcut waiting. Give up and try again at the next refresh.
                let stop = DispatchWorkItem { process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
                let data = errors.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                stop.cancel()
                let message = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
                done.resume(returning: (process.terminationStatus == 0, process.terminationReason == .uncaughtSignal ? L("等待逾時。") : message))
            }
        }
    }
}
