#if os(iOS)
import SmallBillCore
import SwiftUI
import UniformTypeIdentifiers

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
        let host = UIHostingController(rootView: view)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: self.view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        preferredContentSize = CGSize(width: 440, height: 320)
    }

    private func saveDocument() async throws {
        let inbox = try SharedImportInbox.current()
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let candidates = items.flatMap { $0.attachments ?? [] }.compactMap { provider -> (NSItemProvider, UTType)? in
            let known = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
            let type = known.first { $0.conforms(to: .pdf) }
                ?? known.first { $0 != .image && $0.conforms(to: .image) }
                ?? known.first { $0.conforms(to: .image) }
            return type.map { (provider, $0) }
        }
        guard let (provider, type) = candidates.first else { throw SharedImportError.unsupported }
        guard candidates.count == 1 else { throw SharedImportError.multipleDocuments }
        let name = provider.suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let (data, filename): (Data, String)
        if let file = try await loadFile(from: provider, type: type) {
            (data, filename) = file
        } else if let representation = await loadData(from: provider, type: type) {
            (data, filename) = (representation, "Documento")
        } else if type.conforms(to: .image), let png = await loadImage(from: provider) {
            (data, filename) = (png, "Imagen.png")
        } else {
            throw SharedImportError.unsupported
        }

        let candidate = name.flatMap { $0.isEmpty ? nil : $0 } ?? filename
        let extensionHint = (filename as NSString).pathExtension
        let suffix = extensionHint.isEmpty ? (type.preferredFilenameExtension ?? "") : extensionHint
        let fullName = (candidate as NSString).pathExtension.isEmpty && !suffix.isEmpty ? candidate + "." + suffix : candidate
        try await Task.detached(priority: .userInitiated) {
            try inbox.enqueue(data, named: fullName)
        }.value
    }

    private func loadFile(from provider: NSItemProvider, type: UTType) async throws -> (Data, String)? {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                guard let url else { continuation.resume(returning: nil); return }
                do {
                    continuation.resume(returning: (try SharedImportInbox.read(url), url.lastPathComponent))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func loadData(from provider: NSItemProvider, type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    private func loadImage(from provider: NSItemProvider) async -> Data? {
        guard provider.canLoadObject(ofClass: UIImage.self) else { return nil }
        return await withCheckedContinuation { continuation in
            provider.loadObject(ofClass: UIImage.self) { image, _ in
                continuation.resume(returning: (image as? UIImage)?.pngData())
            }
        }
    }
}

private struct ShareDocumentView: View {
    let save: @MainActor () async throws -> Void
    let finish: @MainActor () -> Void
    let cancel: @MainActor () -> Void
    @State private var saving = false
    @State private var saved = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if saved {
                        Label("Documento listo para revisar", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                        Text("Abrí SmallBill AI para revisar los datos y guardar el documento.")
                    } else if saving {
                        ProgressView("Preparando el documento…")
                    } else if let problem {
                        Text(problem)
                    } else {
                        Label("Importar documento", systemImage: "doc.badge.plus")
                            .font(.headline)
                        Text("Agregá un PDF o una imagen para revisar en SmallBill AI.")
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding()
            }
            .navigationTitle("SmallBill AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !saved {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar", action: cancel).disabled(saving)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saved {
                        Button("Listo", action: finish)
                    } else {
                        Button("Agregar", action: add).disabled(saving || problem != nil)
                    }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .environment(\.locale, Locale(identifier: "es_AR"))
    }

    private func add() {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await save()
                saved = true
            } catch SharedImportError.unavailable {
                problem = "El acceso compartido no está disponible con esta instalación. Podés importar desde Fotos o Archivos en SmallBill AI."
            } catch SharedImportError.tooLarge {
                problem = "El documento supera los 20 MB."
            } catch SharedImportError.multipleDocuments {
                problem = "Compartí un documento por vez."
            } catch {
                problem = "No pudimos recibir el documento. Probá con un PDF, JPEG, PNG o HEIC."
            }
        }
    }
}
#endif
