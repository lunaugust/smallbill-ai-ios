import Foundation

public enum Currency: String, Codable, CaseIterable, Identifiable, Sendable {
    case ars = "ARS"
    case usd = "USD"

    public var id: String { rawValue }
}

public struct Money: Codable, Hashable, Sendable {
    public let minor: Int64
    public let currency: Currency

    public init(_ minor: Int64, _ currency: Currency) {
        self.minor = minor
        self.currency = currency
    }

    public var decimal: Decimal { Decimal(minor) / 100 }

    public var entryText: String {
        "\(minor / 100)," + String(format: "%02d", abs(minor % 100))
    }

    public var formatted: String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_AR")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let value = formatter.string(from: NSDecimalNumber(decimal: decimal)) ?? entryText
        return "\(currency.rawValue) \(value)"
    }
}

public enum MoneyParser {
    public static func parse(_ input: String, currency fallback: Currency = .ars) -> Money? {
        let text = input.trimmed.uppercased()
        let prefixPattern = /^(USD|US\$|U\$S|ARS|\$)\s*/
        let prefix = text.prefixMatch(of: prefixPattern)
        let currency: Currency
        switch prefix?.1 {
        case "USD", "US$", "U$S": currency = .usd
        case "ARS", "$": currency = .ars
        default: currency = fallback
        }

        let number = prefix.map { String(text[$0.range.upperBound...]) } ?? text
        let normalized = number.replacingOccurrences(of: "[\u{00A0}\u{202F}]", with: " ", options: .regularExpression)
        let pattern = /^(?<whole>[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]{1,3}(?: [0-9]{3})+)(?:,(?<fraction>[0-9]{1,2}))?$/
        let usdPattern = /^(?<whole>[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)\.(?<fraction>[0-9]{1,2})$/
        let whole: String
        let fraction: String
        if let match = normalized.wholeMatch(of: pattern) {
            whole = match.whole.filter(\.isNumber)
            fraction = match.fraction.map(String.init) ?? ""
        } else if currency == .usd, let match = normalized.wholeMatch(of: usdPattern) {
            whole = match.whole.replacingOccurrences(of: ",", with: "")
            fraction = String(match.fraction)
        } else {
            return nil
        }
        guard let minor = Int64(whole + fraction.padding(toLength: 2, withPad: "0", startingAt: 0)) else {
            return nil
        }
        return Money(minor, currency)
    }
}

public struct LocalDate: Hashable, Comparable, Codable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard (1900...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        let calendar = Self.calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components), Self(date, calendar: calendar).day == day else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ value: Date = .now, calendar: Calendar = Self.calendar()) {
        let components = calendar.dateComponents([.year, .month, .day], from: value)
        year = components.year!
        month = components.month!
        day = components.day!
    }

    public static func calendar(timeZone: TimeZone = .autoupdatingCurrent) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    public func date(calendar: Calendar = Self.calendar(), hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    public var formatted: String { String(format: "%02d/%02d/%04d", day, month, year) }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public func isInMonth(of other: Self) -> Bool {
        (year, month) == (other.year, other.month)
    }

    static var pattern: Regex<(Substring, Substring, Substring, Substring, Substring)> {
        /\b([0-9]{1,2})([\/-])([0-9]{1,2})[\/-]([0-9]{4})\b/
    }

    public static func extract(from text: String) -> [Self] {
        text.matches(of: pattern).compactMap { match in
            guard match.0.filter({ $0 == "/" || $0 == "-" }).allSatisfy({ String($0) == match.2 }) else { return nil }
            return Self(year: Int(match.4)!, month: Int(match.3)!, day: Int(match.1)!)
        }
    }
}

public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    var merchantKey: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_AR"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
