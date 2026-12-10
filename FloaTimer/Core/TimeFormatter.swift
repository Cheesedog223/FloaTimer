import Foundation

enum Precision: Int, Codable, CaseIterable, Sendable {
    case seconds
    case tenths
    case hundredths

    /// Display refresh rate that keeps every shown digit current without wasted redraws.
    var refreshRate: TimeInterval {
        switch self {
        case .seconds: return 1.0
        case .tenths: return 1.0 / 10
        case .hundredths: return 1.0 / 30
        }
    }
}

enum TimeFormatter {
    /// Formats a duration as `MM:SS`, `H:MM:SS` past one hour, with an optional
    /// fractional suffix. Negative values (countdown overtime) get a leading `-`.
    /// The magnitude is truncated, never rounded, so a countdown shows `00:00`
    /// only once it has actually reached zero.
    static func string(from seconds: TimeInterval, precision: Precision = .seconds) -> String {
        let sign = seconds < 0 ? "-" : ""
        let magnitude = abs(seconds)

        // Work in integer fractional units to avoid floating-point carry errors
        // (e.g. 59.999 must not print as 59.100).
        let unitsPerSecond: Int
        switch precision {
        case .seconds: unitsPerSecond = 1
        case .tenths: unitsPerSecond = 10
        case .hundredths: unitsPerSecond = 100
        }
        let totalUnits = Int((magnitude * Double(unitsPerSecond)).rounded(.down))
        let totalSeconds = totalUnits / unitsPerSecond
        let fraction = totalUnits % unitsPerSecond

        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60

        var result = sign
        if hours > 0 {
            result += "\(hours):"
        }
        result += String(format: "%02d:%02d", minutes, secs)

        switch precision {
        case .seconds: break
        case .tenths: result += String(format: ".%01d", fraction)
        case .hundredths: result += String(format: ".%02d", fraction)
        }
        return result
    }
}
