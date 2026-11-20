import Foundation

public struct Suggestion<Value: Hashable & Sendable>: Sendable {
    public let value: Value
    public let evidence: String
    public let strength: Int
}

public struct Field<Value: Hashable & Sendable>: Sendable {
    public let candidates: [Suggestion<Value>]

    var requiresUnique = false

    public var suggested: Value? {
        guard let best = candidates.first, best.strength >= 2, !requiresUnique || candidates.count == 1,
              candidates.dropFirst().first?.strength != best.strength else { return nil }
        return best.value
    }
}

public struct ImportDraft: Sendable {
    public let kind: DocumentKind
    public let provider: Field<String>
    public let amount: Field<Money>
    public let firstDue: Field<LocalDate>
    public let secondDue: Field<LocalDate>
    public let secondAmount: Field<Money>
    public let issueDate: Field<LocalDate>
    public let purchaseDate: Field<LocalDate>
    public let period: String
    public let invoiceNumber: String
    public let reference: String
    public let hasRecognizedText: Bool

    public func statementBalance(in currency: Currency) -> Field<Money> {
        Field(candidates: amount.candidates.filter { $0.value.currency == currency }, requiresUnique: true)
    }
}

public protocol InvoiceParsing: Sendable {
    func parse(_ text: String, kind: DocumentKind?, currency: Currency) -> ImportDraft
}

public struct InvoiceParser: InvoiceParsing {
    public init() {}

