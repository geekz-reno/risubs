import AppKit
import RisubsCore
import SwiftUI
import UserNotifications

struct DashboardWindowView: View {
    @Bindable var state: AppState

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                if let message = state.bannerMessage {
                    toastBanner(message: message, isError: state.isErrorBanner)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !isSearching && !state.database.subscriptions.isEmpty {
                            if state.selectedFilter == .upcoming30 {
                                forecastCard
                            } else if state.selectedFilter == .active || state.selectedFilter == .all {
                                metricsOverview
                            }
                            if (state.selectedFilter == .active || state.selectedFilter == .all || state.selectedFilter == .upcoming30)
                                && !state.attentionSubscriptions.isEmpty {
                                attentionCard
                            }
                        }
                        subscriptionListSection
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 18)
                }

                Divider()
                footerBar
            }
            .animation(.easeInOut(duration: 0.2), value: state.bannerMessage)
            .frame(minWidth: 580)
            .navigationTitle(state.selectedFilter.title)
            .navigationSubtitle(detailSubtitle)
            .searchable(text: $state.searchQuery, placement: .toolbar, prompt: "Search subscriptions")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Picker("Sort By", selection: $state.sortOrder) {
                            ForEach(SortOrder.allCases) { order in
                                Text(order.rawValue).tag(order)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label("Sort", systemImage: "arrow.up.arrow.down")
                    }
                    .help("Sort subscriptions")

                    Button {
                        state.showingAddSheet = true
                    } label: {
                        Label("New Subscription", systemImage: "plus")
                    }
                    .keyboardShortcut("n", modifiers: .command)
                    .help("New Subscription (⌘N)")

                    Menu {
                        Button("Settings…") {
                            state.showingSettingsSheet = true
                        }
                        Divider()
                        Button("Export Visible Dates to Calendar…") {
                            state.exportCalendar(state.filteredSubscriptions)
                        }
                        .disabled(!state.filteredSubscriptions.contains { $0.effectiveTargetDate != nil })
                        Button("Export Backup…") {
                            state.exportBackup()
                        }
                        Button("Import Backup (Merge)…") {
                            state.importBackup(mode: .merge)
                        }
                        Button("Restore Backup (Replace)…") {
                            state.importBackup(mode: .replaceAll)
                        }
                        Divider()
                        Button("Reveal Data Folder") {
                            state.revealDataFolder()
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                    .help("Backup & Settings")
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $state.showingAddSheet) {
            SubscriptionFormSheet(state: state, existing: nil)
        }
        .sheet(item: $state.editingSubscription) { sub in
            SubscriptionFormSheet(state: state, existing: sub)
        }
        .sheet(isPresented: $state.showingSettingsSheet) {
            SettingsSheet(state: state)
        }
    }

    private var detailSubtitle: String {
        let count = state.filteredSubscriptions.count
        let noun = count == 1 ? "subscription" : "subscriptions"
        return "\(count) \(noun)"
    }

    private var isSearching: Bool {
        !state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: Binding<SidebarFilter?>(
            get: { state.selectedFilter },
            set: { if let v = $0 { state.selectedFilter = v } }
        )) {
            Section {
                sidebarRow(.active)
                sidebarRow(.upcoming30)
                sidebarRow(.trials)
                sidebarRow(.all)
                sidebarRow(.inactive)
            }

            if !state.sidebarCategories.isEmpty {
                Section("Categories") {
                    ForEach(state.sidebarCategories) { cat in
                        sidebarRow(.category(cat))
                    }
                }
            }

            if !state.knownEmails.isEmpty {
                Section("Accounts") {
                    ForEach(state.knownEmails, id: \.self) { email in
                        sidebarRow(.account(email))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 185, ideal: 205, max: 250)
    }

    private func sidebarRow(_ filter: SidebarFilter) -> some View {
        Label {
            Text(filter.title)
                .lineLimit(1)
                .truncationMode(.middle)
        } icon: {
            Image(systemName: filter.symbol)
        }
        .badge(state.count(for: filter))
        .tag(filter)
    }

    // MARK: - Unified Metrics Strip

    private var metricsOverview: some View {
        let summary = state.spendSummary
        let combined = summary.combined
        let showCurrencyBreakdown = summary.byCurrency.count > 1
            || (summary.byCurrency.first?.currency != combined.currency && !summary.byCurrency.isEmpty)

        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                metricColumn(
                    label: "MONTHLY",
                    value: CurrencyFormatter.format(combined.monthlyTotal, currency: combined.currency),
                    footnote: monthlyFootnote(combined),
                    footnoteWarning: combined.unconvertedCount > 0
                )

                Divider()
                    .frame(height: 44)
                    .padding(.vertical, 6)

                metricColumn(
                    label: "YEARLY",
                    value: CurrencyFormatter.format(combined.yearlyTotal, currency: combined.currency),
                    footnote: yearlyFootnote(combined),
                    footnoteWarning: false
                )

                Divider()
                    .frame(height: 44)
                    .padding(.vertical, 6)

                nextRenewalColumn
            }
            .padding(.vertical, 14)

            if showCurrencyBreakdown {
                Divider()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(summary.byCurrency) { item in
                            HStack(spacing: 5) {
                                Text(item.currency)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text("\(CurrencyFormatter.format(item.monthlyTotal, currency: item.currency))/mo")
                                    .font(.caption.monospacedDigit())
                                Text("(\(CurrencyFormatter.format(item.yearlyTotal, currency: item.currency))/yr)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }

    private func metricColumn(
        label: String,
        value: String,
        footnote: String,
        footnoteWarning: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.numericText())
            Text(footnote)
                .font(.caption)
                .foregroundStyle(footnoteWarning ? Color.orange : Color.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
    }

    private var nextRenewalColumn: some View {
        Group {
            if let next = state.nextDue {
                let sub = next.subscription
                let dueLabel = shortDuePhrase(days: next.days)
                Button {
                    state.editingSubscription = sub
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sub.status == .trial ? "NEXT TRIAL END" : "NEXT DUE")
                            .font(.caption2.weight(.semibold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)

                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(sub.name)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(dueLabel)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(next.days <= 3 ? .orange : .secondary)
                        }

                        let targetText = sub.effectiveTargetDate?.formattedCompact(referenceYear: state.today.year) ?? ""
                        Text("\(CurrencyFormatter.format(sub.price, currency: sub.currency)) · \(targetText)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NEXT DUE")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    Text("None")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                    Text("No upcoming renewals")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
            }
        }
    }

    private func monthlyFootnote(_ combined: CombinedSpend) -> String {
        if combined.unconvertedCount > 0 {
            let list = combined.unconvertedCurrencies.joined(separator: ", ")
            return "\(combined.unconvertedCount) unconverted (\(list))"
        }
        let n = combined.includedCount
        return n == 0 ? "No active plans" : "\(n) active \(n == 1 ? "plan" : "plans")"
    }

    private func yearlyFootnote(_ combined: CombinedSpend) -> String {
        if combined.trialMonthlyExposure > 0 {
            return "+\(CurrencyFormatter.format(combined.trialMonthlyExposure, currency: combined.currency))/mo in trials"
        }
        if combined.yearlyTotal > 0 {
            let daily = combined.yearlyTotal / Decimal(365)
            return "\(CurrencyFormatter.format(daily, currency: combined.currency))/day average"
        }
        return "Annual projection"
    }

    private func shortDuePhrase(days: Int) -> String {
        switch days {
        case 0: "today"
        case 1: "tomorrow"
        default: "in \(days)d"
        }
    }

    // MARK: - Action Needed

    private var attentionCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle()
                    .fill(.orange)
                    .frame(width: 7, height: 7)
                Text("Action Needed")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(state.attentionSubscriptions.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            Divider()

            let items = state.attentionSubscriptions
            ForEach(items) { sub in
                let days = BillingCalculator.daysUntilDue(for: sub, asOf: state.today) ?? 0
                HStack(spacing: 11) {
                    SubscriptionIconView(
                        iconDomain: sub.iconDomain,
                        symbolName: sub.symbolName,
                        accentHex: sub.accentHex,
                        iconService: state.iconService,
                        iconVersion: state.iconVersion,
                        size: 28
                    )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(sub.name)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Text(attentionLabel(for: sub, days: days))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 10)

                    if sub.status == .trial {
                        Button("Mark Cancelled") {
                            state.markCancelled(sub)
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)

                        Button("Convert to Active") {
                            state.convertTrialToActive(sub)
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("Review") {
                            state.editingSubscription = sub
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)

                if sub.id != items.last?.id {
                    Divider()
                        .padding(.leading, 53)
                }
            }
        }
        .background(Color.orange.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.22), lineWidth: 0.75)
        )
    }

    private var forecastCard: some View {
        let end = state.today.addingDays(29)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Next 30 days", systemImage: "calendar")
                    .font(.headline)
                Spacer()
                Text("\(state.today.formattedCompact(referenceYear: state.today.year)) – \(end.formattedCompact(referenceYear: state.today.year))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            forecastLine("Renewals", amounts: state.upcomingCharges.renewals)
            forecastLine("Potential trial charges", amounts: state.upcomingCharges.trialConversions)
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }

    private func forecastLine(_ label: String, amounts: [String: Decimal]) -> some View {
        let display = state.database.settings.displayCurrency
        let codes = amounts.keys.sorted { lhs, rhs in
            if lhs == display { return true }
            if rhs == display { return false }
            return lhs < rhs
        }
        return HStack(alignment: .firstTextBaseline) {
            Text(label)
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 3) {
                if codes.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                }
                ForEach(codes, id: \.self) { code in
                    Text(CurrencyFormatter.format(amounts[code, default: 0], currency: code))
                        .font(.body.weight(.medium).monospacedDigit())
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func attentionLabel(for sub: Subscription, days: Int) -> String {
        if sub.status == .trial {
            if days < 0 { return "Trial ended \(-days)d ago" }
            if days == 0 { return "Trial ends today" }
            return "Trial ends tomorrow"
        }
        if days < 0 { return "Overdue by \(-days)d" }
        return "Renews today · \(CurrencyFormatter.format(sub.price, currency: sub.currency))"
    }

    // MARK: - Subscription List

    @ViewBuilder
    private var subscriptionListSection: some View {
        let items = state.filteredSubscriptions
        if items.isEmpty {
            emptyStateView
        } else {
            LazyVStack(spacing: 0) {
                ForEach(items) { sub in
                    SubscriptionRowView(
                        subscription: sub,
                        today: state.today,
                        isHighlighted: state.highlightedSubscriptionId == sub.id,
                        iconService: state.iconService,
                        iconVersion: state.iconVersion,
                        onEdit: {
                            state.highlightedSubscriptionId = nil
                            state.editingSubscription = sub
                        },
                        onOpenWebsite: { url in
                            NSWorkspace.shared.open(url)
                        },
                        onCopyEmail: { email in
                            state.copyToClipboard(email, message: "Copied \(email).")
                        },
                        onExport: { state.exportCalendar([sub]) },
                        onConvertTrial: {
                            state.convertTrialToActive(sub)
                        },
                        onTogglePause: {
                            state.togglePause(sub)
                        },
                        onMarkCancelled: {
                            state.markCancelled(sub)
                        },
                        onDelete: {
                            state.deleteSubscription(sub)
                        }
                    )

                    if sub.id != items.last?.id {
                        Divider()
                            .padding(.leading, 62)
                    }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if isSearching {
            ContentUnavailableView {
                Label("No matches", systemImage: "magnifyingglass")
            } description: {
                Text("No subscriptions match “\(state.searchQuery)” in \(state.selectedFilter.title).")
            } actions: {
                Button("Clear Search") { state.searchQuery = "" }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 56)
        } else if state.database.subscriptions.isEmpty {
            ContentUnavailableView {
                Label("No Subscriptions", systemImage: "calendar.badge.plus")
            } description: {
                Text("Add recurring plans and free trials to track spend and upcoming renewals.")
            } actions: {
                Button("Add Subscription") {
                    state.showingAddSheet = true
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 56)
        } else {
            ContentUnavailableView {
                Label("Nothing Here", systemImage: state.selectedFilter.symbol)
            } description: {
                Text("No subscriptions in \(state.selectedFilter.title).")
            } actions: {
                if state.selectedFilter != .all {
                    Button("View All") {
                        state.selectedFilter = .all
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 56)
        }
    }

    // MARK: - Toast & Footer

    private func toastBanner(message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .red : .green)
                .font(.callout)
            Text(message)
                .font(.caption)
                .lineLimit(2)
            Spacer()
            Button {
                state.dismissBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss message")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background((isError ? Color.red : Color.green).opacity(0.09))
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            if !state.notificationManager.hasValidBundle {
                Circle()
                    .fill(.orange)
                    .frame(width: 7, height: 7)
                Text("Run Risubs.app to enable notifications.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if state.notificationStatus == .authorized || state.notificationStatus == .provisional {
                Circle()
                    .fill(state.failedReminderCount > 0 ? Color.orange : Color.green)
                    .frame(width: 7, height: 7)
                let count = state.schedulePlan.notifications.count
                if state.failedReminderCount > 0 {
                    Text("\(count) scheduled · \(state.failedReminderCount) failed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Retry", action: state.scheduleNotificationSync)
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                } else if count == 0 {
                    Text("Reminders ready")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let until = state.schedulePlan.coveredUntil {
                    Text("\(count) reminders scheduled through \(until.formattedCompact(referenceYear: state.today.year))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(count) reminders scheduled")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Circle()
                    .fill(.orange)
                    .frame(width: 7, height: 7)
                Text("Notifications off")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(state.notificationStatus == .denied ? "Open Settings" : "Enable") {
                    if state.notificationStatus == .denied {
                        state.notificationManager.openSystemNotificationSettings()
                    } else {
                        state.requestNotificationsPermission()
                    }
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
            }

            Spacer()

            Text(state.database.settings.displayCurrency)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(.bar)
    }
}

// MARK: - Subscription Row (isolated hover state)

private struct SubscriptionRowView: View {
    let subscription: Subscription
    let today: LocalDate
    let isHighlighted: Bool
    let iconService: SiteIconService
    let iconVersion: Int

    let onEdit: () -> Void
    let onOpenWebsite: (URL) -> Void
    let onCopyEmail: (String) -> Void
    let onExport: () -> Void
    let onConvertTrial: () -> Void
    let onTogglePause: () -> Void
    let onMarkCancelled: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var webURL: URL? {
        subscription.websiteURL.flatMap { LocalStore.normalizedWebURL(from: $0) }
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onEdit) {
                rowDetails.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Edit subscription")

            Menu {
                rowActions
            } label: {
                Label("Actions for \(subscription.name)", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Actions for \(subscription.name)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(rowBackground)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu { rowActions }
    }

    private var rowDetails: some View {
        let days = BillingCalculator.daysUntilDue(for: subscription, asOf: today)
        let isMuted = subscription.status == .paused || subscription.status == .cancelled

        return HStack(spacing: 12) {
            SubscriptionIconView(
                iconDomain: subscription.iconDomain,
                symbolName: subscription.symbolName,
                accentHex: subscription.accentHex,
                iconService: iconService,
                iconVersion: iconVersion,
                size: 36
            )
            .opacity(isMuted ? 0.55 : 1)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(subscription.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(isMuted ? .secondary : .primary)
                        .lineLimit(1)

                    statusTag(subscription.status)

                    if !subscription.remindersEnabled && !isMuted {
                        Image(systemName: "bell.slash")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .help("Reminders muted")
                    }
                }

                HStack(spacing: 5) {
                    if let target = subscription.effectiveTargetDate {
                        let prefix = subscription.status == .trial ? "Ends" : "Renews"
                        Text("\(prefix) \(target.formattedCompact(referenceYear: today.year))")
                            .layoutPriority(1)
                    } else {
                        Text(subscription.category.displayName)
                            .layoutPriority(1)
                    }

                    if let email = subscription.accountEmail, !email.isEmpty {
                        Text("·")
                        Text(email).truncationMode(.middle)
                    }
                }
                .lineLimit(1)
                .font(.caption)
                .foregroundStyle(.secondary)

                if let deadline = subscription.cancellationDeadline {
                    cancellationDeadlineLabel(deadline)
                } else if !subscription.notes.isEmpty {
                    Text(subscription.notes)
                        .lineLimit(1)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 10)

            if let days {
                dueIndicator(days: days, isTrial: subscription.status == .trial)
            }

            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 1) {
                    Text(CurrencyFormatter.format(subscription.price, currency: subscription.currency))
                        .font(.body.weight(.medium).monospacedDigit())
                        .foregroundStyle(isMuted ? .secondary : .primary)
                    Text(subscription.billingCycle.shortSuffix)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if
                    let convPrice = subscription.convertedPrice,
                    let convCurr = subscription.convertedCurrency,
                    convCurr != subscription.currency
                {
                    Text("≈ \(CurrencyFormatter.format(convPrice, currency: convCurr))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 112, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var rowActions: some View {
        Button("Edit…", action: onEdit)
        if let url = webURL {
            Button("Open Website") {
                onOpenWebsite(url)
            }
        }
        if let email = subscription.accountEmail, !email.isEmpty {
            Button("Copy Account") {
                onCopyEmail(email)
            }
        }
        if subscription.effectiveTargetDate != nil {
            Button("Export Date to Calendar…", action: onExport)
        }
        if subscription.status != .cancelled {
            Divider()
            if subscription.status == .trial {
                Button("Convert to Active") {
                    onConvertTrial()
                }
            }
            if subscription.status == .active || subscription.status == .paused {
                Button(subscription.status == .paused ? "Resume" : "Pause") {
                    onTogglePause()
                }
            }
            Button("Mark Cancelled") {
                onMarkCancelled()
            }
        }
        Divider()
        Button("Delete", role: .destructive) {
            onDelete()
        }
    }

    private func cancellationDeadlineLabel(_ deadline: LocalDate) -> some View {
        let daysLeft = today.daysUntil(deadline)
        let dateText = deadline.formattedCompact(referenceYear: today.year)
        let title: String
        let color: Color
        if daysLeft < 0 {
            title = "Cancel deadline passed (\(dateText))"
            color = .red
        } else if daysLeft == 0 {
            title = "Cancel today"
            color = .red
        } else {
            title = "Cancel by \(dateText)"
            color = daysLeft <= 3 ? .orange : .secondary
        }
        return Label(title, systemImage: "calendar.badge.clock")
            .lineLimit(1)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
    }

    private var rowBackground: Color {
        if isHighlighted {
            return Color.accentColor.opacity(0.11)
        }
        return isHovered ? Color.primary.opacity(0.035) : .clear
    }

    @ViewBuilder
    private func statusTag(_ status: SubscriptionStatus) -> some View {
        switch status {
        case .active:
            EmptyView()
        case .trial:
            Text("Trial")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.purple)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(Color.purple.opacity(0.12), in: Capsule())
        case .paused:
            Text("Paused")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(Color.orange.opacity(0.12), in: Capsule())
        case .cancelled:
            Text("Cancelled")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    @ViewBuilder
    private func dueIndicator(days: Int, isTrial: Bool) -> some View {
        if days < 0 {
            Text(isTrial ? "Ended \(-days)d ago" : "Overdue \(-days)d")
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.red)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.red.opacity(0.1), in: Capsule())
        } else if days == 0 {
            Text("Today")
                .font(.caption.weight(.medium))
                .foregroundStyle(.red)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.red.opacity(0.1), in: Capsule())
        } else if days == 1 {
            Text("Tomorrow")
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.orange.opacity(0.1), in: Capsule())
        } else if days <= 3 {
            Text("In \(days)d")
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.orange)
                .frame(minWidth: 46, alignment: .trailing)
        } else {
            Text("In \(days)d")
                .font(.caption.monospacedDigit())
                .foregroundStyle(days <= 7 ? .secondary : .tertiary)
                .frame(minWidth: 46, alignment: .trailing)
        }
    }
}
