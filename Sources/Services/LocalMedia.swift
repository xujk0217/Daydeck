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
        case "waiting": L("等待回覆")
        case "error": L("執行出錯")
        case "thinking": L("思考中")
        case "typing": L("回覆中")
        default: L("執行中")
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

    /// Apps do not see the shell's PATH, so this looks where Homebrew, the installer and version managers put Node.js.
    static func node(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let manager = FileManager.default
        let versions = [".nvm/versions/node", ".local/share/fnm/node-versions", "Library/Application Support/fnm/node-versions"].flatMap { folder in
            let base = home.appendingPathComponent(folder)
            return ((try? manager.contentsOfDirectory(atPath: base.path)) ?? [])
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
                .flatMap { [base.appendingPathComponent("\($0)/bin/node").path, base.appendingPathComponent("\($0)/installation/bin/node").path] }
        }
        return (["/opt/homebrew/bin/node", "/usr/local/bin/node", home.appendingPathComponent(".volta/bin/node").path] + versions)
            .first(where: manager.isExecutableFile(atPath:))
    }

    static func sessions() async -> [AgentSession]? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        guard let node = node() else { return nil }
        let cli = resources.appendingPathComponent("AgentWatcher/bin/cli.js").path
        guard let result = await run(URL(fileURLWithPath: node), [cli, "--json", "--private"]),
              result.status == 0,
              let rows = try? JSONDecoder().decode([AgentSession].self, from: result.data) else { return nil }
        let active = ["thinking", "tool", "typing", "waiting", "error"]
        return rows.filter { ["codex", "claude"].contains($0.agent) && active.contains($0.status) }
            .sorted { $0.requiresAttention && !$1.requiresAttention }
    }
}
