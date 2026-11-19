#if os(iOS)
import SmallBillCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
package enum ShareAttachment {
    package static func read(from context: NSExtensionContext?, allowImageObject: Bool = false) async throws -> CapturedDocument {
        let items = context?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        guard providers.count <= 1 else { throw SharedImportError.multipleDocuments }
        guard let provider = providers.first else { throw SharedImportError.unsupported }
        let known = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        guard let type = known.first(where: { $0.conforms(to: .pdf) })
                ?? known.first(where: { $0 != .image && $0.conforms(to: .image) })
                ?? known.first(where: { $0.conforms(to: .image) }) else { throw SharedImportError.unsupported }
        let name = provider.suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let (data, filename): (Data, String)
        if let file = try await loadFile(from: provider, type: type) {
            (data, filename) = file
        } else if let representation = await loadData(from: provider, type: type) {
            (data, filename) = (representation, tr("Documento"))
        } else if allowImageObject, type.conforms(to: .image), let png = await loadImage(from: provider) {
            (data, filename) = (png, tr("Imagen") + ".png")
        } else {
            throw SharedImportError.unsupported
        }

        let candidate = name.flatMap { $0.isEmpty ? nil : $0 } ?? filename
        let extensionHint = (filename as NSString).pathExtension
        let suffix = extensionHint.isEmpty ? (type.preferredFilenameExtension ?? "") : extensionHint
        let fullName = (candidate as NSString).pathExtension.isEmpty && !suffix.isEmpty ? candidate + "." + suffix : candidate
        try Task.checkCancellation()
        guard data.count <= CapturedDocument.maximumBytes else { throw SharedImportError.tooLarge }
        guard !data.isEmpty else { throw SharedImportError.empty }
        return CapturedDocument(data: data, name: fullName, source: .share)
    }

    private static func loadFile(from provider: NSItemProvider, type: UTType) async throws -> (Data, String)? {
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

    private static func loadData(from provider: NSItemProvider, type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    private static func loadImage(from provider: NSItemProvider) async -> Data? {
        guard provider.canLoadObject(ofClass: UIImage.self) else { return nil }
        return await withCheckedContinuation { continuation in
            provider.loadObject(ofClass: UIImage.self) { image, _ in
                continuation.resume(returning: (image as? UIImage)?.pngData())
            }
        }
    }
}

package extension UIViewController {
    func hostExtension(_ content: some View) {
        let host = UIHostingController(rootView: content.environment(\.locale, Locale(identifier: "es_AR")))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }
}
#endif
