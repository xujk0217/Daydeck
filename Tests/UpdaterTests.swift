import Foundation

/// Usage for the full check: UpdaterTests <notarized new app zip> <older installed app> <team> <new version> <old version>
@main struct UpdaterTests {
    static func release(_ tag: String, host: String = "https://github.com/xujk0217/Daydeck/releases", extra: String = "") -> Data {
        Data(#"{"tag_name":"\#(tag)","html_url":"\#(host)/tag/\#(tag)","body":"notes","assets":[{"name":"Other.zip","browser_download_url":"\#(host)/download/x/Other.zip"},{"name":"Daydeck-\#(tag.dropFirst()).zip","browser_download_url":"\#(host)/download/\#(tag)/Daydeck-\#(tag.dropFirst()).zip"}]\#(extra)}"#.utf8)
    }

    static func main() throws {
        for (new, old, newer) in [("0.4.0", "0.3.0", true), ("0.10.0", "0.9.9", true), ("1.0", "0.99.9", true), ("0.3.0", "0.3.0", false), ("0.2.9", "0.3.0", false)] {
            precondition(Updater.isNewer(new, than: old) == newer, "\(new) \(old)")
        }
        let good = Updater.parse(release("v0.4.0"))!
        precondition(good.version == "0.4.0" && good.download?.lastPathComponent == "Daydeck-0.4.0.zip" && good.notes == "notes")
        precondition(Updater.parse(release("v0.4.0", host: "https://example.com/xujk0217/Daydeck/releases")) == nil, "only this project's own releases")
        precondition(Updater.parse(release("v0.4.0", host: "http://github.com/xujk0217/Daydeck/releases")) == nil)
        precondition(Updater.parse(release("v0.4.0", extra: #","prerelease":true"#)) == nil && Updater.parse(release("v0.4-beta")) == nil && Updater.parse(Data("{}".utf8)) == nil)
        // A name that could change the meaning of the signature check is refused outright.
        precondition(!AppSignature.isTrusted(URL(fileURLWithPath: "/System/Applications/Calculator.app"), identifier: "x\" or anchor apple", team: "A"))
        precondition(!AppSignature.isTrusted(URL(fileURLWithPath: "/System/Applications/Calculator.app"), identifier: "com.apple.calculator", team: "A"))
        print("PASS: versions, release parsing, signature requirement")

        let input = CommandLine.arguments
        guard input.count == 6 else { return }
        let manager = FileManager.default, work = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: work) }
        let archive = URL(fileURLWithPath: input[1]), team = input[3], new = input[4], old = input[5], id = "io.github.xujk0217.daydeck"
        func installed() throws -> URL {
            let app = work.appendingPathComponent(UUID().uuidString).appendingPathComponent("Daydeck.app")
            try manager.createDirectory(at: app.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.copyItem(at: URL(fileURLWithPath: input[2]), to: app)
            return app
        }
        func version(_ app: URL) -> String { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))!["CFBundleShortVersionString"] as! String }
        func refused(_ name: String, _ archive: URL, team: String, expected: String, than: String) throws {
            let app = try installed(), before = version(app)
            do {
                try AppReplacement.run(archive: archive, replacing: app, identifier: id, team: team, expected: expected, newerThan: than)
                preconditionFailure("\(name) was installed")
            } catch let problem as AppReplacement.Problem { print("refused \(name):", problem.localizedDescription) }
            precondition(version(app) == before && AppSignature.team(of: app) == input[3], "\(name) touched the installed app")
        }
        func shell(_ path: String, _ arguments: [String]) throws { let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = arguments; p.standardError = FileHandle.nullDevice; try p.run(); p.waitUntilExit() }
        func altered(_ change: (URL) throws -> Void) throws -> URL {
            let folder = work.appendingPathComponent(UUID().uuidString), zip = folder.appendingPathExtension("zip")
            try shell("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path])
            try change(folder.appendingPathComponent("Daydeck.app"))
            try shell("/usr/bin/ditto", ["-c", "-k", "--keepParent", folder.appendingPathComponent("Daydeck.app").path, zip.path])
            return zip
        }
        let app = try installed()
        precondition(version(app) == old)
        try AppReplacement.run(archive: archive, replacing: app, identifier: id, team: team, expected: new, newerThan: old)
        precondition(version(app) == new && AppSignature.isTrusted(app, identifier: id, team: team))
        print("updated \(old) to \(version(app))")
        try refused("another team", archive, team: "ABCDE12345", expected: new, than: old)
        try refused("same version", archive, team: team, expected: new, than: new)
        try refused("unexpected version", archive, team: team, expected: "9.9.9", than: old)
        try refused("changed resource", try altered { try Data("x".utf8).write(to: $0.appendingPathComponent("Contents/Resources/extra.txt")) }, team: team, expected: new, than: old)
        try refused("re-signed app", try altered { try shell("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", $0.path]) }, team: team, expected: new, than: old)
        let junk = work.appendingPathComponent("junk.zip"); try Data("not a zip".utf8).write(to: junk)
        try refused("broken download", junk, team: team, expected: new, than: old)
        print("PASS: real update, six refusals")
    }
}
