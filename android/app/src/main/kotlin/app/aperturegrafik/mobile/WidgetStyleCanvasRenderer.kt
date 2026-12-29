package app.aperturegrafik.mobile

import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.util.LruCache
import androidx.annotation.Keep
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

@Keep
enum class WidgetDesignStyle {
    SWISS,
    LIQUID_GLASS,
    SKEUOMORPHISM,
    NEUMORPHISM,
    NEOBRUTALISM,
    CLAYMORPHISM;

    companion object {
        fun parse(raw: String?): WidgetDesignStyle {
            return when (raw?.trim()?.lowercase()) {
                "liquidglass", "liquid_glass" -> LIQUID_GLASS
                "skeuomorphism", "braun" -> SKEUOMORPHISM
                "neumorphism" -> NEUMORPHISM
                "neobrutalism", "neobrutal" -> NEOBRUTALISM
                "claymorphism", "clay" -> CLAYMORPHISM
                else -> SWISS
            }
        }
    }
}

@Keep
data class WidgetPalette(
    val primaryText: Int,
    val secondaryText: Int,
    val mutedText: Int,
    val accent: Int,
    val badgeBg: Int,
    val badgeText: Int,
    val todayCellBg: Int,
    val dayCellBg: Int,
    val progressTrack: Int,
    val progressFill: Int,
)

@Keep
object WidgetStyleCanvasRenderer {

    private const val BITMAP_CACHE_MAX_KB = 2048

    // Bounded in-memory bitmap cache; entries are never manually recycled while
    // RemoteViews may still serialize them across Binder.
    private val bitmapCache = object : LruCache<String, Bitmap>(BITMAP_CACHE_MAX_KB) {
        override fun sizeOf(key: String, value: Bitmap): Int {
            return (value.allocationByteCount / 1024).coerceAtLeast(1)
        }
    }

    private inline fun cachedBitmap(key: String, builder: () -> Bitmap): Bitmap {
        synchronized(bitmapCache) {
            bitmapCache.get(key)?.let { existing ->
                if (!existing.isRecycled) return existing
            }
        }
        val created = builder()
        synchronized(bitmapCache) {
            bitmapCache.put(key, created)
        }
        return created
    }

