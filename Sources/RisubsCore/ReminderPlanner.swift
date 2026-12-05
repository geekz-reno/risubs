import Foundation

public struct PlannedNotification: Hashable, Sendable, Identifiable {
    public var id: String { identifier }
    public let identifier: String
    public let subscriptionId: UUID
    public let subscriptionName: String
    public let title: String
    public let subtitle: String
    public let body: String
    public let fireDate: Date
    public let fireComponents: DateComponents
    public let targetDate: LocalDate
    public let leadDays: Int
    public let isTrial: Bool
    public let iconDomain: String?
    public let symbolName: String
    public let accentHex: String
    public let websiteURL: String?

    public init(
        identifier: String,
        subscriptionId: UUID,
        subscriptionName: String,
        title: String,
        subtitle: String,
        body: String,
        fireDate: Date,
        fireComponents: DateComponents,
        targetDate: LocalDate,
        leadDays: Int,
        isTrial: Bool,
        iconDomain: String?,
        symbolName: String,
        accentHex: String,
        websiteURL: String?
    ) {
        self.identifier = identifier
        self.subscriptionId = subscriptionId
        self.subscriptionName = subscriptionName
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.fireDate = fireDate
        self.fireComponents = fireComponents
        self.targetDate = targetDate
        self.leadDays = leadDays
        self.isTrial = isTrial
        self.iconDomain = iconDomain
        self.symbolName = symbolName
        self.accentHex = accentHex
        self.websiteURL = websiteURL
    }
}

public struct SchedulePlan: Hashable, Sendable {
    public let notifications: [PlannedNotification]
    public let coveredUntil: LocalDate?
    public let wasCapped: Bool

    public init(notifications: [PlannedNotification], coveredUntil: LocalDate?, wasCapped: Bool) {
        self.notifications = notifications
        self.coveredUntil = coveredUntil
        self.wasCapped = wasCapped
    }

    public static let empty = SchedulePlan(notifications: [], coveredUntil: nil, wasCapped: false)
}

public enum ReminderPlanner {
    public static let maxScheduledNotifications = 60
    public static let identifierPrefix = "risubs."
    private static let horizonDays = 370
    private static let maxOccurrencesPerSubscription = 60

