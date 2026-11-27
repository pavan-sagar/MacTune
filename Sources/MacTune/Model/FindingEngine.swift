import Foundation

enum FindingEngine {
    struct Context {
        var tempC: Double?
        var thermal: ThermalLevel
        var spotlightPaused: Bool
        var memoryPressure: PressureLevel
    }

    static func make(processes: [WireProcess], context: Context) -> [Finding] {
        var findings: [Finding] = []
        var claimed = Set<Int32>()

        var familyByPID: [Int32: ProcessFamily] = [:]
        familyByPID.reserveCapacity(processes.count)
        for process in processes {
            familyByPID[process.pid] = ProcessDisplay.family(of: process)
        }
        func family(_ process: WireProcess) -> ProcessFamily {
            familyByPID[process.pid] ?? .generic
        }

        func claim(_ list: [WireProcess]) {
            claimed.formUnion(list.map(\.pid))
        }

        func targets(_ list: [WireProcess]) -> [KillTarget] {
            list.prefix(8).map { KillTarget(pid: $0.pid, expectedName: $0.name) }
        }

        let temp = context.tempC

        // MARK: Running hot

        if let kernel = processes.first(where: { family($0) == .kernel }) {
            let hot = (temp ?? 0) >= 76 || context.thermal.isStrained
            if kernel.cpu >= 4 && (hot || kernel.cpu >= 14) {
                let detail = hot
                    ? "macOS is slowing the CPU to protect it from heat. The fan stays loud until the temperature drops."
                    : "macOS is limiting the CPU to protect it. This is thermal management, not a runaway app."
                findings.append(Finding(
                    id: "kernel-task",
                    title: hot ? "Your Mac is running hot" : "macOS is limiting the CPU",
                    detail: detail,
                    cpu: kernel.cpu,
                    targets: [KillTarget(pid: kernel.pid, expectedName: kernel.name)],
                    root: true,
                    severity: hot ? .critical : .high,
                    action: .coolDown,
                    icon: "thermometer.sun",
                    safety: .locked,
                    safetyLabel: "Leave it running",
                    actionTitle: "Cool down"
                ))
                claim([kernel])
            }
        }

        // MARK: Chrome

        let chromeRenderers = processes.filter {
            family($0) == .chromeRenderer && $0.cpu >= 8
        }
        let chromeTotal = chromeRenderers.reduce(0) { $0 + $1.cpu }
        if chromeTotal >= 25 {
            let detail = chromeTotal >= 100
                ? "A busy tab, video or background script is keeping both cores working. Closing the helpers makes Chrome reload only the affected tabs."
                : "Open tabs are keeping the CPU busy. Closing the helpers makes Chrome reload them."
            findings.append(Finding(
                id: "chrome-renderers",
                title: "Chrome is using a lot of CPU",
                detail: detail,
                cpu: chromeTotal,
                targets: targets(chromeRenderers),
                root: chromeRenderers.contains(where: \.runsAsRoot),
                severity: chromeTotal >= 150 ? .critical : chromeTotal >= 80 ? .high : .medium,
                action: .terminate,
                icon: "globe",
                safety: .safe,
                safetyLabel: "Safe to close",
                actionTitle: chromeRenderers.count == 1 ? "Close tab" : "Close helpers",
                confirmTitle: chromeRenderers.count == 1 ? "Close this Chrome tab?" : "Close Chrome helpers?",
                heroTitle: chromeRenderers.count == 1 ? "Close tab" : "Close Chrome helpers"
            ))
            claim(chromeRenderers)
        }

        let chromeHelpers = processes.filter {
            family($0) == .chromeHelper && $0.cpu >= 18
        }
        if let busiest = chromeHelpers.max(by: { $0.cpu < $1.cpu }) {
            findings.append(Finding(
                id: "chrome-helpers",
                title: "A Chrome helper is stuck",
                detail: "A shared Chrome process is busy with graphics or audio. Closing it is safe; Chrome recreates it.",
                cpu: busiest.cpu,
                targets: targets(chromeHelpers),
                root: chromeHelpers.contains(where: \.runsAsRoot),
                severity: busiest.cpu >= 60 ? .high : .medium,
                action: .terminate,
                icon: "globe",
                safety: .safe,
                safetyLabel: "Safe to close",
                actionTitle: "Close",
                confirmTitle: "Close this Chrome helper?",
                heroTitle: "Close Chrome helper"
            ))
            claim(chromeHelpers)
        }

        // MARK: Safari

        let safari = processes.filter { family($0) == .safari && $0.cpu >= 10 }
        let safariTotal = safari.reduce(0) { $0 + $1.cpu }
        if safariTotal >= 25 {
            findings.append(Finding(
                id: "safari",
                title: "Safari is working hard",
                detail: "A media-heavy page is using both cores. Closing the web content makes Safari reload the tab.",
                cpu: safariTotal,
                targets: targets(safari),
                root: safari.contains(where: \.runsAsRoot),
                severity: safariTotal >= 90 ? .high : .medium,
                action: .terminate,
                icon: "safari",
                safety: .safe,
                safetyLabel: "Safe to close",
                actionTitle: "Close tabs",
                confirmTitle: "Close the busy Safari tabs?",
                heroTitle: "Close Safari tabs"
            ))
            claim(safari)
        }

        // MARK: Spotlight

        let spotlight = processes.filter { family($0) == .spotlight && $0.cpu >= 5 }
        let spotlightTotal = spotlight.reduce(0) { $0 + $1.cpu }
        if spotlightTotal >= 14 {
            let detail = context.spotlightPaused
                ? "Indexing is paused. Work already queued is still finishing."
                : "macOS is rebuilding its search index, which competes for both cores. Pausing it for 15 minutes gives the CPU a break."
            findings.append(Finding(
                id: "spotlight",
                title: "Spotlight is reindexing",
                detail: detail,
                cpu: spotlightTotal,
                targets: [],
                root: true,
                severity: spotlightTotal >= 55 ? .high : .medium,
                action: context.spotlightPaused ? .none : .pauseSpotlight,
                icon: "magnifyingglass",
                safety: .safe,
                safetyLabel: context.spotlightPaused ? "Already paused" : "Safe to pause",
                actionTitle: "Pause",
                heroTitle: "Pause Spotlight"
            ))
            claim(spotlight)
        }

        // MARK: iCloud

        let icloud = processes.filter { family($0) == .icloud && $0.cpu >= 4 }
        let icloudTotal = icloud.reduce(0) { $0 + $1.cpu }
        if icloudTotal >= 8 {
            findings.append(Finding(
                id: "icloud",
                title: "iCloud is stuck syncing",
                detail: "A large upload or an account issue is keeping iCloud retrying. Restarting it is safe; macOS starts it again on its own.",
                cpu: icloudTotal,
                targets: targets(icloud),
                root: icloud.contains(where: \.runsAsRoot),
                severity: icloudTotal >= 45 ? .high : .medium,
                action: .terminate,
                icon: "cloud",
                safety: .safe,
                safetyLabel: "Safe to restart",
                actionTitle: "Restart",
                confirmTitle: "Restart iCloud sync?",
                heroTitle: "Restart iCloud"
            ))
            claim(icloud)
        }

        // MARK: Display

        if let windowServer = processes.first(where: { family($0) == .windowServer }),
           windowServer.cpu >= 30 {
            findings.append(Finding(
                id: "window-server",
                title: "The display is working hard",
                detail: "Scaling, an extra screen or transparency is costing graphics memory. Try default scaling or fewer displays.",
                cpu: windowServer.cpu,
                targets: [],
                root: true,
                severity: windowServer.cpu >= 65 ? .high : .medium,
                action: .openDisplays,
                icon: "display",
                safety: .locked,
                safetyLabel: "Don't close",
                actionTitle: "Settings",
                heroTitle: "Open display settings"
            ))
            claim([windowServer])
        }

        // MARK: Time Machine

        let backup = processes.filter { family($0) == .timeMachine && $0.cpu >= 6 }
        if !backup.isEmpty {
            let total = backup.reduce(0) { $0 + $1.cpu }
            findings.append(Finding(
                id: "time-machine",
                title: "Time Machine is backing up",
                detail: "A backup is running and adding heat. Stopping it is safe; the backup continues at the next scheduled time.",
                cpu: total,
                targets: targets(backup),
                root: true,
                severity: total >= 45 ? .high : .medium,
                action: .terminate,
                icon: "externaldrive",
                safety: .safe,
                safetyLabel: "Safe to stop",
                actionTitle: "Stop",
                confirmTitle: "Stop the backup?",
                heroTitle: "Stop backup"
            ))
            claim(backup)
        }

        // MARK: Photos

        let photos = processes.filter { family($0) == .photos && $0.cpu >= 6 }
        if !photos.isEmpty {
            let total = photos.reduce(0) { $0 + $1.cpu }
            findings.append(Finding(
                id: "photos-analysis",
                title: "Photos is analysing your library",
                detail: "Background analysis uses both cores. Letting it finish while plugged in avoids doing this work again.",
                cpu: total,
                targets: targets(photos),
                root: photos.contains(where: \.runsAsRoot),
                severity: total >= 50 ? .high : .medium,
                action: .terminate,
                icon: "photo",
                safety: .safe,
                safetyLabel: "Safe to close",
                actionTitle: "Close",
                confirmTitle: "Close Photos analysis?",
                heroTitle: "Close Photos"
            ))
            claim(photos)
        }

        // MARK: Security scan

        if let scan = processes
            .filter({ process in family(process) == .xprotect && process.cpu >= 20 })
            .max(by: { lhs, rhs in lhs.cpu < rhs.cpu }) {
            findings.append(Finding(
                id: "xprotect",
                title: "macOS is scanning a file",
                detail: "Xprotect is checking a download. The scan stops as soon as it finishes and needs no action.",
                cpu: scan.cpu,
                targets: [],
                root: true,
                severity: .medium,
                action: .none,
                icon: "shield.lefthalf.filled",
                safety: .locked,
                safetyLabel: "No action needed",
                actionTitle: ""
            ))
            claim([scan])
        }

        // MARK: Login items

        let loginItems = processes
            .filter { family($0) == .loginItem && $0.cpu >= 8 }
            .sorted { $0.cpu > $1.cpu }

        for item in loginItems.prefix(2) {
            let name = ProcessDisplay.friendlyName(item)
            findings.append(Finding(
                id: "login-\(name)",
                title: "\(name) is running in the background",
                detail: "It started at login and is using CPU. Quit it if you don't need it right now.",
                cpu: item.cpu,
                targets: targets([item]),
                root: item.runsAsRoot,
                severity: item.cpu >= 40 ? .high : .medium,
                action: .terminate,
                icon: "power",
                safety: .safe,
                safetyLabel: "Safe to close",
                actionTitle: "Close app",
                confirmTitle: "Close \(name)?",
                heroTitle: "Close \(name)"
            ))
            claim([item])
        }

        // MARK: Anything else

        let generic = processes
            .filter { !claimed.contains($0.pid) && $0.cpu >= 30 }
            .sorted { $0.cpu > $1.cpu }

        for process in generic.prefix(2) {
            if findings.count >= 6 { break }
            let name = ProcessDisplay.friendlyName(process)
            let safe = !process.runsAsRoot && !KillSafety.isProtected(name: process.name, pid: process.pid)
            findings.append(Finding(
                id: "process-\(process.pid)",
                title: "\(name) is using a lot of CPU",
                detail: safe
                    ? "It is taking most of a CPU core. Close it if you don't need it right now."
                    : "This is a macOS process. Leave it running; macOS will manage it.",
                cpu: process.cpu,
                targets: safe ? targets([process]) : [],
                root: process.runsAsRoot,
                severity: process.cpu >= 100 ? .high : .medium,
                action: safe ? .terminate : .none,
                icon: ProcessDisplay.icon(for: process),
                safety: safe ? .safe : .locked,
                safetyLabel: safe ? "Safe to close" : "Leave it running",
                actionTitle: safe ? "Close app" : "",
                confirmTitle: safe ? "Close \(name)?" : "",
                heroTitle: safe ? "Close \(name)" : ""
            ))
            claim([process])
        }

        let sorted = findings.sorted {
            if $0.severity == $1.severity { return $0.cpu > $1.cpu }
            return $0.severity > $1.severity
        }

        return Array(sorted.prefix(5))
    }
}