    fun paletteFor(
        style: WidgetDesignStyle,
        isDark: Boolean,
        accentColor: Int,
    ): WidgetPalette {
        val safeAccent = if (accentColor == 0) 0xFFD92B2B.toInt() else accentColor
        return when (style) {
            WidgetDesignStyle.SWISS -> {
                if (isDark) {
                    WidgetPalette(
                        primaryText = 0xFFF5F4F0.toInt(),
                        secondaryText = 0xFFE2E8F0.toInt(),
                        mutedText = 0xFF94A3B8.toInt(),
                        accent = safeAccent,
                        badgeBg = withAlpha(safeAccent, 0x33),
                        badgeText = 0xFFF5F4F0.toInt(),
                        todayCellBg = withAlpha(safeAccent, 0x38),
                        dayCellBg = 0xFF17191E.toInt(),
                        progressTrack = 0xFF262A32.toInt(),
                        progressFill = safeAccent,
                    )
                } else {
                    WidgetPalette(
                        primaryText = 0xFF111214.toInt(),
                        secondaryText = 0xFF334155.toInt(),
                        mutedText = 0xFF64748B.toInt(),
                        accent = safeAccent,
                        badgeBg = withAlpha(safeAccent, 0x22),
                        badgeText = safeAccent,
                        todayCellBg = withAlpha(safeAccent, 0x24),
                        dayCellBg = 0xFFEAE7DF.toInt(),
                        progressTrack = 0xFFDAD6CC.toInt(),
                        progressFill = safeAccent,
                    )
                }
            }

            WidgetDesignStyle.LIQUID_GLASS -> {
                if (isDark) {
                    WidgetPalette(
                        primaryText = 0xFFF8FAFC.toInt(),
                        secondaryText = 0xFFCBD5E1.toInt(),
                        mutedText = 0xFF94A3B8.toInt(),
                        accent = safeAccent,
                        badgeBg = 0x33FFFFFF,
                        badgeText = 0xFFF8FAFC.toInt(),
                        todayCellBg = withAlpha(safeAccent, 0x44),
                        dayCellBg = 0x22FFFFFF,
                        progressTrack = 0x33FFFFFF,
                        progressFill = safeAccent,
                    )
                } else {
                    WidgetPalette(
                        primaryText = 0xFF0F172A.toInt(),
                        secondaryText = 0xFF334155.toInt(),
                        mutedText = 0xFF475569.toInt(),
                        accent = safeAccent,
                        badgeBg = withAlpha(safeAccent, 0x22),
                        badgeText = 0xFF0F172A.toInt(),
                        todayCellBg = withAlpha(safeAccent, 0x2E),
                        dayCellBg = 0x44FFFFFF,
                        progressTrack = 0x330F172A,
                        progressFill = safeAccent,
                    )
                }
            }

            WidgetDesignStyle.SKEUOMORPHISM -> {
                if (isDark) {
                    WidgetPalette(
                        primaryText = 0xFFF3F4F6.toInt(),
                        secondaryText = 0xFFD1D5DB.toInt(),
                        mutedText = 0xFF9CA3AF.toInt(),
                        accent = safeAccent,
                        badgeBg = 0xFF14161A.toInt(),
                        badgeText = safeAccent,
                        todayCellBg = withAlpha(safeAccent, 0x33),
                        dayCellBg = 0xFF1A1C21.toInt(),
                        progressTrack = 0xFF121417.toInt(),
                        progressFill = safeAccent,
                    )
                } else {
                    WidgetPalette(
                        primaryText = 0xFF181A1F.toInt(),
                        secondaryText = 0xFF374151.toInt(),
                        mutedText = 0xFF6B7280.toInt(),
                        accent = safeAccent,
                        badgeBg = 0xFFD1D5DB.toInt(),
                        badgeText = 0xFF181A1F.toInt(),
                        todayCellBg = withAlpha(safeAccent, 0x26),
                        dayCellBg = 0xFFD9DCE2.toInt(),
                        progressTrack = 0xFFC4C8D0.toInt(),
                        progressFill = safeAccent,
                    )
                }
            }

            WidgetDesignStyle.NEUMORPHISM -> {
                if (isDark) {
                    WidgetPalette(
                        primaryText = 0xFFF1F5F9.toInt(),
                        secondaryText = 0xFFCBD5E1.toInt(),
                        mutedText = 0xFF94A3B8.toInt(),
                        accent = safeAccent,
                        badgeBg = 0xFF282D38.toInt(),
                        badgeText = 0xFFF1F5F9.toInt(),
                        todayCellBg = withAlpha(safeAccent, 0x33),
                        dayCellBg = 0xFF252A34.toInt(),
                        progressTrack = 0xFF151820.toInt(),
                        progressFill = safeAccent,
                    )
                } else {
                    WidgetPalette(
                        primaryText = 0xFF1E293B.toInt(),
                        secondaryText = 0xFF475569.toInt(),
                        mutedText = 0xFF64748B.toInt(),
                        accent = safeAccent,
                        badgeBg = 0xFFD8DFE9.toInt(),
                        badgeText = 0xFF1E293B.toInt(),
                        todayCellBg = withAlpha(safeAccent, 0x24),
                        dayCellBg = 0xFFDCE2EC.toInt(),
                        progressTrack = 0xFFCBD5E1.toInt(),
                        progressFill = safeAccent,
                    )
                }
            }

            WidgetDesignStyle.NEOBRUTALISM -> {
                if (isDark) {
                    WidgetPalette(
                        primaryText = 0xFFF8FAFC.toInt(),
                        secondaryText = 0xFFE2E8F0.toInt(),
                        mutedText = 0xFF94A3B8.toInt(),
                        accent = safeAccent,
                        badgeBg = safeAccent,
                        badgeText = contrastTextFor(safeAccent),
                        todayCellBg = withAlpha(safeAccent, 0x44),
                        dayCellBg = 0xFF2B2F3A.toInt(),
                        progressTrack = 0xFF121419.toInt(),
                        progressFill = safeAccent,
                    )
                } else {
                    WidgetPalette(
                        primaryText = 0xFF111111.toInt(),
                        secondaryText = 0xFF1F2937.toInt(),
                        mutedText = 0xFF4B5563.toInt(),
                        accent = safeAccent,
                        badgeBg = 0xFFFFE500.toInt(),
                        badgeText = 0xFF111111.toInt(),
                        todayCellBg = 0xFFFFE500.toInt(),
                        dayCellBg = 0xFFF3EFE2.toInt(),
                        progressTrack = 0xFFE5E0D0.toInt(),
                        progressFill = safeAccent,
                    )
                }
            }

            WidgetDesignStyle.CLAYMORPHISM -> {
                if (isDark) {
                    WidgetPalette(
                        primaryText = 0xFFF8FAFC.toInt(),
                        secondaryText = 0xFFE0E7FF.toInt(),
                        mutedText = 0xFFA5B4FC.toInt(),
                        accent = safeAccent,
                        badgeBg = 0x33FFFFFF,
                        badgeText = 0xFFF8FAFC.toInt(),
                        todayCellBg = withAlpha(safeAccent, 0x48),
                        dayCellBg = 0xFF2E3354.toInt(),
                        progressTrack = 0xFF1B1E36.toInt(),
                        progressFill = safeAccent,
                    )
                } else {
                    WidgetPalette(
                        primaryText = 0xFF1E1B4B.toInt(),
                        secondaryText = 0xFF3730A3.toInt(),
                        mutedText = 0xFF4F46E5.toInt(),
                        accent = safeAccent,
                        badgeBg = 0xFFE0E7FF.toInt(),
                        badgeText = 0xFF312E81.toInt(),
                        todayCellBg = withAlpha(safeAccent, 0x2B),
                        dayCellBg = 0xFFE0E7FF.toInt(),
                        progressTrack = 0xFFC7D2FE.toInt(),
                        progressFill = safeAccent,
                    )
                }
            }
        }
    }

