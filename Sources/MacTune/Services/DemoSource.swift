import Foundation

/// Synthetic, self-consistent data for previewing the interface without
/// administrator access. Never used in normal operation.
final class DemoSource {
    private let calm: Bool
    private let start = Date()
    private var killed = Set<Int32>()
    private var compressedBytes: UInt64 = 1_010_000_000
    private var swapBytes: UInt64 = 880_000_000
    private var purged = false
    var spotlightPausedUntil: Date?

    init(calm: Bool = false) {
        self.calm = calm
    }

    private func elapsed() -> Double {
        Date().timeIntervalSince(start)
    }

    func system() -> SystemSnapshot {
        let t = elapsed()
        let temp = calm ? 53.0 + sin(t / 31.0) * 0.8 : 76.2 + sin(t / 21.0) * 1.4
        let load = calm ? 19.0 + sin(t / 14.0) * 4.0 : 55.0 + sin(t / 9.0) * 6.0

        var snapshot = SystemSnapshot()
        snapshot.cpu.user = max(20, load * 0.72)
        snapshot.cpu.system = max(8, load * 0.28)
        snapshot.cpu.idle = max(0, 100 - snapshot.cpu.user - snapshot.cpu.system)
        snapshot.thermal = calm ? .nominal : (temp >= 78 ? .serious : .fair)
        snapshot.loadAverage = 3.6 + sin(t / 17) * 0.4

        let total: UInt64 = 8_589_934_592
        let wired: UInt64 = calm ? 1_260_000_000 : 1_540_000_000
        let active: UInt64 = calm ? 2_020_000_000 : 3_180_000_000
        let app: UInt64 = calm ? 3_180_000_000 : 4_780_000_000
        let compressed: UInt64 = calm ? 380_000_000 : compressedBytes
        let swap: UInt64 = calm ? 60_000_000 : swapBytes
        snapshot.memory = MemorySnapshot(
            total: total,
            app: app,
            wired: wired,
            active: active,
            inactive: 420_000_000,
            compressed: compressed,
            free: calm ? 1_380_000_000 : 190_000_000,
            cached: 610_000_000,
            swapTotal: 2_147_483_648,
            swapUsed: swap,
            pressure: calm ? .normal : (compressedBytes > 850_000_000 ? .warning : .normal)
        )

        return snapshot
    }

    func smc() -> SMCSnapshot {
        let t = elapsed()
        let temp = calm ? 53.0 + sin(t / 31.0) * 0.8 : 76.2 + sin(t / 21.0) * 1.4
        let fan = calm ? 1_212.0 + sin(t / 41.0) * 8.0 : 4_240 + sin(t / 13.0) * 170
        return SMCSnapshot(
            tempC: temp,
            fanRpm: Int(fan.rounded()),
            ok: true,
            updatedAt: Date(),
            error: nil
        )
    }

    func history() -> [HistoryPoint] {
        let now = Date()
        let t = elapsed()
        return (0..<120).map { index in
            let offset = Double(120 - index) * 2.0
            let phase = (t - offset) / 13.0
            if calm {
                return HistoryPoint(
                    time: now.addingTimeInterval(-offset),
                    tempC: 52.6 + sin(phase / 2.6) * 1.2,
                    fanRpm: Int((1_210 + sin(phase) * 14).rounded()),
                    load: 18 + sin(phase / 0.9) * 5
                )
            }
            return HistoryPoint(
                time: now.addingTimeInterval(-offset),
                tempC: 74.8 + sin(phase / 1.7) * 4.2 + sin(phase / 6.0) * 2.0,
                fanRpm: Int((4_180 + sin(phase) * 220).rounded()),
                load: 52 + sin(phase / 0.7) * 9
            )
        }
    }

