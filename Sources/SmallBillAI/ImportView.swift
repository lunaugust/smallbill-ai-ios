#if os(iOS)
import AVFoundation
import PhotosUI
import SmallBillCore
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct ImportView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State var kind: DocumentKind
    var extractor: any DocumentTextExtractor = LocalDocumentExtractor()
    var parser: any InvoiceParsing = InvoiceParser()
    var sharedEntry: SharedImportInbox.Entry?
    var onSharedSave: (() -> Void)?
    @State private var startedSharedImport = false
    @State private var filePicker = false
    @State private var showCamera = false
    @State private var photo: PhotosPickerItem?
    @State private var capture: CapturedDocument?
    @State private var extracted: ExtractedDocument?
    @State private var drafts: [DocumentKind: ImportDraft] = [:]
    @State private var review = false
    @State private var manual = false
    @State private var task: Task<Void, Never>?
    @State private var job: UUID?
    @State private var progress: (done: Int, total: Int) = (0, 0)
    @State private var problem: String?
    @State private var cameraDenied = false

    var body: some View {
        Form {
            if task != nil {
                Section(tr("Procesando")) {
                    if progress.total == 0 {
                        ProgressView(tr("Leyendo el documento"))
                    } else {
                        ProgressView(value: Double(progress.done), total: Double(progress.total)) {
                            VStack(alignment: .leading) {
                                Text(tr("Analizando el documento en el iPhone"))
                                Text(String.localizedStringWithFormat(tr("%lld de %lld páginas"), Int64(progress.done), Int64(progress.total)))
                            }
                        }
                    }
                    Button(tr("Cancelar procesamiento"), role: .cancel, action: cancelWork)
                }
            } else {
                if let capture, let extracted {
                    Section(tr("Documento original")) {
                        DocumentPreview(data: capture.data, isPDF: extracted.isPDF)
                        Text(extracted.pages == 1 ? tr("1 página procesada") :
                             String.localizedStringWithFormat(tr("%lld páginas procesadas"), Int64(extracted.pages)))
                    }
                    Section {
                        Picker(tr("Tipo de documento"), selection: $kind) {
                            Text(tr("Factura")).tag(DocumentKind.bill)
                            Text(tr("Ticket")).tag(DocumentKind.receipt)
                        }
                        Button(tr("Revisar datos")) { review = true }.fontWeight(.semibold)
                        if sharedEntry == nil {
                            Button(tr("Elegir otro documento")) {
                                self.capture = nil
                                self.extracted = nil
                                drafts = [:]
                            }
                        }
                    }
                } else if let sharedEntry {
                    Section(tr("Documento compartido")) {
                        Text(sharedEntry.name)
                        Button(tr("Reintentar")) { loadShared(sharedEntry) }
                    }
                } else {
                    Section(tr("Seleccionar documento")) {
                        Button(tr("Cámara"), systemImage: "camera", action: openCamera)
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label(tr("Fotos"), systemImage: "photo")
                        }
                        Button(tr("Archivos"), systemImage: "folder") { filePicker = true }
                        Text(tr("PDF, JPEG, PNG o HEIC. Hasta 20 MB y 10 páginas."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Section {
                        Button(tr("Cargar a mano"), systemImage: "square.and.pencil") { manual = true }
                    }
                }
            }
        }
        .navigationTitle(kind == .bill ? tr("Importar factura") : tr("Escanear ticket"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if sharedEntry == nil {
                    Button(tr("Cerrar")) { cancelWork(); dismiss() }
                }
            }
        }
        .fileImporter(isPresented: $filePicker, allowedContentTypes: [.pdf, .jpeg, .png, .heic, .heif]) { result in
            switch result {
            case .success(let url): begin { try await CapturedDocument.read(url) }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { problem = message(for: error) }
            }
        }
        .onChange(of: photo) {
            guard let selected = photo else { return }
            photo = nil
            begin {
                guard let data = try await selected.loadTransferable(type: Data.self) else { throw DocumentError.unreadable }
                let ext = selected.supportedContentTypes.first { [.jpeg, .png, .heic, .heif].contains($0) }?.preferredFilenameExtension
                return CapturedDocument(data: data, name: ext.map { "Foto." + $0 } ?? "Foto", source: .photos)
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            if VNDocumentCameraViewController.isSupported {
                DocumentScanner(completion: cameraResult).ignoresSafeArea()
            } else {
                StillCamera(completion: cameraResult).ignoresSafeArea()
            }
        }
        .navigationDestination(isPresented: $review) {
            if let capture, let extracted, let draft = drafts[kind] {
                let document = ReviewedDocument(capture: capture, extracted: extracted, draft: draft)
                if kind == .bill {
                    BillEditor(currency: store.currency, review: document, didSave: finishReview)
                } else {
                    ExpenseEditor(currency: store.currency, review: document, didSave: finishReview)
                }
            }
        }
        .navigationDestination(isPresented: $manual) {
            if kind == .bill { BillEditor(currency: store.currency, didSave: { dismiss() }) }
            else { ExpenseEditor(currency: store.currency, didSave: { dismiss() }) }
        }
        .problemAlert($problem)
        .alert(tr("Cámara desactivada"), isPresented: $cameraDenied) {
            Button(tr("Abrir Ajustes del iPhone")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button(tr("Cerrar"), role: .cancel) {}
        } message: {
            Text(message(for: DocumentError.cameraDenied))
        }
        .onDisappear(perform: cancelWork)
        .onAppear {
            guard let sharedEntry, !startedSharedImport else { return }
            startedSharedImport = true
            loadShared(sharedEntry)
        }
    }

    private func loadShared(_ entry: SharedImportInbox.Entry) {
        begin { try await CapturedDocument.read(entry.url, source: .share) }
    }

    private func finishReview() {
        if let onSharedSave { onSharedSave() }
        else { dismiss() }
    }

    private func openCamera() {
        guard VNDocumentCameraViewController.isSupported || UIImagePickerController.isSourceTypeAvailable(.camera) else {
            problem = message(for: DocumentError.cameraUnavailable)
            return
        }
        Task {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: showCamera = true
            case .notDetermined:
                if await AVCaptureDevice.requestAccess(for: .video) { showCamera = true }
                else { cameraDenied = true }
            default: cameraDenied = true
            }
        }
    }

    private func cameraResult(_ result: Result<CapturedDocument, Error>?) {
        showCamera = false
        switch result {
        case .success(let document): begin { document }
        case .failure(let error): problem = message(for: error)
        case nil: break
        }
    }

    private func begin(_ load: @escaping @Sendable () async throws -> CapturedDocument) {
        cancelWork()
        let ticket = UUID()
        job = ticket
        progress = (0, 0)
        task = Task {
            defer {
                if job == ticket { task = nil; job = nil }
            }
            do {
                let document = try await load()
                try Task.checkCancellation()
                let result = try await extractor.extract(document) { done, total in
                    Task { @MainActor in
                        if job == ticket { progress = (done, total) }
                    }
                }
                let currency = store.currency
                let parser = self.parser
                let parsed = await Task.detached(priority: .userInitiated) {
                    let detected = parser.parse(result.text, kind: nil, currency: currency)
                    let bill = (detected.kind == .bill ? detected : parser.parse(result.text, kind: .bill, currency: currency))
                        .addingModelEvidence(result.modelEvidence, sourceText: result.text, currency: currency)
                    let receipt = (detected.kind == .receipt ? detected : parser.parse(result.text, kind: .receipt, currency: currency))
                        .addingModelEvidence(result.modelEvidence, sourceText: result.text, currency: currency)
                    let kind: DocumentKind = bill.firstDue.candidates.isEmpty ? detected.kind : .bill
                    return (kind, [DocumentKind.bill: bill, .receipt: receipt])
                }.value
                try Task.checkCancellation()
                capture = document
                extracted = result
                drafts = parsed.1
                if document.source == .share { kind = parsed.0 }
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { problem = message(for: error) }
            }
        }
    }

    private func cancelWork() {
        job = nil
        task?.cancel()
        task = nil
    }
}

private struct StillCamera: UIViewControllerRepresentable {
    let completion: (Result<CapturedDocument, Error>?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let completion: (Result<CapturedDocument, Error>?) -> Void

        init(completion: @escaping (Result<CapturedDocument, Error>?) -> Void) { self.completion = completion }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.82) else {
                completion(.failure(DocumentError.unreadable))
                return
            }
            completion(.success(CapturedDocument(data: data, name: "Foto.jpg", source: .camera)))
        }
    }
}
#endif
