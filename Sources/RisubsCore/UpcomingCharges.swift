import Foundation

public struct UpcomingCharges: Hashable, Sendable {
    public private(set) var renewals: [String: Decimal] = [:]
    public private(set) var trialConversions: [String: Decimal] = [:]

    public init() {}

    public mutating func include(_ sub: Subscription, starting today: LocalDate) {
        guard sub.price > 0, var date = sub.effectiveTargetDate else { return }
        let repeats = sub.status == .active && sub.autoRenew
        if repeats {
            date = date.firstOccurrence(onOrAfter: today, cycle: sub.billingCycle, anchorDay: sub.billingAnchorDay)
        }
        let end = today.addingDays(30)
        guard date >= today, date < end else { return }
        let code = CurrencyFormatter.normalizeCode(sub.currency, fallback: "USD")
        if sub.status == .trial {
            trialConversions[code, default: 0] += sub.price
            return
        }
        var count = 1
        if repeats {
            let remainingDays = date.daysUntil(end) - 1
            switch sub.billingCycle {
            case .weekly:
                count += remainingDays / 7
            case .customDays(let days):
                count += remainingDays / max(1, days)
            case .monthly:
                if date.adding(cycle: .monthly, anchorDay: sub.billingAnchorDay) < end {
                    count += 1
                }
            case .quarterly, .yearly:
                break
            }
        }
        renewals[code, default: 0] += Decimal(count) * sub.price
    }
}
