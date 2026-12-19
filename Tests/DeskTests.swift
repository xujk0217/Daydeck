import Foundation
@main struct Verify {
    static func main() async {
        let b = DeskReadings.parseBatteries("Now drawing from 'AC Power'\n -InternalBattery-0 (id=37093475)\t100%; charged; 0:00 remaining present: true\n -My (Big) Mouse (id=5)\t15%; discharging present: true\n -LIFT (id=50271130)\t85%; \n")
        precondition(b.map(\.name) == ["這台 Mac", "My (Big) Mouse", "LIFT"] && b.map(\.percent) == [100, 15, 85] && b.map(\.charging) == [true, false, false])
        let l = DeskReadings.parseLoads("  12  45.3 102400 Google Chrome He\n 9 1.0 10 x\n")
        precondition(l.count == 2 && l[0].name == "Google Chrome He" && l[0].cpu == 45.3 && l[0].memory == 102400 * 1024)
        let now = Date()
        let w = AIUsage.Window(minutes: 300, used: 60, resets: now.addingTimeInterval(9000))
        precondition(abs(w.full(at: now)!.timeIntervalSince(now) - 6000) < 1 && w.percent(at: now.addingTimeInterval(9001)) == 0)
        precondition(AIUsage.Window(minutes: 300, used: 10, resets: now.addingTimeInterval(600)).full(at: now) == nil)
        // Synthetic logs: duplicates, a half-written line, yesterday's rows, empty quota after a real one.
        let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"]!).appendingPathComponent(UUID().uuidString)
        let cx = home.appendingPathComponent("cx/a"), cl = home.appendingPathComponent("cl/p")
        for d in [cx, cl] { try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let t = f.string(from: now), y = f.string(from: now.addingTimeInterval(-90000))
        func cod(_ s: String, _ total: Int, _ last: Int, _ lim: String) -> String { "{\"timestamp\":\"\(s)\",\"payload\":{\"type\":\"token_count\",\"rate_limits\":{\"primary\":\(lim)},\"info\":{\"total_token_usage\":{\"total_tokens\":\(total)},\"last_token_usage\":{\"total_tokens\":\(last),\"cached_input_tokens\":10}}}}\n" }
        let real = "{\"used_percent\":42.5,\"window_minutes\":300,\"resets_at\":\(Int(now.timeIntervalSince1970) + 500)}"
        let file = cx.appendingPathComponent("r.jsonl")
        try! (cod(y, 100, 100, "null") + cod(t, 200, 110, real) + cod(t, 200, 110, "null")).write(to: file, atomically: false, encoding: .utf8)
        func cla(_ id: String, _ s: String) -> String { "{\"type\":\"assistant\",\"timestamp\":\"\(s)\",\"message\":{\"id\":\"\(id)\",\"usage\":{\"input_tokens\":1,\"cache_creation_input_tokens\":2,\"cache_read_input_tokens\":999,\"output_tokens\":4}}}\n" }
        let one = cl.appendingPathComponent("1.jsonl"), partial = cla("c", t)
        try! (cla("a", t) + cla("a", t) + cla("z", y) + String(partial.prefix(60))).write(to: one, atomically: false, encoding: .utf8)
        try! (cla("a", t) + cla("b", t)).write(to: cl.appendingPathComponent("2.jsonl"), atomically: false, encoding: .utf8)
        let reader = UsageReader(codexLogs: home.appendingPathComponent("cx"), claudeLogs: home.appendingPathComponent("cl"), claudeState: home.appendingPathComponent("state.json"))
        var r = await reader.read(now: now)
        precondition(r.codexTokens == 100 && r.codex.count == 1 && r.codex[0].used == 42.5 && r.claudeTokens == 14, "\(r)")
        let h = try! FileHandle(forWritingTo: one); h.seekToEndOfFile(); h.write(Data(partial.dropFirst(60).utf8)); try! h.close()
        precondition(r.claude.isEmpty && r.claudeRead == nil, "no state file")
        let state = #"{"other":"x","cachedUsageUtilization":{"fetchedAtMs":1797666778118,"utilization":{"five_hour":{"utilization":12,"resets_at":"2026-12-19T12:40:00.123456+00:00"},"seven_day":{"utilization":23,"resets_at":null},"seven_day_opus":null}}}"#
        let quota = UsageReader.claudeQuota(Data(state.utf8))!
        precondition(quota.windows.map(\.minutes) == [300, 10080] && quota.windows.map(\.used) == [12, 23] && quota.windows[1].resets == nil)
        precondition(quota.windows[0].resets == ISO8601DateFormatter().date(from: "2026-12-19T12:40:00Z") && Int(quota.read.timeIntervalSince1970) == 1_797_666_778)
        for broken in ["", "{}", #"{"cachedUsageUtilization":null}"#, #"{"cachedUsageUtilization":{"fetchedAtMs":1,"utilization":{"five_hour":null}}}"#] { precondition(UsageReader.claudeQuota(Data(broken.utf8)) == nil) }
        try! Data(state.utf8).write(to: home.appendingPathComponent("state.json"))
        r = await reader.read(now: now); precondition(r.claudeTokens == 21 && r.codexTokens == 100, "\(r)")
        try? FileManager.default.removeItem(at: home)
        // Version managers: the newest version wins, numerically rather than alphabetically.
        if !["/opt/homebrew/bin/node", "/usr/local/bin/node"].contains(where: FileManager.default.isExecutableFile(atPath:)) {
            let user = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"]!).appendingPathComponent(UUID().uuidString)
            precondition(LocalServices.node(home: user) == nil)
            for version in ["v9.1.0", "v20.2.0"] {
                let bin = user.appendingPathComponent(".nvm/versions/node/\(version)/bin")
                try! FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: bin.path + "/node", contents: Data(), attributes: [.posixPermissions: 0o755])
            }
            precondition(LocalServices.node(home: user)!.contains("v20.2.0"))
        }
        print("PASS: batteries, processes, quota windows, usage logs")
    }
}
