import Foundation

public struct CurrencySpend: Hashable, Sendable, Identifiable {
    public var id: String { currency }
    public let currency: String
    public let monthlyTotal: Decimal
    public let yearlyTotal: Decimal
    public let activeCount: Int
    public let trialCount: Int
    public let trialMonthlyExposure: Decimal

    public init(
        currency: String,
        monthlyTotal: Decimal,
        yearlyTotal: Decimal,
        activeCount: Int,
        trialCount: Int,
        trialMonthlyExposure: Decimal
    ) {
        self.currency = currency
        self.monthlyTotal = monthlyTotal
        self.yearlyTotal = yearlyTotal
        self.activeCount = activeCount
        self.trialCount = trialCount
        self.trialMonthlyExposure = trialMonthlyExposure
    }
}

public struct CombinedSpend: Hashable, Sendable {
    public let currency: String
    public let monthlyTotal: Decimal
    public let yearlyTotal: Decimal
    public let trialMonthlyExposure: Decimal
    public let includedCount: Int
    public let unconvertedCurrencies: [String]
    public let unconvertedCount: Int

    public init(
        currency: String,
        monthlyTotal: Decimal,
        yearlyTotal: Decimal,
        trialMonthlyExposure: Decimal,
        includedCount: Int,
        unconvertedCurrencies: [String],
        unconvertedCount: Int
    ) {
        self.currency = currency
        self.monthlyTotal = monthlyTotal
        self.yearlyTotal = yearlyTotal
        self.trialMonthlyExposure = trialMonthlyExposure
        self.includedCount = includedCount
        self.unconvertedCurrencies = unconvertedCurrencies
        self.unconvertedCount = unconvertedCount
    }
}

public struct SpendSummary: Hashable, Sendable {
    public let byCurrency: [CurrencySpend]
    public let combined: CombinedSpend

    public init(byCurrency: [CurrencySpend], combined: CombinedSpend) {
        self.byCurrency = byCurrency
        self.combined = combined
    }
}

public enum BillingCalculator {
    public static func monthlyEquivalent(price: Decimal, cycle: BillingCycle) -> Decimal {
        switch cycle {
        case .weekly:
            return (price * Decimal(52)) / Decimal(12)
        case .monthly:
            return price
        case .quarterly:
            return price / Decimal(3)
        case .yearly:
            return price / Decimal(12)
        case .customDays(let days):
            let divisor = Decimal(max(1, days))
            return ((price * Decimal(365)) / divisor) / Decimal(12)
        }
    }

    public static func yearlyEquivalent(price: Decimal, cycle: BillingCycle) -> Decimal {
        switch cycle {
        case .weekly:
            return price * Decimal(52)
        case .monthly:
            return price * Decimal(12)
        case .quarterly:
            return price * Decimal(4)
        case .yearly:
            return price
        case .customDays(let days):
            let divisor = Decimal(max(1, days))
            return (price * Decimal(365)) / divisor
        }
    }

    public static func daysUntilDue(
        for subscription: Subscription,
        asOf today: LocalDate,
        calendar: Calendar = .current
    ) -> Int? {
        guard let target = subscription.effectiveTargetDate else { return nil }
        return today.daysUntil(target, in: calendar)
    }

    public static func rollForwardOverdueActiveSubscriptions(
        _ subscriptions: [Subscription],
        asOf today: LocalDate,
        calendar: Calendar = .current
    ) -> (subscriptions: [Subscription], changed: Bool) {
        var didChange = false
        let updated = subscriptions.map { sub -> Subscription in
            guard sub.status == .active, sub.autoRenew, sub.nextBillingDate < today else {
                return sub
            }
            var copy = sub
            var iterations = 0
            while copy.nextBillingDate < today && iterations < 500 {
                let next = copy.nextBillingDate.adding(
                    cycle: copy.billingCycle,
                    anchorDay: copy.billingAnchorDay,
                    in: calendar
                )
                if next <= copy.nextBillingDate {
                    break
                }
                copy.nextBillingDate = next
                iterations += 1
            }
            if copy.nextBillingDate != sub.nextBillingDate {
                didChange = true
                copy.updatedAt = Date()
            }
            return copy
        }
        return (updated, didChange)
    }

