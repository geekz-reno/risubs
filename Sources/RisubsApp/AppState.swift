import AppKit
import Foundation
import RisubsCore
import UniformTypeIdentifiers
import UserNotifications

enum SidebarFilter: Hashable, Identifiable {
    case active
    case upcoming30
    case trials
    case all
    case inactive
    case category(SubscriptionCategory)
    case account(String)

    var id: String {
        switch self {
        case .active: "active"
        case .upcoming30: "upcoming30"
        case .trials: "trials"
        case .all: "all"
        case .inactive: "inactive"
        case .category(let cat): "cat.\(cat.rawValue)"
        case .account(let email): "acct.\(email.lowercased())"
        }
    }

    var title: String {
        switch self {
        case .active: "Active"
        case .upcoming30: "Upcoming"
        case .trials: "Trials"
        case .all: "All"
        case .inactive: "Inactive"
        case .category(let cat): cat.displayName
        case .account(let email): email
        }
    }

    var symbol: String {
        switch self {
        case .active: "checkmark.circle"
        case .upcoming30: "calendar"
        case .trials: "hourglass"
        case .all: "tray"
        case .inactive: "pause.circle"
        case .category(let cat): cat.sidebarSymbol
        case .account: "at"
        }
    }
}

extension SubscriptionCategory {
    var sidebarSymbol: String {
        switch self {
        case .ai: "sparkles"
        case .dev: "chevron.left.forwardslash.chevron.right"
        case .cloud: "icloud"
        case .media: "play.rectangle"
        case .productivity: "checkmark.square"
        case .utilities: "wrench.and.screwdriver"
        case .other: "creditcard"
        }
    }
}

enum SortOrder: String, CaseIterable, Identifiable {
    case soonestDue = "Soonest Due"
    case highestCost = "Highest Cost"
    case name = "Name"

    var id: String { rawValue }
}

struct NextDueInfo: Equatable {
    let subscription: Subscription
    let days: Int
}

@MainActor
@Observable
final class AppState {
    let store: LocalStore
    let iconService: SiteIconService
    let rateFetcher: ExchangeRateFetcher
    let notificationManager: NotificationManager

    var database: RisubsDatabase = RisubsDatabase()
    var schedulePlan: SchedulePlan = .empty
    var failedReminderCount = 0
    private(set) var upcomingCharges = UpcomingCharges()
    var notificationStatus: UNAuthorizationStatus = .notDetermined

    var selectedFilter: SidebarFilter = .active {
        didSet {
            if oldValue != selectedFilter {
                rebuildFilteredSubscriptions()
            }
        }
    }
    var searchQuery: String = "" {
        didSet {
            if oldValue != searchQuery {
                rebuildFilteredSubscriptions()
            }
        }
    }
    var sortOrder: SortOrder = .soonestDue {
        didSet {
            if oldValue != sortOrder {
                rebuildFilteredSubscriptions()
            }
        }
    }
    var highlightedSubscriptionId: UUID?

    var showingAddSheet: Bool = false
    var editingSubscription: Subscription?
    var showingSettingsSheet: Bool = false

    var bannerMessage: String?
    var isErrorBanner: Bool = false
    var iconVersion: Int = 0

    // Cached derived state (recomputed only when database/day/filter changes)
    private(set) var today: LocalDate = LocalDate.today()
    private(set) var spendSummary: SpendSummary = BillingCalculator.spendSummary(for: [], displayCurrency: "IDR")
    private(set) var attentionSubscriptions: [Subscription] = []
    private(set) var knownEmails: [String] = []
    private(set) var visibleCategories: [SubscriptionCategory] = []
    private(set) var filteredSubscriptions: [Subscription] = []
    private(set) var nextDue: NextDueInfo?

    private var coreCounts: [SidebarFilter: Int] = [:]
    private var accountCounts: [String: Int] = [:]
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    @ObservationIgnored private var dayChangeTask: Task<Void, Never>?

    init(store: LocalStore = LocalStore()) {
        self.store = store
        self.iconService = SiteIconService(store: store)
        self.rateFetcher = ExchangeRateFetcher()
        self.notificationManager = NotificationManager(iconService: iconService)

        self.notificationManager.onSelectSubscription = { [weak self] id in
            self?.selectedFilter = .all
            self?.highlightedSubscriptionId = id
        }

        loadInitialData()
        observeDayChanges()
    }

