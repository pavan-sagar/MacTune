import Foundation

enum ProcessSafety {
    case safeClose
    case safeRestart
    case leaveRunning

    var label: String {
        switch self {
        case .safeClose: return "Safe to close"
        case .safeRestart: return "Safe to restart"
        case .leaveRunning: return "Leave it running"
        }
    }

    var isSafe: Bool { self != .leaveRunning }
}

enum ProcessFamily {
    case chromeRenderer
    case chromeHelper
    case chromeApp
    case safari
    case spotlight
    case icloud
    case kernel
    case windowServer
    case timeMachine
    case photos
    case xprotect
    case loginItem
    case systemDaemon
    case generic
}

enum ProcessDisplay {
    private static let loginItemMarkers: [String] = [
        "cleanmymac", "dropbox", "onedrive", "google drive", "googledrive",
        "backblaze", "crashplan", "creative cloud", "adobe creative",
        "logi options", "logitech", "alt tab", "jumpcut", "keepingyouawake",
        "raycast", "alttab", "microsoft auto update", "steam"
    ]

    static let restartableDaemons: Set<String> = [
        "cloudd", "bird", "nsurlsessiond", "cloudphotosd",
        "photoanalysisd", "mediaanalysisd", "backupd", "backupd-helper"
    ]

    static func safety(for process: WireProcess) -> ProcessSafety {
        if KillSafety.isProtected(name: process.name, pid: process.pid) {
            return .leaveRunning
        }
        if process.runsAsRoot {
            return restartableDaemons.contains(process.name.lowercased()) ? .safeRestart : .leaveRunning
        }
        return .safeClose
    }

    static func isOwnUtility(_ process: WireProcess) -> Bool {
        let hay = haystack(process)
        return process.pid == getpid()
            || hay.contains("mactune-helper")
            || hay.contains("/mactune.app/")
    }

    static func haystack(_ process: WireProcess) -> String {
        (process.name + " " + process.path).lowercased()
    }

    static func family(of process: WireProcess) -> ProcessFamily {
        let hay = haystack(process)
        let name = process.name.lowercased()

        if name == "kernel_task" { return .kernel }
        if name == "windowserver" { return .windowServer }

        if hay.contains("google chrome helper (renderer)") { return .chromeRenderer }
        if hay.contains("google chrome helper") { return .chromeHelper }
        if hay.contains("google chrome.app/contents/macos/google chrome") { return .chromeApp }

        if hay.contains("com.apple.webkit") || hay.contains("safari") { return .safari }

        if name == "mds" || name == "mds_stores" || name == "mdworker" ||
            name == "mdworker_shared" || hay.contains("metadata.framework") {
            return .spotlight
        }

        if name == "cloudd" || name == "bird" || name == "nsurlsessiond" ||
            name == "cloudphotosd" || name == "fileproviderd" {
            return .icloud
        }

        if name == "backupd" || name == "backupd-helper" || hay.contains("timemachine") {
            return .timeMachine
        }

        if name == "photoanalysisd" || name == "mediaanalysisd" || name == "photolibraryd" {
            return .photos
        }

        if name.contains("xprotect") { return .xprotect }

        if loginItemMarkers.contains(where: { hay.contains($0) }) { return .loginItem }

        if hay.contains("mdworker") || hay.contains("spotlight") { return .spotlight }

        if isSystemDaemon(name: name) { return .systemDaemon }

        return .generic
    }

    static func friendlyName(_ process: WireProcess) -> String {
        let name = process.name
        let hay = haystack(process)

        switch family(of: process) {
        case .chromeRenderer: return "Chrome renderer"
        case .chromeHelper: return "Chrome helper"
        case .chromeApp: return "Google Chrome"
        case .kernel: return "Kernel task"
        case .windowServer: return "WindowServer"
        case .spotlight:
            if name == "mds_stores" { return "Spotlight indexer" }
            if name == "mdworker_shared" || name == "mdworker" { return "Spotlight worker" }
            return "Spotlight"
        case .icloud:
            if name == "bird" { return "iCloud Drive" }
            if name == "nsurlsessiond" { return "Background downloads" }
            return "iCloud sync"
        case .timeMachine: return "Time Machine"
        case .photos:
            return name == "photoanalysisd" ? "Photos analysis" : "Media analysis"
        case .xprotect: return "Xprotect scan"
        case .systemDaemon:
            if name == "sysmond" { return "System monitor" }
            if name == "coreduetd" { return "Duet activity" }
            if name == "syspolicyd" { return "Security policy" }
            return prettify(name)
        case .loginItem:
            if hay.contains("cleanmymac") { return "CleanMyMac health monitor" }
            if hay.contains("dropbox") { return "Dropbox" }
            if hay.contains("onedrive") { return "OneDrive" }
            if hay.contains("google drive") || hay.contains("googledrive") { return "Google Drive" }
            if hay.contains("backblaze") { return "Backblaze" }
            if hay.contains("crashplan") { return "CrashPlan" }
            if hay.contains("creative cloud") || hay.contains("adobe creative") { return "Creative Cloud" }
            if hay.contains("logi") || hay.contains("logitech") { return "Logi Options" }
            if hay.contains("raycast") { return "Raycast" }
            if hay.contains("steam") { return "Steam" }
            return prettify(name)
        case .safari:
            if hay.contains("webcontent") { return "Safari web content" }
            if hay.contains("webkit.gpu") || hay.contains("webkit.gpuprocess") { return "Safari graphics" }
            return "Safari"
        case .generic:
            if name == "Google Chrome Helper (Renderer)" { return "Chrome renderer" }
            if name == "app_mode_loader" { return "Chrome app launcher" }
            return prettify(name)
        }
    }

    static func icon(for family: ProcessFamily) -> String {
        switch family {
        case .chromeRenderer, .chromeHelper, .chromeApp: return "globe"
        case .safari: return "safari"
        case .spotlight: return "magnifyingglass"
        case .icloud: return "cloud"
        case .kernel: return "thermometer.sun"
        case .windowServer: return "display"
        case .timeMachine: return "externaldrive"
        case .photos: return "photo"
        case .xprotect: return "shield.lefthalf.filled"
        case .loginItem: return "power"
        case .systemDaemon: return "gearshape"
        case .generic: return "cpu"
        }
    }

    static func icon(for process: WireProcess) -> String {
        icon(for: family(of: process))
    }

    static func prettify(_ name: String) -> String {
        var value = name
        for suffix in [" Helper (Renderer)", " Helper (GPU)", " Helper (Plugin)", " Helper"] {
            if value.hasSuffix(suffix) {
                value.removeLast(suffix.count)
                if suffix.contains("Renderer") { value += " renderer" }
                if suffix.contains("GPU") { value += " graphics" }
                break
            }
        }
        if value.hasPrefix("com.apple.") {
            value = String(value.dropFirst("com.apple.".count))
        }
        value = value.replacingOccurrences(of: "_", with: " ")
        if value.count > 34 {
            value = String(value.prefix(33)) + "…"
        }
        return value
    }

    private static func isSystemDaemon(name: String) -> Bool {
        let daemons: Set<String> = [
            "sysmond", "coreduetd", "syspolicyd", "runningboardd", "distnoted",
            "useractivityd", "contextstored", "duetexpertd", "knowledge-agent",
            "spotlightknowledged", "corespotlightd", "suggestd", "biometrickitd",
            "universalaccessd", "universalcontrol", "controlcenter", "notifyd"
        ]
        return daemons.contains(name.lowercased())
    }
}

extension UInt32 {
    var accountLabel: String {
        if self == 0 { return "root" }
        if self == getuid() { return "you" }
        return "system"
    }
}
