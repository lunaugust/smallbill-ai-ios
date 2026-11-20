import Foundation

/// A page's excerpts proposed by the on-device model. They are treated as untrusted input.
public struct InvoiceModelEvidence: Sendable {
    public enum Key: String, CaseIterable, Sendable {
        case provider, total, pesosBalance, dollarsBalance, firstDue, secondDue, secondTotal, issueDate, purchaseDate
    }

    public let excerpts: [Key: String]

    public init(excerpts: [Key: String]) {
        self.excerpts = excerpts
    }
}

public extension ImportDraft {
    func addingModelEvidence(_ pages: [InvoiceModelEvidence], sourceText: String, currency: Currency) -> Self {
        guard !pages.isEmpty else { return self }
        let source = " " + sourceText.merchantKey + " "
        let parser = InvoiceParser()

        func add<Value>(_ key: InvoiceModelEvidence.Key, to field: Field<Value>,
                        read: (String) -> Value?) -> Field<Value> {
            var candidates = field.candidates
            let corroboratedStrength = max(3, candidates.first?.strength ?? 0)
            for page in pages {
                guard let excerpt = page.excerpts[key]?.trimmed, !excerpt.isEmpty, excerpt.count <= 180,
                      let value = read(excerpt) else { continue }
                let normalized = excerpt.merchantKey
                let corroborated = !normalized.isEmpty && source.contains(" " + normalized + " ")
                // A model can quote a payable-looking substring of a purchase or minimum-payment line.
                // For a statement, the parser must also have seen the value under the appropriate label.
                let grounded = corroborated && (kind != .cardStatement || key == .provider || field.candidates.contains { $0.value == value })
                let strength = grounded ? corroboratedStrength : 1
                if let index = candidates.firstIndex(where: { $0.value == value }) {
                    if candidates[index].strength >= strength { continue }
                    candidates.remove(at: index)
                }
                candidates.append(Suggestion(value: value, evidence: excerpt, strength: strength))
            }
            return Field(candidates: candidates.sorted { $0.strength > $1.strength })
        }

        func parse(_ line: String) -> ImportDraft {
            parser.parse(line, kind: kind, currency: currency)
        }

        let name = add(.provider, to: provider) { excerpt in
            let letters = excerpt.filter(\.isLetter).count
            guard letters >= 2, excerpt.count <= 75, !excerpt.contains(where: \.isNewline) else { return nil }
            return parse(excerpt).provider.suggested
        }
        let total: Field<Money>
        if kind == .cardStatement {
            let pesos = add(.pesosBalance, to: statementBalance(in: .ars)) { parse($0).statementBalance(in: .ars).suggested }
            let dollars = add(.dollarsBalance, to: statementBalance(in: .usd)) { parse($0).statementBalance(in: .usd).suggested }
            total = Field(candidates: pesos.candidates + dollars.candidates)
        } else {
            total = add(.total, to: amount) { excerpt -> Money? in
                let parsed = parse(excerpt).amount
                if let existing = amount.candidates.first, existing.strength >= 4,
                   (parsed.candidates.first?.strength ?? 0) < existing.strength { return nil }
                return parsed.suggested
            }
        }
        var due = kind != .receipt ? add(.firstDue, to: firstDue) { parse($0).firstDue.suggested } : firstDue
        if kind == .cardStatement { due.requiresUnique = true }
        let later = kind == .bill ? add(.secondDue, to: secondDue) { parse($0).secondDue.suggested } : secondDue
        let laterTotal = kind == .bill ? add(.secondTotal, to: secondAmount) { parse($0).secondAmount.suggested } : secondAmount
        let issue = kind != .receipt ? add(.issueDate, to: issueDate) { parse($0).issueDate.suggested } : issueDate
        let purchase = kind == .receipt ? add(.purchaseDate, to: purchaseDate) { parse($0).purchaseDate.suggested } : purchaseDate
        return Self(kind: kind, provider: name, amount: total, firstDue: due, secondDue: later,
                    secondAmount: laterTotal, issueDate: issue, purchaseDate: purchase,
                    period: period, invoiceNumber: invoiceNumber, reference: reference,
                    hasRecognizedText: hasRecognizedText || !name.candidates.isEmpty || !total.candidates.isEmpty
                        || !due.candidates.isEmpty || !later.candidates.isEmpty || !laterTotal.candidates.isEmpty
                        || !issue.candidates.isEmpty || !purchase.candidates.isEmpty)
    }
}
