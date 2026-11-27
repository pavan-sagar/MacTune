import Foundation

/// Turns cumulative libproc counters into per-process CPU percentages.
/// Works unprivileged for the current user's processes, and as root for all.
final class ProcessSampler {
    private struct Previous {
        var cpuTime: UInt64
        var sampledAt: UInt64
        var started: UInt64
    }

    private var previous: [Int32: Previous] = [:]
    private let lock = NSLock()
    private let capacity = 4096

    private static let alwaysInteresting: Set<String> = [
        "kernel_task", "windowserver", "mds", "mds_stores", "mdworker",
        "mdworker_shared", "cloudd", "bird", "backupd", "backupd-helper",
        "photoanalysisd", "mediaanalysisd", "coreduetd", "nsurlsessiond",
        "xprotectservice", "xprotectremediator"
    ]

    func sample() -> [WireProcess] {
        lock.lock()
        defer { lock.unlock() }

        var buffer = [MTProcess](repeating: MTProcess(), count: capacity)
        let count = Int(mt_process_snapshot(&buffer, Int32(capacity)))
        guard count > 0 else {
            previous.removeAll(keepingCapacity: true)
            return []
        }

        let now = DispatchTime.now().uptimeNanoseconds
        var nextPrevious: [Int32: Previous] = [:]
        nextPrevious.reserveCapacity(count)
        var result: [WireProcess] = []
        result.reserveCapacity(count)

        for index in 0..<count {
            let process = buffer[index]
            let name = process.nameString
            let path = process.pathString

            var percent = 0.0
            if let last = previous[process.pid],
               last.started == process.start_abstime,
               now > last.sampledAt,
               process.cpu_time_ns >= last.cpuTime {
                let elapsed = Double(now - last.sampledAt) / 1_000_000_000.0
                let consumed = Double(process.cpu_time_ns - last.cpuTime) / 1_000_000_000.0
                if elapsed > 0.05 {
                    percent = (consumed / elapsed) * 100.0
                }
            }

            nextPrevious[process.pid] = Previous(
                cpuTime: process.cpu_time_ns,
                sampledAt: now,
                started: process.start_abstime
            )

            // The kernel scheduler is pid 0. Some SDK versions cannot report a
            // resident size for it, but its CPU time still matters here.
            let interestingName = ProcessSampler.alwaysInteresting.contains(name.lowercased())
            guard percent >= 0.7 || process.resident_bytes >= 110 * 1_048_576 || process.pid == 0 || interestingName else {
                continue
            }

            result.append(WireProcess(
                pid: process.pid,
                ppid: process.ppid,
                uid: process.uid,
                cpu: (percent * 10).rounded() / 10,
                rss: process.resident_bytes,
                threads: process.threads,
                name: name,
                path: path
            ))
        }

        previous = nextPrevious
        return Array(
            result
                .sorted { lhs, rhs in
                    if lhs.cpu == rhs.cpu { return lhs.rss > rhs.rss }
                    return lhs.cpu > rhs.cpu
                }
                .prefix(90)
        )
    }
}
