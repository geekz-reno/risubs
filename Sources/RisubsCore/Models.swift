import Foundation
import os

public enum SubscriptionCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case ai
    case dev
    case cloud
    case media
    case productivity
    case utilities
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ai: "AI"
        case .dev: "Dev Tools"
        case .cloud: "Cloud"
        case .media: "Media"
        case .productivity: "Productivity"
        case .utilities: "Utilities"
        case .other: "Other"
        }
    }

    public var defaultSymbol: String {
        switch self {
        case .ai: "sparkles"
        case .dev: "chevron.left.forwardslash.chevron.right"
        case .cloud: "icloud.fill"
        case .media: "play.rectangle.fill"
        case .productivity: "checkmark.circle.fill"
        case .utilities: "wrench.and.screwdriver.fill"
        case .other: "creditcard.fill"
        }
    }

    public var defaultAccentHex: String {
        switch self {
        case .ai: "#10A37F"
        case .dev: "#6366F1"
        case .cloud: "#0EA5E9"
        case .media: "#EC4899"
        case .productivity: "#F59E0B"
        case .utilities: "#64748B"
        case .other: "#8B5CF6"
        }
    }
}

public enum BillingCycle: Hashable, Sendable {
    case weekly
    case monthly
    case quarterly
    case yearly
    case customDays(Int)

    public var displayName: String {
        switch self {
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        case .quarterly: "Quarterly"
        case .yearly: "Yearly"
        case .customDays(let days): "Every \(max(1, days)) days"
        }
    }

    public var shortSuffix: String {
        switch self {
        case .weekly: "/wk"
        case .monthly: "/mo"
        case .quarterly: "/qtr"
        case .yearly: "/yr"
        case .customDays(let days): "/\(max(1, days))d"
        }
    }
}

extension BillingCycle: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case days
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "weekly": self = .weekly
        case "monthly": self = .monthly
        case "quarterly": self = .quarterly
        case "yearly": self = .yearly
        case "customDays":
            let days = try container.decode(Int.self, forKey: .days)
            self = .customDays(max(1, days))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown BillingCycle type: \(type)"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .weekly:
            try container.encode("weekly", forKey: .type)
        case .monthly:
            try container.encode("monthly", forKey: .type)
        case .quarterly:
            try container.encode("quarterly", forKey: .type)
        case .yearly:
            try container.encode("yearly", forKey: .type)
        case .customDays(let days):
            try container.encode("customDays", forKey: .type)
            try container.encode(max(1, days), forKey: .days)
        }
    }
}

public enum SubscriptionStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case active
    case trial
    case paused
    case cancelled

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .active: "Active"
        case .trial: "Free Trial"
        case .paused: "Paused"
        case .cancelled: "Cancelled"
        }
    }
}

public struct PlanPrice: Codable, Hashable, Sendable {
    public let amount: Decimal
    public let currency: String
    public let cycle: BillingCycle

    init(_ subscription: Subscription) {
        self.init(amount: subscription.price, currency: subscription.currency, cycle: subscription.billingCycle)
    }

    init(amount: Decimal, currency: String, cycle: BillingCycle) {
        self.amount = max(Decimal.zero, amount)
        self.currency = CurrencyFormatter.normalizeCode(currency, fallback: "USD")
        if case .customDays(let days) = cycle {
            self.cycle = .customDays(max(1, days))
        } else {
            self.cycle = cycle
        }
    }

    func sanitized() -> PlanPrice {
        PlanPrice(amount: amount, currency: currency, cycle: cycle)
    }

    public var formatted: String { CurrencyFormatter.format(amount, currency: currency) + cycle.shortSuffix }
}

public struct PriceChange: Codable, Hashable, Sendable {
    public let date: LocalDate
    public let previous: PlanPrice
    public let updated: PlanPrice

    public var annualDifference: Decimal? {
        guard previous.currency == updated.currency else { return nil }
        return BillingCalculator.yearlyEquivalent(price: updated.amount, cycle: updated.cycle)
            - BillingCalculator.yearlyEquivalent(price: previous.amount, cycle: previous.cycle)
    }
}

