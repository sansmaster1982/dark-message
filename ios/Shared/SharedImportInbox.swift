import Foundation

/// File transport between the share extension and the containing app. No chat
/// keys or plaintext previews are shared with the extension. Each import is an
/// independent atomic directory; a manifest becomes visible only after copying.
struct SharedImportInbox {
    static let appGroup = "group.com.darkmessage.ios"
    static let maximumPlaintextBytes = 32 * 1024 * 1024
    // New share imports accept a complete encrypted envelope, including its
    // existing header/name overhead. Plaintext encryption has a separate cap.
    static let maximumTransportBytes = 64 * 1024 * 1024
    static let maximumQueueBytes = 64 * 1024 * 1024
    static let maximumItems = 8
    static let lifetime: TimeInterval = 24 * 60 * 60

    let root: URL
    let maximumPayloadBytes: Int
    let maximumStoredBytes: Int
    private let manager = FileManager.default

    init(root: URL,
         maximumPayloadBytes: Int = SharedImportInbox.maximumTransportBytes,
         maximumStoredBytes: Int = SharedImportInbox.maximumQueueBytes) {
        self.root = root
        self.maximumPayloadBytes = maximumPayloadBytes
        self.maximumStoredBytes = maximumStoredBytes
    }

    struct Item: Codable, Identifiable, Equatable {
        let id: UUID
        let fileName: String
        let createdAt: Date
        let byteCount: Int
        /// Only file-open routes set this; a share sheet always asks what to do.
        let openForDecryption: Bool
    }

    enum InboxError: Error {
        case unavailable, unsupportedFile, tooLarge, full, invalidItem
    }

