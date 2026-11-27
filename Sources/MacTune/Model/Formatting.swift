import Foundation

enum Fmt {
    private static let groupedFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    static func grouped(_ value: Int) -> String {
        groupedFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func grouped(_ value: Double) -> String {
        grouped(Int(value.rounded()))
    }

    static func percent(_ value: Double, decimals: Int = 0) -> String {
        if decimals == 0 {
            return "\(Int(value.rounded()))%"
        }
        return String(format: "%.\(decimals)f%%", value)
    }

    static func cpu(_ value: Double) -> String {
        if value >= 100 {
            return "\(Int(value.rounded()))%"
        }
        if value >= 10 {
            return String(format: "%.0f%%", value)
        }
        return String(format: "%.1f%%", value)
    }

    static func temperature(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f", value)
    }

    static func temperatureShort(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int(value.rounded()))°"
    }

    static func rpm(_ value: Int?) -> String {
        guard let value else { return "—" }
        return grouped(value)
    }

    static func gigabytes(_ bytes: UInt64) -> String {
        let value = Double(bytes) / 1_073_741_824.0
        if value >= 10 {
            return String(format: "%.0f GB", value)
        }
        return String(format: "%.1f GB", value)
    }

    static func memoryCompact(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576.0
        if mb >= 1024 {
            return gigabytes(bytes)
        }
        return "\(Int(mb.rounded())) MB"
    }

    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func timeRange(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
