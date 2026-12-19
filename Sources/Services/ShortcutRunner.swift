import Foundation

/// Runs the user's own shortcuts for the shortcut keys.
enum ShortcutRunner {
    static func command(_ arguments: [String], timeout: TimeInterval) async -> (ok: Bool, message: String) {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                let errors = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                process.arguments = arguments
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = FileHandle.nullDevice
                process.standardError = errors
                do { try process.run() } catch { done.resume(returning: (false, error.localizedDescription)); return }
                // A permission prompt can keep the shortcut waiting. Give up and try again at the next refresh.
                let stop = DispatchWorkItem { process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
                let data = errors.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                stop.cancel()
                let message = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
                done.resume(returning: (process.terminationStatus == 0, process.terminationReason == .uncaughtSignal ? L("等待逾時。") : message))
            }
        }
    }
}
