package dev.courselens.courselens.glance

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class GlanceBoundaryReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action !in SUPPORTED_ACTIONS) return

        GlanceWidgetUpdater.refreshAll(context)
        GlanceWidgetScheduler.scheduleNextBoundary(context)
    }

    companion object {
        private val SUPPORTED_ACTIONS = setOf(
            GlanceWidgetScheduler.ACTION_BOUNDARY_REFRESH,
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
        )
    }
}
