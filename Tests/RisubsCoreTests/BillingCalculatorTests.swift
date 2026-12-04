import Foundation
import Testing
@testable import RisubsCore

@Suite("BillingCalculator")
struct BillingCalculatorTests {
    @Test("Monthly and yearly Decimal equivalents across all cycles")
    func cycleEquivalents() {
        #expect(BillingCalculator.monthlyEquivalent(price: 20, cycle: .monthly) == 20)
        #expect(BillingCalculator.yearlyEquivalent(price: 20, cycle: .monthly) == 240)

        #expect(BillingCalculator.monthlyEquivalent(price: 120, cycle: .yearly) == 10)
        #expect(BillingCalculator.yearlyEquivalent(price: 120, cycle: .yearly) == 120)

        #expect(BillingCalculator.monthlyEquivalent(price: 30, cycle: .quarterly) == 10)
        #expect(BillingCalculator.yearlyEquivalent(price: 30, cycle: .quarterly) == 120)

        #expect(BillingCalculator.yearlyEquivalent(price: 10, cycle: .weekly) == 520)
        #expect(BillingCalculator.yearlyEquivalent(price: 10, cycle: .customDays(365)) == 10)
    }

    @Test("Per-currency and combined spend summary uses saved converted prices")
    func spendSummaryWithFrozenConversions() {
        let today = LocalDate(year: 2026, month: 12, day: 4)
        let subs: [Subscription] = [
            // Active USD with saved IDR conversion
            Subscription(
                name: "ChatGPT Plus",
                category: .ai,
                price: 20,
                currency: "USD",
                convertedPrice: 330_000,
                convertedCurrency: "IDR",
                exchangeRateUsed: 16_500,
                billingCycle: .monthly,
                nextBillingDate: today.addingDays(10)
            ),
            // Native IDR sub
            Subscription(
                name: "Spotify",
                category: .media,
                price: 55_000,
                currency: "IDR",
                billingCycle: .monthly,
                nextBillingDate: today.addingDays(5)
            ),
            // Unconverted EUR active sub
            Subscription(
                name: "Cloud EU",
                category: .cloud,
                price: 10,
                currency: "EUR",
                billingCycle: .monthly,
                nextBillingDate: today.addingDays(7)
            ),
            // Active trial (excluded from active monthly, counted in trial exposure)
            Subscription(
                name: "Gemini AI Pro",
                category: .ai,
                price: 20,
                currency: "USD",
                convertedPrice: 330_000,
                convertedCurrency: "IDR",
                billingCycle: .monthly,
                nextBillingDate: today.addingDays(3),
                status: .trial,
                trialEndDate: today.addingDays(3)
            ),
            // Paused & cancelled (excluded completely)
            Subscription(
                name: "Old Tool",
                price: 50,
                currency: "USD",
                nextBillingDate: today,
                status: .paused
            ),
            Subscription(
                name: "Cancelled Tool",
                price: 99,
                currency: "IDR",
                nextBillingDate: today,
                status: .cancelled
            )
        ]

        let summary = BillingCalculator.spendSummary(for: subs, displayCurrency: "IDR")

        #expect(summary.combined.currency == "IDR")
        #expect(summary.combined.monthlyTotal == 385_000)
        #expect(summary.combined.yearlyTotal == 4_620_000)
        #expect(summary.combined.trialMonthlyExposure == 330_000)
        #expect(summary.combined.includedCount == 2)
        #expect(summary.combined.unconvertedCount == 1)
        #expect(summary.combined.unconvertedCurrencies == ["EUR"])

        let usdBucket = summary.byCurrency.first { $0.currency == "USD" }
        #expect(usdBucket?.monthlyTotal == 20)
        #expect(usdBucket?.activeCount == 1)
        #expect(usdBucket?.trialCount == 1)
    }

    @Test("Rolls forward overdue active auto-renew subs without advancing trials or manual subs")
    func rollForwardBehavior() {
        let today = LocalDate(year: 2026, month: 4, day: 5)
        let activeAuto = Subscription(
            name: "ChatGPT Plus",
            price: 20,
            billingCycle: .monthly,
            nextBillingDate: LocalDate(year: 2026, month: 1, day: 31),
            billingAnchorDay: 31,
            status: .active,
            autoRenew: true
        )
        let trialEnded = Subscription(
            name: "Gemini Trial",
            price: 20,
            billingCycle: .monthly,
            nextBillingDate: LocalDate(year: 2026, month: 4, day: 1),
            status: .trial,
            trialEndDate: LocalDate(year: 2026, month: 4, day: 1),
            autoRenew: true
        )
        let manualSub = Subscription(
            name: "Domain",
            price: 12,
            billingCycle: .yearly,
            nextBillingDate: LocalDate(year: 2026, month: 3, day: 1),
            status: .active,
            autoRenew: false
        )

        let result = BillingCalculator.rollForwardOverdueActiveSubscriptions(
            [activeAuto, trialEnded, manualSub],
            asOf: today
        )

        #expect(result.changed == true)
        #expect(result.subscriptions[0].nextBillingDate == LocalDate(year: 2026, month: 4, day: 30))
        #expect(result.subscriptions[1].trialEndDate == LocalDate(year: 2026, month: 4, day: 1))
        #expect(result.subscriptions[2].nextBillingDate == LocalDate(year: 2026, month: 3, day: 1))
    }

    @Test("Currency formatting and parsing handle IDR thousands, decimals, and reject negatives")
    func currencyFormattingAndParsing() {
        #expect(CurrencyFormatter.format(330_000, currency: "IDR") == "Rp 330.000")
        #expect(CurrencyFormatter.format(Decimal(string: "19.99")!, currency: "USD") == "$19.99")
        #expect(CurrencyFormatter.format(1_500, currency: "JPY") == "¥1,500")
        #expect(CurrencyFormatter.formatRate(16_500) == "16,500")
        #expect(CurrencyFormatter.formatRate(Decimal(string: "0.9234")!) == "0.9234")

        #expect(CurrencyFormatter.parseAmount("330.000", currency: "IDR") == 330_000)
        #expect(CurrencyFormatter.parseAmount("330000", currency: "IDR") == 330_000)
        #expect(CurrencyFormatter.parseAmount("1,299.50", currency: "USD") == Decimal(string: "1299.50"))
        #expect(CurrencyFormatter.parseAmount("19.99", currency: "USD") == Decimal(string: "19.99"))
        #expect(CurrencyFormatter.parseAmount("-10", currency: "USD") == nil)
        #expect(CurrencyFormatter.parseAmount("-330.000", currency: "IDR") == nil)
        #expect(CurrencyFormatter.parseAmount("  ", currency: "USD") == nil)
    }
}
