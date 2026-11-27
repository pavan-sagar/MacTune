import Foundation
import Darwin

/// Fallback termination for the current user's own processes when the
/// privileged helper is unavailable. Root processes are refused.
enum LocalActions {
    struct Outcome {
        var message: String
        var ok: Bool
    }

    static func terminate(targets: [KillTarget], completion: @escaping (Outcome) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var stopped: [String] = []
            var failures: [String] = []

            for target in targets {
                var info = MTProcess()
                guard mt_process_info(target.pid, &info) == 1 else {
                    stopped.append(target.expectedName)
                    continue
                }

                let currentName = info.nameString.isEmpty ? info.pathString : info.nameString
                guard KillSafety.namesMatch(expected: target.expectedName, current: currentName) else {
                    failures.append("\(target.expectedName) changed since it was listed")
                    continue
                }
                guard info.uid == getuid() else {
                    failures.append("\(target.expectedName) needs admin access")
                    continue
                }
                if let reason = KillSafety.refusalReason(
                    name: currentName,
                    pid: target.pid,
                    uid: info.uid,
                    confirmRoot: false
                ) {
                    failures.append(reason)
                    continue
                }

                if kill(target.pid, SIGTERM) != 0 {
                    if errno == ESRCH {
                        stopped.append(target.expectedName)
                    } else {
                        failures.append("\(target.expectedName): \(String(cString: strerror(errno)))")
                    }
                    continue
                }

                var alive = true
                for _ in 0..<10 {
                    usleep(100_000)
                    if !exists(target.pid) {
                        alive = false
                        break
                    }
                }
                if alive {
                    _ = kill(target.pid, SIGKILL)
                    usleep(120_000)
                }

                if exists(target.pid) {
                    failures.append("\(target.expectedName) did not exit")
                } else {
                    stopped.append(target.expectedName)
                }
            }

            let message: String
            if failures.isEmpty {
                message = stopped.count == 1
                    ? "Stopped \(stopped[0])"
                    : "Stopped \(stopped.count) processes"
            } else if stopped.isEmpty {
                message = failures[0]
            } else {
                message = "Stopped \(stopped.count) of \(targets.count) processes. \(failures[0])"
            }

            DispatchQueue.main.async {
                completion(Outcome(message: message, ok: failures.isEmpty))
            }
        }
    }

    private static func exists(_ pid: Int32) -> Bool {
        if kill(pid, 0) == 0 { return true }
        return errno != ESRCH
    }
}
