import AppKit

enum WeatherSymbol {
    static func filled(_ name: String) -> String {
        NSImage(systemSymbolName: name + ".fill", accessibilityDescription: nil) == nil ? name : name + ".fill"
    }

    /// Picks a picture for a forecast written in words, in Chinese or English.
    static func named(_ condition: String, day: Bool) -> String {
        let text = condition.lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        if has("雷", "thunder", "storm") { return "cloud.bolt.rain.fill" }
        if has("雪", "冰", "霰", "snow", "sleet", "hail", "flurries") { return "cloud.snow.fill" }
        if has("毛毛雨", "細雨", "drizzle") { return "cloud.drizzle.fill" }
        if has("大雨", "豪雨", "heavy rain") { return "cloud.heavyrain.fill" }
        if has("雨", "rain", "showers") { return "cloud.rain.fill" }
        if has("霧", "霾", "fog", "haze", "smoke") { return "cloud.fog.fill" }
        if has("風", "wind", "breez") { return "wind" }
        if has("局部", "時晴", "晴時", "大致晴", "partly", "mostly clear", "mostly sunny") { return day ? "cloud.sun.fill" : "cloud.moon.fill" }
        if has("陰", "overcast") { return "cloud.fill" }
        if has("晴", "clear", "sunny") { return day ? "sun.max.fill" : "moon.stars.fill" }
        return "cloud.fill"
    }
}