    public static func plan(
        database: RisubsDatabase,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> SchedulePlan {
        let settings = database.settings.sanitized()
        let today = LocalDate(date: now, in: calendar)
        let horizonEnd = today.addingDays(horizonDays, in: calendar)
        var candidates: [PlannedNotification] = []

        for rawSub in database.subscriptions {
            let sub = rawSub.sanitized()
            guard sub.remindersEnabled else { continue }

            let targetDates: [LocalDate]
            let isTrial: Bool
            let isProjectedAutoRenew: Bool
            var leads: [Int]

            switch sub.status {
            case .trial:
                guard let target = sub.effectiveTargetDate else { continue }
                leads = sub.customLeadDays ?? settings.trialLeadDays
                if let notice = sub.noticeDays, !leads.contains(notice) {
                    leads.append(notice)
                }
                targetDates = [target]
                isTrial = true
                isProjectedAutoRenew = false

            case .active:
                leads = sub.customLeadDays ?? settings.defaultLeadDays
                if let notice = sub.noticeDays, !leads.contains(notice) {
                    leads.append(notice)
                }
                isTrial = false
                if sub.autoRenew {
                    let targetHorizon = horizonEnd.addingDays(leads.max() ?? 0, in: calendar)
                    targetDates = projectedTargetDates(
                        startingAt: sub.nextBillingDate,
                        today: today,
                        horizonEnd: targetHorizon,
                        cycle: sub.billingCycle,
                        anchorDay: sub.billingAnchorDay,
                        calendar: calendar
                    )
                    isProjectedAutoRenew = true
                } else {
                    targetDates = [sub.nextBillingDate]
                    isProjectedAutoRenew = false
                }

            case .paused, .cancelled:
                continue
            }

            for targetDate in targetDates {
                for lead in leads {
                    let alertDate = targetDate.addingDays(-lead, in: calendar)
                    if isProjectedAutoRenew, alertDate > horizonEnd {
                        continue
                    }
                    guard let fireDate = alertDate.toDate(
                        hour: settings.reminderHour,
                        minute: settings.reminderMinute,
                        in: calendar
                    ) else {
                        continue
                    }
                    guard fireDate > now else { continue }

                    let identifier = "\(identifierPrefix)\(sub.id.uuidString).\(targetDate.isoString).\(lead)"
                    let copy = formatCopy(
                        for: sub,
                        targetDate: targetDate,
                        leadDays: lead,
                        isTrial: isTrial,
                        calendar: calendar
                    )
                    candidates.append(
                        PlannedNotification(
                            identifier: identifier,
                            subscriptionId: sub.id,
                            subscriptionName: sub.name,
                            title: copy.title,
                            subtitle: copy.subtitle,
                            body: copy.body,
                            fireDate: fireDate,
                            fireComponents: alertDate.dateComponents(
                                hour: settings.reminderHour,
                                minute: settings.reminderMinute
                            ),
                            targetDate: targetDate,
                            leadDays: lead,
                            isTrial: isTrial,
                            iconDomain: sub.iconDomain,
                            symbolName: sub.symbolName,
                            accentHex: sub.accentHex,
                            websiteURL: sub.websiteURL
                        )
                    )
                }
            }
        }

        candidates.sort { lhs, rhs in
            if lhs.fireDate != rhs.fireDate { return lhs.fireDate < rhs.fireDate }
            if lhs.subscriptionName != rhs.subscriptionName {
                return lhs.subscriptionName.localizedCaseInsensitiveCompare(rhs.subscriptionName) == .orderedAscending
            }
            return lhs.identifier < rhs.identifier
        }

        let wasCapped = candidates.count > maxScheduledNotifications
        let capped = Array(candidates.prefix(maxScheduledNotifications))
        let coveredUntil = capped.map(\.targetDate).max()

        return SchedulePlan(
            notifications: capped,
            coveredUntil: coveredUntil,
            wasCapped: wasCapped
        )
    }

    public static func formatCopy(
        for sub: Subscription,
        targetDate: LocalDate,
        leadDays: Int,
        isTrial: Bool,
        calendar: Calendar = .current
    ) -> (title: String, subtitle: String, body: String) {
        let title: String
        if let noticeDays = sub.noticeDays, noticeDays > 0, noticeDays == leadDays {
            title = "Cancellation deadline today: \(sub.name)"
        } else if isTrial {
            switch leadDays {
            case 0: title = "Free trial ends today: \(sub.name)"
            case 1: title = "Free trial ends tomorrow: \(sub.name)"
            default: title = "Free trial ends in \(leadDays) days: \(sub.name)"
            }
        } else {
            switch leadDays {
            case 0: title = "\(sub.name) renews today"
            case 1: title = "\(sub.name) renews tomorrow"
            default: title = "\(sub.name) renews in \(leadDays) days"
            }
        }

        var priceText = "\(CurrencyFormatter.format(sub.price, currency: sub.currency))\(sub.billingCycle.shortSuffix)"
        if
            let convPrice = sub.convertedPrice,
            let convCurr = sub.convertedCurrency,
            CurrencyFormatter.normalizeCode(convCurr, fallback: "") != CurrencyFormatter.normalizeCode(sub.currency, fallback: "")
        {
            priceText += " (≈ \(CurrencyFormatter.format(convPrice, currency: convCurr)))"
        }

        let subtitle = "\(priceText) · \(targetDate.formattedShort(in: calendar))"

        var bodyParts: [String] = []
        if isTrial {
            bodyParts.append("Trial converts unless cancelled")
        } else if sub.autoRenew {
            bodyParts.append("Auto-renews (\(sub.billingCycle.displayName))")
        } else {
            bodyParts.append("Manual renewal (\(sub.billingCycle.displayName))")
        }

        if let email = sub.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
            bodyParts.append("Account: \(email)")
        }

        let trimmedNotes = sub.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty {
            let snippet = trimmedNotes.count > 100
                ? String(trimmedNotes.prefix(97)) + "..."
                : trimmedNotes
            bodyParts.append(snippet)
        }

        return (title, subtitle, bodyParts.joined(separator: " · "))
    }

    private static func projectedTargetDates(
        startingAt firstDate: LocalDate,
        today: LocalDate,
        horizonEnd: LocalDate,
        cycle: BillingCycle,
        anchorDay: Int,
        calendar: Calendar
    ) -> [LocalDate] {
        var current = firstDate.firstOccurrence(onOrAfter: today, cycle: cycle, anchorDay: anchorDay)

        var dates: [LocalDate] = []
        while current <= horizonEnd && dates.count < maxOccurrencesPerSubscription {
            dates.append(current)
            let next = current.adding(cycle: cycle, anchorDay: anchorDay, in: calendar)
            if next <= current { break }
            current = next
        }
        return dates
    }
}
