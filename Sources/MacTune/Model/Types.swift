import Foundation

enum ThermalLevel: String, Equatable {
    case nominal
    case fair
    case serious
    case critical

    init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }
}

enum PressureLevel: String, Equatable {
    case normal
    case warning
    case critical

    init(kernelValue: Int32) {
        if kernelValue >= 4 {
            self = .critical
        } else if kernelValue >= 2 {
            self = .warning
        } else {
            self = .normal
        }
    }
}

enum HealthState: String, Equatable {
    case good
    case caution
    case critical

    var label: String {
        switch self {
        case .good: return "All good"
        case .caution: return "Worth a look"
        case .critical: return "Needs attention"
        }
    }
}

enum SafetyTone: String, Equatable {
    case safe
    case locked
}

enum Severity: Int, Comparable, Equatable {
    case low = 0
    case medium = 1
    case high = 2
    case critical = 3

    static func < (lhs: Severity, rhs: Severity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum FindingAction: Equatable {
    case terminate
    case pauseSpotlight
    case resumeSpotlight
    case coolDown
    case openDisplays
    case none
}

struct CPUUsage: Equatable {
    var user: Double = 0
    var system: Double = 0
    var idle: Double = 100

    var total: Double {
        min(100, max(0, user + system))
    }
}

struct MemorySnapshot: Equatable {
    var total: UInt64 = 0
    var app: UInt64 = 0
    var wired: UInt64 = 0
    var active: UInt64 = 0
    var inactive: UInt64 = 0
    var compressed: UInt64 = 0
    var free: UInt64 = 0
    var cached: UInt64 = 0
    var swapTotal: UInt64 = 0
    var swapUsed: UInt64 = 0
    var pressure: PressureLevel = .normal

    var used: UInt64 {
        min(total, wired + compressed + app)
    }

    var available: UInt64 {
        total > used ? total - used : 0
    }

    var swapRatio: Double {
        swapTotal > 0 ? Double(swapUsed) / Double(swapTotal) : 0
    }
}

struct SMCSnapshot: Equatable {
    var tempC: Double?
    var fanRpm: Int?
    var ok: Bool = false
    var updatedAt: Date?
    var error: String?

    var hasAnyReading: Bool {
        tempC != nil || fanRpm != nil
    }

    var fanFraction: Double {
        guard let fanRpm else { return 0 }
        return min(1, max(0, Double(fanRpm) / 6500.0))
    }

    static let unavailable = SMCSnapshot()
}

struct HistoryPoint: Identifiable, Equatable {
    let id = UUID()
    let time: Date
    let tempC: Double
    let fanRpm: Int?
    let load: Double
}

struct SystemSnapshot: Equatable {
    var cpu = CPUUsage()
    var memory = MemorySnapshot()
    var thermal: ThermalLevel = .nominal
    var loadAverage: Double = 0
}

struct Finding: Identifiable, Equatable {
    let id: String
    var title: String
    var detail: String
    var cpu: Double
    var targets: [KillTarget]
    var root: Bool
    var severity: Severity
    var action: FindingAction
    var icon: String

    // Plain-language safety and action labels used by the simplified dashboard.
    var safety: SafetyTone = .safe
    var safetyLabel: String = "Safe to close"
    var actionTitle: String = "Close"
    var confirmTitle: String = ""
    var heroTitle: String = ""

    var canPerformAction: Bool {
        guard action != .none else { return false }
        if safety == .safe { return true }
        return action == .coolDown || action == .openDisplays
    }

    var isSafeToClose: Bool {
        action == .terminate && safety == .safe
    }
}

enum HelperStatus: Equatable {
    case inactive
    case requesting
    case connecting
    case ready(pid: Int32, isRoot: Bool)
    case unavailable(String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    var shortLabel: String {
        switch self {
        case .inactive: return "Admin access"
        case .requesting: return "Requesting access"
        case .connecting: return "Connecting"
        case .ready(_, let isRoot): return isRoot ? "Admin access" : "Development helper"
        case .unavailable: return "Limited mode"
        }
    }

    var detail: String? {
        switch self {
        case .ready(let pid, let isRoot):
            return isRoot ? "Helper \(pid) · root" : "Helper \(pid) · runs without root"
        case .unavailable(let message):
            return message
        case .requesting:
            return "Waiting for administrator approval"
        case .connecting:
            return "Starting the admin helper"
        case .inactive:
            return nil
        }
    }
}

struct StatusMessage: Equatable {
    enum Kind { case info, success, error }
    var text: String
    var kind: Kind
    var timestamp = Date()
}

struct DashboardData {
    var system: SystemSnapshot
    var smc: SMCSnapshot
    var processes: [WireProcess]
    var findings: [Finding]
    var spotlightPausedUntil: Date?
    var helper: HelperStatus
}
