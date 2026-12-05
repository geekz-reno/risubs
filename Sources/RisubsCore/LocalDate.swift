import Foundation

public struct LocalDate: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    private static let shortMonthNames = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    ]

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(date: Date, in calendar: Calendar = .current) {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = comps.year ?? 1970
        self.month = comps.month ?? 1
        self.day = comps.day ?? 1
    }

    public static func today(in calendar: Calendar = .current) -> LocalDate {
        LocalDate(date: Date(), in: calendar)
    }

    public var isoString: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var description: String {
        isoString
    }

    public static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }

    public static func isValid(year: Int, month: Int, day: Int) -> Bool {
        guard (1...9999).contains(year), (1...12).contains(month), day >= 1 else {
            return false
        }
        return day <= daysInMonth(year: year, month: month)
    }

    public func dateComponents(hour: Int, minute: Int) -> DateComponents {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return comps
    }

    public func toDate(hour: Int = 0, minute: Int = 0, in calendar: Calendar = .current) -> Date? {
        calendar.date(from: dateComponents(hour: hour, minute: minute))
    }

    public func daysUntil(_ target: LocalDate, in _: Calendar = .current) -> Int {
        target.daysSinceCivilEpoch - daysSinceCivilEpoch
    }

    public func addingDays(_ days: Int, in _: Calendar = .current) -> LocalDate {
        Self.fromCivilEpochDays(daysSinceCivilEpoch + days)
    }

    public func adding(cycle: BillingCycle, anchorDay: Int, in calendar: Calendar = .current) -> LocalDate {
        let clampedAnchor = min(max(anchorDay, 1), 31)
        switch cycle {
        case .weekly:
            return addingDays(7, in: calendar)
        case .monthly:
            return addingMonths(1, anchorDay: clampedAnchor)
        case .quarterly:
            return addingMonths(3, anchorDay: clampedAnchor)
        case .yearly:
            return addingMonths(12, anchorDay: clampedAnchor)
        case .customDays(let count):
            return addingDays(max(1, count), in: calendar)
        }
    }

    func firstOccurrence(onOrAfter start: LocalDate, cycle: BillingCycle, anchorDay: Int) -> LocalDate {
        guard self < start else { return self }
        let interval: Int
        switch cycle {
        case .weekly: interval = 7
        case .customDays(let days): interval = max(1, days)
        case .monthly, .quarterly, .yearly:
            let months = cycle == .monthly ? 1 : (cycle == .quarterly ? 3 : 12)
            let elapsed = (start.year - year) * 12 + start.month - month
            let jump = elapsed / months * months
            let anchor = min(max(anchorDay, 1), 31)
            let candidate = jump == 0 ? self : addingMonths(jump, anchorDay: anchor)
            return candidate >= start ? candidate : candidate.addingMonths(months, anchorDay: anchor)
        }
        let remainder = daysUntil(start) % interval
        return remainder == 0 ? start : start.addingDays(interval - remainder)
    }

    public func formattedShort(in _: Calendar = .current) -> String {
        guard Self.isValid(year: year, month: month, day: day) else {
            return isoString
        }
        return "\(Self.shortMonthNames[month - 1]) \(day), \(year)"
    }

    public func formattedCompact(referenceYear: Int) -> String {
        guard Self.isValid(year: year, month: month, day: day) else {
            return isoString
        }
        let monthName = Self.shortMonthNames[month - 1]
        return year == referenceYear ? "\(monthName) \(day)" : "\(monthName) \(day), \(year)"
    }

    private func addingMonths(_ deltaMonths: Int, anchorDay: Int) -> LocalDate {
        let totalMonths = (year * 12 + (month - 1)) + deltaMonths
        let targetYear = totalMonths / 12
        let targetMonth = (totalMonths % 12) + 1
        let maxDay = Self.daysInMonth(year: targetYear, month: targetMonth)
        return LocalDate(year: targetYear, month: targetMonth, day: min(anchorDay, maxDay))
    }

    private static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    private static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2: return isLeapYear(year) ? 29 : 28
        default: return 0
        }
    }

    // Howard Hinnant's civil-to-days algorithm (proleptic Gregorian, 1970-01-01 = 0).
    private var daysSinceCivilEpoch: Int {
        let y = year - (month <= 2 ? 1 : 0)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    private static func fromCivilEpochDays(_ z: Int) -> LocalDate {
        let shifted = z + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let doe = shifted - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        return LocalDate(year: y + (m <= 2 ? 1 : 0), month: m, day: d)
    }
}

extension LocalDate: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        let parts = raw.split(separator: "-")
        guard
            parts.count == 3,
            parts[0].count == 4,
            parts[1].count == 2,
            parts[2].count == 2,
            let y = Int(parts[0]),
            let m = Int(parts[1]),
            let d = Int(parts[2]),
            LocalDate.isValid(year: y, month: m, day: d)
        else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid LocalDate string: '\(raw)' (expected valid YYYY-MM-DD)"
            )
        }
        self.init(year: y, month: m, day: d)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(isoString)
    }
}
