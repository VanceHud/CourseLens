package dev.courselens.courselens.glance

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Bundle
import androidx.core.content.ContextCompat
import dev.courselens.courselens.MainActivity

data class CourseColorStyle(
    val accent: Int,
    val fill: Int,
    val border: Int,
    val titleColor: Int,
    val subtitleColor: Int,
)

object GlanceWidgetCommon {
    const val TAB_SCHEDULE: String = "schedule"
    const val TAB_EXAMS: String = "exams"

    private val lightCourseStyles = arrayOf(
        // 0. Slate Cobalt
        CourseColorStyle(0xFF3B5F9E.toInt(), 0xFFEEF2F8.toInt(), 0xFFD5DFEF.toInt(), 0xFF1D3256.toInt(), 0xFF3E5985.toInt()),
        // 1. Sage Moss
        CourseColorStyle(0xFF3D7A62.toInt(), 0xFFEDF4F1.toInt(), 0xFFCFE3DA.toInt(), 0xFF1C4334.toInt(), 0xFF396654.toInt()),
        // 2. Warm Terracotta
        CourseColorStyle(0xFFA85D43.toInt(), 0xFFF7EFEA.toInt(), 0xFFE9D4C8.toInt(), 0xFF5A2C1D.toInt(), 0xFF884B36.toInt()),
        // 3. Dusk Plum
        CourseColorStyle(0xFF75578B.toInt(), 0xFFF2EEF6.toInt(), 0xFFDFD5E8.toInt(), 0xFF3D284D.toInt(), 0xFF624876.toInt()),
        // 4. Ochre Sand
        CourseColorStyle(0xFF9B742E.toInt(), 0xFFF6F2E7.toInt(), 0xFFE7DBC0.toInt(), 0xFF543C13.toInt(), 0xFF7F5E24.toInt()),
        // 5. Fjord Teal
        CourseColorStyle(0xFF2F7482.toInt(), 0xFFECF4F6.toInt(), 0xFFCCE1E6.toInt(), 0xFF184049.toInt(), 0xFF306470.toInt()),
        // 6. Camellia Rose
        CourseColorStyle(0xFF9E4F61.toInt(), 0xFFF7EEF0.toInt(), 0xFFE8D1D7.toInt(), 0xFF572330.toInt(), 0xFF854253.toInt()),
        // 7. Indigo Ink
        CourseColorStyle(0xFF4D5999.toInt(), 0xFFEFF0F8.toInt(), 0xFFD6D9EE.toInt(), 0xFF262E58.toInt(), 0xFF465086.toInt()),
    )

    private val darkCourseStyles = arrayOf(
        // 0. Slate Cobalt
        CourseColorStyle(0xFF7FA4E0.toInt(), 0xFF151D2B.toInt(), 0xFF25344E.toInt(), 0xFFD9E4F7.toInt(), 0xFF9BB4DC.toInt()),
        // 1. Sage Moss
        CourseColorStyle(0xFF77B59C.toInt(), 0xFF13221C.toInt(), 0xFF213C31.toInt(), 0xFFD6EAE2.toInt(), 0xFF95C4B1.toInt()),
        // 2. Warm Terracotta
        CourseColorStyle(0xFFD69178.toInt(), 0xFF251A16.toInt(), 0xFF422D25.toInt(), 0xFFF2DDD5.toInt(), 0xFFD4A493.toInt()),
        // 3. Dusk Plum
        CourseColorStyle(0xFFAF92C7.toInt(), 0xFF1E1725.toInt(), 0xFF352842.toInt(), 0xFFE6DCF0.toInt(), 0xFFBBA3CF.toInt()),
        // 4. Ochre Sand
        CourseColorStyle(0xFFCFA962.toInt(), 0xFF231D12.toInt(), 0xFF3F331E.toInt(), 0xFFEFE4CB.toInt(), 0xFFD0B684.toInt()),
        // 5. Fjord Teal
        CourseColorStyle(0xFF6EB3C2.toInt(), 0xFF122125.toInt(), 0xFF1F3B42.toInt(), 0xFFD3E9EE.toInt(), 0xFF8EC2CE.toInt()),
        // 6. Camellia Rose
        CourseColorStyle(0xFFD48899.toInt(), 0xFF25171B.toInt(), 0xFF42272F.toInt(), 0xFFF2DADF.toInt(), 0xFFD19DA9.toInt()),
        // 7. Indigo Ink
        CourseColorStyle(0xFF8C97D6.toInt(), 0xFF171A29.toInt(), 0xFF292F4B.toInt(), 0xFFDCE0F5.toInt(), 0xFFA2ABDC.toInt()),
    )

