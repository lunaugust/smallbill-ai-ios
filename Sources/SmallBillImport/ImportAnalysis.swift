#if os(iOS)
import SmallBillCore
import SwiftUI

package struct ImportAnalysis: Sendable {
    let capture: CapturedDocument
    let extracted: ExtractedDocument
    let bill: ImportDraft
    let receipt: ImportDraft
    package let initialKind: DocumentKind

    package func review(as kind: DocumentKind) -> ReviewedDocument {
        ReviewedDocument(capture: capture, extracted: extracted, draft: kind == .bill ? bill : receipt)
    }

    package static func analyze(
        _ capture: CapturedDocument, currency: Currency, defaultKind: DocumentKind = .bill,
        detectKind: Bool = true, progress: @escaping @Sendable (Int, Int) -> Void
    ) async throws -> Self {
        let result = try await LocalDocumentExtractor().extract(capture, progress: progress)
        let parsed = await Task.detached(priority: .userInitiated) {
            let parser = InvoiceParser()
            let detected = parser.parse(result.text, kind: nil, currency: currency)
            let bill = (detected.kind == .bill ? detected : parser.parse(result.text, kind: .bill, currency: currency))
                .addingModelEvidence(result.modelEvidence, sourceText: result.text, currency: currency)
            let receipt = (detected.kind == .receipt ? detected : parser.parse(result.text, kind: .receipt, currency: currency))
                .addingModelEvidence(result.modelEvidence, sourceText: result.text, currency: currency)
            let kind = detectKind && detected.hasRecognizedText
                ? (bill.firstDue.candidates.isEmpty ? detected.kind : .bill) : defaultKind
            return Self(capture: capture, extracted: result, bill: bill, receipt: receipt, initialKind: kind)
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
