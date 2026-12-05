import AppKit
import RisubsCore
import SwiftUI

struct SubscriptionFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    let state: AppState
    let existing: Subscription?

    @State private var presetQuery: String = ""
    @State private var showsPriceHistory = false
    @State private var name: String
    @State private var category: SubscriptionCategory
    @State private var status: SubscriptionStatus
    @State private var priceText: String
    @State private var currencySelection: String
    @State private var customCurrencyCode: String
    @State private var cycleKind: CycleKind
    @State private var customDays: Int
    @State private var targetDate: Date
    @State private var noticeDays: Int
    @State private var autoRenew: Bool
    @State private var remindersEnabled: Bool
    @State private var useCustomLeadDays: Bool
    @State private var customLeadDays: Set<Int>
    @State private var websiteURL: String
    @State private var accountEmail: String
    @State private var iconDomain: String?
    @State private var previewIcon: NSImage?
    @State private var isFetchingIcon: Bool = false
    @State private var iconTask: Task<Void, Never>?

    @State private var exchangeRate: Decimal?
    @State private var convertedAmountText: String
    @State private var userEditedConvertedAmount: Bool
    @State private var isFetchingRate: Bool = false
    @State private var rateErrorMessage: String?
    @State private var rateTask: Task<Void, Never>?

    @State private var notes: String
    @State private var symbolName: String
    @State private var accentHex: String

    enum CycleKind: String, CaseIterable, Identifiable {
        case weekly = "Weekly"
        case monthly = "Monthly"
        case quarterly = "Quarterly"
        case yearly = "Yearly"
        case custom = "Custom"
        var id: String { rawValue }
    }

    init(state: AppState, existing: Subscription?) {
        self.state = state
        self.existing = existing
        _noticeDays = State(initialValue: existing?.noticeDays ?? 0)

        let displayCurrency = state.database.settings.displayCurrency
        if let existing {
            _name = State(initialValue: existing.name)
            _category = State(initialValue: existing.category)
            _status = State(initialValue: existing.status)
            _priceText = State(initialValue: NSDecimalNumber(decimal: existing.price).stringValue)

            if CurrencyFormatter.commonCurrencies.contains(existing.currency) {
                _currencySelection = State(initialValue: existing.currency)
                _customCurrencyCode = State(initialValue: "")
            } else {
                _currencySelection = State(initialValue: "CUSTOM")
                _customCurrencyCode = State(initialValue: existing.currency)
            }

            switch existing.billingCycle {
            case .weekly:
                _cycleKind = State(initialValue: .weekly)
                _customDays = State(initialValue: 30)
            case .monthly:
                _cycleKind = State(initialValue: .monthly)
                _customDays = State(initialValue: 30)
            case .quarterly:
                _cycleKind = State(initialValue: .quarterly)
                _customDays = State(initialValue: 30)
            case .yearly:
                _cycleKind = State(initialValue: .yearly)
                _customDays = State(initialValue: 30)
            case .customDays(let d):
                _cycleKind = State(initialValue: .custom)
                _customDays = State(initialValue: d)
            }

            let localDate = existing.effectiveTargetDate ?? existing.nextBillingDate
            _targetDate = State(initialValue: localDate.toDate(hour: 12, minute: 0) ?? Date())
            _autoRenew = State(initialValue: existing.autoRenew)
            _remindersEnabled = State(initialValue: existing.remindersEnabled)

            if let leads = existing.customLeadDays, !leads.isEmpty {
                _useCustomLeadDays = State(initialValue: true)
                _customLeadDays = State(initialValue: Set(leads))
            } else {
                _useCustomLeadDays = State(initialValue: false)
                _customLeadDays = State(initialValue: [3, 1, 0])
            }

            _websiteURL = State(initialValue: existing.websiteURL ?? "")
            _accountEmail = State(initialValue: existing.accountEmail ?? "")
            _iconDomain = State(initialValue: existing.iconDomain)
            _previewIcon = State(initialValue: state.iconService.cachedImage(for: existing.iconDomain))
            _notes = State(initialValue: existing.notes)
            _symbolName = State(initialValue: existing.symbolName)
            _accentHex = State(initialValue: existing.accentHex)

            if existing.convertedCurrency == displayCurrency, let conv = existing.convertedPrice {
                _exchangeRate = State(initialValue: existing.exchangeRateUsed)
                _convertedAmountText = State(initialValue: CurrencyFormatter.plainInputString(conv, currency: displayCurrency))
                _userEditedConvertedAmount = State(initialValue: existing.exchangeRateUsed == nil)
            } else {
                _exchangeRate = State(initialValue: nil)
                _convertedAmountText = State(initialValue: "")
                _userEditedConvertedAmount = State(initialValue: false)
            }
        } else {
            let defaultCurrency = state.database.settings.defaultCurrency
            let nextMonth = state.today.adding(cycle: .monthly, anchorDay: state.today.day)

            _name = State(initialValue: "")
            _category = State(initialValue: .ai)
            _status = State(initialValue: .active)
            _priceText = State(initialValue: "")

            if CurrencyFormatter.commonCurrencies.contains(defaultCurrency) {
                _currencySelection = State(initialValue: defaultCurrency)
                _customCurrencyCode = State(initialValue: "")
            } else {
                _currencySelection = State(initialValue: "CUSTOM")
                _customCurrencyCode = State(initialValue: defaultCurrency)
            }

            _cycleKind = State(initialValue: .monthly)
            _customDays = State(initialValue: 30)
            _targetDate = State(initialValue: nextMonth.toDate(hour: 12, minute: 0) ?? Date())
            _autoRenew = State(initialValue: true)
            _remindersEnabled = State(initialValue: true)
            _useCustomLeadDays = State(initialValue: false)
            _customLeadDays = State(initialValue: [3, 1, 0])
            _websiteURL = State(initialValue: "")
            _accountEmail = State(initialValue: "")
            _iconDomain = State(initialValue: nil)
            _previewIcon = State(initialValue: nil)
            _exchangeRate = State(initialValue: nil)
            _convertedAmountText = State(initialValue: "")
            _userEditedConvertedAmount = State(initialValue: false)
            _notes = State(initialValue: "")
            _symbolName = State(initialValue: SubscriptionCategory.ai.defaultSymbol)
            _accentHex = State(initialValue: SubscriptionCategory.ai.defaultAccentHex)
        }
    }

    private var effectiveCurrency: String {
        if currencySelection == "CUSTOM" {
            return CurrencyFormatter.normalizeCode(customCurrencyCode, fallback: state.database.settings.defaultCurrency)
        }
        return currencySelection
    }

    private var displayCurrency: String {
        state.database.settings.displayCurrency
    }

    private var needsConversion: Bool {
        effectiveCurrency != displayCurrency
    }

    private var parsedPrice: Decimal? {
        CurrencyFormatter.parseAmount(priceText, currency: effectiveCurrency)
    }

    private var parsedConvertedPrice: Decimal? {
        CurrencyFormatter.parseAmount(convertedAmountText, currency: displayCurrency)
    }

    private var validationMessage: String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Enter a subscription name."
        }
        if parsedPrice == nil {
            return "Enter a price of zero or more."
        }
        return nil
    }

    private var isSchedulableStatus: Bool {
        status == .active || status == .trial
    }

    private var filteredPresets: [SubscriptionPreset] {
        let q = presetQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return SubscriptionPresets.all }
        return SubscriptionPresets.all.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.category.displayName.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            Form {
                if existing == nil {
                    presetsSection
                }
                detailsSection
                billingSection
                scheduleSection
                if isSchedulableStatus {
                    remindersSection
                }
                if let history = existing?.priceHistory, !history.isEmpty {
                    Section {
                        DisclosureGroup("Price history (\(history.count))", isExpanded: $showsPriceHistory) {
                            ForEach(history.indices.reversed(), id: \.self) { index in
                                let change = history[index]
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(change.date.formattedShort())
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text("\(change.previous.formatted) → \(change.updated.formatted)")
                                        .monospacedDigit()
                                    if let delta = change.annualDifference {
                                        let deltaText: String = if delta == 0 {
                                            "No annual change"
                                        } else if delta > 0 {
                                            "Annual change: +\(CurrencyFormatter.format(delta, currency: change.updated.currency))"
                                        } else {
                                            "Annual change: \(CurrencyFormatter.format(delta, currency: change.updated.currency))"
                                        }
                                        Text(deltaText)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                notesSection
            }
            .formStyle(.grouped)

            Divider()
            footerBar
        }
        .frame(width: 550, height: existing == nil ? 640 : 580)
        .onAppear {
            if existing == nil, needsConversion {
                triggerRateFetchIfNeeded(forceRefresh: false)
            }
        }
        .onDisappear {
            iconTask?.cancel()
            rateTask?.cancel()
        }
    }

    // MARK: - Header & Footer

    private var headerBar: some View {
        HStack(spacing: 12) {
            iconPreviewBadge(size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(existing == nil ? "New Subscription" : "Edit Subscription")
                    .font(.headline)
                if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if let price = parsedPrice {
                Text("\(CurrencyFormatter.format(price, currency: effectiveCurrency))\(currentBillingCycle.shortSuffix)")
                    .font(.callout.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }

    private var footerBar: some View {
        HStack {
            if let existing {
                Button("Delete", role: .destructive) {
                    state.deleteSubscription(existing)
                    dismiss()
                }
            }
            if let validationMessage {
                Text(validationMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)

            Button(existing == nil ? "Add" : "Save") {
                save()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(validationMessage != nil)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Sections

    private var presetsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    TextField("Quick fill from popular services…", text: $presetQuery)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                    if !presetQuery.isEmpty {
                        Button {
                            presetQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear preset search")
                    }
                }

                if filteredPresets.isEmpty {
                    Text("No matching services. Enter a name below to add your own.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(filteredPresets) { preset in
                                Button {
                                    applyPreset(preset)
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(ColorHex.color(from: preset.accentHex))
                                            .frame(width: 7, height: 7)
                                        Text(preset.name)
                                            .font(.caption.weight(.medium))
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private var detailsSection: some View {
        Section("Details") {
            TextField("Name", text: $name, prompt: Text("ChatGPT Plus, Spotify…"))

            Picker("Category", selection: $category) {
                ForEach(SubscriptionCategory.allCases) { cat in
                    Text(cat.displayName).tag(cat)
                }
            }
            .onChange(of: category) { _, newCat in
                if existing == nil && previewIcon == nil {
                    symbolName = newCat.defaultSymbol
                    accentHex = newCat.defaultAccentHex
                }
            }

            HStack(spacing: 8) {
                TextField("Website", text: $websiteURL, prompt: Text("chatgpt.com"))
                    .onChange(of: websiteURL) { _, newValue in
                        scheduleIconFetch(for: newValue, forceRefresh: false)
                    }

                if isFetchingIcon {
                    ProgressView()
                        .controlSize(.small)
                } else if LocalStore.normalizedPublicHost(from: websiteURL) != nil {
                    Button {
                        scheduleIconFetch(for: websiteURL, forceRefresh: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh site icon")
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                TextField("Account", text: $accountEmail, prompt: Text("you@example.com"))

                if !state.knownEmails.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(state.knownEmails, id: \.self) { email in
                                let selected = accountEmail.caseInsensitiveCompare(email) == .orderedSame
                                Button {
                                    accountEmail = email
                                } label: {
                                    Text(email)
                                        .font(.caption)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(
                                            selected ? Color.accentColor : Color.primary.opacity(0.06),
                                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        )
                                        .foregroundStyle(selected ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private var billingSection: some View {
        Section("Billing") {
            LabeledContent("Amount") {
                HStack(spacing: 8) {
                    TextField("Price", text: $priceText, prompt: Text("0"))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 110)
                        .onChange(of: priceText) { _, _ in
                            recomputeConvertedFromRate()
                        }

                    Picker("Currency", selection: $currencySelection) {
                        ForEach(CurrencyFormatter.commonCurrencies, id: \.self) { code in
                            Text(code).tag(code)
                        }
                        Divider()
                        Text("Custom…").tag("CUSTOM")
                    }
                    .labelsHidden()
                    .frame(width: 88)
                    .onChange(of: currencySelection) { _, _ in
                        userEditedConvertedAmount = false
                        triggerRateFetchIfNeeded(forceRefresh: false)
                    }

                    if currencySelection == "CUSTOM" {
                        TextField("Currency code", text: $customCurrencyCode, prompt: Text("ISO"))
                            .labelsHidden()
                            .frame(width: 58)
                            .onChange(of: customCurrencyCode) { _, _ in
                                userEditedConvertedAmount = false
                                triggerRateFetchIfNeeded(forceRefresh: false)
                            }
                    }
                }
            }

            LabeledContent("Cycle") {
                HStack(spacing: 8) {
                    Picker("Cycle", selection: $cycleKind) {
                        ForEach(CycleKind.allCases) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 120)

                    if cycleKind == .custom {
                        Stepper("\(customDays)d", value: $customDays, in: 1...365)
                            .frame(width: 90)
                    }
                }
            }

            if needsConversion {
                LabeledContent("In \(displayCurrency)") {
                    HStack(spacing: 8) {
                        TextField("Converted price in \(displayCurrency)", text: $convertedAmountText, prompt: Text("0"))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 120)
                            .onChange(of: convertedAmountText) { _, newValue in
                                if !isFetchingRate {
                                    if let p = parsedPrice, let r = exchangeRate {
                                        let autoStr = CurrencyFormatter.plainInputString(p * r, currency: displayCurrency)
                                        userEditedConvertedAmount = (newValue != autoStr)
                                    } else {
                                        userEditedConvertedAmount = !newValue.isEmpty
                                    }
                                }
                            }

                        if isFetchingRate {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Button {
                                userEditedConvertedAmount = false
                                triggerRateFetchIfNeeded(forceRefresh: true)
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .help("Refresh exchange rate")
                        }
                    }
                }

                if let rate = exchangeRate {
                    HStack {
                        Text("1 \(effectiveCurrency) = \(CurrencyFormatter.formatRate(rate)) \(displayCurrency)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let conv = parsedConvertedPrice {
                            Text("≈ \(CurrencyFormatter.format(conv, currency: displayCurrency))\(currentBillingCycle.shortSuffix)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if let err = rateErrorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var scheduleSection: some View {
        Section("Schedule") {
            Picker("Status", selection: $status) {
                ForEach(SubscriptionStatus.allCases) { st in
                    Text(st.displayName).tag(st)
                }
            }
            .pickerStyle(.segmented)

            if isSchedulableStatus {
                DatePicker(
                    status == .trial ? "Trial Ends" : "Next Billing",
                    selection: $targetDate,
                    displayedComponents: .date
                )

                Stepper(value: $noticeDays, in: 0...365) {
                    LabeledContent("Cancellation notice", value: noticeDays == 0 ? "None" : "\(noticeDays) \(noticeDays == 1 ? "day" : "days")")
                }
                if noticeDays > 0 {
                    let deadline = LocalDate(date: targetDate).addingDays(-noticeDays)
                    Label("Cancel by \(deadline.formattedShort())", systemImage: "calendar.badge.clock")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(deadline < state.today ? .orange : .secondary)
                }
                if status == .active {
                    Toggle("Auto-renew", isOn: $autoRenew)
                }
            }
        }
    }

    private var remindersSection: some View {
        Section("Reminders") {
            Toggle(status == .trial ? "Notify before trial ends" : "Notify before renewal", isOn: $remindersEnabled)

            if remindersEnabled {
                Toggle("Custom reminder days", isOn: $useCustomLeadDays)

                if useCustomLeadDays {
                    LeadDayPicker(selection: $customLeadDays)
                } else {
                    let defaults = status == .trial ? state.database.settings.trialLeadDays : state.database.settings.defaultLeadDays
                    let labels = defaults.map { $0 == 0 ? "same day" : "\($0)d before" }.joined(separator: ", ")
                    let time = String(format: "%02d:%02d", state.database.settings.reminderHour, state.database.settings.reminderMinute)
                    Text("Default: \(labels) at \(time)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var notesSection: some View {
        Section("Notes") {
            TextField("Notes", text: $notes, prompt: Text("Card ending 4242, cancel if unused…"), axis: .vertical)
                .lineLimit(1...3)
        }
    }

    @ViewBuilder
    private func iconPreviewBadge(size: CGFloat) -> some View {
        if let img = previewIcon {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .strokeBorder(.primary.opacity(0.09), lineWidth: 0.75)
                )
        } else {
            SubscriptionIconView(
                iconDomain: iconDomain,
                symbolName: symbolName,
                accentHex: accentHex,
                iconService: state.iconService,
                iconVersion: state.iconVersion,
                size: size
            )
        }
    }

    // MARK: - Logic

    private var currentBillingCycle: BillingCycle {
        switch cycleKind {
        case .weekly: .weekly
        case .monthly: .monthly
        case .quarterly: .quarterly
        case .yearly: .yearly
        case .custom: .customDays(max(1, customDays))
        }
    }

    private func applyPreset(_ preset: SubscriptionPreset) {
        name = preset.name
        category = preset.category
        priceText = NSDecimalNumber(decimal: preset.defaultPrice).stringValue
        if CurrencyFormatter.commonCurrencies.contains(preset.defaultCurrency) {
            currencySelection = preset.defaultCurrency
        } else {
            currencySelection = "CUSTOM"
            customCurrencyCode = preset.defaultCurrency
        }
        switch preset.defaultCycle {
        case .weekly: cycleKind = .weekly
        case .monthly: cycleKind = .monthly
        case .quarterly: cycleKind = .quarterly
        case .yearly: cycleKind = .yearly
        case .customDays(let d):
            cycleKind = .custom
            customDays = d
        }
        websiteURL = preset.websiteURL
        symbolName = preset.symbolName
        accentHex = preset.accentHex
        userEditedConvertedAmount = false

        scheduleIconFetch(for: preset.websiteURL, forceRefresh: false)
        triggerRateFetchIfNeeded(forceRefresh: false)
    }

    private func scheduleIconFetch(for rawURL: String, forceRefresh: Bool) {
        iconTask?.cancel()
        guard let host = LocalStore.normalizedPublicHost(from: rawURL) else {
            isFetchingIcon = false
            return
        }
        if !forceRefresh, let cached = state.iconService.cachedImage(for: host) {
            iconDomain = host
            previewIcon = cached
            isFetchingIcon = false
            return
        }

        iconTask = Task {
            if !forceRefresh {
                try? await Task.sleep(for: .milliseconds(450))
            }
            guard !Task.isCancelled else { return }
            isFetchingIcon = true
            let result = await state.iconService.fetchAndCacheIcon(for: rawURL, forceRefresh: forceRefresh)
            guard !Task.isCancelled else { return }
            isFetchingIcon = false
            if let result {
                iconDomain = result.domain
                previewIcon = result.image
                state.notifyIconUpdated()
            }
        }
    }

    private func triggerRateFetchIfNeeded(forceRefresh: Bool) {
        rateTask?.cancel()
        rateErrorMessage = nil
        guard needsConversion else {
            exchangeRate = nil
            convertedAmountText = ""
            isFetchingRate = false
            return
        }

        let from = effectiveCurrency
        let to = displayCurrency
        rateTask = Task {
            isFetchingRate = true
            do {
                let rate = try await state.rateFetcher.fetchRate(from: from, to: to, forceRefresh: forceRefresh)
                guard !Task.isCancelled else { return }
                exchangeRate = rate
                isFetchingRate = false
                recomputeConvertedFromRate()
            } catch {
                guard !Task.isCancelled else { return }
                isFetchingRate = false
                rateErrorMessage = error.localizedDescription
            }
        }
    }

    private func recomputeConvertedFromRate() {
        guard needsConversion, !userEditedConvertedAmount, let price = parsedPrice, let rate = exchangeRate else {
            return
        }
        convertedAmountText = CurrencyFormatter.plainInputString(price * rate, currency: displayCurrency)
    }

    private func save() {
        guard let price = parsedPrice else { return }
        let chosenDate = LocalDate(date: targetDate)
        let resolvedHost = iconDomain ?? LocalStore.normalizedPublicHost(from: websiteURL)

        let savedConvertedPrice: Decimal? = needsConversion ? parsedConvertedPrice : nil
        let savedConvertedCurrency: String? = (needsConversion && savedConvertedPrice != nil) ? displayCurrency : nil
        let savedRate: Decimal? = (needsConversion && savedConvertedPrice != nil) ? exchangeRate : nil

        let sub = Subscription(
            id: existing?.id ?? UUID(),
            name: name,
            category: category,
            price: price,
            currency: effectiveCurrency,
            convertedPrice: savedConvertedPrice,
            convertedCurrency: savedConvertedCurrency,
            exchangeRateUsed: savedRate,
            billingCycle: currentBillingCycle,
            nextBillingDate: chosenDate,
            billingAnchorDay: chosenDate == existing?.nextBillingDate ? existing?.billingAnchorDay : chosenDate.day,
            status: status,
            noticeDays: noticeDays == 0 ? nil : noticeDays,
            priceHistory: existing?.priceHistory,
            trialEndDate: status == .trial ? chosenDate : nil,
            autoRenew: status == .active ? autoRenew : false,
            remindersEnabled: remindersEnabled,
            customLeadDays: useCustomLeadDays ? Array(customLeadDays).sorted(by: >) : nil,
            websiteURL: websiteURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : websiteURL,
            iconDomain: resolvedHost,
            accountEmail: accountEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : accountEmail,
            notes: notes,
            symbolName: symbolName,
            accentHex: accentHex,
            createdAt: existing?.createdAt ?? Date(),
            updatedAt: Date()
        )

        state.saveSubscription(sub)
        dismiss()
    }
}