    private val timeRangeRegex = Regex("""(\d{1,2}:\d{2}\s*[-~–—]\s*\d{1,2}:\d{2})""")
    private val datePrefixRegex = Regex("""^\s*\d{4}[-/.年]\d{1,2}[-/.月]\d{1,2}日?\s*""")

    fun isDarkMode(context: Context): Boolean =
        (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES

    fun color(context: Context, colorResId: Int): Int =
        ContextCompat.getColor(context, colorResId)

    fun courseStyle(colorIndex: Int, isDark: Boolean): CourseColorStyle {
        val palette = if (isDark) darkCourseStyles else lightCourseStyles
        val safeIdx = ((colorIndex % palette.size) + palette.size) % palette.size
        return palette[safeIdx]
    }

    fun createDeepLinkPendingIntent(
        context: Context,
        tab: String,
        requestCode: Int,
    ): PendingIntent {
        val uri = Uri.parse("courselens://open?tab=$tab")
        val intent = Intent(Intent.ACTION_VIEW, uri, context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun formatPeriod(startPeriod: Int, endPeriod: Int): String =
        if (startPeriod == endPeriod) "第${startPeriod}节" else "${startPeriod}-${endPeriod}节"

    fun formatCountdown(minutes: Int): String {
        val safe = minutes.coerceAtLeast(1)
        return when {
            safe < 60 -> "${safe}分钟后"
            safe % 60 == 0 -> "${safe / 60}小时后"
            else -> "${safe / 60}小时${safe % 60}分后"
        }
    }

    fun formatRemaining(minutes: Int): String {
        val safe = minutes.coerceAtLeast(1)
        return if (safe < 60) {
            "剩余 ${safe} 分钟"
        } else {
            val h = safe / 60
            val m = safe % 60
            if (m == 0) "剩余 ${h} 小时" else "剩余 ${h} 小时 ${m} 分"
        }
    }

    fun formatExamDaysBadge(daysLeft: Int): String = when {
        daysLeft <= 0 -> "今天"
        daysLeft == 1 -> "明天"
        else -> "${daysLeft}天"
    }

    fun formatExamClock(exam: GlanceExamItem): String {
        val raw = exam.timeText.trim()
        if (raw.isEmpty()) return GlanceTime.shortMonthDay(exam.date)
        val rangeMatch = timeRangeRegex.find(raw)
        if (rangeMatch != null) {
            return rangeMatch.groupValues[1].replace(" ", "")
        }
        val stripped = raw.replace(datePrefixRegex, "").trim()
        return stripped.ifEmpty { GlanceTime.shortMonthDay(exam.date) }
    }

    fun formatExamLocationAndSeat(exam: GlanceExamItem): String {
        val loc = exam.location.trim()
        val seat = exam.seat.trim()
        val formattedSeat = when {
            seat.isEmpty() -> ""
            seat.contains("座") -> seat
            else -> "${seat}座"
        }
        return when {
            loc.isNotEmpty() && formattedSeat.isNotEmpty() -> "$loc · $formattedSeat"
            loc.isNotEmpty() -> loc
            formattedSeat.isNotEmpty() -> "座位 $formattedSeat"
            else -> "考场待公布"
        }
    }

    fun truncateName(name: String, maxChars: Int): String {
        val trimmed = name.trim()
        if (trimmed.length <= maxChars) return trimmed
        return trimmed.take((maxChars - 1).coerceAtLeast(1)) + "…"
    }

    fun formatClockRange(cls: GlanceClassItem): String = when {
        cls.startClock.isNotEmpty() && cls.endClock.isNotEmpty() -> "${cls.startClock}-${cls.endClock}"
        cls.startClock.isNotEmpty() -> cls.startClock
        else -> formatPeriod(cls.startPeriod, cls.endPeriod)
    }
}

object GlanceWidgetUpdater {
    private val providerClasses: List<Class<out AppWidgetProvider>> = listOf(
        NextClassWidgetProvider::class.java,
        TodayScheduleWidgetProvider::class.java,
        WeekGridWidgetProvider::class.java,
        ExamCountdownWidgetProvider::class.java,
    )

    fun hasAnyPlacedWidgets(context: Context): Boolean {
        val manager = AppWidgetManager.getInstance(context) ?: return false
        return providerClasses.any { providerClass ->
            manager.getAppWidgetIds(ComponentName(context, providerClass)).isNotEmpty()
        }
    }

    fun refreshAll(context: Context) {
        val appContext = context.applicationContext
        val manager = AppWidgetManager.getInstance(appContext) ?: return
        val snapshot = GlanceSnapshotStore.loadSnapshot(appContext)
        val nowEpochSec = System.currentTimeMillis() / 1000L

        val nextIds = manager.getAppWidgetIds(ComponentName(appContext, NextClassWidgetProvider::class.java))
        for (id in nextIds) {
            NextClassWidgetProvider.updateWidget(appContext, manager, id, snapshot, nowEpochSec)
        }

        val todayIds = manager.getAppWidgetIds(ComponentName(appContext, TodayScheduleWidgetProvider::class.java))
        for (id in todayIds) {
            TodayScheduleWidgetProvider.updateWidget(appContext, manager, id, snapshot, nowEpochSec)
        }

        val weekIds = manager.getAppWidgetIds(ComponentName(appContext, WeekGridWidgetProvider::class.java))
        for (id in weekIds) {
            WeekGridWidgetProvider.updateWidget(appContext, manager, id, snapshot, nowEpochSec)
        }

        val examIds = manager.getAppWidgetIds(ComponentName(appContext, ExamCountdownWidgetProvider::class.java))
        for (id in examIds) {
            ExamCountdownWidgetProvider.updateWidget(appContext, manager, id, snapshot, nowEpochSec)
        }
    }
}

abstract class BaseGlanceWidgetProvider : AppWidgetProvider() {
    abstract fun renderWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        snapshot: GlanceSnapshot?,
        nowEpochSec: Long,
    )

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val snapshot = GlanceSnapshotStore.loadSnapshot(context)
        val nowEpochSec = System.currentTimeMillis() / 1000L
        for (appWidgetId in appWidgetIds) {
            renderWidget(context, appWidgetManager, appWidgetId, snapshot, nowEpochSec)
        }
        GlanceWidgetScheduler.scheduleNextBoundary(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        val snapshot = GlanceSnapshotStore.loadSnapshot(context)
        val nowEpochSec = System.currentTimeMillis() / 1000L
        renderWidget(context, appWidgetManager, appWidgetId, snapshot, nowEpochSec)
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        GlanceWidgetScheduler.scheduleNextBoundary(context)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        if (!GlanceWidgetUpdater.hasAnyPlacedWidgets(context)) {
            GlanceWidgetScheduler.cancel(context)
        }
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        if (!GlanceWidgetUpdater.hasAnyPlacedWidgets(context)) {
            GlanceWidgetScheduler.cancel(context)
        }
    }
}