    public static func spendSummary(
        for subscriptions: [Subscription],
        displayCurrency: String
    ) -> SpendSummary {
        let normalizedDisplay = CurrencyFormatter.normalizeCode(displayCurrency, fallback: "IDR")

        struct Bucket {
            var monthly: Decimal = 0
            var yearly: Decimal = 0
            var activeCount: Int = 0
            var trialCount: Int = 0
            var trialMonthly: Decimal = 0
        }

        var buckets: [String: Bucket] = [:]
        var combinedMonthly: Decimal = 0
        var combinedYearly: Decimal = 0
        var combinedTrialMonthly: Decimal = 0
        var includedCount = 0
        var unconvertedCount = 0
        var unconvertedCurrencySet: Set<String> = []

        for sub in subscriptions {
            let code = CurrencyFormatter.normalizeCode(sub.currency, fallback: "USD")
            switch sub.status {
            case .active:
                let monthly = monthlyEquivalent(price: sub.price, cycle: sub.billingCycle)
                let yearly = yearlyEquivalent(price: sub.price, cycle: sub.billingCycle)

                var bucket = buckets[code] ?? Bucket()
                bucket.monthly += monthly
                bucket.yearly += yearly
                bucket.activeCount += 1
                buckets[code] = bucket

                if code == normalizedDisplay {
                    combinedMonthly += monthly
                    combinedYearly += yearly
                    includedCount += 1
                } else if
                    let convPrice = sub.convertedPrice,
                    let convCurrency = sub.convertedCurrency,
                    CurrencyFormatter.normalizeCode(convCurrency, fallback: "") == normalizedDisplay
                {
                    combinedMonthly += monthlyEquivalent(price: convPrice, cycle: sub.billingCycle)
                    combinedYearly += yearlyEquivalent(price: convPrice, cycle: sub.billingCycle)
                    includedCount += 1
                } else {
                    unconvertedCount += 1
                    unconvertedCurrencySet.insert(code)
                }

            case .trial:
                let trialMonthly = monthlyEquivalent(price: sub.price, cycle: sub.billingCycle)

                var bucket = buckets[code] ?? Bucket()
                bucket.trialCount += 1
                bucket.trialMonthly += trialMonthly
                buckets[code] = bucket

                if code == normalizedDisplay {
                    combinedTrialMonthly += trialMonthly
                } else if
                    let convPrice = sub.convertedPrice,
                    let convCurrency = sub.convertedCurrency,
                    CurrencyFormatter.normalizeCode(convCurrency, fallback: "") == normalizedDisplay
                {
                    combinedTrialMonthly += monthlyEquivalent(price: convPrice, cycle: sub.billingCycle)
                }

            case .paused, .cancelled:
                continue
            }
        }

        let byCurrency = buckets.map { code, bucket in
            CurrencySpend(
                currency: code,
                monthlyTotal: bucket.monthly,
                yearlyTotal: bucket.yearly,
                activeCount: bucket.activeCount,
                trialCount: bucket.trialCount,
                trialMonthlyExposure: bucket.trialMonthly
            )
        }
        .sorted { lhs, rhs in
            if lhs.currency == normalizedDisplay { return true }
            if rhs.currency == normalizedDisplay { return false }
            if lhs.activeCount != rhs.activeCount { return lhs.activeCount > rhs.activeCount }
            return lhs.currency < rhs.currency
        }

        let combined = CombinedSpend(
            currency: normalizedDisplay,
            monthlyTotal: combinedMonthly,
            yearlyTotal: combinedYearly,
            trialMonthlyExposure: combinedTrialMonthly,
            includedCount: includedCount,
            unconvertedCurrencies: unconvertedCurrencySet.sorted(),
            unconvertedCount: unconvertedCount
        )

        return SpendSummary(byCurrency: byCurrency, combined: combined)
    }

    public static func sortedByUrgency(
        _ subscriptions: [Subscription],
        asOf today: LocalDate,
        calendar: Calendar = .current
    ) -> [Subscription] {
        subscriptions
            .map { (sub: $0, days: daysUntilDue(for: $0, asOf: today, calendar: calendar)) }
            .sorted { lhs, rhs in
                switch (lhs.days, rhs.days) {
                case let (l?, r?):
                    if l != r { return l < r }
                    return lhs.sub.name.localizedCaseInsensitiveCompare(rhs.sub.name) == .orderedAscending
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.sub.name.localizedCaseInsensitiveCompare(rhs.sub.name) == .orderedAscending
                }
            }
            .map(\.sub)
    }
}
