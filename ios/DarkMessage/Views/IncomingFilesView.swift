import SwiftUI

struct IncomingFilesView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var incoming: IncomingFilesStore
    let onSelect: (IncomingFilesStore.Entry, Bool) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(L("incoming_hint"))
                        .font(.callout)
                        .foregroundStyle(AppTheme.onSurfaceVariant)
                }
                ForEach(incoming.files) { entry in
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.item.fileName).font(.headline).lineLimit(3)
                                Text(ByteCountFormatter.string(fromByteCount: Int64(entry.item.byteCount), countStyle: .file))
                                    .font(.caption).foregroundStyle(AppTheme.onSurfaceVariant)
                            }
                        } icon: {
                            Image(systemName: "doc")
                                .foregroundStyle(AppTheme.primary)
                        }
                        Button {
                            onSelect(entry, false)
                        } label: {
                            Label(L("incoming_encrypt"), systemImage: "lock")
                        }
                        Button {
                            onSelect(entry, true)
                        } label: {
                            Label(L("incoming_decrypt"), systemImage: "lock.open")
                        }
                        Button(role: .destructive) {
                            incoming.discard(entry)
                        } label: {
                            Label(L("incoming_remove"), systemImage: "trash")
                        }
                    }
                }
                if incoming.files.isEmpty {
                    ContentUnavailableView(L("incoming_empty"), systemImage: "tray")
                }
                if let error = incoming.errorMessage {
                    Text(error).font(.callout).foregroundStyle(AppTheme.error)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle(L("incoming_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("qr_done")) { dismiss() }
                }
            }
        }
        .tint(AppTheme.primary)
    }
}
