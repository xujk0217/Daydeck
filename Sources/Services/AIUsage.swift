import Combine
import Foundation

/// Reads quota and token counts from the logs Codex and Claude Code keep on this Mac.
/// Only numbers are kept. No sign-in is used and nothing is sent anywhere.
@MainActor
final class AIUsage: ObservableObject {
    struct Window: Identifiable, Equatable {
        let minutes: Int
        let used: Double
        let resets: Date?
        var id: Int { minutes }

        var title: String {
            switch minutes {
            case ..<60: L("\(minutes) 分鐘")
            case ..<1440: L("\(minutes / 60) 小時")
            case 10080: L("每週")
            default: L("\(minutes / 1440) 天")
            }
        }

        /// Usage falls to zero once the window has passed, even if no newer reading exists.
        func percent(at now: Date) -> Double { resets.map { $0 <= now } == true ? 0 : used }

        /// When the window fills up if usage goes on at its average pace. Nil when it resets first.
        func full(at now: Date) -> Date? {
            guard let resets, resets > now, used > 0, used < 100 else { return nil }
            let elapsed = Double(minutes) * 60 - resets.timeIntervalSince(now)
            guard elapsed > 300 else { return nil }
            let end = now.addingTimeInterval((100 - used) / (used / elapsed))
            return end < resets ? end : nil
        }
    }

    struct Report: Equatable {
        var codex: [Window] = []
        var codexRead: Date?
        var claude: [Window] = []
        var claudeRead: Date?
        var codexTokens = 0
        var claudeTokens = 0
    }

    @Published private(set) var report: Report?
    private let reader = UsageReader()

    func refresh() async { report = await reader.read(now: Date()) }
}

