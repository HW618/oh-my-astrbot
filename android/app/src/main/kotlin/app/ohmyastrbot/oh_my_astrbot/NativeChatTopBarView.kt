package app.ohmyastrbot.oh_my_astrbot

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.roundToInt

/**
 * Native Android replica of Flutter's [_ChatTopBar] so the top app bar stays
 * stationary in native View space while Flutter's message viewport is clipped
 * below it during hardware-synchronized IME translation.
 */
class NativeChatTopBarView(context: Context) : LinearLayout(context) {

    var onMenuTap: (() -> Unit)? = null
    var onSubtitleTap: (() -> Unit)? = null
    var onMoreTap: (() -> Unit)? = null
    var onHeightChanged: ((Int) -> Unit)? = null

    private var colors: ChatChromeColors = ChatChromeColors.LIGHT_DEFAULT
    private var statusBarTopPx: Int = 0
    private var lastReportedHeight: Int = -1

    private val contentRow: LinearLayout
    private val menuButton: ImageView
    private val centerContainer: LinearLayout
    private val titleView: TextView
    private val statusDotView: ImageView
    private val subtitleView: TextView
    private val chevronView: ImageView
    private val moreButton: ImageView
    private val dividerView: View

    private val menuDrawable: MenuIconDrawable
    private val statusDotDrawable: StatusDotDrawable
    private val chevronDrawable: ChevronDownIconDrawable
    private val moreDrawable: MoreHorizIconDrawable
    private val centerBgDrawable: GradientDrawable

    init {
        orientation = VERTICAL
        isClickable = true
        isFocusable = false
        setBackgroundColor(colors.bg)

        menuDrawable = MenuIconDrawable(colors.ink2, dp(22))
        menuButton = ImageView(context).apply {
            contentDescription = "会话列表"
            scaleType = ImageView.ScaleType.CENTER
            setImageDrawable(menuDrawable)
            attachPressAlpha(this)
            setOnClickListener { onMenuTap?.invoke() }
        }

        titleView = TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            typeface = semiBoldTypeface()
            setTextColor(colors.ink)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            gravity = Gravity.CENTER
            text = "新对话"
        }

        statusDotDrawable = StatusDotDrawable(colors.success, dp(9), dpF(5f))
        statusDotView = ImageView(context).apply {
            setImageDrawable(statusDotDrawable)
            scaleType = ImageView.ScaleType.CENTER
        }

        subtitleView = TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 10.5f)
            setTextColor(colors.muted)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            text = ""
        }

        chevronDrawable = ChevronDownIconDrawable(colors.subtle, dp(14))
        chevronView = ImageView(context).apply {
            setImageDrawable(chevronDrawable)
            scaleType = ImageView.ScaleType.CENTER
        }

        val subtitleRow = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(statusDotView, LayoutParams(dp(9), dp(9)))
            addView(
                subtitleView,
                LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginStart = dp(3)
                },
            )
            addView(
                chevronView,
                LayoutParams(dp(14), dp(14)).apply {
                    marginStart = dp(2)
                },
            )
        }

        centerBgDrawable = GradientDrawable().apply {
            cornerRadius = dpF(10f)
            setColor(Color.TRANSPARENT)
        }
        centerContainer = LinearLayout(context).apply {
            orientation = VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            background = centerBgDrawable
            setPadding(dp(8), dp(7), dp(8), dp(7))
            isClickable = true
            isFocusable = true
            addView(
                titleView,
                LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT),
            )
            addView(
                subtitleRow,
                LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
                    topMargin = dp(1)
                },
            )
            attachPressAlpha(this)
            setOnClickListener { onSubtitleTap?.invoke() }
        }

        moreDrawable = MoreHorizIconDrawable(colors.ink2, dp(22))
        moreButton = ImageView(context).apply {
            contentDescription = "更多"
            scaleType = ImageView.ScaleType.CENTER
            setImageDrawable(moreDrawable)
            attachPressAlpha(this)
            setOnClickListener { onMoreTap?.invoke() }
        }

        contentRow = LinearLayout(context).apply {
            orientation = HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(4), dp(2), dp(4), 0)
            addView(menuButton, LayoutParams(dp(48), dp(48)))
            addView(centerContainer, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
            addView(moreButton, LayoutParams(dp(48), dp(48)))
        }

        dividerView = View(context).apply {
            setBackgroundColor(colors.line)
        }

        addView(contentRow, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
        addView(dividerView, LayoutParams(LayoutParams.MATCH_PARENT, dp(1).coerceAtLeast(1)))
    }

    fun setStatusBarTopPx(topPx: Int) {
        val clamped = topPx.coerceAtLeast(0)
        if (statusBarTopPx != clamped) {
            statusBarTopPx = clamped
            setPadding(0, clamped, 0, 0)
        }
    }

    fun applyTheme(newColors: ChatChromeColors) {
        colors = newColors
        setBackgroundColor(newColors.bg)
        menuDrawable.iconColor = newColors.ink2
        moreDrawable.iconColor = newColors.ink2
        titleView.setTextColor(newColors.ink)
        statusDotDrawable.iconColor = newColors.success
        subtitleView.setTextColor(newColors.muted)
        chevronDrawable.iconColor = newColors.subtle
        dividerView.setBackgroundColor(newColors.line)
    }

    fun updateContent(title: String, subtitle: String) {
        if (titleView.text.toString() != title) {
            titleView.text = title
        }
        if (subtitleView.text.toString() != subtitle) {
            subtitleView.text = subtitle
        }
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        val h = b - t
        if (h != lastReportedHeight) {
            lastReportedHeight = h
            onHeightChanged?.invoke(h)
        }
    }

    private fun attachPressAlpha(view: View) {
        view.setOnTouchListener { v, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> v.alpha = 0.55f
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> v.alpha = 1f
            }
            false
        }
    }

    private fun semiBoldTypeface(): Typeface {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            Typeface.create(Typeface.SANS_SERIF, 600, false)
        } else {
            Typeface.DEFAULT_BOLD
        }
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density).roundToInt()

    private fun dpF(value: Float): Float =
        value * resources.displayMetrics.density
}
