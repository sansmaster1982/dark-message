import SwiftUI

@MainActor
final class IncomingFilesStore: ObservableObject {
    struct Entry: Identifiable {
        let item: SharedImportInbox.Item
        let inbox: SharedImportInbox
        var id: UUID { item.id }
    }

    @Published private(set) var files: [Entry] = []
    @Published var errorMessage: String?
    private var selections: [URL: Entry] = [:]

    func receive(_ url: URL) async throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try await Task.detached(priority: .userInitiated) {
            try SharedImportInbox.legacyFileOpen().stage(url, openForDecryption: true)
        }.value
        reload()
    }

    func reload() {
        errorMessage = nil
        SharedImportInbox.removeExpiredSelected()
        let inboxes = [SharedImportInbox.local(), SharedImportInbox.legacyFileOpen(), try? SharedImportInbox.shared()].compactMap { $0 }
        var loaded: [Entry] = []
        for inbox in inboxes {
            do {
                loaded += try inbox.items().map { Entry(item: $0, inbox: inbox) }
            } catch {
                // A locked device can temporarily deny complete-protection
                // files. Retry when the containing app becomes active again.
                errorMessage = L("incoming_import_failed")
            }
        }
        let selectedIDs = Set(selections.values.map(\.id))
        files = loaded.filter { !selectedIDs.contains($0.id) }
            .sorted { $0.item.createdAt < $1.item.createdAt }
    }

    func take(_ entry: Entry) throws -> URL {
        let url = try entry.inbox.prepareForProcessing(entry.item)
        selections[url] = entry
        reload()
        return url
    }

    func complete(_ url: URL?) {
        guard let url, let entry = selections.removeValue(forKey: url) else { return }
        do { try entry.inbox.remove(entry.item) }
        catch { errorMessage = L("incoming_import_failed") }
        reload()
    }

    func returnSelection(_ url: URL?) {
        guard let url, selections.removeValue(forKey: url) != nil else { return }
        SharedImportInbox.discardSelected(url)
        reload()
    }

    func returnSelections() {
        for url in selections.keys { SharedImportInbox.discardSelected(url) }
        selections.removeAll()
        // The protected view will reload after the next successful unlock.
    }

    func discard(_ entry: Entry) {
        do {
            try entry.inbox.remove(entry.item)
            reload()
        } catch {
            errorMessage = L("incoming_import_failed")
        }
    }
}