public struct Subscription: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var category: SubscriptionCategory
    public var price: Decimal
    public var currency: String
    public var convertedPrice: Decimal?
    public var convertedCurrency: String?
    public var exchangeRateUsed: Decimal?
    public var billingCycle: BillingCycle
    public var nextBillingDate: LocalDate
    public var billingAnchorDay: Int
    public var status: SubscriptionStatus
    public var noticeDays: Int?
    public var priceHistory: [PriceChange]?

    public var cancellationDeadline: LocalDate? {
        guard let noticeDays, noticeDays > 0 else { return nil }
        return effectiveTargetDate?.addingDays(-noticeDays)
    }

    public mutating func recordPriceChange(from old: Subscription, on date: LocalDate) {
        priceHistory = old.priceHistory
        let previous = PlanPrice(old)
        let updated = PlanPrice(self)
        if previous != updated {
            if priceHistory == nil { priceHistory = [] }
            priceHistory?.append(PriceChange(date: date, previous: previous, updated: updated))
        }
    }

    public var trialEndDate: LocalDate?
    public var autoRenew: Bool
    public var remindersEnabled: Bool
    public var customLeadDays: [Int]?
    public var websiteURL: String?
    public var iconDomain: String?
    public var accountEmail: String?
    public var notes: String
    public var symbolName: String
    public var accentHex: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        category: SubscriptionCategory = .other,
        price: Decimal,
        currency: String = "USD",
        convertedPrice: Decimal? = nil,
        convertedCurrency: String? = nil,
        exchangeRateUsed: Decimal? = nil,
        billingCycle: BillingCycle = .monthly,
        nextBillingDate: LocalDate,
        billingAnchorDay: Int? = nil,
        status: SubscriptionStatus = .active,
        noticeDays: Int? = nil,
        priceHistory: [PriceChange]? = nil,
        trialEndDate: LocalDate? = nil,
        autoRenew: Bool = true,
        remindersEnabled: Bool = true,
        customLeadDays: [Int]? = nil,
        websiteURL: String? = nil,
        iconDomain: String? = nil,
        accountEmail: String? = nil,
        notes: String = "",
        symbolName: String? = nil,
        accentHex: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.price = price
        self.currency = currency
        self.convertedPrice = convertedPrice
        self.convertedCurrency = convertedCurrency
        self.exchangeRateUsed = exchangeRateUsed
        self.billingCycle = billingCycle
        self.nextBillingDate = nextBillingDate
        self.billingAnchorDay = billingAnchorDay ?? nextBillingDate.day
        self.status = status
        self.noticeDays = noticeDays
        self.priceHistory = priceHistory
        self.trialEndDate = trialEndDate
        self.autoRenew = autoRenew
        self.remindersEnabled = remindersEnabled
        self.customLeadDays = customLeadDays
        self.websiteURL = websiteURL
        self.iconDomain = iconDomain
        self.accountEmail = accountEmail
        self.notes = notes
        self.symbolName = symbolName ?? category.defaultSymbol
        self.accentHex = accentHex ?? category.defaultAccentHex
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var effectiveTargetDate: LocalDate? {
        switch status {
        case .active:
            return nextBillingDate
        case .trial:
            return trialEndDate ?? nextBillingDate
        case .paused, .cancelled:
            return nil
        }
    }

    public func sanitized() -> Subscription {
        var copy = self
        copy.name = copy.name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.currency = CurrencyFormatter.normalizeCode(copy.currency, fallback: "USD")
        copy.price = max(Decimal.zero, copy.price)
        if let convCurr = copy.convertedCurrency {
            let normalized = CurrencyFormatter.normalizeCode(convCurr, fallback: "")
            if normalized.isEmpty || normalized == copy.currency {
                copy.convertedCurrency = nil
                copy.convertedPrice = nil
                copy.exchangeRateUsed = nil
            } else {
                copy.convertedCurrency = normalized
                if let convPrice = copy.convertedPrice {
                    copy.convertedPrice = max(Decimal.zero, convPrice)
                }
                if let rate = copy.exchangeRateUsed, rate <= 0 {
                    copy.exchangeRateUsed = nil
                }
            }
        } else {
            copy.convertedPrice = nil
            copy.exchangeRateUsed = nil
        }
        copy.noticeDays = copy.noticeDays.flatMap { (1...365).contains($0) ? $0 : nil }
        if let history = copy.priceHistory {
            copy.priceHistory = history.isEmpty
                ? nil
                : history.map { PriceChange(date: $0.date, previous: $0.previous.sanitized(), updated: $0.updated.sanitized()) }
        }
        copy.billingAnchorDay = min(max(copy.billingAnchorDay, 1), 31)
        if case .customDays(let d) = copy.billingCycle {
            copy.billingCycle = .customDays(max(1, d))
        }
        if let leads = copy.customLeadDays {
            let cleaned = Array(Set(leads.filter { $0 >= 0 })).sorted(by: >)
            copy.customLeadDays = cleaned.isEmpty ? nil : cleaned
        }
        if let url = copy.websiteURL?.trimmingCharacters(in: .whitespacesAndNewlines) {
            copy.websiteURL = url.isEmpty ? nil : url
        }
        if let domain = copy.iconDomain?.trimmingCharacters(in: .whitespacesAndNewlines) {
            copy.iconDomain = domain.isEmpty ? nil : domain.lowercased()
        }
        if let email = copy.accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines) {
            copy.accountEmail = email.isEmpty ? nil : email
        }
        copy.notes = copy.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if copy.symbolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copy.symbolName = copy.category.defaultSymbol
        }
        if copy.accentHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copy.accentHex = copy.category.defaultAccentHex
        }
        return copy
    }
}

