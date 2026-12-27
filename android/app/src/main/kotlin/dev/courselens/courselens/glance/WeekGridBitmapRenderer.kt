package dev.courselens.courselens.glance

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import dev.courselens.courselens.R
import kotlin.math.min
import kotlin.math.sqrt

object WeekGridBitmapRenderer {
    private val DAY_LABELS = arrayOf("一", "二", "三", "四", "五", "六", "日")

    fun render(
        context: Context,
        weekGrid: GlanceWeekGrid,
        highlightDay: Int,
        contentWidthDp: Int,
        contentHeightDp: Int,
    ): Bitmap {
        val density = context.resources.displayMetrics.density.coerceIn(1.5f, 2.5f)
        val rawW = (contentWidthDp.coerceAtLeast(180) * density).toInt()
        val rawH = (contentHeightDp.coerceAtLeast(140) * density).toInt()
        val maxPixels = if (Build.VERSION.SDK_INT >= 28) 380_000 else 180_000
        val totalPixels = rawW.toLong() * rawH.toLong()
        val downscale = if (totalPixels > maxPixels) {
            sqrt(maxPixels.toDouble() / totalPixels.toDouble()).toFloat()
        } else {
            1f
        }
        val widthPx = (rawW * downscale).toInt().coerceAtLeast(160)
        val heightPx = (rawH * downscale).toInt().coerceAtLeast(120)
        val pxScale = widthPx.toFloat() / contentWidthDp.coerceAtLeast(180).toFloat()

        val bitmap = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)

        val isDark = GlanceWidgetCommon.isDarkMode(context)
        val accentColor = GlanceWidgetCommon.color(context, R.color.widget_accent)
        val accentContainer = GlanceWidgetCommon.color(context, R.color.widget_accent_container)
        val onAccentContainer = GlanceWidgetCommon.color(context, R.color.widget_on_accent_container)
        val textSecondary = GlanceWidgetCommon.color(context, R.color.widget_text_secondary)
        val textMuted = GlanceWidgetCommon.color(context, R.color.widget_text_muted)
        val gridLineColor = GlanceWidgetCommon.color(context, R.color.widget_grid_line)

        val dayCount = if (weekGrid.slots.any { it.day > 5 }) 7 else 5
        val maxPeriod = maxOf(
            10,
            weekGrid.maxPeriod,
            weekGrid.slots.maxOfOrNull { it.endPeriod } ?: 10,
        ).coerceAtMost(14)

        val gutterW = (18f * pxScale).coerceAtMost(widthPx * 0.08f)
        val headerH = (22f * pxScale).coerceAtMost(heightPx * 0.12f)
        val gridLeft = gutterW
        val gridTop = headerH
        val gridW = (widthPx - gridLeft).coerceAtLeast(1f)
        val gridH = (heightPx - gridTop).coerceAtLeast(1f)
        val colW = gridW / dayCount.toFloat()
        val rowH = gridH / maxPeriod.toFloat()

