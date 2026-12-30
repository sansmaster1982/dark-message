package com.darkmessage.app.security

import androidx.compose.runtime.staticCompositionLocalOf

/** Separate dialog/popup windows must also obey the root lock, not just the view opacity. */
val LocalAppLocked = staticCompositionLocalOf { true }
