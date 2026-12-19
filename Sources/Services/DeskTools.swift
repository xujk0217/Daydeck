import AppKit
import Combine
import CoreAudio
import CoreMediaIO

/// Notes, the daily checklist, shortcut keys and world clocks. Everything stays in this Mac's preferences.
@MainActor
final class DeskStore: ObservableObject {
    struct Check: Codable, Identifiable, Equatable {
        var id = UUID()
        var title: String
        var doneOn: String?
    }

    struct Key: Codable, Identifiable, Equatable {
        enum Kind: String, Codable { case app, web, shortcut }
        var id = UUID()
        let kind: Kind
        let title: String
        let target: String
    }

    static let zones: [(name: String, zone: String)] = [
        ("臺北", "Asia/Taipei"), ("東京", "Asia/Tokyo"), ("首爾", "Asia/Seoul"), ("香港", "Asia/Hong_Kong"), ("新加坡", "Asia/Singapore"),
        ("曼谷", "Asia/Bangkok"), ("雪梨", "Australia/Sydney"), ("杜拜", "Asia/Dubai"), ("巴黎", "Europe/Paris"), ("柏林", "Europe/Berlin"),
        ("倫敦", "Europe/London"), ("紐約", "America/New_York"), ("芝加哥", "America/Chicago"), ("溫哥華", "America/Vancouver"), ("舊金山", "America/Los_Angeles")
    ]

    @Published var note: String { didSet { defaults.set(note, forKey: "daydeck.note") } }
    @Published private(set) var checks: [Check]
    @Published private(set) var keys: [Key]
    @Published private(set) var clocks: [String]
    @Published var keyError: String?
    private let defaults = UserDefaults.standard

    init() {
        func load<Value: Decodable>(_ key: String) -> Value? {
            UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
        }
        note = defaults.string(forKey: "daydeck.note") ?? ""
        checks = load("daydeck.checklist") ?? []
        keys = load("daydeck.keys") ?? []
        clocks = defaults.stringArray(forKey: "daydeck.clocks") ?? ["Asia/Tokyo", "Europe/London", "America/New_York"]
    }

    private func save<Value: Encodable>(_ value: Value, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    func addCheck(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        checks.append(Check(title: title))
        save(checks, "daydeck.checklist")
    }

    /// A tick belongs to one day, so the list starts fresh every morning.
    func toggle(_ check: Check, today: Date) {
        guard let index = checks.firstIndex(where: { $0.id == check.id }) else { return }
        let day = TaskDate.string(today)
        checks[index].doneOn = checks[index].doneOn == day ? nil : day
        save(checks, "daydeck.checklist")
    }

    func remove(_ check: Check) {
        checks.removeAll { $0.id == check.id }
        save(checks, "daydeck.checklist")
    }

    func addApp(_ url: URL) {
        add(Key(kind: .app, title: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""), target: url.path))
    }

    /// Accepts ordinary web addresses only.
    func addWeb(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: text.contains("://") ? text : "https://" + text), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host, host.contains(".") else { return false }
        add(Key(kind: .web, title: host.replacingOccurrences(of: "www.", with: ""), target: url.absoluteString))
        return true
    }

    func addShortcut(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { add(Key(kind: .shortcut, title: name, target: name)) }
    }

    private func add(_ key: Key) {
        guard !keys.contains(where: { $0.kind == key.kind && $0.target == key.target }) else { return }
        keys.append(key)
        save(keys, "daydeck.keys")
    }

    func remove(_ key: Key) {
        keys.removeAll { $0.id == key.id }
        save(keys, "daydeck.keys")
    }

    func press(_ key: Key) {
        keyError = nil
        switch key.kind {
        case .app:
            let url = URL(fileURLWithPath: key.target)
            guard FileManager.default.fileExists(atPath: url.path) else { keyError = L("找不到 \(key.title)。"); return }
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        case .web:
            if let url = URL(string: key.target) { NSWorkspace.shared.open(url) }
        case .shortcut:
            Task {
                let result = await ShortcutRunner.command(["run", key.target], timeout: 120)
                if !result.ok { keyError = L("「\(key.title)」沒有完成。\(result.message)") }
            }
        }
    }

    func setClock(_ zone: String, _ on: Bool) {
        clocks.removeAll { $0 == zone }
        if on { clocks.append(zone) }
        defaults.set(clocks, forKey: "daydeck.clocks")
    }
}

enum DeskReadings {
    struct Battery: Identifiable, Equatable {
        let name: String
        let percent: Int
        let charging: Bool
        let isMac: Bool
        var id: String { name }
    }

    struct Load: Identifiable, Equatable {
        let id: Int
        let name: String
        let cpu: Double
        let memory: Double
    }

    /// The Mac plus whatever mice, keyboards and headphones macOS itself reports.
    static func batteries() async -> [Battery] {
        guard let result = await LocalServices.run(URL(fileURLWithPath: "/usr/bin/pmset"), ["-g", "accps"]) else { return [] }
        return parseBatteries(String(decoding: result.data, as: UTF8.self))
    }

    static func parseBatteries(_ text: String) -> [Battery] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let match = line.firstMatch(of: #/^\s*-(.+?)\s*\(id=\d+\)\s*(\d+)%;\s*(.*)$/#), let percent = Int(match.2) else { return nil }
            let mac = match.1.hasPrefix("InternalBattery")
            let state = match.3
            return Battery(name: mac ? L("這台 Mac") : String(match.1), percent: percent,
                           charging: !state.contains("discharging") && (state.contains("charg") || state.contains("AC attached")), isMac: mac)
        }
    }

    static func loads() async -> [Load] {
        guard let result = await LocalServices.run(URL(fileURLWithPath: "/bin/ps"), ["-Aceo", "pid=,pcpu=,rss=,comm=", "-r"]) else { return [] }
        return parseLoads(String(decoding: result.data, as: UTF8.self))
    }

    static func parseLoads(_ text: String) -> [Load] {
        text.split(whereSeparator: \.isNewline).prefix(12).compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let id = Int(parts[0]), let cpu = Double(parts[1]), let memory = Double(parts[2]) else { return nil }
            return Load(id: id, name: parts[3].trimmingCharacters(in: .whitespaces), cpu: cpu, memory: memory * 1024)
        }
    }

    /// Whether any app is recording. Asks macOS for the state only, so it needs no microphone or camera permission.
    static func microphoneInUse() -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr, device != 0 else { return false }
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        address.mScope = kAudioObjectPropertyScopeInput
        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr && running != 0
    }

    static func cameraInUse() -> Bool {
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size = UInt32(0)
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used = UInt32(0)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &used, &devices) == noErr else { return false }
        address.mSelector = CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)
        return devices.contains { device in
            var running = UInt32(0), got = UInt32(0)
            return CMIOObjectGetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &running) == noErr && running != 0
        }
    }
}
