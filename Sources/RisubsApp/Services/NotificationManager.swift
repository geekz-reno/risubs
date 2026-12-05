import AppKit
import Foundation
import RisubsCore
import UserNotifications

enum NotificationManagerError: Error, LocalizedError {
    case missingAppBundle
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .missingAppBundle:
            return "Notifications require running the packaged Risubs.app bundle (build via ./scripts/build-app.sh)."
        case .permissionDenied:
            return "Notifications are disabled in macOS System Settings for Risubs."
        }
    }
}

@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let categoryStandard = "RISUBS_REMINDER"
    static let categoryWithURL = "RISUBS_REMINDER_URL"
    static let actionOpenURL = "OPEN_URL"
    static let actionSnooze1D = "SNOOZE_1D"

    var onSelectSubscription: ((UUID) -> Void)?
    private let iconService: SiteIconService

    init(iconService: SiteIconService) {
        self.iconService = iconService
        super.init()
        if hasValidBundle {
            let center = UNUserNotificationCenter.current()
            center.delegate = self
            registerCategories(center: center)
        }
    }

    var hasValidBundle: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    private func registerCategories(center: UNUserNotificationCenter) {
        let snoozeAction = UNNotificationAction(
            identifier: Self.actionSnooze1D,
            title: "Remind Tomorrow",
            options: []
        )
        let openURLAction = UNNotificationAction(
            identifier: Self.actionOpenURL,
            title: "Open Billing Page",
            options: [.foreground]
        )

        let standard = UNNotificationCategory(
            identifier: Self.categoryStandard,
            actions: [snoozeAction],
            intentIdentifiers: [],
            options: []
        )
        let withURL = UNNotificationCategory(
            identifier: Self.categoryWithURL,
            actions: [openURLAction, snoozeAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([standard, withURL])
    }

    func refreshAuthorizationStatus() async -> UNAuthorizationStatus {
        guard hasValidBundle else { return .notDetermined }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        guard hasValidBundle else { return false }
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func syncNotifications(database: RisubsDatabase) async -> (status: UNAuthorizationStatus, plan: SchedulePlan, failed: Int) {
        guard hasValidBundle else { return (.notDetermined, .empty, 0) }
        let plan = ReminderPlanner.plan(database: database, now: Date())

        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        guard !Task.isCancelled else { return (.notDetermined, .empty, 0) }

        let pendingById = Dictionary(pending.map { ($0.identifier, $0) }, uniquingKeysWith: { _, last in last })
        let wanted = Set(plan.notifications.map(\.identifier))
        let staleIds = pendingById.keys.filter {
            !wanted.contains($0)
                && $0.hasPrefix(ReminderPlanner.identifierPrefix)
                && !$0.hasPrefix("risubs.test.")
                && !$0.hasPrefix("risubs.snooze.")
        }
        if !staleIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: Array(staleIds))
        }

        let status = await refreshAuthorizationStatus()
        guard !Task.isCancelled else { return (status, .empty, 0) }
        guard status == .authorized || status == .provisional else {
            return (status, .empty, 0)
        }

        var accepted: [PlannedNotification] = []
        accepted.reserveCapacity(plan.notifications.count)
        for item in plan.notifications {
            if Task.isCancelled { return (status, .empty, 0) }
            if let existing = pendingById[item.identifier], matches(existing, item: item) {
                accepted.append(item)
                continue
            }
            let content = buildContent(
                title: item.title,
                subtitle: item.subtitle,
                body: item.body,
                subscriptionId: item.subscriptionId.uuidString,
                websiteURL: item.websiteURL,
                iconDomain: item.iconDomain,
                symbolName: item.symbolName,
                accentHex: item.accentHex
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: item.fireComponents, repeats: false)
            let request = UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
            do {
                try await center.add(request)
                accepted.append(item)
            } catch {
                continue
            }
        }

        let confirmed = SchedulePlan(
            notifications: accepted,
            coveredUntil: accepted.map(\.targetDate).max(),
            wasCapped: plan.wasCapped
        )
        return (status, confirmed, plan.notifications.count - accepted.count)
    }

    private func matches(_ request: UNNotificationRequest, item: PlannedNotification) -> Bool {
        guard
            let trigger = request.trigger as? UNCalendarNotificationTrigger,
            !trigger.repeats,
            trigger.dateComponents.year == item.fireComponents.year,
            trigger.dateComponents.month == item.fireComponents.month,
            trigger.dateComponents.day == item.fireComponents.day,
            trigger.dateComponents.hour == item.fireComponents.hour,
            trigger.dateComponents.minute == item.fireComponents.minute
        else {
            return false
        }
        let content = request.content
        let expectedCategory = item.websiteURL.flatMap { LocalStore.normalizedWebURL(from: $0) } != nil
            ? Self.categoryWithURL
            : Self.categoryStandard
        let info = content.userInfo
        return content.title == item.title
            && content.subtitle == item.subtitle
            && content.body == item.body
            && content.categoryIdentifier == expectedCategory
            && (info["subscriptionId"] as? String) == item.subscriptionId.uuidString
            && (info["websiteURL"] as? String) == item.websiteURL
            && (info["iconDomain"] as? String) == item.iconDomain
            && (info["symbolName"] as? String) == item.symbolName
            && (info["accentHex"] as? String) == item.accentHex
    }

    func sendTestNotification(sample: Subscription?, settings: AppSettings) async throws {
        guard hasValidBundle else { throw NotificationManagerError.missingAppBundle }

        var status = await refreshAuthorizationStatus()
        if status == .notDetermined {
            let granted = await requestAuthorization()
            status = granted ? .authorized : .denied
        }
        guard status == .authorized || status == .provisional else {
            throw NotificationManagerError.permissionDenied
        }

        let previewSub: Subscription
        if let sample {
            previewSub = sample
        } else {
            let inThreeDays = LocalDate.today().addingDays(3)
            previewSub = Subscription(
                name: "ChatGPT Plus",
                category: .ai,
                price: 20,
                currency: "USD",
                convertedPrice: 330_000,
                convertedCurrency: settings.displayCurrency == "USD" ? nil : settings.displayCurrency,
                exchangeRateUsed: 16_500,
                billingCycle: .monthly,
                nextBillingDate: inThreeDays,
                websiteURL: "https://chatgpt.com",
                iconDomain: "chatgpt.com",
                notes: "Test reminder from Risubs",
                symbolName: "sparkles",
                accentHex: "#10A37F"
            )
        }

        let targetDate = previewSub.effectiveTargetDate ?? LocalDate.today().addingDays(3)
        let copy = ReminderPlanner.formatCopy(
            for: previewSub,
            targetDate: targetDate,
            leadDays: 3,
            isTrial: previewSub.status == .trial
        )

        let content = buildContent(
            title: copy.title,
            subtitle: copy.subtitle,
            body: copy.body,
            subscriptionId: previewSub.id.uuidString,
            websiteURL: previewSub.websiteURL,
            iconDomain: previewSub.iconDomain,
            symbolName: previewSub.symbolName,
            accentHex: previewSub.accentHex
        )

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        let request = UNNotificationRequest(
            identifier: "risubs.test.\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        try await UNUserNotificationCenter.current().add(request)
    }

    func openSystemNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func buildContent(
        title: String,
        subtitle: String,
        body: String,
        subscriptionId: String?,
        websiteURL: String?,
        iconDomain: String?,
        symbolName: String,
        accentHex: String
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = body
        content.sound = .default

        var userInfo: [String: String] = [
            "symbolName": symbolName,
            "accentHex": accentHex
        ]
        if let subscriptionId { userInfo["subscriptionId"] = subscriptionId }
        if let websiteURL { userInfo["websiteURL"] = websiteURL }
        if let iconDomain { userInfo["iconDomain"] = iconDomain }
        content.userInfo = userInfo

        let hasValidURL = websiteURL.flatMap { LocalStore.normalizedWebURL(from: $0) } != nil
        content.categoryIdentifier = hasValidURL ? Self.categoryWithURL : Self.categoryStandard

        if let attachmentURL = iconService.writeTemporaryNotificationIcon(
            iconDomain: iconDomain,
            symbolName: symbolName,
            accentHex: accentHex
        ) {
            if let attachment = try? UNNotificationAttachment(
                identifier: "icon-\(UUID().uuidString)",
                url: attachmentURL,
                options: [UNNotificationAttachmentOptionsTypeHintKey: "public.png"]
            ) {
                content.attachments = [attachment]
            } else {
                try? FileManager.default.removeItem(at: attachmentURL)
            }
        }

        return content
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        // Extract Sendable strings before hopping to @MainActor
        let actionId = response.actionIdentifier
        let content = response.notification.request.content
        let title = content.title
        let subtitle = content.subtitle
        let body = content.body
        let info = content.userInfo
        let subIdString = info["subscriptionId"] as? String
        let websiteURL = info["websiteURL"] as? String
        let iconDomain = info["iconDomain"] as? String
        let symbolName = (info["symbolName"] as? String) ?? "creditcard.fill"
        let accentHex = (info["accentHex"] as? String) ?? "#6366F1"

        await handleNotificationAction(
            actionId: actionId,
            title: title,
            subtitle: subtitle,
            body: body,
            subscriptionId: subIdString,
            websiteURL: websiteURL,
            iconDomain: iconDomain,
            symbolName: symbolName,
            accentHex: accentHex
        )
    }

    private func handleNotificationAction(
        actionId: String,
        title: String,
        subtitle: String,
        body: String,
        subscriptionId: String?,
        websiteURL: String?,
        iconDomain: String?,
        symbolName: String,
        accentHex: String
    ) async {
        switch actionId {
        case Self.actionSnooze1D:
            guard hasValidBundle else { return }
            let content = buildContent(
                title: title,
                subtitle: subtitle,
                body: body,
                subscriptionId: subscriptionId,
                websiteURL: websiteURL,
                iconDomain: iconDomain,
                symbolName: symbolName,
                accentHex: accentHex
            )
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 86_400, repeats: false)
            let req = UNNotificationRequest(
                identifier: "risubs.snooze.\(UUID().uuidString)",
                content: content,
                trigger: trigger
            )
            try? await UNUserNotificationCenter.current().add(req)

        case Self.actionOpenURL:
            if let raw = websiteURL, let url = LocalStore.normalizedWebURL(from: raw) {
                NSWorkspace.shared.open(url)
            }

        default:
            if let subIdString = subscriptionId, let uuid = UUID(uuidString: subIdString) {
                onSelectSubscription?(uuid)
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
