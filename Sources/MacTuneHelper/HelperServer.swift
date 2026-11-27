import Foundation
import Darwin

private struct AuthMessage: Codable {
    var token: String
}

private final class HelperClientConnection {
    let fd: Int32
    private let writeLock = NSLock()
    private(set) var closed = false

    init(fd: Int32) {
        self.fd = fd
    }

    func send(_ data: Data) -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard !closed else { return false }
        if UnixSocket.writeAll(fd: fd, data: data) {
            return true
        }
        closeLocked()
        return false
    }

    func close() {
        writeLock.lock()
        closeLocked()
        writeLock.unlock()
    }

    private func closeLocked() {
        guard !closed else { return }
        closed = true
        Darwin.shutdown(fd, SHUT_RDWR)
        Darwin.close(fd)
    }
}

/// Unix-socket server. Only the requesting user (verified with getpeereid)
/// and a random session token can talk to it.
final class HelperServer {
    private let socketPath: String
    private let token: String
    private let expectedUID: uid_t
    private let spotlight: SpotlightController

    private var listenFD: Int32 = -1
    private let clientsLock = NSLock()
    private var clients: [Int32: HelperClientConnection] = [:]
    private let stateLock = NSLock()
    private var lastEmptyAt = Date()

    var onShutdownRequested: (() -> Void)?

    init(socketPath: String, token: String, expectedUID: uid_t, spotlight: SpotlightController) {
        self.socketPath = socketPath
        self.token = token
        self.expectedUID = expectedUID
        self.spotlight = spotlight
    }

    var connectedClients: Int {
        clientsLock.lock()
        defer { clientsLock.unlock() }
        return clients.count
    }

    var emptySince: Date {
        stateLock.lock()
        defer { stateLock.unlock() }
        return lastEmptyAt
    }

