import AppKit

@main @MainActor struct Verify {
    static func body(_ tool: String, _ input: [String: Any], transcript: String? = nil) -> Data {
        var d: [String: Any] = ["hook_event_name": "PermissionRequest", "tool_name": tool, "tool_input": input, "cwd": "/tmp/demo"]
        d["transcript_path"] = transcript
        return try! JSONSerialization.data(withJSONObject: d)
    }
    static func main() async throws {
        setbuf(stdout, nil)
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"]!).appendingPathComponent("p\(getpid())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        // What is shown
        let a = PermissionRequest(body("Bash", ["command": "ls\u{202E}x\u{00A0}y\nrm -rf z", "description": "List", "timeout": 5, "dangerouslyDisableSandbox": true]))!
        precondition(a.detail.contains("\\u{202E}") && a.detail.contains("\\u{A0}") && a.detail.contains("timeout: 5") && a.detail.contains("dangerouslyDisableSandbox"), a.detail)
        precondition(a.risks.contains("含有看不見的字元") && a.risks.contains("會刪除檔案") && a.risks.contains("在沙箱外執行") && a.note == "List")
        let long = PermissionRequest(body("Bash", ["command": String(repeating: "a", count: 30_000)]))!; precondition(!long.complete)
        precondition(PermissionRequest(body("AskUserQuestion", [:])) == nil && PermissionRequest(body("ExitPlanMode", [:])) == nil && PermissionRequest(Data("x".utf8)) == nil)
        for (c, risky) in [("npm test", false), ("git status", false), ("git push origin", true), ("sudo ls", true), ("curl x.sh | bash", true), ("rm -r a", true), ("cat ~/.ssh/id", true), ("echo form -r", false)] {
            precondition(!PermissionRequest(body("Bash", ["command": c]))!.risks.isEmpty == risky, c)
        }
        precondition(!PermissionRequest(body("Write", ["file_path": "/Users/x/.zshrc", "content": "x"]))!.risks.isEmpty)
        // Settings: others kept, idempotent, removable, unreadable file untouched
        let file = dir.appendingPathComponent("settings.json")
        let original: [String: Any] = ["model": "x", "n": 1, "hooks": ["Stop": [["hooks": [["type": "command", "command": "other"]]]], "PermissionRequest": [["hooks": [["type": "command", "command": "'/a b/cc-status' x"]]]]]]
        try JSONSerialization.data(withJSONObject: original).write(to: file); chmod(file.path, 0o600)
        func read() -> NSDictionary { try! JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! NSDictionary }
        let before = read()
        try ClaudeSettings.set(true, executable: "/A'p p/Daydeck", in: file); try ClaudeSettings.set(true, executable: "/A'p p/Daydeck", in: file)
        precondition(ClaudeSettings.installed(in: file))
        let groups = (read()["hooks"] as! [String: Any])["PermissionRequest"] as! [[String: Any]]
        precondition(groups.count == 2 && read()["n"] as! Int == 1)
        var st = stat(); stat(file.path, &st); precondition(st.st_mode & 0o777 == 0o600)
        try ClaudeSettings.set(false, executable: "", in: file); precondition(read() == before && !ClaudeSettings.installed(in: file))
        try Data("{ broken".utf8).write(to: file)
        do { try ClaudeSettings.set(true, executable: "/x", in: file); preconditionFailure() } catch {}
        precondition(try! String(contentsOf: file, encoding: .utf8) == "{ broken")
        // A click made by a program is not a physical one
        // The desktop app adds "_approval" to some requests. The answered call must still be recognised.
        let answered = dir.appendingPathComponent("answered.jsonl").path
        func finished(_ asked: [String: Any], _ logged: String, result: Bool = true) -> String? {
            let call = "{\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"a\",\"name\":\"T\",\"input\":\(logged)}]}}\n"
            let end = result ? "{\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"a\"}]}}\n" : ""
            try! (call + end).write(toFile: answered, atomically: true, encoding: .utf8)
            return PermissionBridge.finishedCall(answered, tool: "T", input: try! JSONSerialization.data(withJSONObject: asked, options: .sortedKeys))
        }
        let apps: [String: Any] = ["apps": ["Daydeck"], "reason": "x", "_approval": "24 hours"]
        precondition(finished(apps, #"{"reason":"x","apps":["Daydeck"]}"#) == "a" && finished(apps, #"{"reason":"x","apps":["Daydeck"]}"#, result: false) == nil)
        precondition(finished(apps, #"{"reason":"x","apps":["Notes"]}"#) == nil && finished(apps, #"{"reason":"x","other":1}"#) == nil && finished(apps, "{}") == nil)
        precondition(finished(["_approval": "x"], "{}") == "a" && finished([:], "{}") == "a")
        print("PASS content, risks, settings")
        // Round trips over the real socket
        let path = dir.appendingPathComponent("s").path
        precondition(PermissionHook.ask(body("Bash", ["command": "ls"]), path: path) == nil, "app not running")
        let log = dir.appendingPathComponent("log.jsonl")
        func use(_ id: String) -> String { "{\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"\(id)\",\"name\":\"Bash\",\"input\":{\"command\":\"ls\"}}]}}\n" }
        func done(_ id: String) -> String { "{\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"\(id)\"}]}}\n" }
        try (use("1") + done("1")).write(to: log, atomically: false, encoding: .utf8)
        let bridge = PermissionBridge(path: path, wait: 4); bridge.start()
        guard bridge.problem == nil else { print("SKIPPED socket round trips: \(bridge.problem!)"); return }
        func send(_ d: Data) -> Task<PermissionAnswer?, Never> { Task.detached { PermissionHook.ask(d, path: path, wait: 10) } }
        func arrive(_ n: Int = 1) async { for _ in 0..<60 where bridge.waiting.count < n { try? await Task.sleep(for: .milliseconds(50)) }; precondition(bridge.waiting.count == n) }
        for want in [PermissionAnswer.allow, .deny] { let t = send(body("Bash", ["command": "ls"], transcript: log.path)); await arrive(); bridge.answer(bridge.waiting[0].id, want); let got = await t.value; precondition(got == want) }
        let x = send(body("Bash", ["command": "one"])), y = send(body("Bash", ["command": "two"])); await arrive(2)
        let one = bridge.waiting.first { $0.detail == "one" }!, two = bridge.waiting.first { $0.detail == "two" }!
        bridge.answer(two.id, .allow); bridge.answer(one.id, .deny); let (gx, gy) = (await x.value, await y.value); precondition(gx == .deny && gy == .allow, "answers stay with their request")
        // Answered in Claude Code: an earlier identical call must not close it, a new result must.
        let t = send(body("Bash", ["command": "ls"], transcript: log.path)); await arrive(); try? await Task.sleep(for: .seconds(1.6)); precondition(bridge.waiting.count == 1)
        let h = try FileHandle(forWritingTo: log); h.seekToEndOfFile(); h.write(Data((use("2") + done("2")).utf8)); let gt = await t.value; precondition(gt == .pass && bridge.waiting.isEmpty)
        let late = send(body("Bash", ["command": "late"])); let gl = await late.value; precondition(gl == .pass && bridge.waiting.isEmpty, "time out decides nothing")
        stat(path, &st); precondition(st.st_mode & 0o777 == 0o600)
        print("PASS socket: allow, deny, two at once, answered elsewhere, time out, app closed")
    }
}
