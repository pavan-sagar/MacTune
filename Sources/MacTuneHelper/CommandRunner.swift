import Foundation

struct CommandResult {
    var status: Int32
    var output: String
    var timedOut = false
    var succeeded: Bool { status == 0 }

    var trimmedOutput: String {
        let value = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count > 1200 {
            return String(value.prefix(1200)) + "…"
        }
        return value
    }
}

enum CommandRunner {
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 120) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8"
        ]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        let payloadLock = NSLock()
        var collected = Data()
        let eof = DispatchSemaphore(value: 0)
        let reader = pipe.fileHandleForReading

        reader.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                eof.signal()
            } else {
                payloadLock.lock()
                collected.append(chunk)
                payloadLock.unlock()
            }
        }

        do {
            try process.run()
        } catch {
            reader.readabilityHandler = nil
            return CommandResult(status: -1, output: "Could not run \(path)")
        }

        var timedOut = false
        if eof.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            usleep(250_000)
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
            _ = eof.wait(timeout: .now() + 1)
        }

        process.waitUntilExit()
        reader.readabilityHandler = nil

        payloadLock.lock()
        let output = String(data: collected, encoding: .utf8) ?? ""
        payloadLock.unlock()

        return CommandResult(
            status: timedOut ? -1 : process.terminationStatus,
            output: timedOut ? "Command timed out" : output,
            timedOut: timedOut
        )
    }
}

enum MemoryMath {
    static func usedBytes(_ stats: MTMemoryStats) -> UInt64 {
        stats.wired_bytes + stats.compressed_bytes + stats.app_bytes
    }
}
