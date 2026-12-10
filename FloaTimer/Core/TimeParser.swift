import Foundation

/// Forgiving free-text duration parser. Returns `nil` for anything it can't
/// understand so callers can keep the previous value and show an error state.
///
/// Accepted forms:
///   `25`            → 25 minutes (bare number is minutes)
///   `25m`, `25 min`, `25 minutes`, `90s`, `2h`
///   `1h30`, `1h30m`, `5m30`     (a trailing bare number is the next-smaller unit)
///   `2h 15m 30s`
///   `5:00` → 5 min, `1:30:00` → 1 h 30 min
///   `17:00`, `5pm`, `5:30pm`    → time until that clock time (today, or tomorrow if past)
///
/// `H:MM` with H in 13…23 is treated as a 24-hour clock time; anything else
/// with one colon is minutes:seconds, matching the spec table (`5:00` = 5 minutes).
enum TimeParser {
    static func parse(
        _ text: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TimeInterval? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !input.isEmpty else { return nil }

        if let seconds = parseClockTime(input, now: now, calendar: calendar) {
            return seconds
        }
        if let seconds = parseColonForm(input) {
            return seconds
        }
        if let seconds = parseUnitForm(input) {
            return seconds
        }
        return nil
    }

    // MARK: - Clock times ("5pm", "5:30 pm", "17:00")

    private static func parseClockTime(_ input: String, now: Date, calendar: Calendar) -> TimeInterval? {
        var hour: Int
        var minute = 0

        if let match = input.wholeMatch(of: /(\d{1,2})(?::(\d{2}))?\s*(am|pm)/) {
            guard let h = Int(match.1), (1...12).contains(h) else { return nil }
            if let m = match.2 {
                guard let mm = Int(m), mm < 60 else { return nil }
                minute = mm
            }
            hour = h % 12 + (match.3 == "pm" ? 12 : 0)
        } else if let match = input.wholeMatch(of: /(\d{1,2}):(\d{2})/) {
            guard let h = Int(match.1), let m = Int(match.2), (13...23).contains(h), m < 60 else {
                return nil
            }
            hour = h
            minute = m
        } else {
            return nil
        }

        guard var target = calendar.date(
            bySettingHour: hour, minute: minute, second: 0, of: now, matchingPolicy: .nextTime
        ) else { return nil }
        // "5pm" said at 6pm means tomorrow's 5pm.
        if target <= now, let tomorrow = calendar.date(byAdding: .day, value: 1, to: target) {
            target = tomorrow
        }
        let seconds = target.timeIntervalSince(now)
        return seconds > 0 ? seconds : nil
    }

    // MARK: - Colon forms ("5:00", "1:30:00")

    private static func parseColonForm(_ input: String) -> TimeInterval? {
        guard input.contains(":") else { return nil }
        let parts = input.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        let numbers = parts.map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard numbers.allSatisfy({ $0 != nil }) else { return nil }
        let values = numbers.compactMap { $0 }
        // Sub-fields must be sensible; the leading field may be anything.
        guard values.dropFirst().allSatisfy({ (0..<60).contains($0) }) else { return nil }

        let seconds: Int
        if values.count == 2 {
            seconds = values[0] * 60 + values[1]
        } else {
            seconds = values[0] * 3600 + values[1] * 60 + values[2]
        }
        return seconds > 0 ? TimeInterval(seconds) : nil
    }

    // MARK: - Unit forms ("25", "25m", "1h30", "2h 15m 30s")

    private enum Unit: Int, Comparable {
        case hours = 3, minutes = 2, seconds = 1

        static func < (lhs: Unit, rhs: Unit) -> Bool { lhs.rawValue < rhs.rawValue }

        var multiplier: TimeInterval {
            switch self {
            case .hours: return 3600
            case .minutes: return 60
            case .seconds: return 1
            }
        }

        var next: Unit? {
            switch self {
            case .hours: return .minutes
            case .minutes: return .seconds
            case .seconds: return nil
            }
        }

        init?(word: Substring) {
            switch word {
            case "h", "hr", "hrs", "hour", "hours": self = .hours
            case "m", "min", "mins", "minute", "minutes": self = .minutes
            case "s", "sec", "secs", "second", "seconds": self = .seconds
            default: return nil
            }
        }
    }

    private static func parseUnitForm(_ input: String) -> TimeInterval? {
        let tokenPattern = /(\d+(?:\.\d+)?)\s*([a-z]*)\s*/
        var total: TimeInterval = 0
        var previousUnit: Unit?
        var remainder = input[...]
        var tokenCount = 0

        while !remainder.isEmpty {
            guard let match = remainder.prefixMatch(of: tokenPattern),
                  let value = Double(match.1) else { return nil }
            remainder = remainder[match.range.upperBound...]
            tokenCount += 1

            let unit: Unit
            if let explicit = Unit(word: match.2) {
                unit = explicit
            } else if match.2.isEmpty {
                if let previousUnit {
                    // "1h30" → 30 minutes; "5m30" → 30 seconds.
                    guard let implied = previousUnit.next else { return nil }
                    unit = implied
                } else if remainder.isEmpty {
                    unit = .minutes  // bare "25"
                } else {
                    return nil
                }
            } else {
                return nil  // unknown word
            }

            // Units must strictly descend: "30m 1h" and "5m 5m" are rejected.
            if let previousUnit, unit >= previousUnit { return nil }
            total += value * unit.multiplier
            previousUnit = unit
        }

        guard tokenCount > 0, total > 0 else { return nil }
        return total
    }
}