        // 1. Subtle highlight tint on today's column.
        if (highlightDay in 1..dayCount) {
            val colX = gridLeft + (highlightDay - 1) * colW
            val tintPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
                color = applyAlpha(accentColor, if (isDark) 28 else 18)
            }
            val colRect = RectF(
                colX + 1f * pxScale,
                gridTop,
                colX + colW - 1f * pxScale,
                heightPx.toFloat(),
            )
            canvas.drawRoundRect(colRect, 6f * pxScale, 6f * pxScale, tintPaint)
        }

        // 2. Subtle horizontal period grid lines (stronger section breaks after period 4 & 8).
        val thinLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = applyAlpha(gridLineColor, if (isDark) 130 else 150)
            strokeWidth = (0.7f * pxScale).coerceAtLeast(1f)
        }
        val sectionLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = applyAlpha(gridLineColor, if (isDark) 210 else 220)
            strokeWidth = (1.1f * pxScale).coerceAtLeast(1.2f)
        }
        for (p in 1 until maxPeriod) {
            val y = gridTop + p * rowH
            val paint = if (p == 4 || p == 8) sectionLinePaint else thinLinePaint
            canvas.drawLine(gridLeft, y, widthPx.toFloat(), y, paint)
        }

        // 3. Day headers (Mon..Fri or Mon..Sun) with Material You pill on today.
        val dayTextPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textAlign = Paint.Align.CENTER
            textSize = (10f * pxScale).coerceIn(10f, headerH * 0.56f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        }
        val pillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = accentContainer
        }
        val headerCenterY = headerH * 0.5f
        val dayFontMetrics = dayTextPaint.fontMetrics
        val dayBaselineOffset = -(dayFontMetrics.ascent + dayFontMetrics.descent) * 0.5f

        for (d in 1..dayCount) {
            val cx = gridLeft + (d - 0.5f) * colW
            val isTodayCol = d == highlightDay
            if (isTodayCol) {
                val pillW = min(colW * 0.68f, 26f * pxScale)
                val pillH = headerH * 0.72f
                val pillRect = RectF(
                    cx - pillW * 0.5f,
                    headerCenterY - pillH * 0.5f,
                    cx + pillW * 0.5f,
                    headerCenterY + pillH * 0.5f,
                )
                canvas.drawRoundRect(pillRect, pillH * 0.5f, pillH * 0.5f, pillPaint)
                dayTextPaint.color = onAccentContainer
                dayTextPaint.isFakeBoldText = true
            } else {
                dayTextPaint.color = textSecondary
                dayTextPaint.isFakeBoldText = false
            }
            canvas.drawText(DAY_LABELS[d - 1], cx, headerCenterY + dayBaselineOffset, dayTextPaint)
        }

        // 4. Period numbers in the left gutter.
        val periodTextPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textAlign = Paint.Align.CENTER
            textSize = (8.5f * pxScale).coerceIn(8f, rowH * 0.58f)
            color = textMuted
        }
        val pMetrics = periodTextPaint.fontMetrics
        val pBaselineOffset = -(pMetrics.ascent + pMetrics.descent) * 0.5f
        for (p in 1..maxPeriod) {
            val cy = gridTop + (p - 0.5f) * rowH
            canvas.drawText(p.toString(), gutterW * 0.45f, cy + pBaselineOffset, periodTextPaint)
        }

        // 5. Course blocks.
        val gap = (1.5f * pxScale).coerceAtLeast(1.5f)
        val cornerRadius = (5f * pxScale).coerceAtLeast(4f)
        val barWidth = (2.4f * pxScale).coerceAtLeast(2f)
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = (0.8f * pxScale).coerceAtLeast(1f)
        }
        val barPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }

        val titleSizeBase = if (dayCount == 7) 7.8f else 8.8f
        val titlePaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textSize = (titleSizeBase * pxScale).coerceAtLeast(9f)
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        }
        val locPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            textSize = ((titleSizeBase - 1.2f) * pxScale).coerceAtLeast(7.5f)
        }

        for (slot in weekGrid.slots) {
            if (slot.day !in 1..dayCount) continue
            val startP = slot.startPeriod.coerceIn(1, maxPeriod)
            val endP = slot.endPeriod.coerceIn(startP, maxPeriod)

            val left = gridLeft + (slot.day - 1) * colW + gap
            val top = gridTop + (startP - 1) * rowH + gap
            val right = gridLeft + slot.day * colW - gap
            val bottom = gridTop + endP * rowH - gap
            if (right <= left + 4f || bottom <= top + 4f) continue

            val rect = RectF(left, top, right, bottom)
            val style = GlanceWidgetCommon.courseStyle(slot.colorIndex, isDark)

            fillPaint.color = style.fill
            borderPaint.color = style.border
            barPaint.color = style.accent

            canvas.drawRoundRect(rect, cornerRadius, cornerRadius, fillPaint)
            canvas.drawRoundRect(rect, cornerRadius, cornerRadius, borderPaint)

            // Clip inside card for left accent strip and wrapped text.
            canvas.save()
            canvas.clipRect(rect)

            val barRect = RectF(left, top, left + barWidth, bottom)
            canvas.drawRect(barRect, barPaint)

            val textPadStart = barWidth + 2.5f * pxScale
            val textPadEnd = 2f * pxScale
            val textPadTop = 2.5f * pxScale
            val availW = (rect.width() - textPadStart - textPadEnd).coerceAtLeast(4f)
            val availH = (rect.height() - textPadTop * 2f).coerceAtLeast(4f)

            val titleLineH = titlePaint.fontMetrics.let { (it.descent - it.ascent) * 1.08f }
            val locLineH = locPaint.fontMetrics.let { (it.descent - it.ascent) * 1.05f }
            val showLocation = slot.location.isNotEmpty() && availH >= titleLineH * 2f + locLineH
            val reservedForLoc = if (showLocation) locLineH + 1f * pxScale else 0f
            val maxTitleLines = ((availH - reservedForLoc) / titleLineH).toInt().coerceIn(1, 3)

            titlePaint.color = style.titleColor
            val titleLines = wrapText(slot.name, titlePaint, availW, maxTitleLines)
            var y = top + textPadTop - titlePaint.fontMetrics.ascent
            for (line in titleLines) {
                canvas.drawText(line, left + textPadStart, y, titlePaint)
                y += titleLineH
            }

            if (showLocation) {
                locPaint.color = style.subtitleColor
                val locLine = wrapText(slot.location, locPaint, availW, 1).firstOrNull().orEmpty()
                if (locLine.isNotEmpty()) {
                    val locY = bottom - textPadTop - locPaint.fontMetrics.descent
                    if (locY >= y - titleLineH * 0.25f) {
                        canvas.drawText(locLine, left + textPadStart, locY, locPaint)
                    }
                }
            }

            canvas.restore()
        }

        return bitmap
    }

    private fun wrapText(
        text: String,
        paint: Paint,
        maxWidth: Float,
        maxLines: Int,
    ): List<String> {
        val clean = text.trim()
        if (clean.isEmpty() || maxLines <= 0) return emptyList()
        val lines = ArrayList<String>(maxLines)
        var start = 0
        val len = clean.length

        while (start < len && lines.size < maxLines) {
            val isLastLine = lines.size == maxLines - 1
            val count = paint.breakText(clean, start, len, true, maxWidth, null)
            if (count <= 0) break

            if (isLastLine && start + count < len) {
                val ellipsis = "…"
                val ellipsisW = paint.measureText(ellipsis)
                val trimmedCount = paint.breakText(
                    clean,
                    start,
                    len,
                    true,
                    (maxWidth - ellipsisW).coerceAtLeast(1f),
                    null,
                )
                val end = (start + trimmedCount.coerceAtLeast(1)).coerceAtMost(len)
                lines.add(clean.substring(start, end) + ellipsis)
                break
            } else {
                val end = (start + count).coerceAtMost(len)
                lines.add(clean.substring(start, end))
                start = end
            }
        }
        return lines
    }

    private fun applyAlpha(color: Int, alpha: Int): Int =
        Color.argb(alpha.coerceIn(0, 255), Color.red(color), Color.green(color), Color.blue(color))
}
