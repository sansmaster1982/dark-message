import UIKit
import SwiftUI
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }
        let model = ShareImportModel(providers: providers)
        let host = UIHostingController(rootView: ShareImportView(
            model: model,
            onCancel: { [weak self] in
                self?.extensionContext?.cancelRequest(withError: NSError(
                    domain: NSCocoaErrorDomain, code: NSUserCancelledError
                ))
            },
            onDone: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            }
        ))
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

@MainActor
private final class ShareImportModel: ObservableObject {
    @Published private(set) var isWorking = false
    @Published private(set) var isComplete = false
    @Published private(set) var completedCount = 0
    @Published private(set) var error: String?
    let providers: [NSItemProvider]

    init(providers: [NSItemProvider]) { self.providers = providers }

    var canImport: Bool {
        !providers.isEmpty && providers.count <= SharedImportInbox.maximumItems && !isWorking
    }

    func importFiles() async {
        guard canImport, !isComplete else { return }
        isWorking = true
        error = nil
        var imported: [SharedImportInbox.Item] = []
        do {
            let inbox = try SharedImportInbox.shared()
            do {
                for provider in providers {
                    let item = try await Self.stage(provider, in: inbox)
                    imported.append(item)
                    completedCount = imported.count
                }
                isComplete = true
            } catch {
                // A failed batch must not quietly import only half a selection.
                for item in imported { try? inbox.remove(item) }
                completedCount = 0
                throw error
            }
        } catch SharedImportInbox.InboxError.tooLarge {
            self.error = extensionL("share_too_large")
        } catch SharedImportInbox.InboxError.full {
            self.error = extensionL("share_inbox_full")
        } catch SharedImportInbox.InboxError.unavailable {
            self.error = extensionL("share_unavailable")
        } catch {
            self.error = extensionL("share_failed")
        }
        isWorking = false
    }

    /// Copy inside the provider callback: the URL ceases to be valid as soon as
    /// that callback returns. Never return a provider temporary URL to a Task.
    private static func stage(_ provider: NSItemProvider, in inbox: SharedImportInbox) async throws -> SharedImportInbox.Item {
        if let type = provider.registeredTypeIdentifiers.first(where: {
            guard let type = UTType($0) else { return false }
            return (type.conforms(to: .data) || type.conforms(to: .content))
                && !type.conforms(to: .url)
        }) {
            return try await withCheckedThrowingContinuation { continuation in
                provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                    guard let url else {
                        continuation.resume(throwing: error ?? SharedImportInbox.InboxError.unsupportedFile)
                        return
                    }
                    do {
                        let item = try inbox.stage(url, preferredName: Self.fileName(provider, url: url))
                        continuation.resume(returning: item)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            return try await withCheckedThrowingContinuation { continuation in
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { object, error in
                    guard let url = object as? URL, url.isFileURL else {
                        continuation.resume(throwing: error ?? SharedImportInbox.InboxError.unsupportedFile)
                        return
                    }
                    do {
                        let item = try inbox.stage(url, preferredName: Self.fileName(provider, url: url))
                        continuation.resume(returning: item)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
        throw SharedImportInbox.InboxError.unsupportedFile
    }

    nonisolated private static func fileName(_ provider: NSItemProvider, url: URL) -> String {
        guard var name = provider.suggestedName, !name.isEmpty else { return url.lastPathComponent }
        if (name as NSString).pathExtension.isEmpty, !url.pathExtension.isEmpty {
            name += "." + url.pathExtension
        }
        return name
    }
}

private struct ShareImportView: View {
    @ObservedObject var model: ShareImportModel
    let onCancel: () -> Void
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: model.isComplete ? "checkmark.circle" : "tray.and.arrow.down")
                        .font(.largeTitle)
                        .foregroundStyle(SharePalette.accent)
                        .accessibilityHidden(true)
                    Text(extensionL(model.isComplete ? "share_saved" : "share_title"))
                        .font(.title2.bold())
                    Text(extensionL(model.isComplete ? "share_next_step" : "share_hint"))
                        .font(.body)
                        .foregroundStyle(.secondary)
                    Text(String(format: extensionL("share_count"), model.providers.count))
                        .font(.headline)
                    if model.isWorking {
                        ProgressView(value: Double(model.completedCount), total: Double(model.providers.count))
                        Text(extensionL("share_importing")).font(.callout)
                    }
                    if model.providers.count > SharedImportInbox.maximumItems {
                        Text(extensionL("share_too_many")).foregroundStyle(.red)
                    }
                    if let error = model.error {
                        Text(error).font(.callout).foregroundStyle(.red)
                    }
                    if model.isComplete {
                        Button(extensionL("share_done"), action: onDone)
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(SharePalette.onAccent)
                    } else {
                        Button(extensionL("share_import")) {
                            Task { await model.importFiles() }
                        }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(SharePalette.onAccent)
                        .disabled(!model.canImport)
                    }
                }
                .padding(24)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Dark Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !model.isComplete {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(extensionL("share_cancel"), action: onCancel)
                            .disabled(model.isWorking)
                    }
                }
            }
        }
        .tint(SharePalette.accent)
        .interactiveDismissDisabled(model.isWorking)
    }
}

private func extensionL(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

private enum SharePalette {
    static let accent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 231 / 255, green: 161 / 255, blue: 127 / 255, alpha: 1)
            : UIColor(red: 169 / 255, green: 81 / 255, blue: 50 / 255, alpha: 1)
    })
    static let onAccent = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 22 / 255, green: 25 / 255, blue: 28 / 255, alpha: 1)
            : .white
    })
}
