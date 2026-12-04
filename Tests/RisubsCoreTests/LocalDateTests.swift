import Foundation
import Testing
@testable import RisubsCore

@Suite("LocalDate")
struct LocalDateTests {
    @Test("ISO round-trip encoding and decoding")
    func isoRoundTrip() throws {
        let date = LocalDate(year: 2026, month: 12, day: 4)
        let data = try JSONEncoder().encode(date)
        #expect(String(data: data, encoding: .utf8) == "\"2026-12-04\"")
        let decoded = try JSONDecoder().decode(LocalDate.self, from: data)
        #expect(decoded == date)
    }

    @Test("Rejects invalid calendar dates on decode")
    func rejectsInvalidDates() {
        let invalid = ["\"2026-02-30\"", "\"2025-02-29\"", "\"2026-13-01\"", "\"not-a-date\""]
        for raw in invalid {
            let data = Data(raw.utf8)
            #expect(throws: (any Error).self) {
                _ = try JSONDecoder().decode(LocalDate.self, from: data)
            }
        }
    }

    @Test("Preserves month-end anchor day across short months and leap years")
    func monthEndAnchorPreservation() {
        let jan31 = LocalDate(year: 2026, month: 1, day: 31)
        let feb28 = jan31.adding(cycle: .monthly, anchorDay: 31)
        #expect(feb28 == LocalDate(year: 2026, month: 2, day: 28))

        let mar31 = feb28.adding(cycle: .monthly, anchorDay: 31)
        #expect(mar31 == LocalDate(year: 2026, month: 3, day: 31))

        let leapFeb29 = LocalDate(year: 2024, month: 2, day: 29)
        let nextYear = leapFeb29.adding(cycle: .yearly, anchorDay: 29)
        #expect(nextYear == LocalDate(year: 2025, month: 2, day: 28))

        let backToLeap = LocalDate(year: 2027, month: 2, day: 28).adding(cycle: .yearly, anchorDay: 29)
        #expect(backToLeap == LocalDate(year: 2028, month: 2, day: 29))
    }

    @Test("Day difference and shifting")
    func dayDifferenceAndShift() {
        let a = LocalDate(year: 2026, month: 12, day: 4)
        let b = LocalDate(year: 2026, month: 12, day: 10)
        #expect(a.daysUntil(b) == 6)
        #expect(b.daysUntil(a) == -6)
        #expect(a.addingDays(6) == b)
        #expect(b.addingDays(-6) == a)
    }

    @Test("Gregorian century leap years, year boundaries, and fast formatting")
    func gregorianEdgeCasesAndFormatting() {
        // Century leap-year rules: 2000 is leap, 1900 and 2100 are not.
        #expect(LocalDate.isValid(year: 2000, month: 2, day: 29) == true)
        #expect(LocalDate.isValid(year: 1900, month: 2, day: 29) == false)
        #expect(LocalDate.isValid(year: 2100, month: 2, day: 29) == false)

        let dec31 = LocalDate(year: 2026, month: 12, day: 31)
        let jan1 = LocalDate(year: 2027, month: 1, day: 1)
        #expect(dec31.addingDays(1) == jan1)
        #expect(jan1.addingDays(-1) == dec31)
        #expect(dec31.daysUntil(jan1) == 1)

        let leap = LocalDate(year: 2024, month: 2, day: 28)
        #expect(leap.addingDays(1) == LocalDate(year: 2024, month: 2, day: 29))
        #expect(leap.addingDays(2) == LocalDate(year: 2024, month: 3, day: 1))
        #expect(LocalDate(year: 2024, month: 1, day: 1).daysUntil(LocalDate(year: 2025, month: 1, day: 1)) == 366)
        #expect(LocalDate(year: 2025, month: 1, day: 1).daysUntil(LocalDate(year: 2026, month: 1, day: 1)) == 365)

        #expect(dec31.formattedShort() == "Dec 31, 2026")
        #expect(dec31.formattedCompact(referenceYear: 2026) == "Dec 31")
        #expect(jan1.formattedCompact(referenceYear: 2026) == "Jan 1, 2027")
    }
}
