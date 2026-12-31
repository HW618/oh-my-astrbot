package app.ohmyastrbot.oh_my_astrbot

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Outline
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.text.Editable
import android.text.InputType
import android.text.TextUtils
import android.text.TextWatcher
import android.util.LruCache
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewOutlineProvider
import android.view.Window
import android.view.WindowInsets
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

data class NativeAttachmentItem(
    val name: String,
    val localPath: String?,
    val isImage: Boolean,
    val uploading: Boolean,
    val uploaded: Boolean,
    val hasError: Boolean,
)

data class NativeQueueItem(
    val id: String,
    val summary: String,
    val attachmentCount: Int,
)

/**
 * Genuine native Android chat composer.
 *
 * Because [editText] lives directly in the Android view hierarchy, tapping it
 * connects to the IME without a Flutter TextInput channel round-trip, and
 * [translationY] updates inside `WindowInsetsAnimation.Callback.onProgress`
 * move in exact VSYNC lockstep with the keyboard without triggering Dart
 * rebuilds or viewport relayouts.
 */
class NativeChatComposerView(context: Context) : LinearLayout(context) {

    var onTextChanged: ((String) -> Unit)? = null
    var onSend: ((String) -> Unit)? = null
    var onEnqueue: ((String) -> Unit)? = null
    var onStop: (() -> Unit)? = null
    var onAttachTap: (() -> Unit)? = null
    var onMicTap: (() -> Unit)? = null
    var onRemoveAttachment: ((Int) -> Unit)? = null
    var onQueueEdit: ((Int) -> Unit)? = null
    var onQueueDelete: ((Int) -> Unit)? = null
    var onQueueContinue: (() -> Unit)? = null
    var onHeightChanged: ((Int) -> Unit)? = null

    val editText: EditText

    private var colors: ChatChromeColors = ChatChromeColors.LIGHT_DEFAULT
    private var navBarBottomPx: Int = 0
    private var lastReportedHeight: Int = -1
    private var isApplyingProgrammaticText: Boolean = false

    private var sending: Boolean = false
    private var listening: Boolean = false
    private var composerEnabled: Boolean = true
    private var canEnqueue: Boolean = false
    private var attachments: List<NativeAttachmentItem> = emptyList()
    private var queueItems: List<NativeQueueItem> = emptyList()
    private var queuePhase: String = "idle"
    private var queuePauseReason: String? = null

    private val pillContainer: LinearLayout
    private val pillDrawable: GradientDrawable
    private val attachmentScroll: HorizontalScrollView
    private val attachmentRow: LinearLayout
    private val attachButton: ImageView
    private val attachDrawable: PlusIconDrawable
    private val actionButton: FrameLayout
    private val actionBgDrawable: GradientDrawable
    private val actionIconView: ImageView
    private val enqueueButton: FrameLayout
    private val enqueueBgDrawable: GradientDrawable
    private val enqueueIconView: ImageView
    private val queueBar: LinearLayout
    private val disclaimerView: TextView

    private val stopDrawable: StopIconDrawable
    private val micDrawable: MicIconDrawable
    private val arrowUpDrawable: ArrowUpIconDrawable

    private val mainHandler = Handler(Looper.getMainLooper())
    private val thumbnailExecutorLazy = lazy { Executors.newSingleThreadExecutor() }
    private val thumbnailExecutor: ExecutorService
        get() = thumbnailExecutorLazy.value
    private val thumbnailCache = LruCache<String, Bitmap>(24)

    init {
        orientation = VERTICAL
        isClickable = true
        isFocusable = false
        clipChildren = false
        clipToPadding = false
        setBackgroundColor(colors.bg)
        setPadding(0, dp(6), 0, 0)

        val themeColors = colors
        pillDrawable = GradientDrawable().apply {
            cornerRadius = dpF(24f)
            setColor(themeColors.surface)
            setStroke(dp(1).coerceAtLeast(1), themeColors.lineStrong)
        }

        attachmentRow = LinearLayout(context).apply {
            orientation = HORIZONTAL
            clipChildren = false
            clipToPadding = false
            setPadding(dp(12), dp(6), dp(12), dp(2))
        }

        attachmentScroll = HorizontalScrollView(context).apply {
            visibility = View.GONE
            clipChildren = false
            clipToPadding = false
            isHorizontalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            addView(
                attachmentRow,
                LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT),
            )
        }

