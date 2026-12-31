package app.ohmyastrbot.oh_my_astrbot

import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.WindowInsetsAnimation
import android.widget.FrameLayout
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.max

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL_NAME = "oh_my_astrbot/native_chat_chrome"
    }

    private var methodChannel: MethodChannel? = null

    private lateinit var rootLayout: FrameLayout
    private lateinit var imeBlockingGate: ImeBlockingClipLayout
    private lateinit var nativeTopBar: NativeChatTopBarView
    private lateinit var nativeComposer: NativeChatComposerView
    private var flutterViewRef: View? = null

    private var colors: ChatChromeColors = ChatChromeColors.LIGHT_DEFAULT
    private var chromeActive: Boolean = false
    private var imeAnimating: Boolean = false
    private var pendingAutoShowIme: Boolean = false

    private var statusBarTopPx: Int = 0
    private var navBarBottomPx: Int = 0
    private var settledImeShiftPx: Int = 0
    private var imeVisible: Boolean = false

    private var lastEmittedTopPx: Int = -1
    private var lastEmittedComposerPx: Int = -1
    private var lastEmittedNavPx: Int = -1
    private var lastEmittedShiftPx: Int = -1
    private var lastEmittedImeVisible: Boolean? = null

    override fun getRenderMode(): RenderMode = RenderMode.texture

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            @Suppress("DEPRECATION")
            window.statusBarColor = Color.TRANSPARENT
            @Suppress("DEPRECATION")
            window.navigationBarColor = Color.TRANSPARENT
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }

        val contentRoot = findViewById<ViewGroup>(android.R.id.content)
        val existingFlutterView = contentRoot.getChildAt(0)
        flutterViewRef = existingFlutterView
        if (existingFlutterView != null) {
            contentRoot.removeView(existingFlutterView)
        }

        rootLayout = FrameLayout(this).apply {
            setBackgroundColor(colors.bg)
        }
        imeBlockingGate = ImeBlockingClipLayout(this)
        if (existingFlutterView != null) {
            imeBlockingGate.addView(
                existingFlutterView,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT,
                ),
            )
        }

        nativeTopBar = NativeChatTopBarView(this).apply {
            visibility = View.GONE
            onMenuTap = { methodChannel?.invokeMethod("onMenuTap", null) }
            onSubtitleTap = { methodChannel?.invokeMethod("onSubtitleTap", null) }
            onMoreTap = { methodChannel?.invokeMethod("onMoreTap", null) }
            onHeightChanged = { height ->
                if (chromeActive) {
                    imeBlockingGate.clipTopPx = height
                }
                emitMetricsIfChanged()
            }
        }

        nativeComposer = NativeChatComposerView(this).apply {
            visibility = View.GONE
            onTextChanged = { text ->
                methodChannel?.invokeMethod("onTextChanged", text)
            }
            onSend = { text ->
                methodChannel?.invokeMethod("onSend", text)
            }
            onEnqueue = { text ->
                methodChannel?.invokeMethod("onEnqueue", text)
            }
            onStop = {
                methodChannel?.invokeMethod("onStop", null)
            }
            onQueueEdit = { index ->
                methodChannel?.invokeMethod("onQueueEdit", index)
            }
            onQueueDelete = { index ->
                methodChannel?.invokeMethod("onQueueDelete", index)
            }
            onQueueContinue = {
                methodChannel?.invokeMethod("onQueueContinue", null)
            }
            onAttachTap = {
                methodChannel?.invokeMethod("onAttachTap", null)
            }
            onMicTap = {
                methodChannel?.invokeMethod("onMicTap", null)
            }
            onRemoveAttachment = { index ->
                methodChannel?.invokeMethod("onRemoveAttachment", index)
            }
            onHeightChanged = {
                emitMetricsIfChanged()
            }
        }

        rootLayout.addView(
            imeBlockingGate,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
        rootLayout.addView(
            nativeTopBar,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP,
            ),
        )
        rootLayout.addView(
            nativeComposer,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            ),
        )

        contentRoot.addView(
            rootLayout,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            rootLayout.requestedFrameRate = View.REQUESTED_FRAME_RATE_CATEGORY_HIGH
            existingFlutterView?.requestedFrameRate = View.REQUESTED_FRAME_RATE_CATEGORY_HIGH
            nativeComposer.requestedFrameRate = View.REQUESTED_FRAME_RATE_CATEGORY_HIGH
        }

        installInsetsSync()
        applyTheme(colors)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
        channel.setMethodCallHandler { call, result ->
            handleMethodCall(call, result)
        }
        methodChannel = channel
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && chromeActive && pendingAutoShowIme) {
            pendingAutoShowIme = false
            nativeComposer.post {
                if (chromeActive && hasWindowFocus()) {
                    nativeComposer.showKeyboard(window)
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (::rootLayout.isInitialized) {
            rootLayout.requestApplyInsets()
        }
    }

    override fun onDestroy() {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        if (::nativeComposer.isInitialized) {
            nativeComposer.dispose()
        }
        super.onDestroy()
    }

    private fun installInsetsSync() {
        rootLayout.setOnApplyWindowInsetsListener { _, insets ->
            val metrics = extractInsets(insets)
            statusBarTopPx = metrics.statusTop
            navBarBottomPx = metrics.navBottom
            nativeTopBar.setStatusBarTopPx(statusBarTopPx)
            nativeComposer.setNavBarBottomPx(navBarBottomPx)

            if (!imeAnimating) {
                imeVisible = metrics.imeBottom > 0
                val shift = if (chromeActive) {
                    (metrics.imeBottom - navBarBottomPx).coerceAtLeast(0)
                } else {
                    0
                }
                settledImeShiftPx = shift
                applyTranslation(shift.toFloat())
                emitMetricsIfChanged()
            }
            insets
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            rootLayout.setWindowInsetsAnimationCallback(
                object : WindowInsetsAnimation.Callback(DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
                    override fun onPrepare(animation: WindowInsetsAnimation) {
                        if (chromeActive && (animation.typeMask and WindowInsets.Type.ime()) != 0) {
                            imeAnimating = true
                        }
                    }

                    override fun onProgress(
                        insets: WindowInsets,
                        runningAnimations: MutableList<WindowInsetsAnimation>,
                    ): WindowInsets {
                        if (chromeActive &&
                            runningAnimations.any { (it.typeMask and WindowInsets.Type.ime()) != 0 }
                        ) {
                            val imeBottom = insets.getInsets(WindowInsets.Type.ime()).bottom
                            val shift = (imeBottom - navBarBottomPx).coerceAtLeast(0).toFloat()
                            applyTranslation(shift)
                        }
                        return insets
                    }

                    override fun onEnd(animation: WindowInsetsAnimation) {
                        if ((animation.typeMask and WindowInsets.Type.ime()) == 0) {
                            return
                        }
                        imeAnimating = false
                        val rootInsets = rootLayout.rootWindowInsets
                        if (rootInsets != null) {
                            val metrics = extractInsets(rootInsets)
                            statusBarTopPx = metrics.statusTop
                            navBarBottomPx = metrics.navBottom
                            nativeTopBar.setStatusBarTopPx(statusBarTopPx)
                            nativeComposer.setNavBarBottomPx(navBarBottomPx)
                            imeVisible = metrics.imeBottom > 0
                            val shift = if (chromeActive) {
                                (metrics.imeBottom - navBarBottomPx).coerceAtLeast(0)
                            } else {
                                0
                            }
                            settledImeShiftPx = shift
                            applyTranslation(shift.toFloat())
                            emitMetricsIfChanged(force = true)
                        } else if (!chromeActive) {
                            settledImeShiftPx = 0
                            applyTranslation(0f)
                        }
                    }
                },
            )
        }
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "attach" -> {
                emitMetricsIfChanged(force = true)
                result.success(true)
            }
            "setChromeActive" -> {
                val active = call.argument<Boolean>("active") ?: false
                val hideKeyboard = call.argument<Boolean>("hideKeyboard") ?: true
                setChromeActive(active, hideKeyboard)
                result.success(null)
            }
            "updateTheme" -> {
                val args = call.arguments as? Map<*, *>
                if (args != null) {
                    applyTheme(ChatChromeColors.fromMap(args))
                }
                result.success(null)
            }
            "updateTopBar" -> {
                val title = call.argument<String>("title") ?: "新对话"
                val subtitle = call.argument<String>("subtitle") ?: ""
                nativeTopBar.updateContent(title, subtitle)
                result.success(null)
            }
            "updateComposerState" -> {
                val sending = call.argument<Boolean>("sending") ?: false
                val listening = call.argument<Boolean>("listening") ?: false
                val enabled = call.argument<Boolean>("enabled") ?: true
                val hintText = call.argument<String>("hintText") ?: "继续追问…"
                val canEnqueue = call.argument<Boolean>("canEnqueue") ?: false
                val queuePhase = call.argument<String>("queuePhase") ?: "idle"
                val queuePauseReason = call.argument<String>("queuePauseReason")
                val rawAttachments = call.argument<List<*>>("attachments") ?: emptyList<Any>()
                val parsedAttachments = rawAttachments.mapNotNull { entry ->
                    val map = entry as? Map<*, *> ?: return@mapNotNull null
                    NativeAttachmentItem(
                        name = map["name"] as? String ?: "",
                        localPath = map["localPath"] as? String,
                        isImage = map["isImage"] as? Boolean ?: false,
                        uploading = map["uploading"] as? Boolean ?: false,
                        uploaded = map["uploaded"] as? Boolean ?: false,
                        hasError = map["hasError"] as? Boolean ?: false,
                    )
                }
                val rawQueue = call.argument<List<*>>("queue") ?: emptyList<Any>()
                val parsedQueue = rawQueue.mapNotNull { entry ->
                    val map = entry as? Map<*, *> ?: return@mapNotNull null
                    NativeQueueItem(
                        id = map["id"] as? String ?: "",
                        summary = map["summary"] as? String ?: "",
                        attachmentCount = (map["attachmentCount"] as? Number)?.toInt() ?: 0,
                    )
                }
                nativeComposer.updateState(
                    sending = sending,
                    listening = listening,
                    enabled = enabled,
                    hintText = hintText,
                    attachments = parsedAttachments,
                    canEnqueue = canEnqueue,
                    queueItems = parsedQueue,
                    queuePhase = queuePhase,
                    queuePauseReason = queuePauseReason,
                )
                result.success(null)
            }
            "setText" -> {
                val text = call.argument<String>("text") ?: ""
                val selectionOffset = call.argument<Int>("selectionOffset")
                nativeComposer.setProgrammaticText(text, selectionOffset)
                result.success(null)
            }
            "focusComposer" -> {
                val showKeyboard = call.argument<Boolean>("showKeyboard") ?: true
                focusNativeComposer(showKeyboard)
                result.success(null)
            }
            "hideKeyboard" -> {
                val clearFocus = call.argument<Boolean>("clearFocus") ?: true
                pendingAutoShowIme = false
                nativeComposer.hideKeyboard(window, clearFocus)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun setChromeActive(active: Boolean, hideKeyboardIfDeactivating: Boolean) {
        if (active) {
            chromeActive = true
            imeBlockingGate.blockImeInsets = true
            imeBlockingGate.clipTopPx = nativeTopBar.height
            nativeTopBar.visibility = View.VISIBLE
            nativeComposer.visibility = View.VISIBLE
            val rootInsets = rootLayout.rootWindowInsets
            if (rootInsets != null) {
                val metrics = extractInsets(rootInsets)
                statusBarTopPx = metrics.statusTop
                navBarBottomPx = metrics.navBottom
                nativeTopBar.setStatusBarTopPx(statusBarTopPx)
                nativeComposer.setNavBarBottomPx(navBarBottomPx)
                imeVisible = metrics.imeBottom > 0
                val shift = (metrics.imeBottom - navBarBottomPx).coerceAtLeast(0)
                settledImeShiftPx = shift
                applyTranslation(shift.toFloat())
            }
            imeBlockingGate.requestApplyInsets()
            emitMetricsIfChanged(force = true)
        } else {
            chromeActive = false
            pendingAutoShowIme = false
            imeAnimating = false
            if (hideKeyboardIfDeactivating) {
                nativeComposer.hideKeyboard(window, clearFocus = true)
            }
            nativeTopBar.visibility = View.GONE
            nativeComposer.visibility = View.GONE
            imeBlockingGate.clipTopPx = 0
            settledImeShiftPx = 0
            applyTranslation(0f)
            imeBlockingGate.blockImeInsets = false
            imeBlockingGate.requestApplyInsets()
        }
    }

    private fun focusNativeComposer(showKeyboard: Boolean) {
        if (!chromeActive) {
            return
        }
        if (!showKeyboard) {
            nativeComposer.editText.requestFocus()
            return
        }
        if (hasWindowFocus()) {
            pendingAutoShowIme = false
            nativeComposer.showKeyboard(window)
        } else {
            pendingAutoShowIme = true
            nativeComposer.editText.requestFocus()
        }
    }

    private fun applyTheme(newColors: ChatChromeColors) {
        colors = newColors
        if (::rootLayout.isInitialized) {
            rootLayout.setBackgroundColor(newColors.bg)
        }
        window.decorView.setBackgroundColor(newColors.bg)
        if (::nativeTopBar.isInitialized) {
            nativeTopBar.applyTheme(newColors)
        }
        if (::nativeComposer.isInitialized) {
            nativeComposer.applyTheme(newColors)
        }
        WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = !newColors.isDark
            isAppearanceLightNavigationBars = !newColors.isDark
        }
    }

    private fun applyTranslation(shiftPx: Float) {
        nativeComposer.translationY = -shiftPx
        flutterViewRef?.translationY = -shiftPx
    }

    private fun emitMetricsIfChanged(force: Boolean = false) {
        val topH = if (nativeTopBar.visibility == View.VISIBLE) nativeTopBar.height else 0
        val composerH = if (nativeComposer.visibility == View.VISIBLE) nativeComposer.height else 0
        val changed = topH != lastEmittedTopPx ||
            composerH != lastEmittedComposerPx ||
            navBarBottomPx != lastEmittedNavPx ||
            settledImeShiftPx != lastEmittedShiftPx ||
            imeVisible != lastEmittedImeVisible
        if (!force && !changed) {
            return
        }
        lastEmittedTopPx = topH
        lastEmittedComposerPx = composerH
        lastEmittedNavPx = navBarBottomPx
        lastEmittedShiftPx = settledImeShiftPx
        lastEmittedImeVisible = imeVisible

        methodChannel?.invokeMethod(
            "onMetricsChanged",
            mapOf(
                "topBarHeightDp" to pxToDp(topH),
                "composerHeightDp" to pxToDp(composerH),
                "navBarBottomDp" to pxToDp(navBarBottomPx),
                "settledImeShiftDp" to pxToDp(settledImeShiftPx),
                "imeVisible" to imeVisible,
            ),
        )
    }

    private fun extractInsets(insets: WindowInsets): ExtractedInsets {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val statusTop = max(
                insets.getInsets(WindowInsets.Type.statusBars()).top,
                insets.displayCutout?.safeInsetTop ?: 0,
            )
            val navBottom = insets.getInsets(WindowInsets.Type.navigationBars()).bottom
            val imeBottom = insets.getInsets(WindowInsets.Type.ime()).bottom
            return ExtractedInsets(statusTop, navBottom, imeBottom)
        }
        @Suppress("DEPRECATION")
        val top = insets.systemWindowInsetTop
        @Suppress("DEPRECATION")
        val nav = insets.stableInsetBottom
        @Suppress("DEPRECATION")
        val ime = (insets.systemWindowInsetBottom - nav).coerceAtLeast(0)
        return ExtractedInsets(top, nav, ime)
    }

    private fun pxToDp(px: Int): Double {
        val density = resources.displayMetrics.density
        if (density <= 0f) {
            return 0.0
        }
        return px.toDouble() / density.toDouble()
    }

    private data class ExtractedInsets(
        val statusTop: Int,
        val navBottom: Int,
        val imeBottom: Int,
    )
}