    public func parse(_ text: String, kind forced: DocumentKind? = nil, currency: Currency = .ars) -> ImportDraft {
        let lines = text.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        let keys = lines.map { $0.replacingOccurrences(of: "º", with: "o").replacingOccurrences(of: "°", with: "o").merchantKey }
        let kind: DocumentKind
        if let forced {
            kind = forced
        } else if keys.contains(where: { $0.contains("resumen de tarjeta") || $0.contains("resumen de la tarjeta") })
                    || (keys.contains(where: { $0.contains("resumen de cuenta") })
                        && keys.contains(where: { $0.contains("pago minimo") || $0.contains("tarjeta de credito") })) {
            kind = .cardStatement
        } else {
            let invoice = keys.contains { $0.contains("vencim") || $0.contains("pagar hasta") || $0.contains("periodo facturado") || $0.hasPrefix("factura") }
            kind = invoice ? .bill : .receipt
        }
        var providers = [Suggestion<String>]()
        var amounts = [Suggestion<Money>]()
        var secondAmounts = [Suggestion<Money>]()
        var dues = [Suggestion<LocalDate>]()
        var secondDues = [Suggestion<LocalDate>]()
        var issues = [Suggestion<LocalDate>]()
        var purchases = [Suggestion<LocalDate>]()
        var period = ""
        var number = ""
        var reference = ""

        for (index, line) in lines.enumerated() {
            let key = keys[index]
            let following = lines.dropFirst(index + 1).first ?? ""
            let evidence = line + (following.isEmpty ? "" : "\n" + following)
            let isSecond = key.contains("segundo") || key.contains("2do") || key.contains("2o") || key.contains("2 venc")
            let isFirst = key.contains("primer") || key.contains("1er") || key.contains("1o") || key.contains("1 venc")
            let otherStatementDate = kind == .cardStatement && ["anterior", "proximo", "proxima"].contains(where: key.contains)
            let excludedDeadline = otherStatementDate || ["cesp", "c e s p", "cae", "c a e", "caea"].contains { (" " + key + " ").contains(" " + $0 + " ") }
            let deadlineLabel = line.firstMatch(of: /(?i)\b(?:vencimiento|vence|vto\.?)\s*(?:[:]|(?=[0-9])|$)/)
            let isDue = !excludedDeadline && (deadlineLabel != nil || key.contains("pagar hasta"))
            let dateValues = LocalDate.extract(from: line)
            let dates = dateValues.isEmpty && following.wholeMatch(of: LocalDate.pattern) != nil
                ? LocalDate.extract(from: following) : dateValues

            let payThrough = line.firstMatch(of: /(?i)\bpagar\s+hasta\b/)
            if kind != .receipt {
                if kind == .cardStatement {
                    // Bind the payment date to its own label, even when the closing date shares the row.
                    let label = line.firstMatch(of: /(?i)\b(?:vencimiento|vence|vto\.?|pagar\s+hasta)\s*:?[ \t]*(?:el\s+)?/)
                    if let label, !excludedDeadline {
                        let suffix = String(line[label.range.upperBound...]).trimmed
                        let value = suffix.isEmpty ? following : suffix
                        if let match = value.prefixMatch(of: LocalDate.pattern),
                           let date = LocalDate.extract(from: String(match.0)).first {
                            dues.append(Suggestion(value: date, evidence: evidence, strength: 4))
                        }
                    }
                } else if let payThrough, !excludedDeadline {
                    let suffix = String(line[payThrough.range.upperBound...])
                    let deadline = LocalDate.extract(from: suffix)
                    let nextLineDate = following.wholeMatch(of: LocalDate.pattern) != nil ? LocalDate.extract(from: following) : []
                    let candidates = deadline.isEmpty && ["", "el"].contains(suffix.merchantKey) ? nextLineDate : deadline
                    let values = candidates.map { Suggestion(value: $0, evidence: evidence, strength: 4) }
                    if isSecond { secondDues += values } else { dues += values }
                } else if isDue, !key.hasPrefix("importe"), !key.hasPrefix("total"), let deadlineLabel {
                    let suffix = String(line[deadlineLabel.range.upperBound...])
                    let inline = LocalDate.extract(from: suffix)
                    let candidates = suffix.merchantKey.isEmpty && following.wholeMatch(of: LocalDate.pattern) != nil
                        ? LocalDate.extract(from: following) : inline
                    let values = candidates.map { Suggestion(value: $0, evidence: evidence, strength: isSecond || isFirst ? 4 : 3) }
                    if isSecond { secondDues += values } else { dues += values }
                }
                if key.contains("emision") || key.contains("fecha de factura") || key.contains("fecha del documento") {
                    let paymentLabel = payThrough ?? deadlineLabel
                    let issueDates = paymentLabel.map { LocalDate.extract(from: String(line[..<$0.range.lowerBound])) } ?? dates
                    issues += issueDates.map { Suggestion(value: $0, evidence: evidence, strength: 3) }
                }
            } else if !isDue, key.contains("fecha") || line.prefixMatch(of: LocalDate.pattern) != nil {
                purchases += dates.map { Suggestion(value: $0, evidence: evidence, strength: 3) }
            }

            let rank = kind == .cardStatement ? statementAmountRank(key)
                : amountRank(key, isDue: isDue || (!excludedDeadline && key.contains("vencimiento")), isFirst: isFirst, isSecond: isSecond)
            if rank > 0 {
                let values: [Money]
                if kind == .cardStatement {
                    values = statementAmounts(line: line, following: following, key: key, previous: index > 0 ? keys[index - 1] : "")
                } else {
                    let inline = money(in: line, currency: currency, allowPlain: !isDue || key.hasPrefix("importe"))
                    if inline.isEmpty, let value = invoiceMoney(following, currency: currency), value.minor > 0 {
                        values = [value]
                    } else {
                        values = inline
                    }
                }
                let candidates = values.map { Suggestion(value: $0, evidence: evidence, strength: rank) }
                if isSecond { secondAmounts += candidates } else { amounts += candidates }
            }

            if kind != .receipt {
                if key.hasPrefix("periodo"), period.isEmpty { period = fieldValue(line) }
                if key.hasPrefix("factura") || key.hasPrefix("numero de factura"), number.isEmpty {
                    number = line.firstMatch(of: /[0-9]{3,}-[0-9]{3,}|[0-9]{5,}/).map { String($0.0) } ?? ""
                }
                if ["referencia", "cuenta", "cliente", "n cliente", "n de cliente", "numero de cliente", "codigo de pago"]
                    .contains(where: { key.hasPrefix($0 + " ") }), reference.isEmpty {
                    reference = fieldValue(line)
                    if reference.isEmpty {
                        reference = line.firstMatch(of: /[0-9][0-9.-]{2,}/).map { String($0.0) } ?? ""
                    }
                }
            }

            let known = key.firstMatch(of: /(?i)\b(ecogas|metrogas|epec|edenor|edesur|aysa|naturgy|osde|carrefour|coto|jumbo)\b/)
            if let known, kind != .cardStatement, index < 10 || key == "epec" || key.contains("epec com ar") {
                let name = String(known.1)
                let displayName = ["epec", "aysa", "osde"].contains(name.lowercased()) ? name.uppercased() : name.capitalized
                providers.append(Suggestion(value: displayName, evidence: line, strength: 4))
            } else if index < 4, (kind != .cardStatement || (!line.contains(where: \.isNumber) && !key.hasPrefix("resumen"))), !isDue, rank == 0, dates.isEmpty, line.count <= 75,
                      key.filter(\.isLetter).count >= 2,
                      !["factura", "ticket", "fecha", "periodo", "cuit", "iva", "comprobante", "original", "copia", "pago"].contains(where: { key.hasPrefix($0) }) {
                providers.append(Suggestion(value: line, evidence: line, strength: max(1, 3 - index)))
            }
        }

        return ImportDraft(kind: kind, provider: field(providers), amount: field(amounts),
                           firstDue: field(dues), secondDue: field(secondDues), secondAmount: field(secondAmounts),
                           issueDate: field(issues), purchaseDate: field(purchases), period: period,
                           invoiceNumber: number, reference: reference, hasRecognizedText: !lines.isEmpty)
    }

    private func field<Value>(_ values: [Suggestion<Value>]) -> Field<Value> {
        var seen = Set<Value>()
        let sorted = values.sorted { $0.strength > $1.strength }.filter { seen.insert($0.value).inserted }
        return Field(candidates: sorted)
    }

