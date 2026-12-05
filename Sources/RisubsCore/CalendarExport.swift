import Foundation

public enum CalendarExport {
    public static func events(for subscriptions: [Subscription], now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let timestamp = formatter.string(from: now)
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Risubs//Subscriptions//EN"]
        for sub in subscriptions {
            guard let target = sub.effectiveTargetDate else { continue }
            let day = target.isoString.replacingOccurrences(of: "-", with: "")
            let name = sub.name.components(separatedBy: .controlCharacters).joined(separator: " ")
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: ";", with: "\\;")
            let kind = sub.status == .trial ? "Trial ends" : "Renewal"
            lines += ["BEGIN:VEVENT", "UID:\(sub.id.uuidString)-\(day)@risubs",
                      "DTSTAMP:\(timestamp)", "DTSTART;VALUE=DATE:\(day)",
                      "SUMMARY:\(kind): \(name)", "END:VEVENT"]
        }
        lines.append("END:VCALENDAR")
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    private static func fold(_ line: String) -> String {
        var result = ""
        var length = 0
        for scalar in line.unicodeScalars {
            if length + scalar.utf8.count > 75 {
                result += "\r\n "
                length = 1
            }
            result.unicodeScalars.append(scalar)
            length += scalar.utf8.count
        }
        return result
    }
}
