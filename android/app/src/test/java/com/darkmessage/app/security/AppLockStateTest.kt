package com.darkmessage.app.security

import org.junit.Assert.*
import org.junit.Test

class AppLockStateTest {
    private class MemoryPreferences(var value: Boolean = false, var writable: Boolean = true) : AppLockPreferences {
        override fun enabled() = value
        override fun writeEnabled(enabled: Boolean): Boolean {
            if (writable) value = enabled
            return writable
        }
    }

    @Test fun enabledLockStartsLockedOnNewProcess() {
        val state = AppLockState(MemoryPreferences(true))
        assertTrue(state.enabled.value)
        assertFalse(state.unlocked.value)
    }

    @Test fun cancelledEnrollmentDoesNotEnableTheSetting() {
        val preferences = MemoryPreferences()
        val state = AppLockState(preferences)
        state.beginAuthentication(AppLockState.Action.ENABLE)
        state.authenticationFailed("cancelled")
        assertFalse(state.enabled.value)
        assertFalse(preferences.value)
    }

    @Test fun cannotUnlockWithoutAnAuthenticationRequest() {
        val state = AppLockState(MemoryPreferences(true))
        state.authenticated()
        assertFalse(state.unlocked.value)
    }

    @Test fun successfulUnlockRelocksOnBackground() {
        val state = AppLockState(MemoryPreferences(true))
        state.beginAuthentication(AppLockState.Action.UNLOCK)
        state.authenticated()
        assertTrue(state.unlocked.value)
        state.lock()
        assertFalse(state.unlocked.value)
    }

    @Test fun cancellationCannotDisableProtection() {
        val preferences = MemoryPreferences(true)
        val state = AppLockState(preferences)
        state.beginAuthentication(AppLockState.Action.DISABLE)
        state.authenticationFailed("cancelled")
        assertTrue(state.enabled.value)
        assertTrue(preferences.value)
    }

    @Test fun failedSettingsWriteKeepsProtectionEnabled() {
        val preferences = MemoryPreferences(true, writable = false)
        val state = AppLockState(preferences)
        state.beginAuthentication(AppLockState.Action.DISABLE)
        state.authenticated()
        assertTrue(state.enabled.value)
        assertFalse(state.unlocked.value)
    }

    @Test fun duplicatePromptsCannotReplacePendingAction() {
        val state = AppLockState(MemoryPreferences())
        assertTrue(state.beginAuthentication(AppLockState.Action.ENABLE))
        assertFalse(state.beginAuthentication(AppLockState.Action.DISABLE))
        state.authenticated()
        assertTrue(state.enabled.value)
    }
}
