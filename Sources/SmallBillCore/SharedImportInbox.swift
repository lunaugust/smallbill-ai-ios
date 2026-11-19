import Foundation

public enum SharedImportError: Error {
    case unavailable, unsupported, multipleDocuments, tooLarge, empty
}

public struct SharedImportInbox: Sendable {
    public struct Entry: Identifiable, Hashable, Sendable {
        public let id: UUID
        public let url: URL
        public let received: Date

        public var name: String { url.lastPathComponent }
    }

    public static let maximumBytes = 20 * 1024 * 1024
    let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    #if os(iOS)
    public static func current(bundle: Bundle = .main) throws -> Self {
        Self(directory: try groupContainer(bundle: bundle).appending(path: "SharedImports", directoryHint: .isDirectory))
    }

    package static func groupContainer(bundle: Bundle = .main) throws -> URL {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: try groupIdentifier(bundle: bundle)
        ) else { throw SharedImportError.unavailable }
        return container
    }

    package static func groupIdentifier(bundle: Bundle = .main) throws -> String {
        guard let bundleID = bundle.bundleIdentifier else { throw SharedImportError.unavailable }
        // iLoader appends the signing team to the app ID and provisions group.<signed app ID>.
        let parentID: String
        if bundle.object(forInfoDictionaryKey: "NSExtension") != nil,
           let separator = bundleID.lastIndex(of: ".") {
            parentID = String(bundleID[..<separator])
        } else {
            parentID = bundleID
        }
        return "group." + parentID
    }
    #endif

    public static func read(_ fileURL: URL) throws -> Data {
        let source = try FileHandle(forReadingFrom: fileURL)
        defer { try? source.close() }
        guard try source.seekToEnd() <= maximumBytes else { throw SharedImportError.tooLarge }
        try source.seek(toOffset: 0)
        let data = try source.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count <= maximumBytes else { throw SharedImportError.tooLarge }
        guard !data.isEmpty else { throw SharedImportError.empty }
        return data
    }

    public func enqueue(_ data: Data, named name: String) throws {
        guard data.count <= Self.maximumBytes else { throw SharedImportError.tooLarge }
        guard !data.isEmpty else { throw SharedImportError.empty }
        let files = FileManager.default
        var root = directory
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        #if os(iOS)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try root.setResourceValues(attributes)
        #endif

        let id = UUID().uuidString
        let staged = root.appending(path: "." + id, directoryHint: .isDirectory)
        try files.createDirectory(at: staged, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staged) }

        let component = URL(fileURLWithPath: name).lastPathComponent
        let safeName = component.hasPrefix(".") || component.isEmpty || component.utf8.count > 240 || component.contains("\0")
            ? "Documento" : component
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        try data.write(to: staged.appending(path: safeName), options: options)
        try files.moveItem(at: staged, to: folder(for: id))
    }

    public func entries() throws -> [Entry] {
        let files = FileManager.default
        guard files.fileExists(atPath: directory.path) else { return [] }
        let folders = try files.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: [.skipsHiddenFiles])
        return try folders.compactMap { folder -> Entry? in
            guard let id = UUID(uuidString: folder.lastPathComponent) else { return nil }
            let values = try folder.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey])
            guard values.isDirectory == true,
                  let file = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                           options: [.skipsHiddenFiles]).first else { return nil }
            return Entry(id: id, url: file, received: values.contentModificationDate ?? .distantPast)
        }.sorted { ($0.received, $0.id.uuidString) < ($1.received, $1.id.uuidString) }
    }

    public func remove(_ id: UUID) throws {
        let url = folder(for: id.uuidString)
        do { try FileManager.default.removeItem(at: url) }
        catch CocoaError.fileNoSuchFile {}
    }

    public func removeAll() throws {
        do { try FileManager.default.removeItem(at: directory) }
        catch CocoaError.fileNoSuchFile {}
    }

    private func folder(for id: String) -> URL {
        directory.appending(path: id, directoryHint: .isDirectory)
    }
}