    func processes() -> [WireProcess] {
        let t = elapsed()

        if calm {
            return [
                process(4312, "Google Chrome Helper (Renderer)",
                        "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/150.0/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)",
                        4.2, 410),
                process(0, "kernel_task", "/System/Library/Kernels/kernel", 1.1, 0, 0),
                process(292, "mds_stores",
                        "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/Support/mds_stores",
                        1.8, 92, 0),
                process(153, "WindowServer", "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer",
                        6.2, 198, 88),
                process(933, "cloudd", "/System/Library/PrivateFrameworks/CloudKitDaemon.framework/Support/cloudd",
                        0.8, 64, 0),
                process(4402, "Slack Helper (Renderer)",
                        "/Applications/Slack.app/Contents/Frameworks/Slack Helper (Renderer).app/Contents/MacOS/Slack Helper (Renderer)",
                        1.2, 210)
            ]
        }

        func process(
            _ pid: Int32,
            _ name: String,
            _ path: String,
            _ cpu: Double,
            _ megabytes: UInt64,
            _ uid: UInt32 = 501
        ) -> WireProcess {
            WireProcess(
                pid: pid,
                ppid: 1,
                uid: uid,
                cpu: max(0, (cpu * 10).rounded() / 10),
                rss: megabytes * 1_048_576,
                threads: 18,
                name: name,
                path: path
            )
        }

        let list: [WireProcess] = [
            process(4312, "Google Chrome Helper (Renderer)",
                    "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/150.0/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)",
                    142 + sin(t / 7) * 8, 512),
            process(4207, "Google Chrome Helper (Renderer)",
                    "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/150.0/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)",
                    34 + cos(t / 5) * 5, 386),
            process(0, "kernel_task", "/System/Library/Kernels/kernel", 13.4 + sin(t / 11) * 1.2, 0, 0),
            process(292, "mds_stores",
                    "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/Support/mds_stores",
                    38 + sin(t / 8) * 6, 182, 0),
            process(153, "WindowServer", "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer",
                    24 + sin(t / 25) * 3, 218, 88),
            process(465, "CleanMyMac_5_HealthMonitor", "/Applications/CleanMyMac 5.app/Contents/MacOS/CleanMyMac_5_HealthMonitor",
                    18 + sin(t / 6) * 3, 146),
            process(933, "cloudd", "/System/Library/PrivateFrameworks/CloudKitDaemon.framework/Support/cloudd",
                    10.5, 84, 0),
            process(318, "mds",
                    "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/Support/mds",
                    6.2, 74, 0),
            process(4402, "Slack Helper (Renderer)",
                    "/Applications/Slack.app/Contents/Frameworks/Slack Helper (Renderer).app/Contents/MacOS/Slack Helper (Renderer)",
                    7.4, 298),
            process(1268, "backupd", "/System/Library/CoreServices/backupd.bundle/Contents/Resources/backupd",
                    3.8, 52, 0),
            process(2201, "com.apple.WebKit.WebContent",
                    "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent",
                    3.1, 214)
        ]

        return list
            .filter { !killed.contains($0.pid) }
            .sorted { $0.cpu > $1.cpu }
    }

    func kill(_ targets: [KillTarget]) -> Int {
        var count = 0
        for target in targets {
            if !killed.contains(target.pid) {
                killed.insert(target.pid)
                count += 1
            }
        }
        return count
    }

    func purge() -> (message: String, reclaimed: UInt64) {
        let before = compressedBytes
        compressedBytes = max(430_000_000, compressedBytes - 318_000_000)
        swapBytes = max(360_000_000, swapBytes - 96_000_000)
        purged = true
        let reclaimed = before > compressedBytes ? before - compressedBytes : 0
        return ("Memory purged · \(Int(Double(reclaimed) / 1_048_576)) MB reclaimed", reclaimed)
    }

    func pauseSpotlight(seconds: Int) -> String {
        let until = Date().addingTimeInterval(Double(seconds))
        spotlightPausedUntil = until
        return "Indexing paused until \(Fmt.clock(until))"
    }

    func resumeSpotlight() -> String {
        spotlightPausedUntil = nil
        return "Indexing resumed"
    }
}
