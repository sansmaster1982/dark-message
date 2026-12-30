package com.darkmessage.app

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.compose.BackHandler
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.appcompat.app.AppCompatActivity
import androidx.appcompat.app.AppCompatDelegate
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.CompositionLocalProvider
import com.darkmessage.app.security.LocalAppLocked
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import com.darkmessage.app.security.AppLockState
import com.darkmessage.app.ui.screens.lock.LockScreen
import com.darkmessage.app.ui.qr.SecureWindow
import javax.inject.Inject
import androidx.core.content.IntentCompat
import androidx.core.os.LocaleListCompat
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.darkmessage.app.ui.components.TutorialOverlay
import com.darkmessage.app.ui.components.TutorialStep
import com.darkmessage.app.ui.navigation.BottomNavBar
import com.darkmessage.app.ui.navigation.DarkMessageNavHost
import com.darkmessage.app.ui.navigation.Screen
import com.darkmessage.app.ui.screens.onboarding.OnboardingScreen
import com.darkmessage.app.ui.screens.settings.SettingsViewModel
import com.darkmessage.app.ui.theme.DarkMessageTheme
import dagger.hilt.android.AndroidEntryPoint
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import com.darkmessage.app.core.files.cleanupExportCache

/** URL scheme of the chat-key QR deep link (see AndroidManifest intent-filter). */
private const val QR_SCHEME = "darkmessage"

/**
 * True for the routes that own the whole screen and must not show the bottom navigation bar:
 * the sender QR card and the receiver scanner.
 */
private fun hidesBottomBar(route: String?): Boolean =
    route != null && (route.startsWith("show_qr") || route == Screen.ScanQr.route)

@AndroidEntryPoint
class MainActivity : AppCompatActivity() {

    /**
     * Holds the file/text handed to us by another app until the Decrypt screen consumes it, or a
     * darkmessage:// chat-key link until the QR scan screen consumes it.
     */
    private val mainViewModel: MainViewModel by viewModels()
    @Inject lateinit var appLock: AppLockState
    private lateinit var biometricPrompt: BiometricPrompt

    private val authenticators: Int
        get() = BiometricManager.Authenticators.BIOMETRIC_WEAK or
            BiometricManager.Authenticators.DEVICE_CREDENTIAL

    private fun requestAuthentication(action: AppLockState.Action) {
        if (!appLock.beginAuthentication(action)) return
        if (BiometricManager.from(this).canAuthenticate(authenticators) !=
            BiometricManager.BIOMETRIC_SUCCESS) {
            appLock.authenticationFailed(getString(R.string.app_lock_unavailable))
            return
        }
        try {
            biometricPrompt.authenticate(
            BiometricPrompt.PromptInfo.Builder()
                .setTitle(getString(R.string.app_lock_auth_title))
                .setSubtitle(getString(R.string.app_lock_auth_subtitle))
                // WEAK | DEVICE_CREDENTIAL also works on API 26–29. Android handles the
                // enrolled biometric and fallback screen-lock PIN/pattern/password.
                .setAllowedAuthenticators(authenticators)
                .build()
            )
        } catch (_: IllegalStateException) {
            appLock.authenticationFailed(getString(R.string.app_lock_unavailable))
        } catch (_: IllegalArgumentException) {
            appLock.authenticationFailed(getString(R.string.app_lock_unavailable))
        }
    }

    private fun extractIncoming(intent: Intent?): Incoming? {
        if (intent == null) return null
        return when (intent.action) {
            Intent.ACTION_SEND -> {
                val stream = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
                    ?: intent.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.uri
                if (stream != null) {
                    Incoming.SharedFiles(listOf(stream))
                } else {
                    // Encrypted Base64 message shared as plain text from a messenger
                    intent.getStringExtra(Intent.EXTRA_TEXT)
                        ?.takeIf { it.isNotBlank() }
                        ?.let { Incoming.Text(it) }
                }
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val streams = IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
                    ?: arrayListOf<Uri>().apply {
                        intent.clipData?.let { clip ->
                            for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { add(it) }
                        }
                    }
                streams.filter { it.scheme == "content" || it.scheme == "file" }
                    .distinct().takeIf { it.isNotEmpty() }?.let { Incoming.SharedFiles(it) }
            }
            Intent.ACTION_VIEW -> intent.data?.let { uri ->
                if (QR_SCHEME.equals(uri.scheme, ignoreCase = true)) {
                    // Chat-key QR link opened from a system camera / scanner app. The payload is
                    // a PATH segment, so the raw string is kept as is and handed to the QR parser
                    // (never getQueryParameter, never routed to Decrypt).
                    intent.dataString?.takeIf { it.isNotBlank() }?.let { Incoming.ChatQr(it) }
                } else {
                    Incoming.File(uri)
                }
            }
            else -> null
        }
    }