    /**
     * Renders a crisp style surface bitmap bounded safely within Binder transaction limits (~1MB).
     */
    fun renderBackground(
        widthDp: Int,
        heightDp: Int,
        style: WidgetDesignStyle,
        isDark: Boolean,
        accentColor: Int,
    ): Bitmap {
        val safeAccent = if (accentColor == 0) 0xFFD92B2B.toInt() else accentColor
        val safeWidthDp = widthDp.coerceIn(80, 520)
        val safeHeightDp = heightDp.coerceIn(44, 460)
        val maxSide = max(safeWidthDp, safeHeightDp)
        // Keep max pixel dimension <= 360px (~388 KB ARGB_8888 max) so RemoteViews stays well
        // within the shared 1MB Binder transaction budget even with badge, progress bar & strip cells.
        val scale = min(1.6f, 360f / maxSide.toFloat())
        val w = (safeWidthDp * scale).roundToInt().coerceAtLeast(64)
        val h = (safeHeightDp * scale).roundToInt().coerceAtLeast(44)
        val cacheKey = "bg:$w:$h:${style.name}:$isDark:$safeAccent"

        return cachedBitmap(cacheKey) {
            fun dp(v: Float): Float = v * scale
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)

            when (style) {
                WidgetDesignStyle.SWISS -> {
                    val r = dp(2f)
                    val rect = RectF(dp(0.75f), dp(0.75f), w - dp(0.75f), h - dp(0.75f))
                    paint.style = Paint.Style.FILL
                    paint.color = if (isDark) 0xFF0F1012.toInt() else 0xFFF5F4F0.toInt()
                    canvas.drawRoundRect(rect, r, r, paint)

                    // Architectural hairline grid
                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = max(1f, dp(0.6f))
                    paint.color = if (isDark) 0xFF1D1F25.toInt() else 0xFFE2DFD7.toInt()
                    val step = dp(28f)
                    var x = step
                    while (x < w - step * 0.4f) {
                        canvas.drawLine(x, dp(1f), x, h - dp(1f), paint)
                        x += step
                    }
                    var y = step
                    while (y < h - step * 0.4f) {
                        canvas.drawLine(dp(1f), y, w - dp(1f), y, paint)
                        y += step
                    }

                    // Crisp Swiss border
                    paint.strokeWidth = max(1.5f, dp(1.2f))
                    paint.color = if (isDark) 0xFF2D3139.toInt() else 0xFFCBC6B8.toInt()
                    canvas.drawRoundRect(rect, r, r, paint)

                    // Signature Swiss accent edge bar on the left
                    paint.style = Paint.Style.FILL
                    paint.color = safeAccent
                    canvas.drawRect(dp(1f), dp(1f), dp(4f), h - dp(1f), paint)
                }

                WidgetDesignStyle.LIQUID_GLASS -> {
                    val r = dp(20f)
                    val rect = RectF(dp(0.8f), dp(0.8f), w - dp(0.8f), h - dp(0.8f))
                    val cStart = if (isDark) blendColor(0xE60D1526.toInt(), safeAccent, 0.14f)
                    else blendColor(0xE8F8FAFC.toInt(), safeAccent, 0.08f)
                    val cEnd = if (isDark) 0xCC16233B.toInt() else 0xD9E2E8F0.toInt()

                    paint.style = Paint.Style.FILL
                    paint.shader = LinearGradient(
                        0f, 0f, w.toFloat(), h.toFloat(),
                        cStart, cEnd, Shader.TileMode.CLAMP,
                    )
                    canvas.drawRoundRect(rect, r, r, paint)
                    paint.shader = null

                    // Soft frosted specular sheen across top-left
                    paint.shader = LinearGradient(
                        0f, 0f, 0f, h * 0.48f,
                        if (isDark) 0x26FFFFFF else 0x80FFFFFF.toInt(),
                        0x00FFFFFF,
                        Shader.TileMode.CLAMP,
                    )
                    canvas.drawRoundRect(rect, r, r, paint)
                    paint.shader = null

                    // Outer frosted rim
                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = max(1f, dp(1f))
                    paint.color = if (isDark) 0x44FFFFFF else 0xAAFFFFFF.toInt()
                    canvas.drawRoundRect(rect, r, r, paint)

                    // Crisp 1dp top specular rim
                    paint.strokeWidth = max(1.5f, dp(1.2f))
                    paint.color = if (isDark) 0x8CFFFFFF.toInt() else 0xFFFFFFFF.toInt()
                    canvas.drawLine(r * 0.85f, dp(1.4f), w - r * 0.85f, dp(1.4f), paint)
                }

                WidgetDesignStyle.SKEUOMORPHISM -> {
                    val r = dp(16f)
                    val rect = RectF(dp(1f), dp(1f), w - dp(1f), h - dp(1f))
                    paint.style = Paint.Style.FILL
                    paint.shader = LinearGradient(
                        0f, 0f, 0f, h.toFloat(),
                        if (isDark) 0xFF2B2E35.toInt() else 0xFFF1F3F6.toInt(),
                        if (isDark) 0xFF191B20.toInt() else 0xFFD5D9E0.toInt(),
                        Shader.TileMode.CLAMP,
                    )
                    canvas.drawRoundRect(rect, r, r, paint)
                    paint.shader = null

                    // Outer metallic bezel
                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = max(1.5f, dp(1.2f))
                    paint.color = if (isDark) 0xFF3E434D.toInt() else 0xFFB8BEC8.toInt()
                    canvas.drawRoundRect(rect, r, r, paint)

                    // Top specular bevel
                    paint.strokeWidth = max(1.5f, dp(1.3f))
                    paint.color = if (isDark) 0x38FFFFFF else 0xE6FFFFFF.toInt()
                    canvas.drawLine(r * 0.7f, dp(2f), w - r * 0.7f, dp(2f), paint)

                    // Bottom shadow bevel
                    paint.color = if (isDark) 0x99000000.toInt() else 0x38000000
                    canvas.drawLine(r * 0.7f, h - dp(2f), w - r * 0.7f, h - dp(2f), paint)
                }

                WidgetDesignStyle.NEUMORPHISM -> {
                    val pad = dp(5f)
                    val r = dp(20f)
                    val rect = RectF(pad, pad, w - pad, h - pad)

                    // Dual soft shadows (light top-left, dark bottom-right)
                    val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG)
                    shadowPaint.style = Paint.Style.FILL
                    shadowPaint.maskFilter = BlurMaskFilter(dp(4.5f), BlurMaskFilter.Blur.NORMAL)

                    // Bottom-right dark shadow
                    shadowPaint.color = if (isDark) 0x99080A0E.toInt() else 0x458A99AD
                    val darkRect = RectF(rect)
                    darkRect.offset(dp(2.5f), dp(2.5f))
                    canvas.drawRoundRect(darkRect, r, r, shadowPaint)

                    // Top-left light shadow
                    shadowPaint.color = if (isDark) 0x26FFFFFF else 0xCCFFFFFF.toInt()
                    val lightRect = RectF(rect)
                    lightRect.offset(-dp(2.5f), -dp(2.5f))
                    canvas.drawRoundRect(lightRect, r, r, shadowPaint)

                    // Soft extruded surface
                    paint.style = Paint.Style.FILL
                    paint.color = if (isDark) 0xFF1E222B.toInt() else 0xFFE6EAF0.toInt()
                    canvas.drawRoundRect(rect, r, r, paint)

                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = max(1f, dp(0.8f))
                    paint.color = if (isDark) 0x1AFFFFFF else 0x66FFFFFF
                    canvas.drawRoundRect(rect, r, r, paint)
                }

                WidgetDesignStyle.NEOBRUTALISM -> {
                    val shadowOffset = dp(4f)
                    val borderW = max(2f, dp(2.5f))
                    val r = dp(6f)
                    val halfB = borderW / 2f

                    val shadowRect = RectF(
                        shadowOffset,
                        shadowOffset,
                        w.toFloat() - halfB,
                        h.toFloat() - halfB,
                    )
                    paint.style = Paint.Style.FILL
                    paint.color = if (isDark) 0xFF000000.toInt() else 0xFF111111.toInt()
                    canvas.drawRoundRect(shadowRect, r, r, paint)

                    val cardRect = RectF(
                        halfB,
                        halfB,
                        w - shadowOffset - halfB,
                        h - shadowOffset - halfB,
                    )
                    paint.color = if (isDark) 0xFF20242C.toInt() else 0xFFFFFDF7.toInt()
                    canvas.drawRoundRect(cardRect, r, r, paint)

                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = borderW
                    paint.color = if (isDark) safeAccent else 0xFF111111.toInt()
                    canvas.drawRoundRect(cardRect, r, r, paint)
                }

                WidgetDesignStyle.CLAYMORPHISM -> {
                    val pad = dp(4.5f)
                    val r = dp(24f)
                    val rect = RectF(pad, pad, w - pad, h - pad)

                    // Soft tinted drop shadow
                    val dropPaint = Paint(Paint.ANTI_ALIAS_FLAG)
                    dropPaint.style = Paint.Style.FILL
                    dropPaint.maskFilter = BlurMaskFilter(dp(4.5f), BlurMaskFilter.Blur.NORMAL)
                    dropPaint.color = if (isDark) 0x800B0D1F.toInt() else withAlpha(safeAccent, 0x33)
                    val shadowRect = RectF(rect)
                    shadowRect.offset(0f, dp(2.5f))
                    canvas.drawRoundRect(shadowRect, r, r, dropPaint)

                    // Plump sculpted body
                    paint.style = Paint.Style.FILL
                    paint.shader = LinearGradient(
                        0f, pad, 0f, h - pad,
                        if (isDark) 0xFF2C3152.toInt() else 0xFFF5F7FF.toInt(),
                        if (isDark) 0xFF1F233D.toInt() else 0xFFE3E9FF.toInt(),
                        Shader.TileMode.CLAMP,
                    )
                    canvas.drawRoundRect(rect, r, r, paint)
                    paint.shader = null

                    // Inner plump highlight along top-left rim
                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = max(2f, dp(2f))
                    paint.color = if (isDark) 0x2EFFFFFF else 0xE6FFFFFF.toInt()
                    val innerHighlight = RectF(
                        rect.left + dp(1.5f),
                        rect.top + dp(1.5f),
                        rect.right - dp(1.5f),
                        rect.bottom - dp(1.5f),
                    )
                    canvas.drawRoundRect(
                        innerHighlight,
                        max(2f, r - dp(1.5f)),
                        max(2f, r - dp(1.5f)),
                        paint,
                    )
                }
            }