    func start() throws {
        unlink(socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw HelperError.socket("Could not create helper socket")
        }

        guard var address = UnixSocket.makeAddress(path: socketPath) else {
            close(fd)
            throw HelperError.socket("Invalid socket path")
        }

        UnixSocket.setNoSigPipe(fd: fd)

        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                bind(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        guard bindResult == 0 else {
            close(fd)
            throw HelperError.socket("Could not bind helper socket: \(String(cString: strerror(errno)))")
        }

        chmod(socketPath, 0o600)
        if let passwordEntry = getpwuid(expectedUID) {
            chown(socketPath, expectedUID, passwordEntry.pointee.pw_gid)
        }

        guard listen(fd, 16) == 0 else {
            close(fd)
            unlink(socketPath)
            throw HelperError.socket("Could not listen on helper socket")
        }

        listenFD = fd
        lastEmptyAt = Date()

        Thread.detachNewThread { [weak self] in
            self?.acceptLoop()
        }
    }

    func stop() {
        clientsLock.lock()
        let open = Array(clients.values)
        clients.removeAll()
        clientsLock.unlock()

        open.forEach { $0.close() }

        if listenFD >= 0 {
            shutdown(listenFD, SHUT_RDWR)
            close(listenFD)
            listenFD = -1
        }
        unlink(socketPath)
    }

    func broadcast(_ data: Data) {
        clientsLock.lock()
        let open = Array(clients.values)
        clientsLock.unlock()

        for connection in open {
            if !connection.send(data) {
                remove(connection)
            }
        }
    }

    // MARK: - Accepting

    private func acceptLoop() {
        while listenFD >= 0 {
            let fd = accept(listenFD, nil, nil)
            if fd < 0 {
                if errno == EINTR { continue }
                break
            }
            UnixSocket.setNoSigPipe(fd: fd)
            Thread.detachNewThread { [weak self] in
                self?.serve(fd: fd)
            }
        }
    }

    private func serve(fd: Int32) {
        var fdTransferred = false
        var buffer = Data()

        defer {
            if !fdTransferred {
                close(fd)
            }
        }

        guard UnixSocket.peerUID(fd: fd) == expectedUID else {
            sendUnauthorized(fd: fd)
            return
        }

        guard waitForReadable(fd, seconds: 5),
              let line = UnixSocket.readLine(fd: fd, buffer: &buffer),
              let data = line.data(using: .utf8),
              let auth = HelperJSON.decode(AuthMessage.self, from: data),
              constantTimeEquals(auth.token, token)
        else {
            sendUnauthorized(fd: fd)
            return
        }

        let connection = HelperClientConnection(fd: fd)
        fdTransferred = true
        clientsLock.lock()
        clients[fd] = connection
        clientsLock.unlock()

        let hello = HelperHello(
            type: "hello",
            version: HelperSocket.protocolVersion,
            helperPid: getpid(),
            isRoot: geteuid() == 0
        )
        if let data = HelperJSON.line(hello) {
            _ = connection.send(data)
        }

        while let line = UnixSocket.readLine(fd: fd, buffer: &buffer) {
            guard let data = line.data(using: .utf8) else { continue }
            guard let command = HelperJSON.decode(HelperCommand.self, from: data) else {
                if let reply = HelperJSON.line(HelperResult(ok: false, message: "Malformed request", output: nil)) {
                    _ = connection.send(reply)
                }
                continue
            }

            let result = handle(command)
            if let data = HelperJSON.line(result) {
                _ = connection.send(data)
            }

            if command.action == "shutdown" {
                break
            }
        }

        remove(connection)
    }

    private func waitForReadable(_ fd: Int32, seconds: Int) -> Bool {
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let result = poll(&descriptor, 1, Int32(seconds * 1000))
        return result > 0 && (descriptor.revents & Int16(POLLIN)) != 0
    }

    private func sendUnauthorized(fd: Int32) {
        let reply = HelperResult(ok: false, message: "Not authorized", output: nil)
        if let data = HelperJSON.line(reply) {
            _ = UnixSocket.writeAll(fd: fd, data: data)
        }
    }

    private func remove(_ connection: HelperClientConnection) {
        connection.close()
        clientsLock.lock()
        clients.removeValue(forKey: connection.fd)
        let nowEmpty = clients.isEmpty
        clientsLock.unlock()

        if nowEmpty {
            stateLock.lock()
            lastEmptyAt = Date()
            stateLock.unlock()
        }
    }

    // MARK: - Commands

    private func handle(_ command: HelperCommand) -> HelperResult {
        switch command.action {
        case "ping":
            return HelperResult(id: command.id, ok: true, message: "pong", output: nil)

        case "purge":
            return handlePurge(command)

        case "flushDNS":
            return handleDNS(command)

        case "spotlight":
            return handleSpotlight(command)

        case "kill":
            return handleKill(command)

        case "shutdown":
            onShutdownRequested?()
            return HelperResult(id: command.id, ok: true, message: "Helper stopped", output: nil)

        default:
            return HelperResult(id: command.id, ok: false, message: "Unknown action", output: nil)
        }
    }

    private func handlePurge(_ command: HelperCommand) -> HelperResult {
        var before = MTMemoryStats()
        var after = MTMemoryStats()
        _ = mt_memory_stats(&before)

        let result = CommandRunner.run("/usr/sbin/purge", [], timeout: 90)

        _ = mt_memory_stats(&after)
        let beforeUsed = MemoryMath.usedBytes(before)
        let afterUsed = MemoryMath.usedBytes(after)
        let reclaimed = beforeUsed > afterUsed ? beforeUsed - afterUsed : 0

        guard result.succeeded else {
            let detail = result.trimmedOutput
            return HelperResult(
                id: command.id,
                ok: false,
                message: detail.isEmpty ? "Purge failed" : "Purge failed: \(detail)",
                output: detail
            )
        }

        var message = "Memory purged"
        if reclaimed > 8 * 1_048_576 {
            let mb = Double(reclaimed) / 1_048_576.0
            message = "Memory purged · \(Int(mb.rounded())) MB reclaimed"
        }

        return HelperResult(
            id: command.id,
            ok: true,
            message: message,
            output: nil,
            reclaimedBytes: reclaimed
        )
    }

    private func handleDNS(_ command: HelperCommand) -> HelperResult {
        let flush = CommandRunner.run("/usr/bin/dscacheutil", ["-flushcache"], timeout: 30)
        let restart = CommandRunner.run("/usr/bin/killall", ["-HUP", "mDNSResponder"], timeout: 20)

        guard flush.succeeded, restart.succeeded else {
            let detail = flush.trimmedOutput.isEmpty ? restart.trimmedOutput : flush.trimmedOutput
            return HelperResult(
                id: command.id,
                ok: false,
                message: detail.isEmpty ? "DNS cache could not be cleared" : "DNS cache could not be cleared: \(detail)",
                output: detail
            )
        }

        return HelperResult(
            id: command.id,
            ok: true,
            message: "DNS cache cleared",
            output: nil
        )
    }

    private func handleSpotlight(_ command: HelperCommand) -> HelperResult {
        if command.enabled == true {
            let outcome = spotlight.resume()
            return HelperResult(
                id: command.id,
                ok: outcome.ok,
                message: outcome.message,
                output: nil,
                spotlightPausedUntil: outcome.ok ? 0 : nil
            )
        }

        let seconds = command.autoResumeSeconds ?? SpotlightDefaults.autoResumeSeconds
        let outcome = spotlight.pause(seconds: seconds)
        return HelperResult(
            id: command.id,
            ok: outcome.ok,
            message: outcome.message,
            output: nil,
            spotlightPausedUntil: outcome.until.map { UInt64($0.timeIntervalSince1970 * 1000) }
        )
    }

    private func handleKill(_ command: HelperCommand) -> HelperResult {
        guard let targets = command.targets, !targets.isEmpty, targets.count <= 12 else {
            return HelperResult(id: command.id, ok: false, message: "No processes were specified", output: nil)
        }

        let confirmRoot = command.confirmRoot ?? false
        var stopped: [String] = []
        var failures: [String] = []

        for target in targets {
            if target.pid == getpid() {
                failures.append("The helper cannot stop itself")
                continue
            }

            var info = MTProcess()
            guard mt_process_info(target.pid, &info) == 1 else {
                // Already gone is the outcome we wanted.
                stopped.append(target.expectedName)
                continue
            }

            let currentName = info.nameString.isEmpty ? info.pathString : info.nameString
            let displayName = target.expectedName.isEmpty ? currentName : target.expectedName

            guard KillSafety.namesMatch(expected: target.expectedName, current: currentName) else {
                failures.append("\(displayName) changed since it was listed")
                continue
            }

            if let reason = KillSafety.refusalReason(
                name: currentName,
                pid: target.pid,
                uid: info.uid,
                confirmRoot: confirmRoot
            ) {
                failures.append(reason)
                continue
            }

            if kill(target.pid, SIGTERM) != 0 {
                if errno == ESRCH {
                    stopped.append(displayName)
                } else {
                    failures.append("\(displayName): \(String(cString: strerror(errno)))")
                }
                continue
            }

            var alive = true
            for _ in 0..<12 {
                usleep(100_000)
                if !processExists(target.pid) {
                    alive = false
                    break
                }
            }

            if alive {
                _ = kill(target.pid, SIGKILL)
                usleep(150_000)
            }

            if processExists(target.pid) {
                failures.append("\(displayName) did not exit")
            } else {
                stopped.append(displayName)
            }
        }

        let total = targets.count
        var message: String
        if failures.isEmpty {
            if total == 1 {
                message = "Stopped \(stopped.first ?? "process")"
            } else {
                message = "Stopped \(stopped.count) processes"
            }
        } else if stopped.isEmpty {
            message = failures[0]
        } else {
            message = "Stopped \(stopped.count) of \(total) processes. \(failures[0])"
        }

        return HelperResult(
            id: command.id,
            ok: failures.isEmpty,
            message: message,
            output: failures.isEmpty ? nil : failures.joined(separator: ". ")
        )
    }

    private func processExists(_ pid: Int32) -> Bool {
        if kill(pid, 0) == 0 { return true }
        return errno != ESRCH
    }

    private func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        if a.count != b.count { return false }
        var difference: UInt8 = 0
        for index in 0..<a.count {
            difference |= a[index] ^ b[index]
        }
        return difference == 0
    }
}

enum HelperError: Error, CustomStringConvertible {
    case socket(String)

    var description: String {
        switch self {
        case .socket(let message): return message
        }
    }
}