    func loadInitialData() {
        today = LocalDate.today()
        do {
            var loaded = try store.load()
            let rollover = BillingCalculator.rollForwardOverdueActiveSubscriptions(
                loaded.subscriptions,
                asOf: today
            )
            if rollover.changed {
                loaded.subscriptions = rollover.subscriptions
                try store.save(loaded)
            }
            self.database = loaded
        } catch {
            showBanner("Could not read subscriptions.json: \(error.localizedDescription)", isError: true)
        }

        rebuildDerivedState()
        scheduleNotificationSync()
    }

    func count(for filter: SidebarFilter) -> Int {
        switch filter {
        case .account(let email):
            return accountCounts[email.lowercased(), default: 0]
        default:
            return coreCounts[filter, default: 0]
        }
    }

    var sidebarCategories: [SubscriptionCategory] {
        if case .category(let selected) = selectedFilter, !visibleCategories.contains(selected) {
            return SubscriptionCategory.allCases.filter { visibleCategories.contains($0) || $0 == selected }
        }
        return visibleCategories
    }

    // MARK: - Mutations

    func saveSubscription(_ subscription: Subscription) {
        var sanitized = subscription.sanitized()
        sanitized.updatedAt = Date()

        if let email = sanitized.accountEmail,
           !database.settings.savedEmails.contains(where: { $0.caseInsensitiveCompare(email) == .orderedSame })
        {
            database.settings.savedEmails.append(email)
        }

        if let idx = database.subscriptions.firstIndex(where: { $0.id == sanitized.id }) {
            sanitized.recordPriceChange(from: database.subscriptions[idx], on: today)
            database.subscriptions[idx] = sanitized
        } else {
            database.subscriptions.append(sanitized)
        }
        persistAndSync()
    }

    func deleteSubscription(_ subscription: Subscription) {
        database.subscriptions.removeAll { $0.id == subscription.id }
        if highlightedSubscriptionId == subscription.id {
            highlightedSubscriptionId = nil
        }
        persistAndSync()
    }

    func convertTrialToActive(_ subscription: Subscription) {
        var updated = subscription
        let start = updated.trialEndDate ?? today
        updated.status = .active
        updated.trialEndDate = nil
        updated.billingAnchorDay = start.day
        updated.nextBillingDate = start >= today
            ? start
            : start.adding(cycle: updated.billingCycle, anchorDay: start.day)
        updated.autoRenew = true
        saveSubscription(updated)
        showBanner("\(updated.name) is now active.")
    }

    func togglePause(_ subscription: Subscription) {
        var updated = subscription
        if updated.status == .paused {
            updated.status = .active
            let rolled = BillingCalculator.rollForwardOverdueActiveSubscriptions([updated], asOf: today)
            updated = rolled.subscriptions.first ?? updated
        } else {
            updated.status = .paused
        }
        saveSubscription(updated)
    }

    func markCancelled(_ subscription: Subscription) {
        var updated = subscription
        updated.status = .cancelled
        updated.autoRenew = false
        saveSubscription(updated)
        showBanner("\(updated.name) marked cancelled.")
    }

    func updateSettings(_ settings: AppSettings) {
        database.settings = settings.sanitized()
        persistAndSync()
    }

    func requestNotificationsPermission() {
        Task {
            let granted = await notificationManager.requestAuthorization()
            scheduleNotificationSync()
            if granted {
                showBanner("Notifications enabled.")
            } else {
                showBanner("Enable notifications for Risubs in System Settings.", isError: true)
            }
        }
    }

    func sendTestNotification() {
        let sample = database.subscriptions.first { $0.status == .active || $0.status == .trial }
        let settings = database.settings
        Task {
            do {
                try await notificationManager.sendTestNotification(sample: sample, settings: settings)
                scheduleNotificationSync()
                showBanner("Test notification sent.")
            } catch {
                showBanner(error.localizedDescription, isError: true)
            }
        }
    }

