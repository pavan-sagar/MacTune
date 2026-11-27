import Foundation
import Darwin

/// Streams the SMC sampler from powermetrics and keeps the latest fan and
/// CPU die temperature. Runs for the lifetime of the privileged helper.
final class PowerMetricsReader {
    struct Snapshot {
        var tempC: Double?
        var fanRpm: Int?
        var updatedAt: Date?
        var error: String?
    }

    private let queue = DispatchQueue(label: "com.mactune.powermetrics")
    private let lock = NSLock()
    private var tempC: Double?
    private var fanRpm: Int?
    private var updatedAt: Date?
    private var error: String?

    private var process: Process?
    private var lineBuffer = Data()
    private var retryScheduled = false
    private var stopped = false

    private static let fanRegex = try! NSRegularExpression(
        pattern: "(?i)fan[^:\\n]*:\\s*([0-9]+(?:\\.[0-9]+)?)\\s*rpm"
    )
    private static let tempRegex = try! NSRegularExpression(
        pattern: "(?i)cpu[^:\\n]*temperature[^:\\n]*:\\s*([0-9]+(?:\\.[0-9]+)?)\\s*c\\b"
    )

    var snapshot: Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(tempC: tempC, fanRpm: fanRpm, updatedAt: updatedAt, error: error)
    }

    func start() {
        queue.async { [weak self] in
            self?.launch()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopped = true
            self.process?.terminate()
            self.process = nil
        }
    }

    private func setError(_ message: String) {
        lock.lock()
        error = message
        lock.unlock()
    }

    private func launch() {
        guard !stopped, process == nil else { return }

        guard geteuid() == 0 else {
            setError("Root access is required for SMC sensors")
            return
        }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/powermetrics")
        child.arguments = [
            "-i", "2000",
            "-n", "-1",
            "-b", "1",
            "--samplers", "smc",
            "--handle-invalid-values"
        ]

        let pipe = Pipe()
        child.standardOutput = pipe
        child.standardError = pipe

        child.terminationHandler = { [weak self] finished in
            guard let self else { return }
            self.queue.async {
                self.process = nil
                let status = finished.terminationStatus
                if !self.stopped {
                    self.setError("powermetrics stopped with status \(status)")
                    self.scheduleRetry()
                }
            }
        }

        do {
            try child.run()
        } catch {
            setError("powermetrics could not start")
            scheduleRetry()
            return
        }

        process = child

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { return }
            self?.queue.async {
                self?.consume(data)
            }
        }
    }

    private func scheduleRetry() {
        guard !retryScheduled, !stopped else { return }
        retryScheduled = true
        queue.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self else { return }
            self.retryScheduled = false
            self.launch()
        }
    }

    private func consume(_ data: Data) {
        lineBuffer.append(data)
        if lineBuffer.count > 2_000_000 {
            lineBuffer.removeAll(keepingCapacity: true)
        }

        while let newline = lineBuffer.firstIndex(of: 0x0A) {
            let lineData = lineBuffer[lineBuffer.startIndex..<newline]
            lineBuffer.removeSubrange(lineBuffer.startIndex...newline)
            guard let line = String(data: Data(lineData), encoding: .utf8) else { continue }
            parse(line)
        }
    }

    private func parse(_ line: String) {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        var changed = false

        if let match = PowerMetricsReader.fanRegex.firstMatch(in: line, range: range),
           let valueRange = Range(match.range(at: 1), in: line),
           let value = Double(line[valueRange]) {
            lock.lock()
            fanRpm = Int(value.rounded())
            updatedAt = Date()
            error = nil
            lock.unlock()
            changed = true
        }

        if let match = PowerMetricsReader.tempRegex.firstMatch(in: line, range: range),
           let valueRange = Range(match.range(at: 1), in: line),
           let value = Double(line[valueRange]), value > 1, value < 130 {
            lock.lock()
            tempC = value
            updatedAt = Date()
            error = nil
            lock.unlock()
            changed = true
        }

        _ = changed
    }
}
