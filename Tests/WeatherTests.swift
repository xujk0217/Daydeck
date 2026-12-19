import Foundation
@main @MainActor struct Verify {
    static func main() async {
        let now = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: Date())!
        let a = AppleWeather.parse("temperature=18.4°C\ncondition=大致多雲\nhigh=21°C\nlow=−2°C\nrain=30%\nplace=三峽區\n", now: now)!
        precondition(a.temperature == 18.4 && a.high == 21 && a.low == -2 && a.rain == 30 && a.source == "Apple 天氣" && a.symbol == "cloud.fill")
        precondition(AppleWeather.parse("temperature=20\nrain=0.35", now: now)!.rain == 35)
        precondition(AppleWeather.parse("temperature=20\nrain=0", now: now)!.rain == 0)
        precondition(AppleWeather.parse("temperature=\ncondition=晴", now: now) == nil && AppleWeather.parse("", now: now) == nil)
        for (t, s) in [("晴", "moon.stars.fill"), ("晴時多雲", "cloud.moon.fill"), ("雷陣雨", "cloud.bolt.rain.fill"), ("Partly Cloudy", "cloud.moon.fill"), ("陣雨", "cloud.rain.fill"), ("陰短暫陣雨", "cloud.rain.fill"), ("陰時多雲", "cloud.fill"), ("多雲時晴", "cloud.moon.fill")] { precondition(AppleWeather.symbol(t, day: false) == s, t) }
        print("PASS: Apple weather parsing")
        func old(_ seconds: Double) -> String? { AppleWeather.parse("temperature=20", now: now.addingTimeInterval(-seconds))!.age(at: now) }
        precondition(old(600) == nil && old(7200) == "21:00" && old(90_000)!.hasSuffix(" 22:00") && old(90_000)!.contains("/"), "\(String(describing: old(90_000)))")
        precondition(CWAWeather.county(of: "台灣台北市大安區") == "臺北市" && CWAWeather.county(of: "日本東京都") == nil)
        do { _ = try CWAWeather.parse(current: "<html>", forecast: "", county: "65", town: "6500100", now: now); preconditionFailure() } catch {}
        let current = "var GT = {\n\t'6500100':{'C_T':'21','C_AT':'23','Sunrise':'06:34','Sunset':'17:09'},\n\t'6500900':{'C_T':'18','Sunrise':'06:34','Sunset':'17:09'}\n};"
        let forecast = "var T = {\n    '63':[\n        {'Temp':{'C':{'L':'1','H':'2'}},'PoP':'9','Wx':'晴'}\n    ],\n    '65':[\n        {'TimeRange':'a','Temp':{'C':{'L':'20','H':'22'},'F':{'L':'68','H':'72'}},'PoP':'60','Wx':'陰短暫陣雨'},\n        {'Temp':{'C':{'L':'5','H':'6'}},'PoP':'0','Wx':'晴'}\n    ]\n};"
        let towns = "var Info_Town = {\n    '65':[\n        {'ID':'6500100','Name':{'C':'板橋區','E':'x'}},\n        {'ID':'6500900','Name':{'C':'三峽區','E':'y'}}\n    ]\n};"
        precondition(CWAWeather.town(named: "三峽區", county: "65", in: towns) == "6500900" && CWAWeather.town(named: "不存在", county: "65", in: towns) == nil)
        let sanxia = try! CWAWeather.parse(current: current, forecast: forecast, county: "65", town: "6500900", now: now)
        precondition(sanxia.temperature == 18 && sanxia.low == 18 && sanxia.high == 22 && sanxia.rain == 60 && sanxia.summary == "陰短暫陣雨" && sanxia.symbol == "cloud.rain.fill")
        print("PASS: Taiwan forecast parsing")
    }
}