    private func fieldValue(_ line: String) -> String {
        guard let colon = line.firstIndex(of: ":") else { return "" }
        return String(line[line.index(after: colon)...]).trimmed
    }

    private func statementAmountRank(_ key: String) -> Int {
        let excluded = ["minimo", "anterior", "consumo", "compra", "cuota", "financi", "a favor", "impuesto", "limite"]
        guard !excluded.contains(where: key.contains) else { return 0 }
        let labels = ["total a pagar", "importe a pagar", "saldo a pagar", "saldo actual", "saldo total",
                      "saldo en pesos", "saldo en dolares", "total en pesos", "total en dolares",
                      "saldo pesos", "saldo dolares", "total pesos", "total dolares", "saldo ars", "saldo usd",
                      "total ars", "total usd"]
        return labels.contains { key == $0 || key.hasPrefix($0 + " ") } ? 4 : 0
    }

    private func statementAmounts(line: String, following: String, key: String, previous: String) -> [Money] {
        // Two plain figures have a currency only when the preceding row labels both columns.
        let columns: [Currency]
        switch previous {
        case "pesos dolares", "ars usd": columns = [.ars, .usd]
        case "dolares pesos", "usd ars": columns = [.usd, .ars]
        default: columns = []
        }
        if columns.count == 2,
           let pair = line.wholeMatch(of: /[\p{L} \t:]+([0-9]+(?:[.,][0-9]+)*)[ \t]+([0-9]+(?:[.,][0-9]+)*)/),
           let first = invoiceMoney(String(pair.1), currency: columns[0]),
           let second = invoiceMoney(String(pair.2), currency: columns[1]) {
            return [first, second].filter { $0.minor > 0 }
        }
        let pesos = key.contains("pesos") || key.hasSuffix(" ars")
        let dollars = key.contains("dolares") || key.hasSuffix(" usd")
        let labelCurrency: Currency? = pesos == dollars ? nil : (dollars ? .usd : .ars)
        let inline = money(in: line, currency: labelCurrency ?? .ars, allowPlain: labelCurrency != nil)
        if !inline.isEmpty { return inline.filter { labelCurrency == nil || $0.currency == labelCurrency } }
        // Only associate the following line when it consists entirely of a monetary value.
        guard !line.contains(where: \.isNumber),
              labelCurrency != nil || following.prefixMatch(of: /(?i)^(?:ARS|USD|US\$|U\$S|\$)/) != nil,
              let value = invoiceMoney(following, currency: labelCurrency ?? .ars), value.minor > 0,
              labelCurrency == nil || value.currency == labelCurrency else { return [] }
        return [value]
    }

    private func amountRank(_ key: String, isDue: Bool, isFirst: Bool, isSecond: Bool) -> Int {
        if key.hasPrefix("importe a pagar") || key.contains("total a pagar") ||
            key == "total factura" || key.hasPrefix("total factura ") { return 4 }
        if key.contains("subtotal") || key.hasPrefix("iva") || key.contains("impuesto") { return 0 }
        if isDue && (isFirst || isSecond) { return 4 }
        if key == "total" || key.hasPrefix("total ") || key == "importe" || key.hasPrefix("importe ") { return 3 }
        if isDue { return 2 }
        if key.hasPrefix("saldo") { return 1 }
        return 0
    }

    private func money(in text: String, currency: Currency, allowPlain: Bool) -> [Money] {
        let cleaned = text.replacing(LocalDate.pattern, with: " ")
        let pattern = /(?i)(?:USD|US\$|U\$S|ARS|\$)\s*-?\s*[0-9]+(?:[., \u{00A0}\u{202F}][0-9]+)*/
        let explicit = cleaned.matches(of: pattern)
        if !explicit.isEmpty {
            return explicit.compactMap { match in
                let preceding = String(cleaned[..<match.range.lowerBound]).trimmed
                guard preceding.last.map({ !"-−(".contains($0) }) ?? true else { return nil }
                return invoiceMoney(String(match.0), currency: currency)
            }.filter { $0.minor > 0 }
        }
        guard allowPlain else { return [] }
        let suffix = cleaned.firstMatch(of: /(?:^|[:\s])(-?[0-9]+(?:[., ][0-9]+)*)\s*$/)
        guard let suffix, let amount = invoiceMoney(String(suffix.1), currency: currency), amount.minor > 0 else { return [] }
        return [amount]
    }

    private func invoiceMoney(_ text: String, currency: Currency) -> Money? {
        if let money = MoneyParser.parse(text, currency: currency) { return money }
        // Some Argentine utility invoices print cents with a decimal point.
        // Exactly one dot and two trailing digits avoids reinterpreting an ARS thousands separator.
        guard text.trimmed.wholeMatch(of: /(?i)(?:(?:ARS|\$)\s*)?[0-9]+\.[0-9]{2}/) != nil else { return nil }
        return MoneyParser.parse(text.replacingOccurrences(of: ".", with: ","), currency: currency)
    }
}
