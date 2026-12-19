import AppKit

struct NowPlaying: Decodable {
    let title: String?
    let artist: String?
    let album: String?
    let playing: Bool?
    let bundleIdentifier: String?
    let artworkData: String?
    let supportedCommands: [Command]?

    struct Command: Decodable {
        let id: Int
        let enabled: Bool?
    }
}

struct AgentSession: Decodable, Identifiable {
    let key: String
    let agent: String
    let project: String?
    let title: String?
    let status: String
    let activity: String?
    var id: String { key }

    var provider: String { agent == "claude" ? "Claude Code" : "Codex" }
    var requiresAttention: Bool { status == "waiting" || status == "error" }
    var label: String {
        switch status {
        case "waiting": "等待回覆"
        case "error": "執行出錯"
        case "thinking": "思考中"
        case "typing": "回覆中"
        default: "執行中"
        }
    }
}

enum LocalServices {
    struct Result {
        let status: Int32
        let data: Data
    }

    static func run(_ executable: URL, _ arguments: [String], timeout: Double = 6) async -> Result? {
        await Task.detached(priority: .utility) {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return nil }
            let stop = DispatchWorkItem {
                if process.isRunning { process.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            stop.cancel()
            return Result(status: process.terminationStatus, data: output)
        }.value
    }

    static func media(_ arguments: [String]) async -> Result? {
        guard let resources = Bundle.main.resourceURL, let frameworks = Bundle.main.privateFrameworksURL else { return nil }
        return await run(URL(fileURLWithPath: "/usr/bin/perl"), [
            resources.appendingPathComponent("mediaremote-adapter.pl").path,
            frameworks.appendingPathComponent("MediaRemoteAdapter.framework").path
        ] + arguments)
    }

    static func sessions() async -> [AgentSession]? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let preferred = Bundle.main.object(forInfoDictionaryKey: "DaydeckNodePath") as? String
        let paths = [preferred, "/opt/homebrew/bin/node", "/usr/local/bin/node"].compactMap { $0 }
        guard let node = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else { return nil }
        let cli = resources.appendingPathComponent("AgentWatcher/bin/cli.js").path
        guard let result = await run(URL(fileURLWithPath: node), [cli, "--json", "--private"]),
              result.status == 0,
              let rows = try? JSONDecoder().decode([AgentSession].self, from: result.data) else { return nil }
        let active = ["thinking", "tool", "typing", "waiting", "error"]
        return rows.filter { ["codex", "claude"].contains($0.agent) && active.contains($0.status) }
            .sorted { $0.requiresAttention && !$1.requiresAttention }
    }
}