    func copyToClipboard(_ value: String, message: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        showBanner(message)
    }

    func notifyIconUpdated() {
        iconVersion &+= 1
    }

    // MARK: - Local JSON Backup

    func exportCalendar(_ subscriptions: [Subscription]) {
        guard subscriptions.contains(where: { $0.effectiveTargetDate != nil }) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.calendarEvent]
        panel.nameFieldStringValue = "risubs-renewals.ics"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try CalendarExport.events(for: subscriptions).write(to: url, atomically: true, encoding: .utf8)
            showBanner("Exported \(url.lastPathComponent).")
        } catch {
            showBanner("Calendar export failed: \(error.localizedDescription)", isError: true)
        }
    }

    func exportBackup() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "risubs-backup-\(today.isoString).json"
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try store.exportJSON(database)
            try data.write(to: url, options: [.atomic])
            showBanner("Exported \(url.lastPathComponent).")
        } catch {
            showBanner("Export failed: \(error.localizedDescription)", isError: true)
        }
    }

    func importBackup(mode: ImportMode) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let decoded = try store.decodeBackup(data)
            let result = try store.applyImport(decoded, into: database, mode: mode)
            database = result.database
            rebuildDerivedState()
            scheduleNotificationSync()
            if mode == .replaceAll {
                showBanner("Restored \(result.added) subscriptions.")
            } else {
                showBanner("Imported: \(result.added) added, \(result.updated) updated.")
            }
        } catch {
            showBanner("Import failed: \(error.localizedDescription)", isError: true)
        }
    }

    func revealDataFolder() {
        do {
            try store.ensureDirectoriesExist()
            NSWorkspace.shared.activateFileViewerSelecting([store.baseDirectoryURL])
        } catch {
            showBanner("Could not open folder: \(error.localizedDescription)", isError: true)
        }
    }

    func showBanner(_ message: String, isError: Bool = false) {
        bannerTask?.cancel()
        bannerMessage = message
        isErrorBanner = isError

        if !isError {
            bannerTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3.5))
                guard !Task.isCancelled else { return }
                self?.bannerMessage = nil
            }
        }
    }

    func dismissBanner() {
        bannerTask?.cancel()
        bannerMessage = nil
    }

    // MARK: - Derived State Caching

    private func rebuildDerivedState() {
        let subs = database.subscriptions
        let currentDay = today

        spendSummary = BillingCalculator.spendSummary(
            for: subs,
            displayCurrency: database.settings.displayCurrency
        )

        var activeCount = 0
        var upcomingCount = 0
        var trialCount = 0
        var inactiveCount = 0
        var catCounts: [SubscriptionCategory: Int] = [:]
        var acctCounts: [String: Int] = [:]
        var attention: [Subscription] = []
        var soonest: (Subscription, Int)?

        var seenEmails: Set<String> = []
        var emails: [String] = []
        for email in database.settings.savedEmails {
            let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seenEmails.insert(trimmed.lowercased()).inserted {
                emails.append(trimmed)
            }
        }

        var charges = UpcomingCharges()
        for sub in subs {
            charges.include(sub, starting: currentDay)
            catCounts[sub.category, default: 0] += 1

            if let email = sub.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
                let lower = email.lowercased()
                acctCounts[lower, default: 0] += 1
                if seenEmails.insert(lower).inserted {
                    emails.append(email)
                }
            }

            switch sub.status {
            case .active:
                activeCount += 1
            case .trial:
                activeCount += 1
                trialCount += 1
            case .paused, .cancelled:
                inactiveCount += 1
            }

            if let days = BillingCalculator.daysUntilDue(for: sub, asOf: currentDay) {
                if days < 30 {
                    upcomingCount += 1
                }
                if (sub.status == .trial && days <= 1) || (sub.status == .active && days <= 0) {
                    attention.append(sub)
                }
                if days >= 0 {
                    if let currentSoonest = soonest {
                        if days < currentSoonest.1 {
                            soonest = (sub, days)
                        }
                    } else {
                        soonest = (sub, days)
                    }
                }
            }
        }

        var counts: [SidebarFilter: Int] = [
            .active: activeCount,
            .upcoming30: upcomingCount,
            .trials: trialCount,
            .all: subs.count,
            .inactive: inactiveCount
        ]
        for (cat, count) in catCounts {
            counts[.category(cat)] = count
        }

        upcomingCharges = charges
        coreCounts = counts
        accountCounts = acctCounts
        knownEmails = emails.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        visibleCategories = SubscriptionCategory.allCases.filter { (catCounts[$0] ?? 0) > 0 }
        attentionSubscriptions = BillingCalculator.sortedByUrgency(attention, asOf: currentDay)
        nextDue = soonest.map { NextDueInfo(subscription: $0.0, days: $0.1) }

        rebuildFilteredSubscriptions()
    }

    private func rebuildFilteredSubscriptions() {
        let currentDay = today
        var list = database.subscriptions.filter { sub in
            switch selectedFilter {
            case .active:
                return sub.status == .active || sub.status == .trial
            case .upcoming30:
                guard let days = BillingCalculator.daysUntilDue(for: sub, asOf: currentDay) else {
                    return false
                }
                return days < 30
            case .trials:
                return sub.status == .trial
            case .all:
                return true
            case .inactive:
                return sub.status == .paused || sub.status == .cancelled
            case .category(let cat):
                return sub.category == cat
            case .account(let email):
                return sub.accountEmail?.caseInsensitiveCompare(email) == .orderedSame
            }
        }

        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            list = list.filter { sub in
                sub.name.localizedCaseInsensitiveContains(query)
                    || (sub.accountEmail?.localizedCaseInsensitiveContains(query) ?? false)
                    || sub.notes.localizedCaseInsensitiveContains(query)
                    || sub.category.displayName.localizedCaseInsensitiveContains(query)
                    || sub.currency.localizedCaseInsensitiveContains(query)
            }
        }

        switch sortOrder {
        case .soonestDue:
            filteredSubscriptions = BillingCalculator.sortedByUrgency(list, asOf: currentDay)
        case .highestCost:
            let display = database.settings.displayCurrency
            filteredSubscriptions = list
                .map { (sub: $0, cost: effectiveMonthlySortValue($0, displayCurrency: display)) }
                .sorted { lhs, rhs in
                    if lhs.cost != rhs.cost { return lhs.cost > rhs.cost }
                    return lhs.sub.name.localizedCaseInsensitiveCompare(rhs.sub.name) == .orderedAscending
                }
                .map(\.sub)
        case .name:
            filteredSubscriptions = list.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }
    }

    // MARK: - Private

    private func persistAndSync() {
        do {
            try store.save(database)
        } catch {
            showBanner("Save failed: \(error.localizedDescription)", isError: true)
        }
        rebuildDerivedState()
        scheduleNotificationSync()
    }

    func scheduleNotificationSync() {
        let previous = syncTask
        previous?.cancel()
        syncTask = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled, let self else { return }
            let result = await notificationManager.syncNotifications(database: database)
            guard !Task.isCancelled else { return }
            notificationStatus = result.status
            schedulePlan = result.plan
            failedReminderCount = result.failed
        }
    }

    private func observeDayChanges() {
        dayChangeTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) {
                guard let self else { return }
                let newDay = LocalDate.today()
                guard newDay != self.today else { continue }
                self.today = newDay
                let rollover = BillingCalculator.rollForwardOverdueActiveSubscriptions(
                    self.database.subscriptions,
                    asOf: newDay
                )
                if rollover.changed {
                    self.database.subscriptions = rollover.subscriptions
                    try? self.store.save(self.database)
                }
                self.rebuildDerivedState()
                self.scheduleNotificationSync()
            }
        }
    }

    private func effectiveMonthlySortValue(_ sub: Subscription, displayCurrency: String) -> Decimal {
        if sub.currency == displayCurrency {
            return BillingCalculator.monthlyEquivalent(price: sub.price, cycle: sub.billingCycle)
        }
        if let conv = sub.convertedPrice, sub.convertedCurrency == displayCurrency {
            return BillingCalculator.monthlyEquivalent(price: conv, cycle: sub.billingCycle)
        }
        return BillingCalculator.monthlyEquivalent(price: sub.price, cycle: sub.billingCycle)
    }
}
