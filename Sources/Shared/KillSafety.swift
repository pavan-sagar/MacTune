import Foundation

enum KillSafety {
    /// Processes that keep the session alive. Never send a signal to these.
    static let protectedNames: Set<String> = [
        "kernel_task", "launchd", "windowserver", "loginwindow", "dock", "finder",
        "systemuiserver", "opendirectoryd", "securityd", "configd", "powerd",
        "hidd", "hidsystem", "coreaudiod", "watchdogd", "syslogd", "notifyd",
        "distnoted", "launchservicesd", "runningboardd", "tccd", "trustd",
        "apsd", "cfprefsd", "logd", "mds", "mds_stores", "mdworker",
        "mdworker_shared", "spindump", "syspolicyd", "storekitagent",
        "symptomsd", "route", "sysdiagnosed", "thermald"
    ]

    static func normalized(_ name: String) -> String {
        var value = name.lowercased()
        if value.contains("/") {
            value = value.split(separator: "/").last.map(String.init) ?? value
        }
        if value.hasSuffix(".app") { value.removeLast(4) }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isProtected(name: String, pid: Int32) -> Bool {
        if pid <= 1 { return true }
        let normalizedName = normalized(name)
        if protectedNames.contains(normalizedName) { return true }
        // Match helper variants such as "Google Chrome Helper" safely while
        // still protecting anything that is clearly a system process.
        return normalizedName.hasPrefix("launchd") || normalizedName.hasPrefix("windowserver")
    }

    static func namesMatch(expected: String, current: String) -> Bool {
        let a = normalized(expected)
        let b = normalized(current)
        if a.isEmpty || b.isEmpty { return false }
        return a == b || a.contains(b) || b.contains(a)
    }

    static func refusalReason(name: String, pid: Int32, uid: UInt32, confirmRoot: Bool) -> String? {
        if pid <= 1 { return "That process is part of macOS and cannot be terminated" }
        if isProtected(name: name, pid: pid) {
            return "That process is critical to macOS and cannot be terminated"
        }
        if uid == 0 && !confirmRoot {
            return "That process runs as root and needs explicit confirmation"
        }
        return nil
    }
}
