import AppKit
import Foundation

enum Elevation {
    struct Failure: Error {
        let message: String
    }

    static func helperBinaryPath() -> String? {
        var candidates: [URL] = []
        if let executable = Bundle.main.executableURL {
            candidates.append(executable.deletingLastPathComponent().appendingPathComponent("mactune-helper"))
        }
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build/bin/mactune-helper"))

        for candidate in candidates {
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate.path
            }
        }
        return nil
    }

    static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        arc4random_buf(&bytes, bytes.count)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Blocks the calling (main) thread while SecurityAgent asks for a password.
    /// The caller shows the dashboard first so the window is painted behind the dialog.
    static func launch(helperPath: String, socketPath: String, token: String, uid: uid_t) -> Result<Void, Failure> {
        let parts = [helperPath, "--socket", socketPath, "--token", token, "--uid", "\(uid)"]
        let shellCommand = parts.map(shellQuote).joined(separator: " ")
            + " </dev/null >/dev/null 2>&1 &"

        let prompt = "MacTune reads the fan and temperature sensors with administrator access and applies repairs only when you ask."
        let appleScript = "do shell script \"\(escapeForAppleScript(shellCommand))\" "
            + "with administrator privileges with prompt \"\(escapeForAppleScript(prompt))\""

        guard let script = NSAppleScript(source: appleScript) else {
            return .failure(Failure(message: "MacTune could not prepare the admin request"))
        }

        var errorInfo: NSDictionary?
        _ = script.executeAndReturnError(&errorInfo)

        guard let errorInfo else {
            return .success(())
        }

        let number = errorInfo["NSAppleScriptErrorNumber"] as? Int ?? 0
        if number == -128 {
            return .failure(Failure(message: "Administrator access was cancelled"))
        }

        if let message = errorInfo["NSAppleScriptErrorMessage"] as? String,
           !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failure(Failure(message: message))
        }

        return .failure(Failure(message: "MacTune could not start the privileged helper"))
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func escapeForAppleScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
