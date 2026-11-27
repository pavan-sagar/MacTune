import Foundation

/// Owns the temporary Spotlight pause. The helper always restores indexing
/// itself — on the timer, on client disconnect, or on shutdown.
final class SpotlightController {
    private let mdutil = "/usr/bin/mdutil"
    private let queue = DispatchQueue(label: "com.mactune.spotlight")
    private var deadline: Date?
    private var timer: DispatchSourceTimer?

    /// Called on the controller queue after an automatic resume.
    var onAutoResume: ((String) -> Void)?

    var pausedUntil: Date? {
        queue.sync { deadline }
    }

    struct PauseOutcome {
        var ok: Bool
        var message: String
        var until: Date?
    }

    func pause(seconds: Int) -> PauseOutcome {
        queue.sync {
            let clamped = max(60, min(seconds, SpotlightDefaults.maximumSeconds))
            let disable = CommandRunner.run(mdutil, ["-i", "off", "/"])
            let status = CommandRunner.run(mdutil, ["-s", "/"])
            let combined = (disable.output + "\n" + status.output).lowercased()

            guard disable.succeeded, combined.contains("disabled") else {
                let detail = disable.trimmedOutput.isEmpty ? status.trimmedOutput : disable.trimmedOutput
                let message = detail.isEmpty
                    ? "macOS kept Spotlight indexing enabled"
                    : "macOS kept Spotlight indexing enabled: \(detail)"
                return PauseOutcome(ok: false, message: message, until: nil)
            }

            let until = Date().addingTimeInterval(Double(clamped))
            deadline = until
            scheduleAutoResume(at: until, seconds: clamped)

            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            return PauseOutcome(
                ok: true,
                message: "Indexing paused until \(formatter.string(from: until))",
                until: until
            )
        }
    }

    func resume() -> PauseOutcome {
        queue.sync {
            let outcome = resumeLocked()
            return outcome
        }
    }

    /// Best-effort restore used when the helper is about to exit.
    func resumeSynchronously() {
        queue.sync {
            if deadline != nil {
                _ = resumeLocked(notify: false)
            }
        }
    }

    private func scheduleAutoResume(at date: Date, seconds: Int) {
        timer?.cancel()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + .seconds(seconds), leeway: .seconds(2))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let outcome = self.resumeLocked(notify: false)
            self.onAutoResume?(outcome.message)
        }
        source.resume()
        timer = source
    }

    @discardableResult
    private func resumeLocked(notify: Bool = false) -> PauseOutcome {
        timer?.cancel()
        timer = nil
        deadline = nil

        let enable = CommandRunner.run(mdutil, ["-i", "on", "/"])
        let status = CommandRunner.run(mdutil, ["-s", "/"])
        let combined = (enable.output + "\n" + status.output).lowercased()

        if enable.succeeded && combined.contains("enabled") {
            return PauseOutcome(ok: true, message: "Indexing resumed", until: nil)
        }

        let detail = enable.trimmedOutput.isEmpty ? status.trimmedOutput : enable.trimmedOutput
        return PauseOutcome(
            ok: false,
            message: detail.isEmpty ? "Indexing could not be resumed" : "Indexing could not be resumed: \(detail)",
            until: nil
        )
    }
}