/// Keeps its place in every file, so each refresh only parses what was added.
actor UsageReader {
    private struct Progress {
        var offset: UInt64 = 0
        var tokens = 0
        var lastTotal = -1
    }

    private let codexLogs: URL
    private let claudeLogs: URL
    private let claudeState: URL
    private var day = ""
    /// Resumed sessions copy earlier messages into a new file, so ids are checked across all files.
    private var claudeSeen: Set<String> = []
    private var files: [String: Progress] = [:]
    private var quota: (read: Date, windows: [AIUsage.Window])?

    init(codexLogs: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions"),
         claudeLogs: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects"),
         claudeState: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")) {
        self.codexLogs = codexLogs
        self.claudeLogs = claudeLogs
        self.claudeState = claudeState
    }

    func read(now: Date) -> AIUsage.Report {
        let today = TaskDate.string(now)
        if today != day { day = today; files = [:]; claudeSeen = [] }
        let start = Calendar.current.startOfDay(for: now)
        var report = AIUsage.Report()
        let codex = logs(in: codexLogs, since: now.addingTimeInterval(-8 * 86_400))
        for (index, file) in codex.enumerated() {
            if file.changed >= start { scan(file.url, since: start, claude: false) }
            // The newest files hold the current quota. Older ones matter only until a reading is found.
            else if quota == nil && index < 12 { scan(file.url, since: start, claude: false) }
            report.codexTokens += files[file.url.path]?.tokens ?? 0
        }
        for file in logs(in: claudeLogs, since: start) {
            scan(file.url, since: start, claude: true)
            report.claudeTokens += files[file.url.path]?.tokens ?? 0
        }
        report.codex = quota?.windows ?? []
        report.codexRead = quota?.read
        if let data = try? Data(contentsOf: claudeState), let found = Self.claudeQuota(data) {
            report.claude = found.windows
            report.claudeRead = found.read
        }
        return report
    }

    /// Claude Code saves its last quota reading in its own state file. Nothing else in that file is used or kept.
    static func claudeQuota(_ data: Data) -> (read: Date, windows: [AIUsage.Window])? {
        guard let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let saved = state["cachedUsageUtilization"] as? [String: Any],
              let read = (saved["fetchedAtMs"] as? NSNumber)?.doubleValue, let limits = saved["utilization"] as? [String: Any] else { return nil }
        let windows = [("five_hour", 300), ("seven_day", 10080)].compactMap { key, minutes -> AIUsage.Window? in
            guard let value = limits[key] as? [String: Any], let used = (value["utilization"] as? NSNumber)?.doubleValue else { return nil }
            let stamp = (value["resets_at"] as? String)?.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
            return .init(minutes: minutes, used: used, resets: stamp.flatMap { ISO8601DateFormatter().date(from: $0) })
        }
        return windows.isEmpty ? nil : (Date(timeIntervalSince1970: read / 1000), windows)
    }

    private func logs(in folder: URL, since: Date) -> [(url: URL, changed: Date)] {
        guard let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
                                                         options: [.skipsHiddenFiles]) else { return [] }
        var found: [(url: URL, changed: Date)] = []
        for case let url as URL in items where url.pathExtension == "jsonl" {
            if let changed = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, changed >= since {
                found.append((url, changed))
            }
        }
        return found.sorted { $0.changed > $1.changed }
    }

    private func scan(_ url: URL, since start: Date, claude: Bool) {
        var progress = files[url.path] ?? Progress()
        defer { files[url.path] = progress }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        let needle = Data((claude ? "\"usage\"" : "\"token_count\"").utf8)
        var rest = Data()
        try? handle.seek(toOffset: progress.offset)
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            rest.append(chunk)
            // A line still being written stays for the next refresh.
            guard let end = rest.lastIndex(of: 10) else { continue }
            let whole = rest[rest.startIndex...end]
            for line in whole.split(separator: 10) where line.range(of: needle) != nil {
                autoreleasepool {
                    guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
                    if claude { addClaude(row, since: start, to: &progress) } else { addCodex(row, since: start, to: &progress) }
                }
            }
            progress.offset += UInt64(whole.count)
            rest = Data(rest[(end + 1)...])
        }
    }

    private static let precise: ISO8601DateFormatter = {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format
    }()

    private func addClaude(_ row: [String: Any], since start: Date, to progress: inout Progress) {
        guard row["type"] as? String == "assistant", let stamp = (row["timestamp"] as? String).flatMap(Self.precise.date(from:)), stamp >= start,
              let message = row["message"] as? [String: Any], let usage = message["usage"] as? [String: Any],
              let id = message["id"] as? String, claudeSeen.insert(id).inserted else { return }
        progress.tokens += ["input_tokens", "cache_creation_input_tokens", "output_tokens"].reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
    }

    private func addCodex(_ row: [String: Any], since start: Date, to progress: inout Progress) {
        guard let payload = row["payload"] as? [String: Any], payload["type"] as? String == "token_count",
              let stamp = (row["timestamp"] as? String).flatMap(Self.precise.date(from:)) else { return }
        if let limits = payload["rate_limits"] as? [String: Any], stamp >= quota?.read ?? .distantPast {
            let windows = ["primary", "secondary"].compactMap { key -> AIUsage.Window? in
                guard let value = limits[key] as? [String: Any], let used = (value["used_percent"] as? NSNumber)?.doubleValue,
                      let minutes = (value["window_minutes"] as? NSNumber)?.intValue else { return nil }
                let resets = (value["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                    ?? (value["resets_in_seconds"] as? NSNumber).map { stamp.addingTimeInterval($0.doubleValue) }
                return .init(minutes: minutes, used: used, resets: resets)
            }
            // Codex sometimes logs an empty reading. The last real one is still the best answer.
            if !windows.isEmpty { quota = (stamp, windows) }
        }
        guard let info = payload["info"] as? [String: Any], let total = info["total_token_usage"] as? [String: Any],
              let last = info["last_token_usage"] as? [String: Any], let sum = total["total_tokens"] as? Int, sum != progress.lastTotal else { return }
        // The same reading is logged more than once. Only a changed total is new usage.
        progress.lastTotal = sum
        if stamp >= start { progress.tokens += max(0, (last["total_tokens"] as? Int ?? 0) - (last["cached_input_tokens"] as? Int ?? 0)) }
    }
}