            bitmap
        }
    }

    fun renderProgressBar(
        widthPx: Int,
        heightPx: Int,
        progress: Float,
        style: WidgetDesignStyle,
        isDark: Boolean,
        accentColor: Int,
    ): Bitmap {
        val w = widthPx.coerceIn(60, 280)
        val h = heightPx.coerceIn(8, 20)
        val clamped = progress.coerceIn(0f, 1f)
        val pctBucket = (clamped * 100f).roundToInt()
        val safeAccent = if (accentColor == 0) 0xFFD92B2B.toInt() else accentColor
        val cacheKey = "bar:$w:$h:$pctBucket:${style.name}:$isDark:$safeAccent"

        return cachedBitmap(cacheKey) {
            val palette = paletteFor(style, isDark, safeAccent)
            val radius = when (style) {
                WidgetDesignStyle.SWISS -> 0f
                WidgetDesignStyle.NEOBRUTALISM -> 2f
                else -> h / 2f
            }

            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)

            paint.style = Paint.Style.FILL
            paint.color = palette.progressTrack
            canvas.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), radius, radius, paint)

            if (clamped > 0.01f) {
                val fillW = max(h.toFloat(), w * clamped).coerceAtMost(w.toFloat())
                paint.color = palette.progressFill
                canvas.drawRoundRect(RectF(0f, 0f, fillW, h.toFloat()), radius, radius, paint)
            }
            bitmap
        }
    }

    fun boxRadiusFor(style: WidgetDesignStyle): Float = when (style) {
        WidgetDesignStyle.SWISS -> 4f
        WidgetDesignStyle.NEOBRUTALISM -> 4f
        WidgetDesignStyle.CLAYMORPHISM -> 16f
        WidgetDesignStyle.NEUMORPHISM -> 14f
        WidgetDesignStyle.LIQUID_GLASS -> 12f
        WidgetDesignStyle.SKEUOMORPHISM -> 10f
    }

    fun renderBadgeBackground(
        label: String,
        style: WidgetDesignStyle,
        palette: WidgetPalette,
    ): Bitmap {
        // Estimate badge pixel width from text length so ImageView fitXY preserves crisp corners
        // and uniform border thickness without excessive bitmap resolution.
        val charCount = label.trim().length.coerceIn(2, 24)
        val widthPx = (charCount * 12 + 34).coerceIn(72, 240)
        val heightPx = 40
        val radiusPx = (boxRadiusFor(style) * 1.25f).coerceIn(3f, 18f)
        return renderRoundedBox(
            widthPx = widthPx,
            heightPx = heightPx,
            fillColor = palette.badgeBg,
            borderColor = palette.accent,
            borderWidthPx = 2f,
            radiusPx = radiusPx,
        )
    }

    fun renderRoundedBox(
        widthPx: Int,
        heightPx: Int,
        fillColor: Int,
        borderColor: Int = Color.TRANSPARENT,
        borderWidthPx: Float = 0f,
        radiusPx: Float = 12f,
    ): Bitmap {
        val w = widthPx.coerceIn(16, 260)
        val h = heightPx.coerceIn(16, 160)
        val strokeKey = (borderWidthPx * 10f).roundToInt()
        val radiusKey = (radiusPx * 10f).roundToInt()
        val cacheKey = "box:$w:$h:$fillColor:$borderColor:$strokeKey:$radiusKey"

        return cachedBitmap(cacheKey) {
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val inset = if (borderWidthPx > 0f && borderColor != Color.TRANSPARENT) borderWidthPx / 2f else 0f
            val rect = RectF(inset, inset, w - inset, h - inset)
            val r = radiusPx.coerceIn(0f, min(w, h) / 2f)

            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.style = Paint.Style.FILL
            paint.color = fillColor
            canvas.drawRoundRect(rect, r, r, paint)

            if (borderWidthPx > 0f && borderColor != Color.TRANSPARENT) {
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = borderWidthPx
                paint.color = borderColor
                canvas.drawRoundRect(rect, r, r, paint)
            }
            bitmap
        }
    }

    fun renderPillDot(
        widthPx: Int,
        heightPx: Int,
        color: Int,
        sharp: Boolean,
    ): Bitmap {
        val w = widthPx.coerceIn(8, 64)
        val h = heightPx.coerceIn(4, 24)
        val cacheKey = "dot:$w:$h:$color:$sharp"

        return cachedBitmap(cacheKey) {
            val r = if (sharp) 1f else h / 2f
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                this.color = color
            }
            canvas.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), r, r, paint)
            bitmap
        }
    }

    private fun withAlpha(color: Int, alpha: Int): Int {
        return (color and 0x00FFFFFF) or ((alpha and 0xFF) shl 24)
    }

    private fun blendColor(base: Int, tint: Int, ratio: Float): Int {
        val inv = 1f - ratio
        val a = Color.alpha(base)
        val r = (Color.red(base) * inv + Color.red(tint) * ratio).roundToInt().coerceIn(0, 255)
        val g = (Color.green(base) * inv + Color.green(tint) * ratio).roundToInt().coerceIn(0, 255)
        val b = (Color.blue(base) * inv + Color.blue(tint) * ratio).roundToInt().coerceIn(0, 255)
        return Color.argb(a, r, g, b)
    }

    private fun contrastTextFor(bgColor: Int): Int {
        val luminance = (0.299 * Color.red(bgColor) + 0.587 * Color.green(bgColor) + 0.114 * Color.blue(bgColor)) / 255.0
        return if (luminance > 0.55) 0xFF111111.toInt() else 0xFFFFFFFF.toInt()
    }
}
