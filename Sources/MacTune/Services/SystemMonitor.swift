import Foundation

/// Reads CPU, memory and thermal state without privileges. Cheap enough to
/// run every second on a dual-core Air.
final class SystemMonitor {
    private var previousTicks: MTCpuTicks?

    func sample() -> SystemSnapshot {
        var snapshot = SystemSnapshot()

        var ticks = MTCpuTicks()
        if mt_cpu_ticks(&ticks) == 0 {
            if let previous = previousTicks {
                let user = delta(ticks.user_ticks, previous.user_ticks) + delta(ticks.nice_ticks, previous.nice_ticks)
                let system = delta(ticks.system_ticks, previous.system_ticks)
                let idle = delta(ticks.idle_ticks, previous.idle_ticks)
                let total = user + system + idle

                if total > 0 {
                    snapshot.cpu.user = (user / total) * 100
                    snapshot.cpu.system = (system / total) * 100
                    snapshot.cpu.idle = (idle / total) * 100
                }
            }
            previousTicks = ticks
        }

        var memory = MTMemoryStats()
        if mt_memory_stats(&memory) == 0 {
            snapshot.memory = MemorySnapshot(
                total: memory.total_bytes,
                app: memory.app_bytes,
                wired: memory.wired_bytes,
                active: memory.active_bytes,
                inactive: memory.inactive_bytes,
                compressed: memory.compressed_bytes,
                free: memory.free_bytes,
                cached: memory.cached_bytes,
                swapTotal: memory.swap_total_bytes,
                swapUsed: memory.swap_used_bytes,
                pressure: PressureLevel(kernelValue: memory.pressure_level)
            )
            snapshot.loadAverage = memory.load1
        }

        snapshot.thermal = ThermalLevel(ProcessInfo.processInfo.thermalState)
        return snapshot
    }

    private func delta(_ current: UInt64, _ previous: UInt64) -> Double {
        current >= previous ? Double(current - previous) : 0
    }
}
