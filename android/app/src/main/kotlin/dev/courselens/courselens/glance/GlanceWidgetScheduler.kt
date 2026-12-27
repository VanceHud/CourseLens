package dev.courselens.courselens.glance

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent

object GlanceWidgetScheduler {
    const val ACTION_BOUNDARY_REFRESH: String =
        "dev.courselens.courselens.glance.ACTION_BOUNDARY_REFRESH"

    private const val ALARM_REQUEST_CODE: Int = 41001
    private const val ALARM_WINDOW_MILLIS: Long = 60_000L
    private const val BOUNDARY_LEAD_BUFFER_SEC: Long = 2L
    private const val MIN_DELAY_SEC: Long = 15L

    fun computeNextBoundaryEpochSec(
        snapshot: GlanceSnapshot?,
        nowEpochSec: Long = System.currentTimeMillis() / 1000L,
    ): Long? {
        if (snapshot == null || snapshot.isEmptyMode) return null

        var nextBoundary = GlanceTime.nextMidnightEpochSec(nowEpochSec)

        for (day in snapshot.days) {
            for (cls in day.classes) {
                if (cls.startEpochSec > nowEpochSec && cls.startEpochSec < nextBoundary) {
                    nextBoundary = cls.startEpochSec
                }
                if (cls.endEpochSec > nowEpochSec && cls.endEpochSec < nextBoundary) {
                    nextBoundary = cls.endEpochSec
                }
            }
        }

        for (exam in snapshot.upcomingExams) {
            val start = exam.startEpochSec
            if (start != null && start > nowEpochSec && start < nextBoundary) {
                nextBoundary = start
            }
            val end = exam.endEpochSec
            if (end != null && end > nowEpochSec && end < nextBoundary) {
                nextBoundary = end
            }
        }

        return nextBoundary.coerceAtLeast(nowEpochSec + MIN_DELAY_SEC)
    }

    fun scheduleNextBoundary(context: Context) {
        val appContext = context.applicationContext
        if (!GlanceWidgetUpdater.hasAnyPlacedWidgets(appContext)) {
            cancel(appContext)
            return
        }

        val snapshot = GlanceSnapshotStore.loadSnapshot(appContext)
        val nowEpochSec = System.currentTimeMillis() / 1000L
        val nextBoundarySec = computeNextBoundaryEpochSec(snapshot, nowEpochSec)
        if (nextBoundarySec == null) {
            cancel(appContext)
            return
        }

        val alarmManager = appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return
        val pendingIntent = buildAlarmPendingIntent(appContext)
        val triggerAtMillis = (nextBoundarySec + BOUNDARY_LEAD_BUFFER_SEC) * 1000L

        try {
            alarmManager.cancel(pendingIntent)
            alarmManager.setWindow(
                AlarmManager.RTC,
                triggerAtMillis,
                ALARM_WINDOW_MILLIS,
                pendingIntent,
            )
        } catch (_: SecurityException) {
            // Defensively ignore OEM-specific alarm quota/policy restrictions.
        }
    }

    fun cancel(context: Context) {
        val appContext = context.applicationContext
        val alarmManager = appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return
        val intent = Intent(appContext, GlanceBoundaryReceiver::class.java).apply {
            action = ACTION_BOUNDARY_REFRESH
        }
        val existing = PendingIntent.getBroadcast(
            appContext,
            ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (existing != null) {
            alarmManager.cancel(existing)
            existing.cancel()
        }
    }

    private fun buildAlarmPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, GlanceBoundaryReceiver::class.java).apply {
            action = ACTION_BOUNDARY_REFRESH
        }
        return PendingIntent.getBroadcast(
            context,
            ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
