package app.ohmyastrbot.oh_my_astrbot

import android.content.Context
import android.graphics.Insets
import android.graphics.Rect
import android.os.Build
import android.view.MotionEvent
import android.view.WindowInsets
import android.view.WindowInsetsAnimation
import android.widget.FrameLayout
import androidx.annotation.RequiresApi

/**
 * Wraps the FlutterView so the Android chat chrome owns IME synchronization.
 *
 * When [blockImeInsets] is true, IME window insets and IME inset animations
 * are stripped before reaching FlutterView so Flutter does zero layout, JNI,
 * or TextInput work during keyboard open/close while moving in hardware
 * translationY lockstep with the native composer.
 */
class ImeBlockingClipLayout(context: Context) : FrameLayout(context) {

    var blockImeInsets: Boolean = false

    var clipTopPx: Int = 0
        set(value) {
            if (field != value) {
                field = value
                applyClip()
            }
        }

    private fun applyClip() {
        clipBounds = if (clipTopPx > 0 && width > 0 && height > 0) {
            Rect(0, clipTopPx.coerceAtMost(height), width, height)
        } else {
            null
        }
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        super.onLayout(changed, left, top, right, bottom)
        applyClip()
    }

    override fun dispatchApplyWindowInsets(insets: WindowInsets): WindowInsets {
        if (blockImeInsets && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val stripped = stripIme(insets)
            return super.dispatchApplyWindowInsets(stripped)
        }
        return super.dispatchApplyWindowInsets(insets)
    }

    @RequiresApi(Build.VERSION_CODES.R)
    override fun dispatchWindowInsetsAnimationPrepare(animation: WindowInsetsAnimation) {
        if (blockImeInsets && (animation.typeMask and WindowInsets.Type.ime()) != 0) {
            return
        }
        super.dispatchWindowInsetsAnimationPrepare(animation)
    }

    @RequiresApi(Build.VERSION_CODES.R)
    override fun dispatchWindowInsetsAnimationStart(
        animation: WindowInsetsAnimation,
        bounds: WindowInsetsAnimation.Bounds,
    ): WindowInsetsAnimation.Bounds {
        if (blockImeInsets && (animation.typeMask and WindowInsets.Type.ime()) != 0) {
            return bounds
        }
        return super.dispatchWindowInsetsAnimationStart(animation, bounds)
    }

    @RequiresApi(Build.VERSION_CODES.R)
    override fun dispatchWindowInsetsAnimationProgress(
        insets: WindowInsets,
        runningAnimations: MutableList<WindowInsetsAnimation>,
    ): WindowInsets {
        if (!blockImeInsets) {
            return super.dispatchWindowInsetsAnimationProgress(insets, runningAnimations)
        }
        val nonIme = runningAnimations.filter { (it.typeMask and WindowInsets.Type.ime()) == 0 }
        if (nonIme.isEmpty()) {
            return insets
        }
        return super.dispatchWindowInsetsAnimationProgress(stripIme(insets), nonIme)
    }

    @RequiresApi(Build.VERSION_CODES.R)
    override fun dispatchWindowInsetsAnimationEnd(animation: WindowInsetsAnimation) {
        if (blockImeInsets && (animation.typeMask and WindowInsets.Type.ime()) != 0) {
            return
        }
        super.dispatchWindowInsetsAnimationEnd(animation)
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (clipTopPx > 0 && ev.actionMasked == MotionEvent.ACTION_DOWN && ev.y < clipTopPx) {
            return false
        }
        return super.dispatchTouchEvent(ev)
    }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun stripIme(insets: WindowInsets): WindowInsets {
        return WindowInsets.Builder(insets)
            .setInsets(WindowInsets.Type.ime(), Insets.NONE)
            .build()
    }
}
