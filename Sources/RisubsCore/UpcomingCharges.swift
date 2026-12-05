import Foundation

public struct UpcomingCharges {
    public private(set) var renewals: [String: Decimal] = [:]
    public private(set) var trialConversions: [String: Decimal] = [:]

    public init() {}

    public mutating func include(_ sub: Subscription, starting today: LocalDate) {
        guard var date = sub.effectiveTargetDate else { return }
        let repeats = sub.status == .active && sub.autoRenew
        if repeats {
            date = date.firstOccurrence(onOrAfter: today, cycle: sub.billingCycle, anchorDay: sub.billingAnchorDay)
        }
        let end = today.addingDays(30)
        guard date >= today, date < end else { return }
        if sub.status == .trial {
            trialConversions[sub.currency, default: 0] += sub.price
            return
        }
        var count = 1
        if repeats {
            let remainingDays = date.daysUntil(end) - 1
            switch sub.billingCycle {
            case .weekly: count += remainingDays / 7
            case .customDays(let days): count += remainingDays / max(1, days)
            case .monthly, .quarterly, .yearly:
                date = date.adding(cycle: sub.billingCycle, anchorDay: sub.billingAnchorDay)
                while date < end {
                    count += 1
                    date = date.adding(cycle: sub.billingCycle, anchorDay: sub.billingAnchorDay)
                }
            }
        }
        renewals[sub.currency, default: 0] += Decimal(count) * sub.price
    }
}