public struct AppSettings: Codable, Hashable, Sendable {
    public var defaultCurrency: String
    public var displayCurrency: String
    public var reminderHour: Int
    public var reminderMinute: Int
    public var defaultLeadDays: [Int]
    public var trialLeadDays: [Int]
    public var savedEmails: [String]

    public init(
        defaultCurrency: String = "USD",
        displayCurrency: String = "IDR",
        reminderHour: Int = 9,
        reminderMinute: Int = 0,
        defaultLeadDays: [Int] = [3, 1, 0],
        trialLeadDays: [Int] = [3, 1, 0],
        savedEmails: [String] = []
    ) {
        self.defaultCurrency = defaultCurrency
        self.displayCurrency = displayCurrency
        self.reminderHour = reminderHour
        self.reminderMinute = reminderMinute
        self.defaultLeadDays = defaultLeadDays
        self.trialLeadDays = trialLeadDays
        self.savedEmails = savedEmails
    }

    private enum CodingKeys: String, CodingKey {
        case defaultCurrency, displayCurrency, reminderHour, reminderMinute, defaultLeadDays, trialLeadDays, savedEmails
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultCurrency = try container.decodeIfPresent(String.self, forKey: .defaultCurrency) ?? "USD"
        self.displayCurrency = try container.decodeIfPresent(String.self, forKey: .displayCurrency) ?? "IDR"
        self.reminderHour = try container.decodeIfPresent(Int.self, forKey: .reminderHour) ?? 9
        self.reminderMinute = try container.decodeIfPresent(Int.self, forKey: .reminderMinute) ?? 0
        self.defaultLeadDays = try container.decodeIfPresent([Int].self, forKey: .defaultLeadDays) ?? [3, 1, 0]
        self.trialLeadDays = try container.decodeIfPresent([Int].self, forKey: .trialLeadDays) ?? [3, 1, 0]
        self.savedEmails = try container.decodeIfPresent([String].self, forKey: .savedEmails) ?? []
    }

    public func sanitized() -> AppSettings {
        var copy = self
        copy.defaultCurrency = CurrencyFormatter.normalizeCode(copy.defaultCurrency, fallback: "USD")
        copy.displayCurrency = CurrencyFormatter.normalizeCode(copy.displayCurrency, fallback: "IDR")
        copy.reminderHour = min(max(copy.reminderHour, 0), 23)
        copy.reminderMinute = min(max(copy.reminderMinute, 0), 59)
        let cleanedDefault = Array(Set(copy.defaultLeadDays.filter { $0 >= 0 })).sorted(by: >)
        copy.defaultLeadDays = cleanedDefault.isEmpty ? [3, 1, 0] : cleanedDefault
        let cleanedTrial = Array(Set(copy.trialLeadDays.filter { $0 >= 0 })).sorted(by: >)
        copy.trialLeadDays = cleanedTrial.isEmpty ? [3, 1, 0] : cleanedTrial
        var seen: Set<String> = []
        copy.savedEmails = copy.savedEmails
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return copy
    }
}

public struct RisubsDatabase: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var settings: AppSettings
    public var subscriptions: [Subscription]

    public init(
        schemaVersion: Int = RisubsDatabase.currentSchemaVersion,
        settings: AppSettings = AppSettings(),
        subscriptions: [Subscription] = []
    ) {
        self.schemaVersion = schemaVersion
        self.settings = settings
        self.subscriptions = subscriptions
    }

    public func sanitized() -> RisubsDatabase {
        RisubsDatabase(
            schemaVersion: schemaVersion,
            settings: settings.sanitized(),
            subscriptions: subscriptions.map { $0.sanitized() }
        )
    }
}

public enum CurrencyFormatter {
    private static let zeroDecimalCurrencies: Set<String> = ["IDR", "JPY", "KRW", "VND"]

    public static let commonCurrencies: [String] = [
        "USD", "IDR", "EUR", "GBP", "SGD", "JPY", "AUD", "MYR", "CAD"
    ]

