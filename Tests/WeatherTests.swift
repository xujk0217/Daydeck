import Foundation
@main @MainActor struct Verify {
    static func main() async {
        let now = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: Date())!
        for (t, s) in [("晴", "moon.stars.fill"), ("晴時多雲", "cloud.moon.fill"), ("雷陣雨", "cloud.bolt.rain.fill"), ("Partly Cloudy", "cloud.moon.fill"), ("陣雨", "cloud.rain.fill"), ("陰短暫陣雨", "cloud.rain.fill"), ("陰時多雲", "cloud.fill"), ("多雲時晴", "cloud.moon.fill")] { precondition(WeatherSymbol.named(t, day: false) == s, t) }
        // Hourly by itself, half-hourly by hand, two minutes after a failure.
        do {
            let t = Date()
            func free(_ read: Double?, attempt: Double? = nil, failed: Bool = false, manual: Bool = false) -> Bool {
                WeatherStore.wait(read: read.map { t.addingTimeInterval(-$0) }, attempt: attempt.map { t.addingTimeInterval(-$0) }, failed: failed, manual: manual, now: t) == nil
            }
            precondition(free(nil) && !free(3_590) && free(3_600) && !free(1_790, manual: true) && free(1_800, manual: true))
            precondition(!free(nil, attempt: 60, failed: true) && free(nil, attempt: 120, failed: true))
            precondition(!free(4_000, attempt: 60, failed: true) && free(4_000, attempt: 130, failed: true) && !free(4_000, attempt: 60, failed: true, manual: true))
            precondition(free(-600), "a reading from the future, after the clock was set back, blocks nothing")
        }
        print("PASS: weather pictures")
        func old(_ seconds: Double) -> String? { WeatherStore.Report(temperature: 20, high: nil, low: nil, rain: nil, summary: "", symbol: "", source: "", fetched: now.addingTimeInterval(-seconds)).age(at: now) }
        precondition(old(600) == nil && old(7200) == "21:00" && old(90_000)!.hasSuffix(" 22:00") && old(90_000)!.contains("/"), "\(String(describing: old(90_000)))")
        precondition(CWAWeather.county(of: "台灣台北市大安區") == "臺北市" && CWAWeather.county(of: "日本東京都") == nil)
        do { _ = try CWAWeather.parse(current: "<html>", forecast: "", county: "65", town: "6500100", now: now); preconditionFailure() } catch {}
        let current = "var GT = {\n\t'6500100':{'C_T':'21','C_AT':'23','Sunrise':'06:34','Sunset':'17:09'},\n\t'6500900':{'C_T':'18','Sunrise':'06:34','Sunset':'17:09'}\n};"
        let forecast = "var T = {\n    '63':[\n        {'Temp':{'C':{'L':'1','H':'2'}},'PoP':'9','Wx':'晴'}\n    ],\n    '65':[\n        {'TimeRange':'a','Temp':{'C':{'L':'20','H':'22'},'F':{'L':'68','H':'72'}},'PoP':'60','Wx':'陰短暫陣雨'},\n        {'Temp':{'C':{'L':'5','H':'6'}},'PoP':'0','Wx':'晴'}\n    ]\n};"
        let towns = "var Info_Town = {\n    '65':[\n        {'ID':'6500100','Name':{'C':'板橋區','E':'x'}},\n        {'ID':'6500900','Name':{'C':'三峽區','E':'y'}}\n    ]\n};"
        precondition(CWAWeather.town(named: "三峽區", county: "65", in: towns) == "6500900" && CWAWeather.town(named: "不存在", county: "65", in: towns) == nil)
        let sanxia = try! CWAWeather.parse(current: current, forecast: forecast, county: "65", town: "6500900", now: now)
        precondition(sanxia.temperature == 18 && sanxia.low == 18 && sanxia.high == 22 && sanxia.rain == 60 && sanxia.summary == "陰短暫陣雨" && sanxia.symbol == "cloud.rain.fill")
        let week = """
        var TableData_Week = {
            '65':[
                {'date':'2026/12/19','time':'18:00','Temp':{'C':{'L':'17','H':'21'},'F':{'L':'63','H':'70'}},'Wx_Icon':'14','Wx':'陰陣雨'},
                {'date':'2026/12/20','time':'06:00','Temp':{'C':{'L':'15','H':'19'},'F':{'L':'59','H':'63'}},'Wx_Icon':'14','Wx':'多雲'},
                {'date':'2026/12/20','time':'18:00','Temp':{'C':{'L':'12','H':'16'},'F':{'L':'57','H':'59'}},'Wx_Icon':'11','Wx':'陰短暫雨'}
            ]
        };
        """
        let days = CWAWeather.days(in: week, county: "65")
        precondition(days.count == 2 && days[0].summary == "陰陣雨" && days[1].summary == "多雲" && days[1].high == 19 && days[1].low == 12, "\(days)")
        precondition(TaskDate.string(days[1].date) == "2026-12-20" && CWAWeather.days(in: week, county: "63").isEmpty && CWAWeather.days(in: "", county: "65").isEmpty)
        // Midnight of the 20th in Tokyo, New York and Auckland, read from any Mac.
        for (stamp, longitude) in [("2026-12-19T15:00:00Z", 139.7), ("2026-12-20T05:00:00Z", -74.0), ("2026-12-19T11:00:00Z", 174.8)] {
            precondition(TaskDate.string(AppleWeather.localDay(ISO8601DateFormatter().date(from: stamp)!, longitude: longitude)) == "2026-12-20", stamp)
        }
        // A reading saved by an earlier version has no days and must still load.
        let old = #"{"temperature":20,"summary":"x","symbol":"y","source":"z","fetched":0}"#
        precondition((try? JSONDecoder().decode(WeatherStore.Report.self, from: Data(old.utf8)))?.days == nil && (try? JSONDecoder().decode(WeatherStore.Report.self, from: Data(old.utf8))) != nil)
        precondition(!AppleWeather.isAllowed, "a plain program has no entitlement")
        print("PASS: Taiwan forecast parsing")
    }
}
