package app.ohmyastrbot.oh_my_astrbot

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.drawable.Drawable

internal abstract class VectorStrokeDrawable(
    color: Int,
    private val intrinsicSizePx: Int,
) : Drawable() {

    protected val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    protected val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        style = Paint.Style.FILL
    }

    var iconColor: Int = color
        set(value) {
            if (field != value) {
                field = value
                paint.color = value
                fillPaint.color = value
                invalidateSelf()
            }
        }

    override fun getIntrinsicWidth(): Int = intrinsicSizePx
    override fun getIntrinsicHeight(): Int = intrinsicSizePx

    override fun setAlpha(alpha: Int) {
        paint.alpha = alpha
        fillPaint.alpha = alpha
        invalidateSelf()
    }

    override fun setColorFilter(colorFilter: ColorFilter?) {
        paint.colorFilter = colorFilter
        fillPaint.colorFilter = colorFilter
        invalidateSelf()
    }

    @Deprecated("Deprecated in Java")
    override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
}

internal class MenuIconDrawable(color: Int, sizePx: Int) :
    VectorStrokeDrawable(color, sizePx) {
    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        val cx = b.left + w / 2f
        val cy = b.top + h / 2f
        paint.strokeWidth = w * 0.085f
        val halfSpan = w * 0.31f
        val offset = h * 0.21f
        canvas.drawLine(cx - halfSpan, cy - offset, cx + halfSpan, cy - offset, paint)
        canvas.drawLine(cx - halfSpan, cy, cx + halfSpan, cy, paint)
        canvas.drawLine(cx - halfSpan, cy + offset, cx + halfSpan, cy + offset, paint)
    }
}

internal class MoreHorizIconDrawable(color: Int, sizePx: Int) :
    VectorStrokeDrawable(color, sizePx) {
    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val cx = b.left + w / 2f
        val cy = b.top + b.height() / 2f
        val r = w * 0.072f
        val dx = w * 0.23f
        canvas.drawCircle(cx - dx, cy, r, fillPaint)
        canvas.drawCircle(cx, cy, r, fillPaint)
        canvas.drawCircle(cx + dx, cy, r, fillPaint)
    }
}

internal class ChevronDownIconDrawable(color: Int, sizePx: Int) :
    VectorStrokeDrawable(color, sizePx) {
    private val path = Path()

    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        val cx = b.left + w / 2f
        val cy = b.top + h / 2f
        paint.strokeWidth = w * 0.12f
        val dx = w * 0.24f
        val dy = h * 0.13f
        path.reset()
        path.moveTo(cx - dx, cy - dy)
        path.lineTo(cx, cy + dy)
        path.lineTo(cx + dx, cy - dy)
        canvas.drawPath(path, paint)
    }
}

internal class PlusIconDrawable(color: Int, sizePx: Int) :
    VectorStrokeDrawable(color, sizePx) {
    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        val cx = b.left + w / 2f
        val cy = b.top + h / 2f
        paint.strokeWidth = w * 0.088f
        val arm = w * 0.28f
        canvas.drawLine(cx - arm, cy, cx + arm, cy, paint)
        canvas.drawLine(cx, cy - arm, cx, cy + arm, paint)
    }
}

internal class MicIconDrawable(color: Int, sizePx: Int) :
    VectorStrokeDrawable(color, sizePx) {
    private val rect = RectF()
    private val arcRect = RectF()

    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        val cx = b.left + w / 2f
        val top = b.top.toFloat()
        paint.strokeWidth = w * 0.078f

        val capW = w * 0.25f
        val capTop = top + h * 0.14f
        val capBottom = top + h * 0.56f
        rect.set(cx - capW / 2f, capTop, cx + capW / 2f, capBottom)
        canvas.drawRoundRect(rect, capW / 2f, capW / 2f, paint)

        val arcR = w * 0.24f
        val arcCy = top + h * 0.45f
        arcRect.set(cx - arcR, arcCy - arcR, cx + arcR, arcCy + arcR)
        canvas.drawArc(arcRect, 0f, 180f, false, paint)

        val stemTop = arcCy + arcR
        val baseY = top + h * 0.83f
        canvas.drawLine(cx, stemTop, cx, baseY, paint)
        canvas.drawLine(cx - w * 0.15f, baseY, cx + w * 0.15f, baseY, paint)
    }
}

internal class ArrowUpIconDrawable(color: Int, sizePx: Int) :
    VectorStrokeDrawable(color, sizePx) {
    private val path = Path()

    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        val cx = b.left + w / 2f
        val cy = b.top + h / 2f
        paint.strokeWidth = w * 0.105f
        val headSpan = w * 0.25f
        val tipY = cy - h * 0.27f
        val bottomY = cy + h * 0.27f

        canvas.drawLine(cx, tipY + w * 0.02f, cx, bottomY, paint)
        path.reset()
        path.moveTo(cx - headSpan, tipY + headSpan)
        path.lineTo(cx, tipY)
        path.lineTo(cx + headSpan, tipY + headSpan)
        canvas.drawPath(path, paint)
    }
}

internal class StopIconDrawable(color: Int, sizePx: Int) :
    VectorStrokeDrawable(color, sizePx) {
    private val rect = RectF()

    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        val half = w * 0.24f
        val cx = b.left + w / 2f
        val cy = b.top + h / 2f
        rect.set(cx - half, cy - half, cx + half, cy + half)
        val r = w * 0.08f
        canvas.drawRoundRect(rect, r, r, fillPaint)
    }
}

internal class FileIconDrawable(color: Int, sizePx: Int) :
    VectorStrokeDrawable(color, sizePx) {
    private val path = Path()

    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        val l = b.left + w * 0.22f
        val r = b.left + w * 0.78f
        val t = b.top + h * 0.14f
        val bt = b.top + h * 0.86f
        val fold = w * 0.18f
        paint.strokeWidth = w * 0.08f
        path.reset()
        path.moveTo(l, t)
        path.lineTo(r - fold, t)
        path.lineTo(r, t + fold)
        path.lineTo(r, bt)
        path.lineTo(l, bt)
        path.close()
        canvas.drawPath(path, paint)

        path.reset()
        path.moveTo(r - fold, t)
        path.lineTo(r - fold, t + fold)
        path.lineTo(r, t + fold)
        canvas.drawPath(path, paint)
    }
}

internal class CloseIconDrawable(color: Int, sizePx: Int) :
    VectorStrokeDrawable(color, sizePx) {
    override fun draw(canvas: Canvas) {
        val b = bounds
        val w = b.width().toFloat()
        val h = b.height().toFloat()
        val cx = b.left + w / 2f
        val cy = b.top + h / 2f
        paint.strokeWidth = w * 0.14f
        val arm = w * 0.25f
        canvas.drawLine(cx - arm, cy - arm, cx + arm, cy + arm, paint)
        canvas.drawLine(cx + arm, cy - arm, cx - arm, cy + arm, paint)
    }
}

internal class StatusDotDrawable(color: Int, sizePx: Int, private val dotDiameterPx: Float) :
    VectorStrokeDrawable(color, sizePx) {
    private val glowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
    }

    override fun draw(canvas: Canvas) {
        val b = bounds
        val cx = b.left + b.width() / 2f
        val cy = b.top + b.height() / 2f
        val r = dotDiameterPx / 2f
        glowPaint.color = Color.argb(
            (0.26f * 255).toInt(),
            Color.red(iconColor),
            Color.green(iconColor),
            Color.blue(iconColor),
        )
        canvas.drawCircle(cx, cy, r * 1.9f, glowPaint)
        canvas.drawCircle(cx, cy, r, fillPaint)
    }
}
