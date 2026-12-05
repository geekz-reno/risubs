import Foundation

public enum CalendarExport {
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    private static let disallowedSummaryCharacters: CharacterSet = {
        var set = CharacterSet(charactersIn: UnicodeScalar(0x0000)!...UnicodeScalar(0x001F)!)
        set.insert(charactersIn: UnicodeScalar(0x007F)!...UnicodeScalar(0x009F)!)
        set.insert(charactersIn: "\u{2028}\u{2029}")
        return set
    }()

    public static func events(for subscriptions: [Subscription], now: Date = Date()) -> String {
        let comps = utcCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        let timestamp = String(
            format: "%04d%02d%02dT%02d%02d%02dZ",
            comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1,
            comps.hour ?? 0, comps.minute ?? 0, comps.second ?? 0
        )
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Risubs//Subscriptions//EN"]
        for sub in subscriptions {
            guard let target = sub.effectiveTargetDate else { continue }
            let day = compactDate(target)
            let nextDay = compactDate(target.addingDays(1))
            let name = sub.name.components(separatedBy: disallowedSummaryCharacters).joined(separator: " ")
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: ";", with: "\\;")
            let kind = sub.status == .trial ? "Trial ends" : "Renewal"
            lines += [
                "BEGIN:VEVENT",
                "UID:\(sub.id.uuidString)-\(day)@risubs",
                "DTSTAMP:\(timestamp)",
                "DTSTART;VALUE=DATE:\(day)",
                "DTEND;VALUE=DATE:\(nextDay)",
                "SUMMARY:\(kind): \(name)",
                "END:VEVENT"
            ]
        }
        lines.append("END:VCALENDAR")
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    private static func compactDate(_ date: LocalDate) -> String {
        String(format: "%04d%02d%02d", date.year, date.month, date.day)
    }

    private static func fold(_ line: String) -> String {
        var result = ""
        result.reserveCapacity(line.utf8.count)
        var length = 0
        for character in line {
            let charBytes = character.utf8.count
            if length > 0, length + charBytes > 75 {
                result += "\r\n "
                length = 1
            }
            if length + charBytes <= 75 {
                result.append(character)
                length += charBytes
            } else {
                for scalar in character.unicodeScalars {
                    let scalarBytes = scalar.utf8.count
                    if length > 1, length + scalarBytes > 75 {
                        result += "\r\n "
                        length = 1
                    }
                    result.unicodeScalars.append(scalar)
                    length += scalarBytes
                }
            }
        }
        return result
    }
}
