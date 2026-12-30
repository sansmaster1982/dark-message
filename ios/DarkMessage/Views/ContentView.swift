import SwiftUI

struct ContentView: View {

    @EnvironmentObject var chatStore: ChatStore
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject private var incomingFiles: IncomingFilesStore
    @Environment(\.scenePhase) private var scenePhase
    @Binding var pendingURLs: [URL]

    // SceneStorage (not State) so the selected tab survives the full view-tree
    // rebuild DarkMessageApp performs via .id(settings.language) when the user
    // switches language in Settings (otherwise the app would jump to Chats).
    @SceneStorage("selected_tab") private var selectedTab: Int = 0
    @State private var showOnboarding = false
    @State private var showTutorial = false
    @State private var pendingFileURL: URL?
    @State private var pendingEncryptFileURL: URL?
    @State private var showIncomingFiles = false
    /// Payload of an incoming "darkmessage://" deep link, handed to ChatsView,
    /// which asks for the PIN and for confirmation. Nothing is ever saved here.
    @State private var pendingQR: ParsedQR?
    @State private var qrAlertMessage: String?

    var body: some View {
        ZStack {
            TabView(selection: $selectedTab) {
                ChatsView(pendingQR: $pendingQR)
                    .tabItem {
                        Label(
                            L("nav_chats"),
                            systemImage: "bubble.left.and.bubble.right"
                        )
                    }
                    .tag(0)

                EncryptView(pendingFileURL: $pendingEncryptFileURL)
                    .tabItem {
                        Label(
                            L("nav_encrypt"),
                            systemImage: "lock"
                        )
                    }
                    .tag(1)

                DecryptView(pendingFileURL: $pendingFileURL)
                    .tabItem {
                        Label(
                            L("nav_decrypt"),
                            systemImage: "lock.open"
                        )
                    }
                    .tag(2)

                SettingsView()
                    .tabItem {
                        Label(
                            L("nav_settings"),
                            systemImage: "gearshape"
                        )
                    }
                    .tag(3)
            }
            .tint(AppTheme.primary)
            .safeAreaInset(edge: .top, spacing: 0) {
                if !incomingFiles.files.isEmpty {
                    Button {
                        showIncomingFiles = true
                    } label: {
                        Label(String(format: L("incoming_banner"), incomingFiles.files.count), systemImage: "tray.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .background(AppTheme.surface)
                }
            }

            if showTutorial {
                TutorialOverlay(
                    currentTab: $selectedTab,
                    isPresented: $showTutorial
                )
            }
        }
        .onAppear {
            configureTabBarAppearance()
            if !settings.onboardingCompleted {
                showOnboarding = true
            }
            incomingFiles.reload()
            handlePendingURLs()
            presentIncomingFiles()
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                settings.onboardingCompleted = true
                showOnboarding = false
                if !settings.tutorialCompleted {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        showTutorial = true
                    }
                }
            }
        }
        .sheet(isPresented: $showIncomingFiles) {
            IncomingFilesView { entry, decrypt in
                selectIncoming(entry, decrypt: decrypt)
            }
            .environmentObject(incomingFiles)
        }
        .onChange(of: pendingURLs) { _, _ in handlePendingURLs() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                incomingFiles.reload()
                presentIncomingFiles()
            }
        }
        .onChange(of: incomingFiles.files.map(\.id)) { old, new in
            if !Set(new).subtracting(Set(old)).isEmpty { presentIncomingFiles() }
        }
        .onChange(of: showOnboarding) { _, shown in
            if !shown { presentIncomingFiles() }
        }
        .alert(
            qrAlertMessage ?? "",
            isPresented: Binding(
                get: { qrAlertMessage != nil },
                set: { if !$0 { qrAlertMessage = nil } }
            )
        ) {
            Button(L("qr_done")) {
                qrAlertMessage = nil
            }
        }
    }

    private func handlePendingURLs() {
        let urls = pendingURLs
        pendingURLs.removeAll()
        for url in urls where url.absoluteString.lowercased().hasPrefix(QRChatCodec.urlScheme + ":") {
            handleIncomingQR(url.absoluteString)
        }
    }

    private func presentIncomingFiles() {
        guard !showOnboarding, !showTutorial, pendingQR == nil else { return }
        if incomingFiles.files.count == 1, let entry = incomingFiles.files.first,
           entry.item.openForDecryption {
            // Preserve existing Files > Open in Dark Message behavior.
            selectIncoming(entry, decrypt: true)
        } else if !incomingFiles.files.isEmpty {
            showIncomingFiles = true
        }
    }

    private func selectIncoming(_ entry: IncomingFilesStore.Entry, decrypt: Bool) {
        guard decrypt || entry.item.byteCount <= SharedImportInbox.maximumPlaintextBytes else {
            incomingFiles.errorMessage = L("incoming_plaintext_too_large")
            showIncomingFiles = true
            return
        }
        do {
            let url = try incomingFiles.take(entry)
            showIncomingFiles = false
            if decrypt {
                pendingFileURL = url
                selectedTab = 2
            } else {
                pendingEncryptFileURL = url
                selectedTab = 1
            }
        } catch {
            incomingFiles.errorMessage = L("incoming_import_failed")
        }
    }

    private func handleIncomingQR(_ text: String) {
        switch QRChatCodec.parse(text) {
        case .success(let parsed):
            pendingQR = parsed
            selectedTab = 0  // Chats presents the PIN step
        case .failure(let error):
            switch error {
            case .unsupportedVersion:
                qrAlertMessage = L("qr_error_version")
            default:
                qrAlertMessage = L("qr_error_malformed")
            }
        }
    }

    private func configureTabBarAppearance() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(AppTheme.surface)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}
