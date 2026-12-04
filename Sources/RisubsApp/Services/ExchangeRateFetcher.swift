import Foundation
import RisubsCore

enum ExchangeRateError: Error, LocalizedError {
    case invalidCurrency
    case rateUnavailable(from: String, to: String)
    case networkFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidCurrency:
            return "Invalid currency code."
        case .rateUnavailable(let from, let to):
            return "Rate unavailable for \(from) → \(to)."
        case .networkFailed(let detail):
            return "Could not fetch rate: \(detail)"
        }
    }
}

actor ExchangeRateFetcher {
    private struct CacheKey: Hashable {
        let from: String
        let to: String
    }

    private struct RatesResponse: Decodable {
        let rates: [String: Double]?
    }

    private var sessionCache: [CacheKey: Decimal] = [:]
    private let decoder = JSONDecoder()

    func fetchRate(from rawSource: String, to rawTarget: String, forceRefresh: Bool = false) async throws -> Decimal {
        let source = CurrencyFormatter.normalizeCode(rawSource, fallback: "")
        let target = CurrencyFormatter.normalizeCode(rawTarget, fallback: "")
        guard !source.isEmpty, !target.isEmpty else {
            throw ExchangeRateError.invalidCurrency
        }
        if source == target {
            return Decimal(1)
        }

        let key = CacheKey(from: source, to: target)
        if !forceRefresh, let cached = sessionCache[key] {
            return cached
        }

        var lastError: Error?

        if let rates = try? await fetchRatesFromOpenERAPI(source: source) {
            cacheAll(rates, source: source)
            if let rate = sessionCache[key] {
                return rate
            }
            lastError = ExchangeRateError.rateUnavailable(from: source, to: target)
        } else {
            lastError = ExchangeRateError.rateUnavailable(from: source, to: target)
        }

        do {
            let rate = try await fetchFromFrankfurter(source: source, to: target)
            sessionCache[key] = rate
            return rate
        } catch {
            throw lastError ?? ExchangeRateError.networkFailed(error.localizedDescription)
        }
    }

    private func cacheAll(_ rates: [String: Double], source: String) {
        for (code, value) in rates where value > 0 {
            if let decimal = Decimal(string: String(value)) {
                sessionCache[CacheKey(from: source, to: code.uppercased())] = decimal
            }
        }
    }

    private func fetchRatesFromOpenERAPI(source: String) async throws -> [String: Double] {
        guard let url = URL(string: "https://open.er-api.com/v6/latest/\(source)") else {
            throw ExchangeRateError.invalidCurrency
        }
        let data = try await get(url: url)
        let decoded = try decoder.decode(RatesResponse.self, from: data)
        guard let rates = decoded.rates, !rates.isEmpty else {
            throw ExchangeRateError.networkFailed("Empty rate table")
        }
        return rates
    }

    private func fetchFromFrankfurter(source: String, to target: String) async throws -> Decimal {
        guard let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=\(source)&symbols=\(target)") else {
            throw ExchangeRateError.invalidCurrency
        }
        let data = try await get(url: url)
        let decoded = try decoder.decode(RatesResponse.self, from: data)
        guard
            let value = decoded.rates?[target],
            value > 0,
            let decimal = Decimal(string: String(value))
        else {
            throw ExchangeRateError.rateUnavailable(from: source, to: target)
        }
        return decimal
    }

    private func get(url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ExchangeRateError.networkFailed("HTTP error")
        }
        return data
    }
}
