import SwiftUI

enum T {
    // A single warm graphite ramp. No gradients, no tinted shadows.
    static let bg = Color(hex: 0x141312)
    static let surface = Color(hex: 0x1B1A18)
    static let surfaceRaised = Color(hex: 0x232220)
    static let surfaceHover = Color(hex: 0x292825)
    static let selection = Color(hex: 0x2E2C29)

    static let textPrimary = Color(hex: 0xEDEAE4)
    static let textSecondary = Color(hex: 0xA8A49C)
    static let textMuted = Color(hex: 0x777269)

    static let accent = Color(hex: 0xC98A5A)
    static let accentHover = Color(hex: 0xD79A6B)
    static let onAccent = Color(hex: 0x18120D)

    static let good = Color(hex: 0x7FA98C)
    static let warn = Color(hex: 0xD7A65C)
    static let bad = Color(hex: 0xCC6156)

    static let hairline = Color.white.opacity(0.07)
    static let hairlineSoft = Color.white.opacity(0.05)
    static let hairlineStrong = Color.white.opacity(0.10)
    static let chartGrid = Color.white.opacity(0.055)
    static let rowHover = Color.white.opacity(0.028)

    static let radiusControl: CGFloat = 8
    static let radiusCard: CGFloat = 12
    static let radiusPanel: CGFloat = 16

    static let gutter: CGFloat = 20
    static let gap: CGFloat = 16
    static let cardPadding: CGFloat = 16
    static let topBarHeight: CGFloat = 56
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

enum MTFont {
    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension ThermalLevel {
    var label: String {
        switch self {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        }
    }

    var color: Color {
        switch self {
        case .nominal: return T.good
        case .fair: return T.warn
        case .serious: return T.warn
        case .critical: return T.bad
        }
    }

    var isStrained: Bool {
        self == .serious || self == .critical
    }
}

extension PressureLevel {
    var label: String {
        switch self {
        case .normal: return "Normal"
        case .warning: return "Tight"
        case .critical: return "Full"
        }
    }

    var color: Color {
        switch self {
        case .normal: return T.good
        case .warning: return T.warn
        case .critical: return T.bad
        }
    }
}

extension HealthState {
    var color: Color {
        switch self {
        case .good: return T.good
        case .caution: return T.warn
        case .critical: return T.bad
        }
    }
}

extension SafetyTone {
    var icon: String {
        self == .safe ? "checkmark.shield" : "lock.shield"
    }
}

extension Severity {
    var color: Color {
        switch self {
        case .low: return T.textMuted
        case .medium: return T.textSecondary
        case .high: return T.warn
        case .critical: return T.bad
        }
    }
}

