#if os(iOS)
import SmallBillCore
import SwiftUI
import SmallBillImport

@objc(SmallBillShareViewController)
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let view = ShareDocumentView(
            save: { [weak self] in
                guard let self else { throw CancellationError() }
                try await saveDocument()
            },
            finish: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) },
            cancel: { [weak self] in
                self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            }
        )
        hostExtension(view)
        preferredContentSize = CGSize(width: 440, height: 320)
    }

    private func saveDocument() async throws {
        let inbox = try SharedImportInbox.current()
        let document = try await ShareAttachment.read(from: extensionContext, allowImageObject: true)
        try await Task.detached(priority: .userInitiated) {
            try inbox.enqueue(document.data, named: document.name)
        }.value
    }
}

private struct ShareDocumentView: View {
    private enum Transfer {
        case ready, transferring, transferred, failed(String)
    }

    let save: @MainActor () async throws -> Void
    let finish: @MainActor () -> Void
    let cancel: @MainActor () -> Void
    @State private var transfer = Transfer.ready

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    switch transfer {
                    case .transferred:
                        Label(tr("Documento listo para revisar"), systemImage: "checkmark.circle.fill")
                            .font(.headline)
                        Text(tr("Abrí SmallBill AI para revisar los datos y guardar el documento."))
                    case .ready, .transferring:
                        ProgressView(tr("Preparando el documento…"))
                    case .failed(let problem):
                        Text(problem)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding()
            }
            .navigationTitle("SmallBill AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if case .failed = transfer {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Cancelar"), action: cancel)
                    }
                }
                if case .transferred = transfer {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Listo"), action: finish)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isTransferring)
        .task {
            guard case .ready = transfer else { return }
            transfer = .transferring
            await stageDocument()
        }
    }

    private var isTransferring: Bool {
        if case .transferring = transfer { return true }
        return false
    }

    private func stageDocument() async {
        do {
            try await save()
            transfer = .transferred
        } catch SharedImportError.unavailable {
            transfer = .failed(tr("El acceso compartido no está disponible con esta instalación. Podés importar desde Fotos o Archivos en SmallBill AI."))
        } catch SharedImportError.tooLarge {
            transfer = .failed(tr("El documento supera los 20 MB."))
        } catch SharedImportError.multipleDocuments {
            transfer = .failed(tr("Compartí un documento por vez."))
        } catch {
            transfer = .failed(tr("No pudimos recibir el documento. Probá con un PDF, JPEG, PNG o HEIC."))
        }
    }
}
#endif
