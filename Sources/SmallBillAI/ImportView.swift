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
    let kind: DocumentKind
    var detectsKind = false
    var extractor: any DocumentTextExtractor = LocalDocumentExtractor()
    var parser: any InvoiceParsing = InvoiceParser()
    var sharedEntry: SharedImportInbox.Entry?
    var onSharedSave: (() -> Void)?
    @State private var startedSharedImport = false
    @State private var filePicker = false
    @State private var showCamera = false
    @State private var photo: PhotosPickerItem?
    @State private var pendingCapture: Result<CapturedDocument, Error>?
    @State private var imported: ImportResult?
    @State private var overrideKind: DocumentKind?
    @State private var manualKind: DocumentKind?
    @State private var task: Task<Void, Never>?
    @State private var job: UUID?
    @State private var progress: (done: Int, total: Int) = (0, 0)
    @State private var problem: String?
    @State private var cameraDenied = false

    private struct ImportResult {
        let capture: CapturedDocument
        let extracted: ExtractedDocument
        let bill: ImportDraft
        let receipt: ImportDraft
        let initialKind: DocumentKind
    }

    var body: some View {
        Group {
            if let imported {
                let reviewKind = overrideKind ?? imported.initialKind
                let draft = reviewKind == .bill ? imported.bill : imported.receipt
                RecordEditor(
                    kind: reviewKind, currency: store.currency,
                    review: ReviewedDocument(capture: imported.capture, extracted: imported.extracted, draft: draft),
                    didSave: finishReview,
                    onCancel: cancelReview,
                    onChangeKind: { overrideKind = reviewKind == .bill ? .receipt : .bill }
                )
                .id(reviewKind)
            } else {
                sourceForm
            }
        }
        .onDisappear(perform: cancelWork)
        .task {
            guard let sharedEntry, !startedSharedImport else { return }
            startedSharedImport = true
            loadShared(sharedEntry)
        }
    }

    private var sourceForm: some View {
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
            } else if let sharedEntry {
                Section(tr("Documento compartido")) {
                    Text(sharedEntry.name)
                    Button(tr("Reintentar")) { loadShared(sharedEntry) }
                }
            } else {
                Section {
                    Button(tr("Escanear con la cámara"), systemImage: "doc.viewfinder", action: openCamera)
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(tr("Elegir de Fotos"), systemImage: "photo")
                    }
                    Button(tr("Elegir de Archivos"), systemImage: "folder") { filePicker = true }
                } footer: {
                    Text(tr("PDF, JPEG, PNG o HEIC. Hasta 20 MB y 10 páginas."))
                }
                Section {
                    if detectsKind {
                        Button(tr("Factura manual"), systemImage: "square.and.pencil") { manualKind = .bill }
                        Button(tr("Gasto manual"), systemImage: "square.and.pencil") { manualKind = .receipt }
                    } else {
                        Button(tr("Cargar a mano"), systemImage: "square.and.pencil") { manualKind = kind }
                    }
                }
            }
        }
        .navigationTitle(importTitle)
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
        .fullScreenCover(isPresented: $showCamera, onDismiss: processCapture) {
            if VNDocumentCameraViewController.isSupported {
                DocumentScanner(completion: cameraResult).ignoresSafeArea()
            } else {
                StillCamera(completion: cameraResult).ignoresSafeArea()
            }
        }
        .navigationDestination(item: $manualKind) { manualKind in
            if manualKind == .bill { BillEditor(currency: store.currency, didSave: { dismiss() }) }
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
    }

    private var importTitle: String {
        if detectsKind || sharedEntry != nil { return tr("Importar documento") }
        return kind == .bill ? tr("Importar factura") : tr("Escanear ticket")
    }

    private func loadShared(_ entry: SharedImportInbox.Entry) {
        begin { try await CapturedDocument.read(entry.url, source: .share) }
    }

    private func finishReview() {
        if let onSharedSave { onSharedSave() }
        else { dismiss() }
    }

    private func cancelReview() {
        if sharedEntry != nil {
            dismiss()
        } else {
            imported = nil
            overrideKind = nil
        }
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
        pendingCapture = result
        showCamera = false
    }

    private func processCapture() {
        let result = pendingCapture
        pendingCapture = nil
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
                let defaultKind = kind
                let shouldDetectKind = detectsKind || sharedEntry != nil
                let parsed = await Task.detached(priority: .userInitiated) {
                    let detected = parser.parse(result.text, kind: nil, currency: currency)
                    let bill = (detected.kind == .bill ? detected : parser.parse(result.text, kind: .bill, currency: currency))
                        .addingModelEvidence(result.modelEvidence, sourceText: result.text, currency: currency)
                    let receipt = (detected.kind == .receipt ? detected : parser.parse(result.text, kind: .receipt, currency: currency))
                        .addingModelEvidence(result.modelEvidence, sourceText: result.text, currency: currency)
                    let kind: DocumentKind
                    if shouldDetectKind && detected.hasRecognizedText {
                        kind = bill.firstDue.candidates.isEmpty ? detected.kind : .bill
                    } else {
                        kind = defaultKind
                    }
                    return ImportResult(capture: document, extracted: result, bill: bill, receipt: receipt, initialKind: kind)
                }.value
                try Task.checkCancellation()
                imported = parsed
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
