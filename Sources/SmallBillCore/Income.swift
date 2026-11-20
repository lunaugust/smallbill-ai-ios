import Foundation

public enum IncomeCurrency: String, Codable, CaseIterable, Sendable {
    case ars = "ARS", usdc = "USDC"

    private var digits: Int { self == .ars ? 2 : 6 }

    public func minorUnits(_ input: String) -> Int64? {
        let pattern = /([0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,([0-9]+))?/
        guard let match = input.trimmed.wholeMatch(of: pattern) else { return nil }
        let fraction = match.2.map(String.init) ?? ""
        guard fraction.count <= digits else { return nil }
        let whole = match.1.filter(\.isNumber)
        guard let value = Int64(whole + fraction.padding(toLength: digits, withPad: "0", startingAt: 0)), value > 0 else { return nil }
        return value
    }

    public func amount(_ minor: Int64) -> Decimal {
        Decimal(minor) / (self == .ars ? 100 : 1_000_000)
    }

    public func format(_ value: Decimal) -> String {
        value.formatted(.number.locale(Locale(identifier: "es_AR")).precision(.fractionLength(2...digits)))
    }
}

public struct Income: Identifiable, Codable, Sendable {
    public let id: UUID
    public var date: LocalDate
    public var currency: IncomeCurrency
    public var minor: Int64
    public var source: String

    public init(id: UUID = UUID(), date: LocalDate, currency: IncomeCurrency = .ars, minor: Int64 = 0, source: String = "") {
        self.id = id
        self.date = date
        self.currency = currency
        self.minor = minor
        self.source = source
    }
}
