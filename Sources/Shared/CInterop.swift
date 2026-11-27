import Foundation

extension MTProcess {
    var nameString: String {
        var copy = self
        return withUnsafePointer(to: &copy.name) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 64) { cString in
                String(cString: cString)
            }
        }
    }

    var pathString: String {
        var copy = self
        return withUnsafePointer(to: &copy.path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 512) { cString in
                String(cString: cString)
            }
        }
    }
}

enum BinaryUnits {
    static func gigabytes(_ bytes: UInt64) -> Double {
        Double(bytes) / 1_073_741_824.0
    }

    static func megabytes(_ bytes: UInt64) -> Double {
        Double(bytes) / 1_048_576.0
    }
}

extension Array where Element == MTProcess {
    /// Processes whose resident footprint or CPU time is worth showing.
    func relevantProcesses(minimumResidentBytes: UInt64 = 64 * 1_048_576) -> [MTProcess] {
        filter { $0.resident_bytes >= minimumResidentBytes || $0.cpu_time_ns > 0 }
    }
}