        attachDrawable = PlusIconDrawable(colors.muted, dp(22))
        attachButton = ImageView(context).apply {
            contentDescription = "添加附件"
            scaleType = ImageView.ScaleType.CENTER
            setImageDrawable(attachDrawable)
            attachPressAlpha(this)
            setOnClickListener {
                if (composerEnabled) {
                    onAttachTap?.invoke()
                }
            }
        }

        editText = EditText(context).apply {
            background = null
            // Theme editTextStyle often forces ~48dp minHeight, which makes
            // ~15sp text look like half the field. Crush min height and keep
            // padding tight so the pill tracks the glyph size, not Material's
            // default text-field box.
            minHeight = 0
            minimumHeight = 0
            minLines = 1
            maxLines = 5
            gravity = Gravity.CENTER_VERTICAL or Gravity.START
            inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            setLineSpacing(0f, 1.0f)
            setTextColor(colors.ink)
            setHintTextColor(colors.subtle)
            hint = "继续追问…"
            includeFontPadding = false
            setPadding(dp(2), dp(4), dp(4), dp(4))
            isVerticalScrollBarEnabled = true
            overScrollMode = View.OVER_SCROLL_IF_CONTENT_SCROLLS
            applyCursorColor(this, colors.accent)

            setOnTouchListener { v, event ->
                if (v.canScrollVertically(-1) || v.canScrollVertically(1)) {
                    v.parent?.requestDisallowInterceptTouchEvent(true)
                    if (event.actionMasked == MotionEvent.ACTION_UP ||
                        event.actionMasked == MotionEvent.ACTION_CANCEL
                    ) {
                        v.parent?.requestDisallowInterceptTouchEvent(false)
                    }
                }
                false
            }

            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
                override fun afterTextChanged(s: Editable?) {
                    updateActionButton()
                    if (!isApplyingProgrammaticText) {
                        onTextChanged?.invoke(s?.toString() ?: "")
                    }
                }
            })
        }

        stopDrawable = StopIconDrawable(colors.bg, dp(19))
        micDrawable = MicIconDrawable(colors.muted, dp(21))
        arrowUpDrawable = ArrowUpIconDrawable(colors.onAccent, dp(19))

        actionBgDrawable = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.TRANSPARENT)
        }
        actionIconView = ImageView(context).apply {
            scaleType = ImageView.ScaleType.CENTER
            setImageDrawable(micDrawable)
        }
        actionButton = FrameLayout(context).apply {
            background = actionBgDrawable
            isClickable = true
            isFocusable = true
            addView(
                actionIconView,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT,
                ),
            )
            attachPressAlpha(this)
            setOnClickListener { handleActionTap() }
        }

        enqueueBgDrawable = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(themeColors.accent)
        }
        enqueueIconView = ImageView(context).apply {
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "加入队列"
            setImageDrawable(PlusIconDrawable(colors.onAccent, dp(16)))
        }
        enqueueButton = FrameLayout(context).apply {
            background = enqueueBgDrawable
            visibility = View.GONE
            isClickable = true
            isFocusable = true
            addView(
                enqueueIconView,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT,
                ),
            )
            attachPressAlpha(this)
            setOnClickListener { handleEnqueueTap() }
        }

        val compact = resources.configuration.screenWidthDp <= 360
        val actionSize = if (compact) dp(28) else dp(30)
        val inputRow = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(2), 0, dp(2))
            addView(
                attachButton,
                LayoutParams(dp(if (compact) 32 else 36), dp(if (compact) 32 else 36)).apply {
                    marginStart = dp(2)
                },
            )
            addView(
                editText,
                LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f),
            )
            addView(
                enqueueButton,
                LayoutParams(actionSize, actionSize).apply {
                    marginEnd = dp(if (compact) 2 else 4)
                },
            )
            addView(
                actionButton,
                LayoutParams(actionSize, actionSize).apply {
                    marginEnd = dp(if (compact) 4 else 6)
                },
            )
        }

        pillContainer = LinearLayout(context).apply {
            orientation = VERTICAL
            background = pillDrawable
            clipChildren = false
            clipToPadding = false
            addView(
                attachmentScroll,
                LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT),
            )
            addView(
                inputRow,
                LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT),
            )
        }

        queueBar = LinearLayout(context).apply {
            orientation = VERTICAL
            visibility = View.GONE
            setPadding(dp(12), dp(4), dp(12), dp(4))
        }

        disclaimerView = TextView(context).apply {
            text = "AstrBot 可能会出错，请核查重要信息"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10.5f)
            setTextColor(withAlpha(colors.subtle, 0.9f))
            includeFontPadding = false
            setPadding(dp(16), dp(7), dp(16), dp(6))
        }

        addView(
            queueBar,
            LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT),
        )
        addView(
            pillContainer,
            LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(12)
                marginEnd = dp(12)
            },
        )
        addView(
            disclaimerView,
            LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT),
        )

        updateActionButton()
    }

    fun setNavBarBottomPx(bottomPx: Int) {
        val clamped = bottomPx.coerceAtLeast(0)
        if (navBarBottomPx != clamped) {
            navBarBottomPx = clamped
            setPadding(0, dp(6), 0, clamped)
        }
    }

    fun applyTheme(newColors: ChatChromeColors) {
        colors = newColors
        setBackgroundColor(newColors.bg)
        pillDrawable.setColor(newColors.surface)
        pillDrawable.setStroke(dp(1).coerceAtLeast(1), newColors.lineStrong)
        attachDrawable.iconColor = newColors.muted
        editText.setTextColor(newColors.ink)
        editText.setHintTextColor(newColors.subtle)
        applyCursorColor(editText, newColors.accent)
        disclaimerView.setTextColor(withAlpha(newColors.subtle, 0.9f))
        enqueueBgDrawable.setColor(newColors.accent)
        enqueueIconView.setImageDrawable(PlusIconDrawable(newColors.onAccent, dp(16)))
        rebuildAttachments()
        rebuildQueueBar()
        updateActionButton()
    }

    fun updateState(
        sending: Boolean,
        listening: Boolean,
        enabled: Boolean,
        hintText: String,
        attachments: List<NativeAttachmentItem>,
        canEnqueue: Boolean = false,
        queueItems: List<NativeQueueItem> = emptyList(),
        queuePhase: String = "idle",
        queuePauseReason: String? = null,
    ) {
        val attachmentsChanged = this.attachments != attachments
        val queueChanged = this.queueItems != queueItems ||
            this.queuePhase != queuePhase ||
            this.queuePauseReason != queuePauseReason
        this.sending = sending
        this.listening = listening
        this.composerEnabled = enabled
        this.canEnqueue = canEnqueue
        this.attachments = attachments
        this.queueItems = queueItems
        this.queuePhase = queuePhase
        this.queuePauseReason = queuePauseReason

        if (editText.isEnabled != enabled) {
            editText.isEnabled = enabled
        }
        if (editText.hint?.toString() != hintText) {
            editText.hint = hintText
        }
        attachButton.isEnabled = enabled
        attachButton.alpha = if (enabled) 1f else 0.4f

        if (attachmentsChanged) {
            rebuildAttachments()
        }
        if (queueChanged) {
            rebuildQueueBar()
        }
        updateActionButton()
    }

    /**
     * Updates [editText] from Dart (draft load, command insertion, send clear).
     *
     * Guarded so identical text never re-enters `EditText.setText` and destroys
     * active Chinese Pinyin IME composing spans.
     */
    fun setProgrammaticText(text: String, selectionOffset: Int?) {
        val current = editText.text?.toString() ?: ""
        if (current == text && selectionOffset == null) {
            return
        }
        isApplyingProgrammaticText = true
        try {
            if (current != text) {
                editText.setText(text)
            }
            val targetOffset = (selectionOffset ?: text.length).coerceIn(0, text.length)
            editText.setSelection(targetOffset)
        } finally {
            isApplyingProgrammaticText = false
        }
        updateActionButton()
    }

    fun showKeyboard(window: Window) {
        if (!editText.isEnabled) {
            return
        }
        editText.requestFocus()
        val len = editText.text?.length ?: 0
        if (editText.selectionStart < 0 && len >= 0) {
            editText.setSelection(len)
        }
        val trigger = Runnable {
            if (!editText.hasFocus()) {
                editText.requestFocus()
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                window.insetsController?.show(WindowInsets.Type.ime())
            }
            val imm = context.getSystemService(InputMethodManager::class.java)
            imm?.showSoftInput(editText, InputMethodManager.SHOW_IMPLICIT)
        }
        if (editText.isAttachedToWindow && editText.isLaidOut && editText.isShown) {
            trigger.run()
        } else {
            editText.post(trigger)
        }
    }

    fun hideKeyboard(window: Window, clearFocus: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.insetsController?.hide(WindowInsets.Type.ime())
        }
        val imm = context.getSystemService(InputMethodManager::class.java)
        imm?.hideSoftInputFromWindow(editText.windowToken, 0)
        if (clearFocus) {
            editText.clearFocus()
        }
    }

    fun dispose() {
        if (thumbnailExecutorLazy.isInitialized()) {
            thumbnailExecutorLazy.value.shutdownNow()
        }
        thumbnailCache.evictAll()
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        val h = b - t
        if (h != lastReportedHeight) {
            lastReportedHeight = h
            onHeightChanged?.invoke(h)
        }
    }

    private fun handleEnqueueTap() {
        val text = editText.text?.toString() ?: ""
        if (sending && canSend(text)) {
            onEnqueue?.invoke(text)
        }
    }

    private fun handleActionTap() {
        if (sending) {
            onStop?.invoke()
            return
        }
        val text = editText.text?.toString() ?: ""
        val showMic = text.trim().isEmpty() && attachments.isEmpty()
        if (showMic) {
            onMicTap?.invoke()
            return
        }
        if (canSend(text)) {
            onSend?.invoke(text)
        }
    }

    private fun canSend(text: String): Boolean {
        val hasText = text.trim().isNotEmpty()
        val hasAttachment = attachments.any { it.uploaded }
        val uploading = attachments.any { it.uploading }
        return (hasText || hasAttachment) && !uploading
    }

    private fun updateActionButton() {
        val text = editText.text?.toString() ?: ""
        val showMic = text.trim().isEmpty() && attachments.isEmpty() && !sending
        val readyToSend = canSend(text)

        val showEnqueue = sending && canEnqueue && readyToSend
        enqueueButton.visibility = if (showEnqueue) View.VISIBLE else View.GONE
        enqueueButton.isEnabled = showEnqueue
        enqueueBgDrawable.setColor(colors.accent)

        when {
            sending -> {
                actionBgDrawable.setColor(colors.ink)
                stopDrawable.iconColor = colors.bg
                actionIconView.setImageDrawable(stopDrawable)
                actionButton.contentDescription = "停止生成"
                actionButton.isEnabled = true
            }
            showMic -> {
                actionBgDrawable.setColor(if (listening) colors.accent else Color.TRANSPARENT)
                if (listening) {
                    stopDrawable.iconColor = colors.onAccent
                    actionIconView.setImageDrawable(stopDrawable)
                } else {
                    micDrawable.iconColor = colors.muted
                    actionIconView.setImageDrawable(micDrawable)
                }
                actionButton.contentDescription = if (listening) "停止录音" else "语音输入"
                actionButton.isEnabled = true
            }
            else -> {
                actionBgDrawable.setColor(if (readyToSend) colors.accent else colors.surfaceSoft)
                arrowUpDrawable.iconColor = if (readyToSend) colors.onAccent else colors.subtle
                actionIconView.setImageDrawable(arrowUpDrawable)
                actionButton.contentDescription =
                    if (attachments.any { it.uploading }) "附件上传中" else "发送"
                actionButton.isEnabled = readyToSend
            }
        }
    }

    private fun rebuildQueueBar() {
        queueBar.removeAllViews()
        if (queueItems.isEmpty()) {
            queueBar.visibility = View.GONE
            return
        }
        queueBar.visibility = View.VISIBLE
        val header = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        header.addView(
            TextView(context).apply {
                text = "待发送 ${queueItems.size}"
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                setTextColor(colors.ink)
            },
            LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f),
        )
        if (queuePhase == "paused") {
            header.addView(
                TextView(context).apply {
                    text = "继续队列"
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                    setTextColor(colors.accent)
                    setPadding(dp(8), dp(6), dp(4), dp(6))
                    setOnClickListener { onQueueContinue?.invoke() }
                },
            )
        }
        queueBar.addView(header, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
        val reason = queuePauseReason
        if (queuePhase == "paused" && !reason.isNullOrEmpty()) {
            queueBar.addView(
                TextView(context).apply {
                    text = reason
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                    setTextColor(colors.muted)
                },
            )
        }
        queueItems.forEachIndexed { index, item ->
            val row = LinearLayout(context).apply {
                orientation = HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, dp(2), 0, dp(2))
            }
            val label = if (item.attachmentCount > 0) {
                "${index + 1}. ${item.summary} · ${item.attachmentCount} 个附件"
            } else {
                "${index + 1}. ${item.summary}"
            }
            row.addView(
                TextView(context).apply {
                    text = label
                    maxLines = 1
                    ellipsize = TextUtils.TruncateAt.END
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                    setTextColor(colors.ink)
                },
                LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f),
            )
            row.addView(
                TextView(context).apply {
                    text = "编辑"
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                    setTextColor(colors.accent)
                    setPadding(dp(10), dp(6), dp(8), dp(6))
                    setOnClickListener { onQueueEdit?.invoke(index) }
                },
            )
            row.addView(
                TextView(context).apply {
                    text = "删除"
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                    setTextColor(colors.muted)
                    setPadding(dp(8), dp(6), dp(4), dp(6))
                    setOnClickListener { onQueueDelete?.invoke(index) }
                },
            )
            queueBar.addView(row, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
        }
    }

    private fun rebuildAttachments() {
        attachmentRow.removeAllViews()
        if (attachments.isEmpty()) {
            attachmentScroll.visibility = View.GONE
            return
        }
        attachmentScroll.visibility = View.VISIBLE
        attachments.forEachIndexed { index, item ->
            val tile = buildAttachmentTile(item, index)
            attachmentRow.addView(
                tile,
                LayoutParams(dp(64), dp(64)).apply {
                    marginEnd = if (index == attachments.lastIndex) 0 else dp(2)
                },
            )
        }
    }

    private fun buildAttachmentTile(item: NativeAttachmentItem, index: Int): View {
        val wrapper = FrameLayout(context).apply {
            clipChildren = false
            clipToPadding = false
        }

        val themeColors = colors
        val boxRadius = dpF(11f)
        val boxBg = GradientDrawable().apply {
            cornerRadius = boxRadius
            setColor(themeColors.surfaceSoft)
            setStroke(
                dp(1).coerceAtLeast(1),
                if (item.hasError) themeColors.danger else themeColors.line,
            )
        }

        val box = FrameLayout(context).apply {
            background = boxBg
            clipToOutline = true
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(view: View, outline: Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, boxRadius)
                }
            }
        }

        val fallback = LinearLayout(context).apply {
            orientation = VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(6), dp(6), dp(6), dp(6))
            addView(
                ImageView(context).apply {
                    setImageDrawable(FileIconDrawable(colors.muted, dp(18)))
                    scaleType = ImageView.ScaleType.CENTER
                },
                LayoutParams(dp(18), dp(18)),
            )
            addView(
                TextView(context).apply {
                    text = truncateName(item.name, 8)
                    maxLines = 1
                    ellipsize = TextUtils.TruncateAt.END
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 8.5f)
                    setTextColor(colors.muted)
                    gravity = Gravity.CENTER
                    includeFontPadding = false
                },
                LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                    topMargin = dp(2)
                },
            )
        }
        box.addView(
            fallback,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )

        val localPath = item.localPath
        if (item.isImage && !localPath.isNullOrEmpty()) {
            val imageView = ImageView(context).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                tag = localPath
            }
            box.addView(
                imageView,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT,
                ),
            )
            loadThumbnailAsync(localPath, imageView, fallback)
        }

        if (item.uploading) {
            val overlay = FrameLayout(context).apply {
                setBackgroundColor(withAlpha(colors.bg, 0.55f))
                val spinner = ProgressBar(context).apply {
                    isIndeterminate = true
                    indeterminateTintList = ColorStateList.valueOf(colors.accent)
                }
                addView(
                    spinner,
                    FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER),
                )
            }
            box.addView(
                overlay,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT,
                ),
            )
        }

        wrapper.addView(
            box,
            FrameLayout.LayoutParams(dp(58), dp(58), Gravity.BOTTOM or Gravity.START),
        )

        val removeBg = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(themeColors.ink)
            setStroke(dpF(1.5f).roundToInt().coerceAtLeast(1), themeColors.bg)
        }
        val removeButton = FrameLayout(context).apply {
            background = removeBg
            contentDescription = "移除附件"
            isClickable = true
            isFocusable = true
            addView(
                ImageView(context).apply {
                    setImageDrawable(CloseIconDrawable(colors.bg, dp(11)))
                    scaleType = ImageView.ScaleType.CENTER
                },
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT,
                ),
            )
            setOnClickListener { onRemoveAttachment?.invoke(index) }
        }
        wrapper.addView(
            removeButton,
            FrameLayout.LayoutParams(dp(18), dp(18), Gravity.TOP or Gravity.END),
        )
        return wrapper
    }

    private fun loadThumbnailAsync(path: String, target: ImageView, fallback: View) {
        val cached = thumbnailCache.get(path)
        if (cached != null && !cached.isRecycled) {
            target.setImageBitmap(cached)
            fallback.visibility = View.GONE
            return
        }
        val targetPx = (58 * resources.displayMetrics.density).roundToInt().coerceIn(58, 256)
        thumbnailExecutor.execute {
            val bitmap = decodeScaledBitmap(path, targetPx)
            mainHandler.post {
                if (target.tag == path && bitmap != null) {
                    thumbnailCache.put(path, bitmap)
                    target.setImageBitmap(bitmap)
                    fallback.visibility = View.GONE
                }
            }
        }
    }

    private fun decodeScaledBitmap(path: String, targetPx: Int): Bitmap? {
        return try {
            val file = File(path)
            if (!file.exists()) {
                return null
            }
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            val width = bounds.outWidth
            val height = bounds.outHeight
            if (width <= 0 || height <= 0) {
                return null
            }
            var sampleSize = 1
            while ((width / sampleSize) > targetPx * 2 && (height / sampleSize) > targetPx * 2) {
                sampleSize *= 2
            }
            val opts = BitmapFactory.Options().apply {
                inSampleSize = max(1, sampleSize)
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            BitmapFactory.decodeFile(path, opts)
        } catch (_: Throwable) {
            null
        }
    }

    private fun truncateName(value: String, maxChars: Int): String {
        if (value.length <= maxChars) {
            return value
        }
        return "${value.substring(0, maxChars - 1)}…"
    }

    private fun applyCursorColor(view: EditText, color: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val cursor = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                setSize(dp(2).coerceAtLeast(2), dp(18))
                cornerRadius = dpF(1f)
                setColor(color)
            }
            view.textCursorDrawable = cursor
        }
    }

    private fun attachPressAlpha(view: View) {
        view.setOnTouchListener { v, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> v.alpha = 0.65f
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> v.alpha = 1f
            }
            false
        }
    }

    private fun withAlpha(color: Int, factor: Float): Int {
        val alpha = (Color.alpha(color) * factor).roundToInt().coerceIn(0, 255)
        return Color.argb(alpha, Color.red(color), Color.green(color), Color.blue(color))
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density).roundToInt()

    private fun dpF(value: Float): Float =
        value * resources.displayMetrics.density
}
