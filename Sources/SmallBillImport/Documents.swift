#if os(iOS)
import CryptoKit
import ImageIO
import PDFKit
import SmallBillCore
import SwiftUI
import UniformTypeIdentifiers
import Vision

package enum DocumentError: Error {
    case unsupported, unreadable, encrypted, tooLarge, tooManyPages, cameraUnavailable, cameraDenied
}

package struct CapturedDocument: Sendable {
    package static let maximumBytes = SharedImportInbox.maximumBytes
    package static let maximumPages = 10

    package let data: Data
    package let name: String
    package let source: ImportSource

    package init(data: Data, name: String, source: ImportSource) {
        self.data = data
        self.name = name
        self.source = source
    }

    package static func read(_ url: URL, source: ImportSource = .file) async throws -> Self {
        try await Task.detached(priority: .userInitiated) {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                return Self(data: try SharedImportInbox.read(url), name: url.lastPathComponent, source: source)
            } catch SharedImportError.tooLarge {
                throw DocumentError.tooLarge
            } catch {
                throw DocumentError.unreadable
            }
        }.value
    }
}

struct ExtractedDocument: Sendable {
    let attachment: Attachment
    let pages: Int
    let text: String
    let isPDF: Bool
    let modelEvidence: [InvoiceModelEvidence]
}

protocol DocumentTextExtractor: Sendable {
    func extract(_ document: CapturedDocument, progress: @escaping @Sendable (Int, Int) -> Void) async throws -> ExtractedDocument
}

struct LocalDocumentExtractor: DocumentTextExtractor {
    func extract(_ document: CapturedDocument, progress: @escaping @Sendable (Int, Int) -> Void) async throws -> ExtractedDocument {
        let work = Task.detached(priority: .userInitiated) {
            try await process(document, progress: progress)
        }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
    }

    private func process(_ document: CapturedDocument, progress: @Sendable (Int, Int) -> Void) async throws -> ExtractedDocument {
        try Task.checkCancellation()
        let data = document.data
        guard !data.isEmpty else { throw DocumentError.unreadable }
        guard data.count <= CapturedDocument.maximumBytes else { throw DocumentError.tooLarge }
        let isPDF = data.prefix(5).elementsEqual(Data("%PDF-".utf8)) || document.name.lowercased().hasSuffix(".pdf")
        var contents: [String] = []
        var modelEvidence: [InvoiceModelEvidence] = []
        let model = LocalInvoiceModel()
        let pages: Int
        let type: String
        if isPDF {
            guard let pdf = PDFDocument(data: data) else { throw DocumentError.unreadable }
            guard !pdf.isEncrypted, !pdf.isLocked else { throw DocumentError.encrypted }
            guard pdf.pageCount > 0 else { throw DocumentError.unreadable }
            guard pdf.pageCount <= CapturedDocument.maximumPages else { throw DocumentError.tooManyPages }
            pages = pdf.pageCount
            type = UTType.pdf.identifier
            progress(0, pages)
            for index in 0..<pages {
                try Task.checkCancellation()
                let (image, pageText) = try autoreleasepool {
                    guard let page = pdf.page(at: index) else { throw DocumentError.unreadable }
                    let embedded = page.string?.trimmed ?? ""
                    let image = render(page)
                    let recognized = image.flatMap { try? recognize($0) } ?? ""
                    let text = [embedded, recognized].filter { !$0.isEmpty }.joined(separator: "\n—\n")
                    return (image, text)
                }
                contents.append(pageText)
                if let result = try? await model.read(image: image, text: pageText) { modelEvidence.append(result) }
                try Task.checkCancellation()
                progress(index + 1, pages)
            }
        } else {
            guard let imageSource = CGImageSourceCreateWithData(data as CFData, nil),
                  let identifier = CGImageSourceGetType(imageSource) else { throw DocumentError.unreadable }
            type = identifier as String
            guard UTType(type)?.conforms(to: .image) == true else { throw DocumentError.unsupported }
            guard let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2600
            ] as CFDictionary) else { throw DocumentError.unreadable }
            pages = 1
            progress(0, pages)
            let recognized = try? recognize(image)
            let pageText = recognized ?? ""
            contents.append(pageText)
            if let result = try? await model.read(image: image, text: pageText) { modelEvidence.append(result) }
            try Task.checkCancellation()
            guard recognized != nil || !modelEvidence.isEmpty else { throw DocumentError.unreadable }
            progress(1, pages)
        }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let attachment = Attachment(name: document.name, mediaType: type, sha256: hash,
                                    source: document.source, size: data.count)
        return ExtractedDocument(attachment: attachment, pages: pages, text: contents.joined(separator: "\n—\n"),
                                 isPDF: isPDF, modelEvidence: modelEvidence)
    }

    private func render(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .cropBox).size
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = 2600 / max(bounds.width, bounds.height)
        return page.thumbnail(of: CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale)),
                              for: .cropBox).cgImage
    }

    private func recognize(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let supported = try request.supportedRecognitionLanguages()
        let preferred = ["es-ES", "en-US"].filter(supported.contains)
        if !preferred.isEmpty { request.recognitionLanguages = preferred }
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        var rows: [[VNRecognizedTextObservation]] = []
        for observation in observations {
            if let previous = rows.last?.first,
               abs(previous.boundingBox.midY - observation.boundingBox.midY) < min(previous.boundingBox.height, observation.boundingBox.height) * 0.55 {
                rows[rows.count - 1].append(observation)
            } else {
                rows.append([observation])
            }
        }
        return rows.map { row in
            row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: " ")
        }.joined(separator: "\n")
    }
}

struct PDFPreview: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(data: data)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

package struct DocumentPreview: View {
    let data: Data
    let isPDF: Bool

    package init(data: Data, isPDF: Bool) {
        self.data = data
        self.isPDF = isPDF
    }

    package var body: some View {
        if isPDF {
            PDFPreview(data: data)
                .frame(height: 340)
                .accessibilityLabel(tr("Documento original"))
        } else if let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1800
                  ] as CFDictionary) {
            NavigationLink {
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: UIImage(cgImage: image))
                        .resizable()
                        .scaledToFit()
                        .frame(width: 850)
                        .accessibilityLabel(tr("Documento original"))
                }
                .navigationTitle(tr("Documento original"))
            } label: {
                Image(uiImage: UIImage(cgImage: image))
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 300)
                    .accessibilityLabel(tr("Ampliar documento original"))
            }
        }
    }
}

#endif
