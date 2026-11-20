#if os(iOS)
import SmallBillImport
import SwiftUI
import VisionKit

struct DocumentScanner: UIViewControllerRepresentable {
    let completion: (Result<CapturedDocument, Error>?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        let completion: (Result<CapturedDocument, Error>?) -> Void

        init(completion: @escaping (Result<CapturedDocument, Error>?) -> Void) { self.completion = completion }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { completion(nil) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            completion(.failure(DocumentError.unreadable))
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount > 0, scan.pageCount <= CapturedDocument.maximumPages else {
                completion(.failure(DocumentError.tooManyPages))
                return
            }
            let data: Data?
            if scan.pageCount == 1 {
                data = scan.imageOfPage(at: 0).jpegData(compressionQuality: 0.82)
            } else {
                let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
                data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { renderer in
                    for index in 0..<scan.pageCount {
                        autoreleasepool {
                            let image = scan.imageOfPage(at: index)
                            let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
                            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                            renderer.beginPage()
                            image.draw(in: CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                                                  width: size.width, height: size.height))
                        }
                    }
                }
            }
            guard let data else { completion(.failure(DocumentError.unreadable)); return }
            let name = scan.pageCount == 1 ? "Escaneo.jpg" : "Escaneo.pdf"
            completion(.success(CapturedDocument(data: data, name: name, source: .camera)))
        }
    }
}
#endif
