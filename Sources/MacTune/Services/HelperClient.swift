import Foundation
import Darwin

/// One authenticated connection to the privileged helper.
final class HelperClient {
    private var fd: Int32
    private let queue = DispatchQueue(label: "com.mactune.helper.read")
    private var source: DispatchSourceRead?
    private var buffer = Data()
    private let writeLock = NSLock()
    private var closed = false

    var onLine: ((Data) -> Void)?
    var onClose: ((String) -> Void)?

    private init(fd: Int32) {
        self.fd = fd
    }

    static func open(path: String, token: String) -> HelperClient? {
        guard let fd = UnixSocket.connect(path: path) else { return nil }
        let client = HelperClient(fd: fd)
        let auth = "{\"token\":\"\(token)\"}\n"
        guard client.sendRaw(Data(auth.utf8)) else {
            client.close()
            return nil
        }
        client.start()
        return client
    }

    private func start() {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.drain()
        }
        source.resume()
        self.source = source
    }

    @discardableResult
    func send(_ command: HelperCommand) -> Bool {
        guard let data = HelperJSON.line(command) else { return false }
        return sendRaw(data)
    }

    @discardableResult
    private func sendRaw(_ data: Data) -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard !closed, fd >= 0 else { return false }
        return UnixSocket.writeAll(fd: fd, data: data)
    }

    func close() {
        writeLock.lock()
        if closed {
            writeLock.unlock()
            return
        }
        closed = true
        let descriptor = fd
        fd = -1
        writeLock.unlock()

        source?.cancel()
        source = nil
        if descriptor >= 0 {
            Darwin.close(descriptor)
        }
    }

    private func drain() {
        var chunk = [UInt8](repeating: 0, count: 65_536)

        while true {
            let count = read(fd, &chunk, chunk.count)
            if count > 0 {
                buffer.append(chunk, count: count)
                if buffer.count > 4_000_000 {
                    finish("Admin helper sent an oversized message")
                    return
                }
                emitLines()
            } else if count == 0 {
                finish("Admin helper stopped")
                return
            } else {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { return }
                finish("Admin helper connection lost")
                return
            }
        }
    }

    private func emitLines() {
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            let data = Data(line)
            if !data.isEmpty {
                onLine?(data)
            }
        }
    }

    private func finish(_ reason: String) {
        guard !closed else { return }
        close()
        onClose?(reason)
    }
}
