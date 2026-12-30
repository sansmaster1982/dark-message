import SwiftUI
import UIKit

/// Owns incoming routes outside the protected view tree. Shared files arriving
/// while locked are staged and offered only after authentication.
struct AppAccessView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var appLock: AppLockStore
    @EnvironmentObject private var settings: SettingsStore
    @StateObject private var incomingFiles = IncomingFilesStore()
    @State private var pendingURLs: [URL] = []
    @State private var importError: String?
    @State private var attemptedInitialUnlock = false
    @State private var unlockAfterBackground = false

    var body: some View {
        Group {
            if appLock.isUnlocked {
                ContentView(pendingURLs: $pendingURLs)
                    .environmentObject(incomingFiles)
                    .id(settings.language)
            } else {
                lockScreen
            }
        }
        .background(AppTheme.background.ignoresSafeArea())
        .background {
            PrivacyWindow(
                isVisible: appLock.isEnabled && scenePhase != .active && !appLock.isAuthenticating
            )
        }
        .task {
            if scenePhase == .active, !attemptedInitialUnlock {
                attemptedInitialUnlock = true
                await appLock.unlock()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                if appLock.isEnabled { incomingFiles.returnSelections() }
                appLock.lock()
                unlockAfterBackground = true
            case .active:
                // LAContext itself can trigger inactive/active. A cancelled
                // prompt stays cancelled until the user taps Unlock again.
                if unlockAfterBackground || !attemptedInitialUnlock {
                    unlockAfterBackground = false
                    attemptedInitialUnlock = true
                    Task { await appLock.unlock() }
                }
            default:
                break
            }
        }
        .onOpenURL { url in
            if url.isFileURL {
                Task {
                    do {
                        try await incomingFiles.receive(url)
                    } catch {
                        importError = L("incoming_import_failed")
                    }
                }
            } else {
                // Preserve the bytes of QR links for the existing parser.
                pendingURLs.append(url)
            }
        }
        .alert(L("incoming_title"), isPresented: Binding(
            get: { importError != nil && appLock.isUnlocked },
            set: { if !$0 { importError = nil } }
        )) {
            Button(L("qr_done")) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
    }

    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(.largeTitle, design: .rounded))
                .foregroundStyle(AppTheme.primary)
                .accessibilityHidden(true)
            Text("Dark Message")
                .font(AppTheme.displayFont)
            Text(L("app_lock_screen_hint"))
                .font(.body)
                .foregroundStyle(AppTheme.onSurfaceVariant)
            if let error = appLock.errorMessage {
                Text(error).font(.callout).foregroundStyle(AppTheme.error)
            }
            Button {
                Task { await appLock.unlock() }
            } label: {
                HStack {
                    if appLock.isAuthenticating { ProgressView() }
                    Text(L("app_lock_unlock"))
                }
            }
            .buttonStyle(DarkMessageButtonStyle())
            .disabled(appLock.isAuthenticating)
            .accessibilityIdentifier("app_lock_unlock")
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: 520, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.background.ignoresSafeArea())
    }
}

/// A non-key window covers modal sheets as well as the root in the app switcher.
private struct PrivacyWindow: UIViewRepresentable {
    let isVisible: Bool

    func makeUIView(context: Context) -> UIView { UIView(frame: .zero) }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.update(visible: isVisible, source: uiView)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.window?.isHidden = true
        coordinator.window = nil
    }

    @MainActor
    final class Coordinator {
        var window: UIWindow?

        func update(visible: Bool, source: UIView) {
            guard visible else {
                window?.isHidden = true
                return
            }
            guard let scene = source.window?.windowScene ?? UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first else { return }
            if window == nil {
                let cover = UIWindow(windowScene: scene)
                cover.windowLevel = .alert + 1
                cover.isUserInteractionEnabled = false
                cover.rootViewController = UIHostingController(rootView:
                    ZStack {
                        AppTheme.background.ignoresSafeArea()
                        Label("Dark Message", systemImage: "lock.fill")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(AppTheme.onSurface)
                    }
                )
                window = cover
            }
            window?.isHidden = false
        }
    }
}
