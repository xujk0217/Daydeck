import AppKit
import Combine
import Security

/// Looks for a newer release on GitHub and installs it when the user asks.
/// A download is only accepted when Apple notarized it and the same developer signed it as the app that is running.
@MainActor
final class Updater: ObservableObject {
    struct Release: Equatable {
        let version: String
        let notes: String
        let page: URL
        let download: URL?
    }

    enum Phase: Equatable { case idle, checking, downloading, installing }

    static let shared = Updater()
    @Published private(set) var available: Release?
    @Published private(set) var phase = Phase.idle
    @Published private(set) var message: String?
    @Published var automatic = UserDefaults.standard.object(forKey: "daydeck.updates.automatic") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "daydeck.updates.automatic") }
    }
    private static let checkedKey = "daydeck.updates.checked"

    var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// Builds from source have no Developer ID signature to compare with, so they are only told where the release is.
    var canInstall: Bool {
        available?.download != nil && AppSignature.team(of: Bundle.main.bundleURL) != nil
            && FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
    }

    /// At most once a day, and only while the user leaves it on.
    func checkDaily() async {
        let last = UserDefaults.standard.object(forKey: Self.checkedKey) as? Date ?? .distantPast
        guard automatic, phase == .idle, Date().timeIntervalSince(last) > 72_000 else { return }
        await check(quiet: true)
    }

    func check(quiet: Bool = false) async {
        guard phase == .idle else { return }
        phase = .checking
        message = nil
        defer { phase = .idle }
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/xujk0217/Daydeck/releases/latest")!)
            request.timeoutInterval = 15
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let release = Self.parse(data) else { throw URLError(.badServerResponse) }
            UserDefaults.standard.set(Date(), forKey: Self.checkedKey)
            available = Self.isNewer(release.version, than: current) ? release : nil
            if available == nil && !quiet { message = L("已經是最新版。") }
        } catch {
            if !quiet { message = L("無法檢查更新，請確認網路後再試。") }
        }
    }

    func install() async {
        guard phase == .idle, canInstall, let release = available, let download = release.download,
              let team = AppSignature.team(of: Bundle.main.bundleURL), let identifier = Bundle.main.bundleIdentifier else { return }
        phase = .downloading
        message = nil
        do {
            let (file, response) = try await URLSession.shared.download(from: download)
            defer { try? FileManager.default.removeItem(at: file) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            phase = .installing
            let app = Bundle.main.bundleURL, version = current
            try await Task.detached {
                try AppReplacement.run(archive: file, replacing: app, identifier: identifier, team: team, expected: release.version, newerThan: version)
            }.value
            AppReplacement.reopen(app)
            NSApp.terminate(nil)
        } catch {
            phase = .idle
            message = (error as? AppReplacement.Problem)?.localizedDescription ?? L("下載失敗，請稍後再試。")
        }
    }

    nonisolated static func parse(_ data: Data) -> Release? {
        guard let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any], row["draft"] as? Bool != true, row["prerelease"] as? Bool != true,
              let tag = row["tag_name"] as? String, let page = (row["html_url"] as? String).flatMap(URL.init), isOurs(page) else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard version.range(of: #"^\d+(\.\d+){1,3}$"#, options: .regularExpression) != nil else { return nil }
        let download = (row["assets"] as? [[String: Any]] ?? []).first { $0["name"] as? String == "Daydeck-\(version).zip" }
            .flatMap { $0["browser_download_url"] as? String }.flatMap(URL.init).flatMap { isOurs($0) ? $0 : nil }
        return Release(version: version, notes: row["body"] as? String ?? "", page: page, download: download)
    }

    private nonisolated static func isOurs(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com" && url.path.hasPrefix("/xujk0217/Daydeck/releases/")
    }

    nonisolated static func isNewer(_ version: String, than other: String) -> Bool {
        version.compare(other, options: .numeric) == .orderedDescending
    }
}

/// Reads and checks code signatures.
enum AppSignature {
    /// The team that signed an app with a Developer ID certificate. Nil for local and development builds.
    static func team(of app: URL) -> String? {
        var code: SecStaticCode?
        var details: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              satisfies(code, developerID),
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &details) == errSecSuccess else { return nil }
        return (details as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    static func isTrusted(_ app: URL, identifier: String, team: String) -> Bool {
        // Both end up inside a requirement, so nothing but plain identifiers may pass.
        guard [identifier, team].allSatisfy({ $0.range(of: #"^[A-Za-z0-9.-]+$"#, options: .regularExpression) != nil }) else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return satisfies(code, "\(developerID) and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(identifier)\" and notarized")
    }

    private static let developerID = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"

    private static func satisfies(_ code: SecStaticCode, _ text: String) -> Bool {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }
}

enum AppReplacement {
    struct Problem: LocalizedError { let errorDescription: String? }

    /// Unpacks, checks and only then swaps the app. The installed app is untouched until every check has passed.
    static func run(archive: URL, replacing app: URL, identifier: String, team: String, expected: String, newerThan version: String) throws {
        let manager = FileManager.default
        // On the app's own volume, so the final step is a rename rather than a copy.
        let folder = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? manager.removeItem(at: folder) }
        let unpack = Process()
        unpack.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unpack.arguments = ["-x", "-k", archive.path, folder.path]
        unpack.standardError = FileHandle.nullDevice
        try unpack.run()
        unpack.waitUntilExit()
        let fresh = folder.appendingPathComponent("Daydeck.app")
        guard unpack.terminationStatus == 0, manager.fileExists(atPath: fresh.path) else { throw Problem(errorDescription: L("下載的檔案不完整，沒有安裝。")) }
        guard AppSignature.isTrusted(fresh, identifier: identifier, team: team) else {
            throw Problem(errorDescription: L("無法確認這個版本來自同一位開發者，沒有安裝。"))
        }
        let found = NSDictionary(contentsOf: fresh.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String ?? ""
        guard found == expected, Updater.isNewer(found, than: version) else { throw Problem(errorDescription: L("下載的版本不對，沒有安裝。")) }
        do { _ = try manager.replaceItemAt(app, withItemAt: fresh) } catch { throw Problem(errorDescription: L("無法取代目前的 App。請從 GitHub 下載後自行安裝。")) }
    }

    /// Waits for this process to end, then opens the new version.
    static func reopen(_ app: URL) {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "while /bin/kill -0 \"$0\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$1\"", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? helper.run()
    }
}
