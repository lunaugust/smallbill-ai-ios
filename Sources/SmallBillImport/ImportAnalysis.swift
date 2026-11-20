#if os(iOS)
import SmallBillCore
import SwiftUI

package struct ImportAnalysis: Sendable {
    let capture: CapturedDocument
    let extracted: ExtractedDocument
    let bill: ImportDraft
    let statement: ImportDraft
    let receipt: ImportDraft
    package let initialKind: DocumentKind

    package func review(as kind: DocumentKind) -> ReviewedDocument {
        let draft = switch kind {
        case .bill: bill
        case .receipt: receipt
        case .cardStatement: statement
        }
        return ReviewedDocument(capture: capture, extracted: extracted, draft: draft)
    }

    package static func analyze(
        _ capture: CapturedDocument, currency: Currency, defaultKind: DocumentKind = .bill,
        detectKind: Bool = true, progress: @escaping @Sendable (Int, Int) -> Void
    ) async throws -> Self {
        let result = try await LocalDocumentExtractor().extract(capture, progress: progress)
        let parsed = await Task.detached(priority: .userInitiated) {
            let parser = InvoiceParser()
            let detected = parser.parse(result.text, kind: nil, currency: currency)
            func reviewed(_ kind: DocumentKind) -> ImportDraft {
                (detected.kind == kind ? detected : parser.parse(result.text, kind: kind, currency: currency))
                    .addingModelEvidence(result.modelEvidence, sourceText: result.text, currency: currency)
            }
            let bill = reviewed(.bill)
            let kind: DocumentKind
            if detected.kind == .cardStatement, detectKind || defaultKind == .bill {
                kind = .cardStatement
            } else if detectKind, detected.hasRecognizedText {
                kind = bill.firstDue.candidates.isEmpty ? detected.kind : .bill
            } else {
                kind = defaultKind
            }
            return Self(capture: capture, extracted: result, bill: bill, statement: reviewed(.cardStatement),
                        receipt: reviewed(.receipt), initialKind: kind)
        }.value
        try Task.checkCancellation()
        return parsed
    }
}

package struct ImportProgress: View {
    let done: Int
    let total: Int

    package init(done: Int, total: Int) {
        self.done = done
        self.total = total
    }

    package var body: some View {
        if total == 0 {
            ProgressView(tr("Leyendo el documento"))
        } else {
            ProgressView(value: Double(done), total: Double(total)) {
                VStack(alignment: .leading) {
                    Text(tr("Analizando el documento en el iPhone"))
                    Text(String.localizedStringWithFormat(tr("%lld de %lld páginas"), Int64(done), Int64(total)))
                }
            }
        }
    }
}
#endif