    private final class Formatters: @unchecked Sendable {
        let idr: NumberFormatter
        let zeroDecimal: NumberFormatter
        let twoDecimal: NumberFormatter
        let rateHigh: NumberFormatter
        let ratePrecise: NumberFormatter

        init() {
            idr = Self.makeDecimalFormatter(grouping: ".", decimal: ",", fractionDigits: 0)
            zeroDecimal = Self.makeDecimalFormatter(grouping: ",", decimal: ".", fractionDigits: 0)
            twoDecimal = Self.makeDecimalFormatter(grouping: ",", decimal: ".", fractionDigits: 2)
            rateHigh = Self.makeRateFormatter(maxFraction: 0)
            ratePrecise = Self.makeRateFormatter(maxFraction: 4)
        }

        private static func makeDecimalFormatter(grouping: String, decimal: String, fractionDigits: Int) -> NumberFormatter {
            let f = NumberFormatter()
            f.numberStyle = .decimal
            f.groupingSeparator = grouping
            f.decimalSeparator = decimal
            f.minimumFractionDigits = fractionDigits
            f.maximumFractionDigits = fractionDigits
            return f
        }

        private static func makeRateFormatter(maxFraction: Int) -> NumberFormatter {
            let f = NumberFormatter()
            f.numberStyle = .decimal
            f.locale = Locale(identifier: "en_US")
            f.minimumFractionDigits = 0
            f.maximumFractionDigits = maxFraction
            return f
        }
    }

    private static let formatterLock = OSAllocatedUnfairLock(initialState: Formatters())

    public static func isZeroDecimal(_ currency: String) -> Bool {
        zeroDecimalCurrencies.contains(normalizeCode(currency, fallback: "USD"))
    }

    public static func normalizeCode(_ raw: String, fallback: String = "USD") -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let letters = String(trimmed.filter { $0.isASCII && $0.isLetter }.prefix(3))
        return letters.count == 3 ? letters : fallback
    }

    public static func format(_ amount: Decimal, currency: String) -> String {
        let code = normalizeCode(currency, fallback: "USD")
        let isNegative = amount < 0
        let magnitude = isNegative ? -amount : amount
        let number = NSDecimalNumber(decimal: magnitude)
        let formattedNumber = formatterLock.withLock { pool in
            let formatter: NumberFormatter
            if code == "IDR" {
                formatter = pool.idr
            } else if zeroDecimalCurrencies.contains(code) {
                formatter = pool.zeroDecimal
            } else {
                formatter = pool.twoDecimal
            }
            return formatter.string(from: number) ?? "\(magnitude)"
        }

        let sign = isNegative ? "-" : ""
        switch code {
        case "USD": return "\(sign)$\(formattedNumber)"
        case "IDR": return "\(sign)Rp \(formattedNumber)"
        case "EUR": return "\(sign)€\(formattedNumber)"
        case "GBP": return "\(sign)£\(formattedNumber)"
        case "JPY": return "\(sign)¥\(formattedNumber)"
        case "SGD": return "\(sign)S$\(formattedNumber)"
        case "AUD": return "\(sign)A$\(formattedNumber)"
        case "CAD": return "\(sign)C$\(formattedNumber)"
        default: return "\(sign)\(code) \(formattedNumber)"
        }
    }

    public static func formatRate(_ rate: Decimal) -> String {
        let number = NSDecimalNumber(decimal: rate)
        let isHigh = rate >= 100
        return formatterLock.withLock { pool in
            let formatter = isHigh ? pool.rateHigh : pool.ratePrecise
            return formatter.string(from: number) ?? "\(rate)"
        }
    }

    public static func plainInputString(_ amount: Decimal, currency: String) -> String {
        var rounded = amount
        var result = Decimal()
        let scale = isZeroDecimal(currency) ? 0 : 2
        NSDecimalRound(&result, &rounded, scale, .plain)
        return NSDecimalNumber(decimal: result).stringValue
    }

    public static func parseAmount(_ raw: String, currency: String) -> Decimal? {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
        guard !trimmed.isEmpty, !trimmed.hasPrefix("-") else { return nil }

        let code = normalizeCode(currency, fallback: "USD")
        let normalized: String
        if code == "IDR" {
            // Indonesian input uses "." for thousands grouping (e.g. "330.000") and optional "," for decimals.
            if trimmed.contains(",") {
                normalized = trimmed.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                normalized = trimmed.replacingOccurrences(of: ".", with: "")
            }
        } else if zeroDecimalCurrencies.contains(code) {
            normalized = trimmed.replacingOccurrences(of: ",", with: "")
        } else {
            normalized = trimmed.replacingOccurrences(of: ",", with: "")
        }

        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")), value >= 0 else {
            return nil
        }
        return value
    }
}
