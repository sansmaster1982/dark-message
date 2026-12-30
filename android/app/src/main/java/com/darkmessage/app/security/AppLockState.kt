package com.darkmessage.app.security

import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import javax.inject.Inject
import javax.inject.Singleton

/** A local screen lock. It never changes chat keys, passwords, or the message format. */
@Singleton
class AppLockState internal constructor(private val preferences: AppLockPreferences) {
    @Inject constructor(@ApplicationContext context: Context) : this(AndroidAppLockPreferences(context))

    private val _enabled = MutableStateFlow(preferences.enabled())
    val enabled = _enabled.asStateFlow()
    private val _unlocked = MutableStateFlow(false)
    val unlocked = _unlocked.asStateFlow()
    private val _authenticating = MutableStateFlow(false)
    val authenticating = _authenticating.asStateFlow()
    private val _error = MutableStateFlow<String?>(null)
    val error = _error.asStateFlow()

    enum class Action { UNLOCK, ENABLE, DISABLE }
    private var action: Action? = null

    fun beginAuthentication(requested: Action): Boolean {
        if (_authenticating.value) return false
        action = requested
        _error.value = null
        _authenticating.value = true
        return true
    }

    /** Called only from the operating system's successful authentication callback. */
    fun authenticated() {
        val completed = action ?: return
        if (completed != Action.UNLOCK) {
            val enable = completed == Action.ENABLE
            // Commit before exposing the changed setting; a failed write must not disable a lock.
            if (!preferences.writeEnabled(enable)) {
                authenticationFailed(null)
                return
            }
            _enabled.value = enable
        }
        _unlocked.value = true
        action = null
        _authenticating.value = false
        _error.value = null
    }

    fun authenticationFailed(message: String?) {
        action = null
        _authenticating.value = false
        _error.value = message
    }

    fun lock() {
        if (_enabled.value) _unlocked.value = false
    }
}

/** Small persistence boundary so state transitions can be tested without biometric hardware. */
internal interface AppLockPreferences {
    fun enabled(): Boolean
    fun writeEnabled(enabled: Boolean): Boolean
}

private class AndroidAppLockPreferences(context: Context) : AppLockPreferences {
    private val preferences = context.getSharedPreferences("app_lock", Context.MODE_PRIVATE)
    override fun enabled() = preferences.getBoolean("enabled", false)
    override fun writeEnabled(enabled: Boolean) = preferences.edit().putBoolean("enabled", enabled).commit()
}
