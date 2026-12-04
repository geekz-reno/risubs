import Foundation
import Testing
@testable import RisubsCore

@Suite("ReminderPlanner")
struct ReminderPlannerTests {
    private func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return cal
    }

    @Test("Projects multi-cycle reminders for auto-renewing active subs and single-cycle for trials")
    func multiCycleProjectionAndRichCopy() {
        let cal = utcCalendar()
        let now = LocalDate(year: 2026, month: 12, day: 4).toDate(hour: 8, minute: 0, in: cal)!

        let chatgpt = Subscription(
            name: "ChatGPT Plus",
            category: .ai,
            price: 20,
            currency: "USD",
            convertedPrice: 330_000,
            convertedCurrency: "IDR",
            billingCycle: .monthly,
            nextBillingDate: LocalDate(year: 2026, month: 12, day: 7),
            status: .active,
            autoRenew: true,
            websiteURL: "https://chatgpt.com",
            iconDomain: "chatgpt.com",
            accountEmail: "me@gmail.com",
            notes: "Work AI assistant"
        )
        let geminiTrial = Subscription(
            name: "Gemini AI Pro",
            category: .ai,
            price: Decimal(string: "19.99")!,
            currency: "USD",
            convertedPrice: 329_835,
            convertedCurrency: "IDR",
            billingCycle: .monthly,
            nextBillingDate: LocalDate(year: 2026, month: 12, day: 5),
            status: .trial,
            trialEndDate: LocalDate(year: 2026, month: 12, day: 5),
            autoRenew: false,
            iconDomain: "gemini.google.com"
        )

        let db = RisubsDatabase(
            settings: AppSettings(reminderHour: 9, reminderMinute: 0, defaultLeadDays: [3, 0], trialLeadDays: [1, 0]),
            subscriptions: [chatgpt, geminiTrial]
        )

        let plan = ReminderPlanner.plan(database: db, now: now, calendar: cal)

        let trialAlerts = plan.notifications.filter { $0.subscriptionId == geminiTrial.id }
        #expect(trialAlerts.count == 2)
        #expect(trialAlerts[0].title == "Free trial ends tomorrow: Gemini AI Pro")
        #expect(trialAlerts[0].subtitle.contains("$19.99/mo"))
        #expect(trialAlerts[0].subtitle.contains("Rp 329.835"))
        #expect(trialAlerts[0].body.contains("Trial converts unless cancelled"))

        let gptAlerts = plan.notifications.filter { $0.subscriptionId == chatgpt.id }
        // Multi-cycle: should project across ~12 months (> 10 alerts)
        #expect(gptAlerts.count > 10)
        #expect(gptAlerts[0].title == "ChatGPT Plus renews in 3 days")
        #expect(gptAlerts[0].subtitle.contains("$20.00/mo (≈ Rp 330.000)"))
        #expect(gptAlerts[0].body.contains("Account: me@gmail.com"))
        #expect(gptAlerts[0].body.contains("Work AI assistant"))
        #expect(gptAlerts[0].iconDomain == "chatgpt.com")
    }

    @Test("Enforces 60-notification OS ceiling in strict chronological order")
    func enforcesSixtySlotCeiling() {
        let cal = utcCalendar()
        let now = LocalDate(year: 2026, month: 12, day: 4).toDate(hour: 8, minute: 0, in: cal)!

        let subs = (1...12).map { idx in
            Subscription(
                name: "Sub \(idx)",
                price: Decimal(idx * 5),
                billingCycle: .monthly,
                nextBillingDate: LocalDate(year: 2026, month: 12, day: 4 + idx),
                status: .active,
                autoRenew: true
            )
        }
        let db = RisubsDatabase(
            settings: AppSettings(reminderHour: 9, reminderMinute: 0, defaultLeadDays: [7, 3, 1, 0]),
            subscriptions: subs
        )

        let plan = ReminderPlanner.plan(database: db, now: now, calendar: cal)

        #expect(plan.notifications.count == ReminderPlanner.maxScheduledNotifications)
        #expect(plan.wasCapped == true)
        #expect(plan.coveredUntil != nil)

        for i in 1..<plan.notifications.count {
            #expect(plan.notifications[i - 1].fireDate <= plan.notifications[i].fireDate)
        }
    }
}
