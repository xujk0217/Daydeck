import AppKit
import Combine
import Darwin

/// One permission prompt from Claude Code, as its PermissionRequest hook described it.
struct PermissionRequest: Identifiable, Equatable {
    let id = UUID()
    let tool: String
    let folder: String
    /// Everything that would run or change, with invisible characters spelled out.
    let detail: String
    let note: String?
    let transcript: String?
    let input: Data
    let risks: [String]
    /// False when the text was too long to show in full. Such a request can only be allowed in Claude Code.
    let complete: Bool

    var project: String { folder.isEmpty ? L("未知專案") : URL(fileURLWithPath: folder).lastPathComponent }

    static let limit = 20_000

    /// Returns nil for anything that is not a plain allow-or-deny question.
    init?(_ data: Data) {
        guard let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any], row["hook_event_name"] as? String == "PermissionRequest",
              let tool = row["tool_name"] as? String, !["AskUserQuestion", "ExitPlanMode"].contains(tool) else { return nil }
        let input = row["tool_input"] as? [String: Any] ?? [:]
        self.tool = Self.visible(tool, lines: false)
        folder = Self.visible(row["cwd"] as? String ?? "", lines: false)
        transcript = row["transcript_path"] as? String
        self.input = (try? JSONSerialization.data(withJSONObject: input, options: .sortedKeys)) ?? Data()
        var text: String
        var rest = input
        // The main part first, then every remaining field, so nothing in the request stays unseen.
        if let command = input["command"] as? String {
            text = command
            rest["command"] = nil
            note = (input["description"] as? String).map { Self.visible($0, lines: false) }
            rest["description"] = nil
        } else {
            note = nil
            text = ""
        }
        for key in rest.keys.sorted() {
            let value = rest[key]!
            let shown = value as? String ?? (try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]))
                .map { String(decoding: $0, as: UTF8.self) } ?? "\(value)"
            text += (text.isEmpty ? "" : "\n\n") + "\(key):" + (shown.contains("\n") ? "\n" : " ") + shown
        }
        let clean = Self.visible(text, lines: true)
        complete = clean.count <= Self.limit
        detail = complete ? clean : String(clean.prefix(Self.limit))
        risks = Self.risks(tool: tool, input: input, hidden: clean.count != text.count)
    }

    /// Control, formatting and text-direction characters can make a command look like another one. Shows them as \u{…}.
    static func visible(_ text: String, lines: Bool) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            if lines && (scalar == "\n" || scalar == "\t") { out.unicodeScalars.append(scalar); continue }
            switch scalar.properties.generalCategory {
            case .control, .format, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator:
                out += "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
            case .spaceSeparator where scalar != " ":
                out += "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// Reasons to look twice. A reminder only: an empty list does not mean the request is safe.
    static func risks(tool: String, input: [String: Any], hidden: Bool) -> [String] {
        var found: [String] = hidden ? [L("含有看不見的字元")] : []
        func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if let command = input["command"] as? String {
            let rules: [(String, String)] = [
                (#"\brm\b[^\n;|&]*\s-\w*[rf]|\brm\b[^\n;|&]*--(recursive|force)|\bfind\b.*-delete|\bshred\b"#, L("會刪除檔案")),
                (#"\b(sudo|doas|su)\b"#, L("使用管理員權限")),
                (#"(curl|wget)\b[^\n]*\|\s*(sudo\s+)?\w*sh\b|\beval\b|base64\s+(-d|--decode|-D)"#, L("會執行下載或編碼過的內容")),
                (#"\bgit\b[^\n;|&]*\b(push|reset\s+--hard|clean\s+-)"#, L("會推送或捨棄 Git 內容")),
                (#"\b(dd|mkfs\S*|diskutil|launchctl|csrutil|spctl|tccutil|killall|pkill|shutdown|reboot)\b"#, L("會影響系統或其他程式")),
                (#"\bchmod\b[^\n;|&]*(777|\+s)|\bchown\b"#, L("會放寬檔案權限")),
                (#"\.(ssh|aws|gnupg|env)\b|keychain|\bsecurity\s+(find|dump|export|delete)|credentials"#, L("可能碰到憑證或密碼")),
                (#"\b(osascript|shortcuts\s+run)\b"#, L("會操作其他 App"))
            ]
            found += rules.filter { has(command, $0.0) }.map(\.1)
            if input["dangerouslyDisableSandbox"] as? Bool == true { found.append(L("在沙箱外執行")) }
        }
        if let path = (input["file_path"] ?? input["notebook_path"]) as? String,
           has(path, #"/\.(ssh|aws|gnupg|claude|codex)/|/\.(zshrc|zprofile|zshenv|bashrc|bash_profile|profile|env)|/Library/Launch|/\.git/hooks"#) {
            found.append(L("會修改設定或敏感檔案"))
        }
        return found
    }
}

enum PermissionAnswer: String { case allow, deny, pass }

/// Paths and framing shared by the app and the hook process.
enum PermissionSocket {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Daydeck")
    }
    static var path: String { folder.appendingPathComponent("claude.sock").path }
    static let flag = "--claude-permission"
    /// Seconds a request waits here before Claude Code is left to ask on its own.
    static let wait = 300

    static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    static func write(_ data: Data, to socket: Int32) -> Bool {
        var sent = 0
        return data.withUnsafeBytes { buffer in
            while sent < buffer.count {
                let count = Darwin.write(socket, buffer.baseAddress! + sent, buffer.count - sent)
                if count <= 0 { return false }
                sent += count
            }
            return true
        }
    }

    static func read(_ count: Int, from socket: Int32) -> Data? {
        var data = Data(count: count)
        var got = 0
        let ok = data.withUnsafeMutableBytes { buffer -> Bool in
            while got < count {
                let part = Darwin.read(socket, buffer.baseAddress! + got, count - got)
                if part <= 0 { return false }
                got += part
            }
            return true
        }
        return ok ? data : nil
    }
}

/// What Claude Code starts: passes the request to the running app and prints the answer.
/// Prints nothing whenever anything is unclear, and then Claude Code asks as usual.
enum PermissionHook {
    static func run(path: String = PermissionSocket.path) {
        signal(SIGPIPE, SIG_IGN)
        let request = FileHandle.standardInput.readDataToEndOfFile()
        guard let answer = ask(request, path: path), answer != .pass else { return }
        var decision: [String: Any] = ["behavior": answer.rawValue]
        if answer == .deny { decision["message"] = L("使用者在 Daydeck 拒絕了這個請求。") }
        let reply: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        if let data = try? JSONSerialization.data(withJSONObject: reply) { FileHandle.standardOutput.write(data) }
    }

    static func ask(_ request: Data, path: String, wait: Int = PermissionSocket.wait) -> PermissionAnswer? {
        guard !request.isEmpty, request.count < 4_000_000, PermissionRequest(request) != nil, var address = PermissionSocket.address(path) else { return nil }
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { return nil }
        defer { close(socket) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return nil }
        var length = UInt32(request.count).bigEndian
        guard PermissionSocket.write(Data(bytes: &length, count: 4) + request, to: socket) else { return nil }
        var ready = pollfd(fd: socket, events: Int16(POLLIN), revents: 0)
        guard poll(&ready, 1, Int32(wait + 5) * 1000) > 0, let size = PermissionSocket.read(1, from: socket),
              let reply = PermissionSocket.read(Int(size[0]), from: socket) else { return nil }
        return PermissionAnswer(rawValue: String(decoding: reply, as: UTF8.self))
    }
}

/// Receives requests while the app runs and holds them until the user answers.
@MainActor
final class PermissionBridge: ObservableObject {
    @Published private(set) var waiting: [PermissionRequest] = []
    @Published private(set) var problem: String?
    private var sockets: [UUID: Int32] = [:]
    private var listener: Int32 = -1
    private var source: DispatchSourceRead?
    private let path: String
    private let wait: Int

    init(path: String = PermissionSocket.path, wait: Int = PermissionSocket.wait) {
        self.path = path
        self.wait = wait
    }

    func start() {
        guard listener < 0 else { return }
        signal(SIGPIPE, SIG_IGN)
        let folder = URL(fileURLWithPath: path).deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(folder.path, 0o700)
        guard var address = PermissionSocket.address(path) else { problem = L("無法建立連線。"); return }
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        unlink(path)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard socket >= 0, bound == 0, chmod(path, 0o600) == 0, listen(socket, 8) == 0 else {
            if socket >= 0 { close(socket) }
            problem = L("無法接收 Claude Code 的請求（\(errno)）。")
            return
        }
        listener = socket
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: .global(qos: .userInitiated))
        source.setEventHandler { [weak self] in
            let client = accept(socket, nil, nil)
            guard client >= 0 else { return }
            DispatchQueue.global(qos: .userInitiated).async { Self.receive(client, for: self) }
        }
        source.resume()
        self.source = source
    }

    private nonisolated static func receive(_ client: Int32, for bridge: PermissionBridge?) {
        var user = uid_t(), group = gid_t()
        var limit = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        guard getpeereid(client, &user, &group) == 0, user == getuid(), let head = PermissionSocket.read(4, from: client) else { close(client); return }
        let length = head.reduce(0) { $0 << 8 | Int($1) }
        guard length > 0, length < 4_000_000, let body = PermissionSocket.read(length, from: client), let request = PermissionRequest(body) else { close(client); return }
        Task { @MainActor in
            guard let bridge else { close(client); return }
            bridge.hold(request, client)
        }
    }

    private func hold(_ request: PermissionRequest, _ client: Int32) {
        sockets[request.id] = client
        waiting.append(request)
        Notifier.shared.send(L("Claude Code 等你決定"), L("\(request.project)：想使用 \(request.tool)"))
        Task {
            let end = Date().addingTimeInterval(Double(wait))
            let path = request.transcript, tool = request.tool, input = request.input
            // The same call may have run before. Only a result that appears from now on counts.
            let earlier = await Task.detached { Self.finishedCall(path, tool: tool, input: input) }.value
            while sockets[request.id] != nil {
                try? await Task.sleep(for: .milliseconds(700))
                guard let client = sockets[request.id] else { return }
                // The hook is gone, the prompt was answered in Claude Code, or time is up.
                var byte: UInt8 = 0
                let gone = recv(client, &byte, 1, MSG_PEEK | MSG_DONTWAIT) == 0
                let finished = await Task.detached { Self.finishedCall(path, tool: tool, input: input) }.value
                if gone || (finished != nil && finished != earlier) || Date() >= end { answer(request.id, .pass) }
            }
        }
    }

    /// Shows what a request looks like. It belongs to no session, so any answer only closes it.
    func showSample() {
        let sample: [String: Any] = ["hook_event_name": "PermissionRequest", "tool_name": "Bash", "cwd": "~/" + L("示範專案"),
                                     "tool_input": ["command": "git push origin main", "description": L("這是示範，按哪個都不會執行任何東西")]]
        if let data = try? JSONSerialization.data(withJSONObject: sample), let request = PermissionRequest(data) { waiting.append(request) }
    }

    func answer(_ id: UUID, _ answer: PermissionAnswer) {
        waiting.removeAll { $0.id == id }
        guard let client = sockets.removeValue(forKey: id) else { return }
        let text = Data(answer.rawValue.utf8)
        _ = PermissionSocket.write(Data([UInt8(text.count)]) + text, to: client)
        close(client)
    }

    /// Claude Code may add fields of its own to a request, such as "_approval", that the log does not have.
    private nonisolated static func isSame(_ asked: [String: Any], as logged: [String: Any]) -> Bool {
        if logged.isEmpty { return asked.keys.allSatisfy { $0.hasPrefix("_") } }
        return NSDictionary(dictionary: asked.filter { logged[$0.key] != nil }).isEqual(to: logged)
    }

    /// The newest identical call in the session's own log, if it already has a result.
    nonisolated static func finishedCall(_ path: String?, tool: String, input: Data) -> String? {
        guard let path, let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 600_000 ? size - 600_000 : 0)
        guard let data = try? handle.readToEnd() else { return nil }
        let asked = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] ?? [:]
        var latest: String?
        var finished: Set<String> = []
        for line in data.split(separator: 10) {
            guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let parts = (row["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            for part in parts {
                if part["type"] as? String == "tool_use", part["name"] as? String == tool, let id = part["id"] as? String,
                   let value = part["input"] as? [String: Any], isSame(asked, as: value) { latest = id }
                if part["type"] as? String == "tool_result", let id = part["tool_use_id"] as? String { finished.insert(id) }
            }
        }
        return latest.flatMap { finished.contains($0) ? $0 : nil }
    }
}

/// Adds or removes Daydeck's single entry in Claude Code's settings. Only ever called from a button the user presses.
enum ClaudeSettings {
    struct Problem: LocalizedError { let errorDescription: String? }

    static var file: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json") }

    static func command(for executable: String) -> String {
        let quoted = "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "[ -x \(quoted) ] && \(quoted) \(PermissionSocket.flag) || true"
    }

    private static func isOurs(_ hook: Any) -> Bool { ((hook as? [String: Any])?["command"] as? String)?.contains(PermissionSocket.flag) == true }

    private static func load(_ file: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        guard let row = try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any] else {
            throw Problem(errorDescription: L("看不懂現有的 settings.json，所以沒有更動。"))
        }
        return row
    }

    static func installed(in file: URL = file) -> Bool {
        let groups = ((try? load(file))?["hooks"] as? [String: Any])?["PermissionRequest"] as? [[String: Any]] ?? []
        return groups.contains { ($0["hooks"] as? [Any] ?? []).contains(where: isOurs) }
    }

    static func set(_ on: Bool, executable: String, in file: URL = file) throws {
        let file = file.resolvingSymlinksInPath()
        var settings = try load(file)
        if let hooks = settings["hooks"], !(hooks is [String: Any]) { throw Problem(errorDescription: L("現有的 hooks 設定格式不同，所以沒有更動。")) }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        if let groups = hooks["PermissionRequest"], !(groups is [[String: Any]]) { throw Problem(errorDescription: L("現有的 PermissionRequest 設定格式不同，所以沒有更動。")) }
        var groups = (hooks["PermissionRequest"] as? [[String: Any]] ?? []).compactMap { group -> [String: Any]? in
            guard let items = group["hooks"] as? [Any], items.contains(where: isOurs) else { return group }
            let others = items.filter { !isOurs($0) }
            var group = group
            group["hooks"] = others
            return others.isEmpty ? nil : group
        }
        if on {
            groups.append(["hooks": [["type": "command", "command": command(for: executable), "timeout": PermissionSocket.wait + 15]]])
        }
        hooks["PermissionRequest"] = groups.isEmpty ? nil : groups
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let manager = FileManager.default
        let mode = (try? manager.attributesOfItem(atPath: file.path)[.posixPermissions]) ?? 0o600
        if manager.fileExists(atPath: file.path) {
            let backup = file.appendingPathExtension("daydeck.bak")
            try? manager.removeItem(at: backup)
            try manager.copyItem(at: file, to: backup)
        }
        let fresh = file.deletingLastPathComponent().appendingPathComponent(".settings.daydeck-\(UUID().uuidString)")
        try data.write(to: fresh)
        try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: fresh.path)
        guard rename(fresh.path, file.path) == 0 else {
            try? manager.removeItem(at: fresh)
            throw Problem(errorDescription: L("無法寫入 settings.json。"))
        }
    }
}
