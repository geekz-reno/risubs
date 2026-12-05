import Foundation
import Testing
@testable import RisubsCore

@Suite("Renewal features")
struct RenewalFeatureTests {
    let today = LocalDate(year: 2026, month: 6, day: 1)

    @Test func forecastCountsChargesInThirtyCalendarDays() {
        var totals = UpcomingCharges()
        var sub = Subscription(name: "Weekly", price: 10, billingCycle: .weekly, nextBillingDate: today)
        totals.include(sub, starting: today)
        sub.autoRenew = false
        sub.currency = "GBP"
        totals.include(sub, starting: today)
        sub.status = .trial
        sub.trialEndDate = today.addingDays(29)
        totals.include(sub, starting: today)
        sub.trialEndDate = today.addingDays(30)
        totals.include(sub, starting: today)
        sub.status = .paused
        totals.include(sub, starting: today)
        #expect(totals.renewals == ["USD": 50, "GBP": 10])
        #expect(totals.trialConversions == ["GBP": 10])
    }

    @Test func overdueRecurrencePreservesAnchor() {
        let old = LocalDate(year: 1970, month: 1, day: 31)
        let feb = LocalDate(year: 2024, month: 2, day: 1)
        #expect(old.firstOccurrence(onOrAfter: feb, cycle: .monthly, anchorDay: 31).day == 29)
        #expect(old.firstOccurrence(onOrAfter: today, cycle: .customDays(1), anchorDay: 31) == today)
    }

    @Test func noticeMatchesSingleReminder() throws {
        var sub = Subscription(name: "Hosting", price: 6, nextBillingDate: today.addingDays(29),
                               autoRenew: false, customLeadDays: [14])
        sub.noticeDays = 14
        let now = try #require(today.toDate())
        let plan = ReminderPlanner.plan(database: RisubsDatabase(subscriptions: [sub]), now: now)
        #expect(sub.cancellationDeadline == today.addingDays(15))
        #expect(plan.notifications.count == 1)
        #expect(plan.notifications.first?.title == "Cancellation deadline today: Hosting")
        #expect(plan.notifications.first?.fireComponents.day == 16)
    }

    @Test func historySurvivesEditsAndBackups() throws {
        let old = Subscription(name: "Storage", price: 10, nextBillingDate: today)
        var edited = old
        edited.price = 12
        edited.recordPriceChange(from: old, on: today)
        let saved = try JSONDecoder().decode(Subscription.self, from: JSONEncoder().encode(edited))
        edited.recordPriceChange(from: saved, on: today)
        #expect(edited.priceHistory?.count == 1)
        #expect(edited.priceHistory?.first?.annualDifference == 24)
        edited.currency = "EUR"
        edited.recordPriceChange(from: saved, on: today)
        #expect(edited.priceHistory?.count == 2)
        #expect(edited.priceHistory?.last?.annualDifference == nil)
    }

    @Test func calendarExportsOnlySelectedActiveDates() {
        var sub = Subscription(name: "Video, 音楽;" + String(repeating: "月", count: 35),
                               price: 10, nextBillingDate: today)
        sub.status = .trial
        sub.trialEndDate = today.addingDays(1)
        var paused = sub
        paused.status = .paused
        let text = CalendarExport.events(for: [sub, paused])
        #expect(text.components(separatedBy: "BEGIN:VEVENT").count == 2)
        #expect(text.contains("DTSTART;VALUE=DATE:20260602\r\n"))
        #expect(text.contains("DTEND;VALUE=DATE:20260603\r\n"))
        #expect(text.contains("SUMMARY:Trial ends: Video\\, 音楽\\;"))
        #expect(text.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
    }

    @Test func calendarStripsUnicodeLineSeparatorsAndPreservesEmojiClusters() {
        let family = "👨‍👩‍👧‍👦"
        let name = "Plan\u{2028}Line\u{2029}Break " + String(repeating: "a", count: 30) + family + " end"
        let sub = Subscription(name: name, price: 10, nextBillingDate: today)
        let text = CalendarExport.events(for: [sub])
        #expect(!text.contains("\u{2028}"))
        #expect(!text.contains("\u{2029}"))
        #expect(text.contains(family))
        #expect(text.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
    }

    @Test func forecastNormalizesCurrencySkipsFreeAndHandlesFebruaryDoubleCharge() {
        let feb1 = LocalDate(year: 2026, month: 2, day: 1)
        var totals = UpcomingCharges()
        totals.include(Subscription(name: "Monthly", price: 15, currency: " usd ", billingCycle: .monthly, nextBillingDate: feb1), starting: feb1)
        totals.include(Subscription(name: "Free", price: 0, currency: "EUR", billingCycle: .monthly, nextBillingDate: feb1), starting: feb1)
        totals.include(Subscription(name: "Quarterly", price: 30, currency: "USD", billingCycle: .quarterly, nextBillingDate: feb1), starting: feb1)
        #expect(totals.renewals == ["USD": 60])
        #expect(totals.trialConversions.isEmpty)
    }

    @Test func noticeHandlesZeroUnsanitizedAndYearlyNextCycleDeadline() throws {
        var zeroNotice = Subscription(name: "Zero", price: 10, nextBillingDate: today, noticeDays: 0)
        let sameDayCopy = ReminderPlanner.formatCopy(for: zeroNotice, targetDate: today, leadDays: 0, isTrial: false)
        #expect(sameDayCopy.title == "Zero renews today")

        zeroNotice = zeroNotice.sanitized()
        #expect(zeroNotice.noticeDays == nil)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let now = try #require(today.toDate(hour: 8, minute: 0, in: cal))
        let yearly = Subscription(
            name: "Annual Pro",
            price: 120,
            billingCycle: .yearly,
            nextBillingDate: today.addingDays(15),
            noticeDays: 30,
            autoRenew: true,
            customLeadDays: [3]
        )
        let plan = ReminderPlanner.plan(database: RisubsDatabase(subscriptions: [yearly]), now: now, calendar: cal)
        let noticeAlerts = plan.notifications.filter { $0.title == "Cancellation deadline today: Annual Pro" }
        #expect(noticeAlerts.count == 1)
        #expect(noticeAlerts.first?.targetDate == LocalDate(year: 2027, month: 6, day: 16))
        #expect(noticeAlerts.first?.fireComponents.year == 2027)
        #expect(noticeAlerts.first?.fireComponents.month == 5)
        #expect(noticeAlerts.first?.fireComponents.day == 17)
    }

    @Test func negativeCurrencyFormattingAndHistorySanitization() {
        #expect(CurrencyFormatter.format(-24, currency: "USD") == "-$24.00")
        #expect(CurrencyFormatter.format(-100_000, currency: "IDR") == "-Rp 100.000")
        #expect(CurrencyFormatter.format(-500, currency: "JPY") == "-¥500")

        let sub = Subscription(name: "Empty", price: 10, nextBillingDate: today, priceHistory: []).sanitized()
        #expect(sub.priceHistory == nil)

        let old = Subscription(name: "Plan", price: 10, currency: "usd", nextBillingDate: today)
        var edited = old
        edited.currency = "USD"
        edited.recordPriceChange(from: old, on: today)
        #expect(edited.priceHistory == nil)
    }
}
