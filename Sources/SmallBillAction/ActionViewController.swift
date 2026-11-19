#if os(iOS)
import SmallBillCore
import SmallBillImport
import SwiftUI

@objc(SmallBillActionViewController)
final class ActionViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        hostExtension(ActionImportView(
            load: { [weak self] in try await ShareAttachment.read(from: self?.extensionContext) },
            finish: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) },
            cancel: { [weak self] in self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) }
        ))
    }
}

private struct ActionImportView: View {
    private struct Review {
        let repository: SharedLedgerRepository
        let ledger: Ledger
        let currency: Currency
        let analysis: ImportAnalysis
    }

    let load: @MainActor () async throws -> CapturedDocument
    let finish: @MainActor () -> Void
    let cancel: @MainActor () -> Void
    @State private var review: Review?
    @State private var overrideKind: DocumentKind?
    @State private var problem: String?
    @State private var retry = 0
    @State private var done = 0
    @State private var total = 0
    @State private var requiresSetup = false

    var body: some View {
        NavigationStack {
            if let review {
                let kind = overrideKind ?? review.analysis.initialKind
                RecordEditor(
                    kind: kind, currency: review.currency, ledger: review.ledger,
                    change: { operation, file in
                        try review.repository.change(operation, file: file)
                    },
                    review: review.analysis.review(as: kind), didSave: finish, onCancel: cancel,
                    onChangeKind: { overrideKind = kind == .bill ? .receipt : .bill }
                )
                .id(kind)
            } else {
                Form {
                    if let problem {
                        Section {
                            Text(problem)
                            if !requiresSetup { Button(tr("Reintentar")) { retry += 1 } }
                        }
                    } else {
                        Section { ImportProgress(done: done, total: total) }
                    }
                }
                .navigationTitle(tr("Importar en SmallBill"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Cancelar"), role: .cancel, action: cancel)
                    }
                }
            }
        }
        .task(id: retry) { await analyze() }
    }

    private func analyze() async {
        problem = nil
        done = 0
        total = 0
        let attempt = retry
        do {
            let repository = try SharedLedgerRepository.openForAction()
            let ledger = try repository.load()
            let currency = repository.preferredCurrency
            let document = try await load()
            try Task.checkCancellation()
            let analysis = try await ImportAnalysis.analyze(document, currency: currency) { done, total in
                Task { @MainActor in
                    guard attempt == retry else { return }
                    self.done = done
                    self.total = total
                }
            }
            review = Review(repository: repository, ledger: ledger, currency: currency, analysis: analysis)
        } catch StorageError.notReady {
            requiresSetup = true
            problem = message(for: StorageError.notReady)
        } catch DocumentError.unreadable {
            problem = tr("No pudimos abrir el documento. Probá con otra copia.")
        } catch {
            if !Task.isCancelled { problem = message(for: error) }
        }
    }
}
#endif
