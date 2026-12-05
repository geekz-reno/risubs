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
        #expect(text.contains("SUMMARY:Trial ends: Video\\, 音楽\\;"))
        #expect(text.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
    }
}
