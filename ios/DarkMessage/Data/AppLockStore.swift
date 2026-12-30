import SwiftUI
import LocalAuthentication

/// The device owns biometric templates and the fallback passcode. Dark Message
/// never collects or stores either. This is an optional application access gate.
@MainActor
final class AppLockStore: ObservableObject {
    static let enabledKey = "app_lock_enabled"

    @Published private(set) var isEnabled: Bool
    @Published private(set) var isUnlocked: Bool
    @Published private(set) var isAuthenticating = false
    @Published private(set) var errorMessage: String?

    private let defaults: UserDefaults
    private var activeContext: LAContext?
    private var requestID = UUID()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let enabled = defaults.bool(forKey: Self.enabledKey)
        isEnabled = enabled
        isUnlocked = !enabled
    }

    func unlock() async {
        guard isEnabled, !isUnlocked, !isAuthenticating else { return }
        if await authenticate(reason: L("app_lock_reason")) {
            isUnlocked = true
        }
    }

    func setEnabled(_ enabled: Bool) async {
        guard enabled != isEnabled, !isAuthenticating else { return }
        // Enabling proves there is a device credential; disabling also requires
        // authentication even when an already-unlocked settings screen is open.
        guard await authenticate(reason: L("app_lock_settings_reason")) else { return }
        defaults.set(enabled, forKey: Self.enabledKey)
        isEnabled = enabled
        isUnlocked = true
    }

    func lock() {
        requestID = UUID()
        activeContext?.invalidate()
        activeContext = nil
        isAuthenticating = false
        isUnlocked = !isEnabled
        errorMessage = nil
    }

    func clearError() { errorMessage = nil }

    private func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = L("cancel")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            errorMessage = L("app_lock_unavailable")
            return false
        }
        let thisRequest = UUID()
        requestID = thisRequest
        activeContext = context
        isAuthenticating = true
        errorMessage = nil
        do {
            let accepted = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: reason
            )
            guard requestID == thisRequest else { return false }
            activeContext = nil
            isAuthenticating = false
            context.invalidate()
            return accepted
        } catch {
            guard requestID == thisRequest else { return false }
            activeContext = nil
            isAuthenticating = false
            context.invalidate()
            let code = (error as? LAError)?.code
            if code != .userCancel && code != .appCancel && code != .systemCancel {
                errorMessage = L("app_lock_failed")
            }
            return false
        }
    }
}