    static func shared() throws -> SharedImportInbox {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroup
        ) else { throw InboxError.unavailable }
        return SharedImportInbox(root: container.appendingPathComponent("IncomingFiles", isDirectory: true))
    }

    static func local() -> SharedImportInbox {
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return SharedImportInbox(root: cache.appendingPathComponent("IncomingFiles", isDirectory: true))
    }

    /// Preserve the pre-existing Open in Dark Message document path: its files
    /// are staged with bounded streaming I/O, but no new share-feature size cap.
    static func legacyFileOpen() -> SharedImportInbox {
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return SharedImportInbox(root: cache.appendingPathComponent("LegacyIncomingFiles", isDirectory: true),
                                 maximumPayloadBytes: Int.max, maximumStoredBytes: Int.max)
    }

    @discardableResult
    func stage(_ source: URL, preferredName: String? = nil, openForDecryption: Bool = false) throws -> Item {
        guard source.isFileURL else { throw InboxError.unsupportedFile }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw InboxError.unsupportedFile
        }
        if let size = values.fileSize, size > maximumPayloadBytes { throw InboxError.tooLarge }
        try prepareRoot()
        return try coordinatedWrite {
            try removeExpiredUncoordinated()
            let current = try itemsUncoordinated()
            guard current.count < Self.maximumItems else { throw InboxError.full }
            let available = maximumStoredBytes - current.reduce(0) { $0 + $1.byteCount }
            guard available > 0 else { throw InboxError.full }

            let id = UUID()
            let name = Self.safeName(preferredName ?? source.lastPathComponent)
            let staging = root.appendingPathComponent(".\(id.uuidString)", isDirectory: true)
            let destination = root.appendingPathComponent(id.uuidString, isDirectory: true)
            try manager.createDirectory(at: staging, withIntermediateDirectories: false,
                                        attributes: [.protectionKey: FileProtectionType.complete])
            do {
                let payload = staging.appendingPathComponent(name)
                let size = try copyBounded(source, to: payload, limit: min(maximumPayloadBytes, available))
                let item = Item(id: id, fileName: name, createdAt: Date(), byteCount: size,
                                openForDecryption: openForDecryption)
                try JSONEncoder().encode(item).write(
                    to: staging.appendingPathComponent("metadata.json"),
                    options: [.atomic, .completeFileProtection]
                )
                try manager.moveItem(at: staging, to: destination)
                return item
            } catch {
                try? manager.removeItem(at: staging)
                throw error
            }
        }
    }

    func items() throws -> [Item] {
        try prepareRoot()
        return try coordinatedWrite {
            try removeExpiredUncoordinated()
            return try itemsUncoordinated().sorted { $0.createdAt < $1.createdAt }
        }
    }

    /// Make app-private working bytes without consuming the original. The app
    /// removes the queue entry only after successful processing; locking or
    /// cancelling can therefore return an untouched item to the inbox.
    func prepareForProcessing(_ item: Item) throws -> URL {
        try prepareRoot()
        return try coordinatedWrite {
            guard let actual = try itemsUncoordinated().first(where: { $0.id == item.id }),
                  actual == item else { throw InboxError.invalidItem }
            let parent = FileManager.default.temporaryDirectory
                .appendingPathComponent("SelectedImports", isDirectory: true)
            try manager.createDirectory(at: parent, withIntermediateDirectories: true,
                                        attributes: [.protectionKey: FileProtectionType.complete])
            let output = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: output, withIntermediateDirectories: false,
                                        attributes: [.protectionKey: FileProtectionType.complete])
            let url = output.appendingPathComponent(item.fileName)
            do {
                _ = try copyBounded(fileURL(for: item), to: url, limit: maximumPayloadBytes)
                return url
            } catch {
                try? manager.removeItem(at: output)
                throw error
            }
        }
    }

    func remove(_ item: Item) throws {
        try prepareRoot()
        try coordinatedWrite {
            try manager.removeItem(at: directory(for: item))
        }
    }

    static func discardSelected(_ url: URL?) {
        guard let url else { return }
        let selected = FileManager.default.temporaryDirectory
            .appendingPathComponent("SelectedImports", isDirectory: true).standardizedFileURL
        let parent = url.deletingLastPathComponent().standardizedFileURL
        guard parent.deletingLastPathComponent() == selected,
              UUID(uuidString: parent.lastPathComponent) != nil else { return }
        try? FileManager.default.removeItem(at: parent)
    }

    static func removeExpiredSelected() {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("SelectedImports", isDirectory: true)
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: parent, includingPropertiesForKeys: [.creationDateKey]
        ) else { return }
        for child in children {
            guard let created = try? child.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  Date().timeIntervalSince(created) > lifetime else { continue }
            try? FileManager.default.removeItem(at: child)
        }
    }

    static func safeName(_ proposed: String) -> String {
        let base = proposed.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/").last.map(String.init) ?? "file"
        let filtered = String(base.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = filtered.isEmpty || filtered == "." || filtered == ".." ? "file" : filtered
        // metadata.json is reserved for the queue manifest.
        if name.lowercased() == "metadata.json" { return "shared-metadata.json" }
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        let suffix = ext.isEmpty ? "" : "." + truncateUTF8(ext, maximumBytes: 32)
        return truncateUTF8(stem, maximumBytes: 180) + suffix
    }

    private static func truncateUTF8(_ text: String, maximumBytes: Int) -> String {
        var value = ""
        for character in text {
            guard value.utf8.count + String(character).utf8.count <= maximumBytes else { break }
            value.append(character)
        }
        return value.isEmpty ? "file" : value
    }

    private func directory(for item: Item) -> URL {
        root.appendingPathComponent(item.id.uuidString, isDirectory: true)
    }

    private func fileURL(for item: Item) -> URL {
        directory(for: item).appendingPathComponent(item.fileName)
    }

    private func prepareRoot() throws {
        try manager.createDirectory(at: root, withIntermediateDirectories: true,
                                    attributes: [.protectionKey: FileProtectionType.complete])
        var rootURL = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try rootURL.setResourceValues(values)
    }

    private func itemsUncoordinated() throws -> [Item] {
        try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .compactMap { directory in
                guard UUID(uuidString: directory.lastPathComponent) != nil,
                      let data = try? Data(contentsOf: directory.appendingPathComponent("metadata.json")),
                      let item = try? JSONDecoder().decode(Item.self, from: data),
                      item.id.uuidString == directory.lastPathComponent,
                      item.fileName == Self.safeName(item.fileName),
                      item.byteCount >= 0, item.byteCount <= maximumPayloadBytes,
                      let values = try? fileURL(for: item).resourceValues(
                        forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
                      ), values.isRegularFile == true, values.isSymbolicLink != true,
                      values.fileSize == item.byteCount else { return nil }
                return item
            }
    }

    private func removeExpiredUncoordinated() throws {
        let children = try manager.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.creationDateKey]
        )
        for child in children {
            let created = try child.resourceValues(forKeys: [.creationDateKey]).creationDate ?? .distantPast
            if Date().timeIntervalSince(created) > Self.lifetime {
                try manager.removeItem(at: child)
            }
        }
    }

    private func copyBounded(_ source: URL, to destination: URL, limit: Int) throws -> Int {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard manager.createFile(atPath: destination.path, contents: nil,
                                 attributes: [.protectionKey: FileProtectionType.complete]) else {
            throw InboxError.unavailable
        }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        var copied = 0
        while let chunk = try input.read(upToCount: 64 * 1024), !chunk.isEmpty {
            guard chunk.count <= limit - copied else { throw InboxError.tooLarge }
            try output.write(contentsOf: chunk)
            copied += chunk.count
        }
        return copied
    }

    private func coordinatedWrite<T>(_ operation: () throws -> T) throws -> T {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<T, Error>?
        coordinator.coordinate(writingItemAt: root, options: .forReplacing,
                               error: &coordinationError) { _ in
            result = Result { try operation() }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw InboxError.unavailable }
        return try result.get()
    }
}
