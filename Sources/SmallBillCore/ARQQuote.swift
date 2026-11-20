import Foundation

public struct ARQQuote: Sendable {
    public let bid: Decimal
    public let date: Date

    /// ARQ's bid is the ARS received for selling one USDC.
    public static func decode(_ data: Data) throws -> Self {
        struct Ticker: Decodable {
            let book: String
            let bid: String?
            let date: String?
        }
        let tickers = try JSONDecoder().decode([Ticker].self, from: data)
        guard let ticker = tickers.first(where: { $0.book == "usdc_ars" }),
              let price = ticker.bid, price.count <= 38,
              price.wholeMatch(of: /[0-9]+(?:\.[0-9]+)?/) != nil,
              let bid = Decimal(string: price, locale: Locale(identifier: "en_US_POSIX")), bid > 0,
              let stamp = ticker.date,
              let match = stamp.wholeMatch(of: /(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.([0-9]{1,9}))?(Z|[+-]\d{2}:\d{2})?/),
              let seconds = ISO8601DateFormatter().date(from: String(match.1) + (match.3.map(String.init) ?? "Z"))
        else { throw CocoaError(.coderReadCorrupt) }
        // The ticker supplies UTC without a suffix, with up to nine fractional digits.
        let fraction = match.2.flatMap { Double("0." + $0) } ?? 0
        return Self(bid: bid, date: seconds.addingTimeInterval(fraction))
    }

    public func isStale(at now: Date) -> Bool {
        abs(now.timeIntervalSince(date)) > 60
    }

    public func usdcNeeded(forPesos pesos: Decimal) -> Decimal? {
        guard pesos > 0 else { return nil }
        var quotient = pesos / bid
        guard !quotient.isNaN else { return nil }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &quotient, 2, .up)
        return rounded
    }
}

public extension Bill {
    func payablePesos(on day: LocalDate) -> Money? {
        guard let balance = balance(in: .ars), balance.payment == nil else { return nil }
        guard let firstDue, day > firstDue else { return balance.amount }
        guard let secondDue, day <= secondDue, secondAmount?.currency == .ars else { return nil }
        return secondAmount
    }
}
