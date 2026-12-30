import XCTest
@testable import DarkMessage

@MainActor
final class AppLockStartupTests: XCTestCase {
    func testEnabledLockStartsClosedAndStaysClosedOnLock() {
        let suite = "AppLockStartupTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: AppLockStore.enabledKey)
        let lock = AppLockStore(defaults: defaults)
        XCTAssertTrue(lock.isEnabled)
        XCTAssertFalse(lock.isUnlocked)
        lock.lock()
        XCTAssertFalse(lock.isUnlocked)
        XCTAssertFalse(lock.isAuthenticating)
    }

    func testFreshInstallRemainsOptIn() {
        let suite = "AppLockStartupTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let lock = AppLockStore(defaults: defaults)
        XCTAssertFalse(lock.isEnabled)
        XCTAssertTrue(lock.isUnlocked)
        lock.lock()
        XCTAssertTrue(lock.isUnlocked)
    }
}