    private fun offerIncomingIntent(source: Intent?) {
        // Store the raw input before any provider I/O. Classification belongs to the retained
        // ViewModel, so a rotation cannot cancel and lose a newly received file.
        val incoming = runCatching { extractIncoming(source) }.getOrNull()
        mainViewModel.offer(incoming)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        biometricPrompt = BiometricPrompt(this, ContextCompat.getMainExecutor(this),
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    appLock.authenticated()
                }
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    appLock.authenticationFailed(errString.toString())
                }
            })

        // Read the launch intent only on a fresh start. After a configuration change getIntent()
        // still returns the original VIEW/SEND intent, and re-reading it would re-import the file.
        if (savedInstanceState == null) {
            offerIncomingIntent(intent)
        }

        lifecycleScope.launch(Dispatchers.IO) { cleanupExportCache(applicationContext) }

        setContent {
            val settingsViewModel: SettingsViewModel = hiltViewModel()
            val themeMode by settingsViewModel.themeMode.collectAsState()
            val language by settingsViewModel.language.collectAsState()
            val isLoaded by settingsViewModel.isLoaded.collectAsState()
            val onboardingCompleted by settingsViewModel.onboardingCompleted.collectAsState()
            val tutorialCompleted by settingsViewModel.tutorialCompleted.collectAsState()
            val pendingIncoming by mainViewModel.incoming.collectAsState()
            val lockEnabled by appLock.enabled.collectAsState()
            val unlocked by appLock.unlocked.collectAsState()
            val authenticating by appLock.authenticating.collectAsState()
            val lockError by appLock.error.collectAsState()
            val locked = lockEnabled && !unlocked
            var contentWasVisible by remember { mutableStateOf(!locked) }
            val focusManager = LocalFocusManager.current
            val keyboard = LocalSoftwareKeyboardController.current
            LaunchedEffect(locked) {
                if (locked) {
                    focusManager.clearFocus(force = true)
                    keyboard?.hide()
                } else contentWasVisible = true
            }
            // Keep the navigation back stack while content is replaced by the lock screen.
            val navController = rememberNavController()

            // Apply the persisted language only once settings are loaded, and only when it
            // actually differs from what AppCompat already has, to avoid a recreate loop/flash.
            LaunchedEffect(isLoaded, language) {
                if (!isLoaded) return@LaunchedEffect
                val wanted = LocaleListCompat.forLanguageTags(language.code)
                val current = AppCompatDelegate.getApplicationLocales()
                if (current.toLanguageTags() != wanted.toLanguageTags()) {
                    AppCompatDelegate.setApplicationLocales(wanted)
                }
            }

            DarkMessageTheme(themeMode = themeMode) {
                if (lockEnabled) SecureWindow()
                // Root Surface: paints the theme background and provides LocalContentColor for
                // every root (loading frame, onboarding, tutorial overlay), not only the Scaffold.
                Surface(
                    modifier = Modifier.fillMaxSize(),
                    color = MaterialTheme.colorScheme.background
                ) {
                    Box(modifier = Modifier.fillMaxSize()) {
                    // A cold start stays gated. Once shown, keep the content registered behind
                    // an opaque lock so photo/document picker result callbacks are not lost.
                    if (isLoaded && (contentWasVisible || !locked)) {
                    Box(modifier = if (locked) Modifier.fillMaxSize().alpha(0f)
                        .clearAndSetSemantics { }.onPreviewKeyEvent { true }
                        else Modifier.fillMaxSize()) {
                        if (!onboardingCompleted) {
                            OnboardingScreen(
                                onFinished = { settingsViewModel.completeOnboarding() }
                            )
                        } else {

                            // Use BoxWithConstraints at full-screen level to measure for tutorial
                            BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
                                val density = LocalDensity.current
                                val screenWidthPx = with(density) { maxWidth.toPx() }
                                val screenHeightPx = with(density) { maxHeight.toPx() }

                                val currentRoute = navController
                                    .currentBackStackEntryAsState().value?.destination?.route

                                // Targeting API 36 enforces edge-to-edge, and a phone held
                                // sideways has its camera cutout on the LEFT or RIGHT edge.
                                // Scaffold, TopAppBar and NavigationBar pad for the system bars
                                // only, never for the cutout, so on a Pixel 7 Pro in landscape
                                // the first avatar and the first glyph of a row sat under the
                                // hole-punch. Pad the whole shell horizontally by the cutout:
                                // the root Surface still paints the background to the edge,
                                // and windowInsetsPadding consumes what it applied, so the
                                // screens' own Scaffolds do not add it a second time.
                                Box(
                                    modifier = Modifier
                                        .fillMaxSize()
                                        .windowInsetsPadding(
                                            WindowInsets.displayCutout.only(WindowInsetsSides.Horizontal)
                                        )
                                ) {
                                    Scaffold(
                                        bottomBar = {
                                            // The QR routes are full screen (camera preview / QR card).
                                            if (!hidesBottomBar(currentRoute)) BottomNavBar(navController)
                                        }
                                    ) { padding ->
                                        Box(
                                            modifier = Modifier
                                                .fillMaxSize()
                                                .padding(padding)
                                                // The root Scaffold already applied the status- and
                                                // navigation-bar insets; consume them so the per-screen
                                                // Scaffolds do not add them a second time.
                                                .consumeWindowInsets(padding)
                                        ) {
                                            CompositionLocalProvider(LocalAppLocked provides locked) {
                                            DarkMessageNavHost(
                                                navController = navController,
                                                incoming = if (locked) null else pendingIncoming,
                                                onIncomingConsumed = { mainViewModel.consume() },
                                                onDecryptFile = { mainViewModel.offer(Incoming.File(it)) },
                                                lockEnabled = lockEnabled,
                                                lockBusy = authenticating,
                                                lockError = lockError,
                                                onLockEnabledChange = { enabled ->
                                                    requestAuthentication(if (enabled) AppLockState.Action.ENABLE
                                                        else AppLockState.Action.DISABLE)
                                                }
                                            )
                                            }
                                        }
                                    }
                                }

                                // Tutorial overlay covers the FULL screen (on top of Scaffold)
                                if (!tutorialCompleted) {
                                    val navBarHeight = with(density) { 80.dp.toPx() }
                                    val navBarInset = with(density) { 48.dp.toPx() } // gesture nav inset
                                    val itemWidth = screenWidthPx / 4f
                                    val navTop = screenHeightPx - navBarHeight - navBarInset

                                    val tutorialSteps = listOf(
                                        TutorialStep(
                                            titleRes = R.string.tutorial_step1_title,
                                            descRes = R.string.tutorial_step1_desc,
                                            highlightRect = Rect(0f, navTop, itemWidth, navTop + navBarHeight)
                                        ),
                                        TutorialStep(
                                            titleRes = R.string.tutorial_step2_title,
                                            descRes = R.string.tutorial_step2_desc,
                                            highlightRect = Rect(itemWidth, navTop, itemWidth * 2, navTop + navBarHeight)
                                        ),
                                        TutorialStep(
                                            titleRes = R.string.tutorial_step3_title,
                                            descRes = R.string.tutorial_step3_desc,
                                            highlightRect = Rect(itemWidth * 2, navTop, itemWidth * 3, navTop + navBarHeight)
                                        ),
                                        TutorialStep(
                                            titleRes = R.string.tutorial_step4_title,
                                            descRes = R.string.tutorial_step4_desc,
                                            highlightRect = Rect(itemWidth * 3, navTop, itemWidth * 4, navTop + navBarHeight)
                                        )
                                    )

                                    var currentTutorialStep by remember { mutableIntStateOf(0) }

                                    TutorialOverlay(
                                        steps = tutorialSteps,
                                        currentStep = currentTutorialStep,
                                        onNext = { currentTutorialStep++ },
                                        onDismiss = { settingsViewModel.completeTutorial() }
                                    )
                                }
                            }
                        }
                    }
                    }
                    if (locked) {
                        Surface(modifier = Modifier.fillMaxSize().pointerInput(Unit) { },
                            color = MaterialTheme.colorScheme.background) {
                            LockScreen(authenticating = authenticating, error = lockError,
                                onUnlock = { requestAuthentication(AppLockState.Action.UNLOCK) })
                        }
                    }
                    BackHandler(enabled = locked) { moveTaskToBack(true) }
                    }
                }
            }
        }
    }

    override fun onPause() {
        if (!isChangingConfigurations) appLock.lock()
        super.onPause()
    }

    /**
     * With launchMode="singleTask" a .darkm opened while the app is already running is delivered
     * here instead of spawning a second MainActivity instance.
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        offerIncomingIntent(intent)
    }
}
