package dev.courselens.courselens.glance

import android.appwidget.AppWidgetManager
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import dev.courselens.courselens.R

class WeekGridWidgetProvider : BaseGlanceWidgetProvider() {
    override fun renderWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        snapshot: GlanceSnapshot?,
        nowEpochSec: Long,
    ) {
        updateWidget(context, appWidgetManager, appWidgetId, snapshot, nowEpochSec)
    }

    companion object {
        private const val DEEP_LINK_REQUEST_CODE = 42004

        fun updateWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            snapshot: GlanceSnapshot?,
            nowEpochSec: Long,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_week_grid)
            views.setOnClickPendingIntent(
                android.R.id.background,
                GlanceWidgetCommon.createDeepLinkPendingIntent(
                    context,
                    GlanceWidgetCommon.TAB_SCHEDULE,
                    DEEP_LINK_REQUEST_CODE,
                ),
            )

            if (snapshot == null || snapshot.isEmptyMode) {
                views.setTextViewText(R.id.week_grid_week_pill, "CourseLens")
                views.setTextViewText(R.id.week_grid_title, "本周课表")
                views.setTextViewText(R.id.week_grid_meta, "")
                views.setViewVisibility(R.id.week_grid_image, View.GONE)
                views.setViewVisibility(R.id.week_grid_empty_container, View.VISIBLE)
                views.setTextViewText(R.id.week_grid_empty_title, "未同步课表")
                views.setTextViewText(R.id.week_grid_empty_subtitle, "点击打开 CourseLens 登录即可同步")
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            val pulse = GlanceSnapshotStore.computePulse(snapshot, nowEpochSec)
            val resolvedGrid = resolveEffectiveWeekGrid(snapshot, pulse, nowEpochSec)
            val weekBadge = if (resolvedGrid.teachingWeek > 0) {
                "第 ${resolvedGrid.teachingWeek} 周"
            } else {
                "假期"
            }
            views.setTextViewText(R.id.week_grid_week_pill, weekBadge)
            views.setTextViewText(R.id.week_grid_title, "本周课表")
            val metaText = when {
                snapshot.schoolLabel.isNotEmpty() -> snapshot.schoolLabel
                snapshot.termId.isNotEmpty() -> snapshot.termId
                else -> "CourseLens"
            }
            views.setTextViewText(R.id.week_grid_meta, metaText)

            if (resolvedGrid.slots.isEmpty()) {
                views.setViewVisibility(R.id.week_grid_image, View.GONE)
                views.setViewVisibility(R.id.week_grid_empty_container, View.VISIBLE)
                views.setTextViewText(
                    R.id.week_grid_empty_title,
                    if (resolvedGrid.teachingWeek > 0) "本周暂无课程" else "当前处于假期",
                )
                views.setTextViewText(
                    R.id.week_grid_empty_subtitle,
                    "点击打开 CourseLens 查看完整学期课表",
                )
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
            val minWidthDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 300)
                .takeIf { it > 0 } ?: 300
            val minHeightDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 280)
                .takeIf { it > 0 } ?: 280
            val contentWidthDp = (minWidthDp - 24).coerceAtLeast(180)
            val contentHeightDp = (minHeightDp - 52).coerceAtLeast(140)

            val highlightDay = resolveHighlightDay(resolvedGrid, pulse, nowEpochSec)
            val bitmap = WeekGridBitmapRenderer.render(
                context = context,
                weekGrid = resolvedGrid,
                highlightDay = highlightDay,
                contentWidthDp = contentWidthDp,
                contentHeightDp = contentHeightDp,
            )

            views.setViewVisibility(R.id.week_grid_image, View.VISIBLE)
            views.setViewVisibility(R.id.week_grid_empty_container, View.GONE)
            views.setImageViewBitmap(R.id.week_grid_image, bitmap)
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun resolveEffectiveWeekGrid(
            snapshot: GlanceSnapshot,
            pulse: GlancePulse,
            nowEpochSec: Long,
        ): GlanceWeekGrid {
            val grid = snapshot.weekGrid
            val currentWeek = pulse.todayDay?.teachingWeek
            val needsRollover = currentWeek != null &&
                currentWeek > 0 &&
                currentWeek != grid.teachingWeek
            if (!needsRollover && grid.slots.isNotEmpty()) return grid

            if (currentWeek == null || currentWeek <= 0) return grid
            val weekDays = snapshot.days.filter { it.teachingWeek == currentWeek }
            if (weekDays.isEmpty()) return grid

            val derivedSlots = mutableListOf<GlanceWeekSlot>()
            var maxP = grid.maxPeriod
            for (day in weekDays) {
                for (cls in day.classes) {
                    if (cls.endPeriod > maxP) maxP = cls.endPeriod
                    derivedSlots.add(
                        GlanceWeekSlot(
                            id = cls.id,
                            name = cls.name,
                            location = cls.location,
                            day = day.weekday,
                            startPeriod = cls.startPeriod,
                            endPeriod = cls.endPeriod,
                            colorIndex = cls.colorIndex,
                            isCustom = cls.isCustom,
                        ),
                    )
                }
            }
            derivedSlots.sortWith(
                compareBy<GlanceWeekSlot>({ it.day }, { it.startPeriod }, { it.endPeriod }),
            )
            val mondaySerial = GlanceTime.localDaySerial(nowEpochSec) - (pulse.todayWeekday - 1).toLong()
            val mondayDate = GlanceTime.isoDateFromSerial(mondaySerial)
            return GlanceWeekGrid(
                teachingWeek = currentWeek,
                weekStartDate = mondayDate,
                maxPeriod = maxP,
                slots = derivedSlots,
            )
        }

        private fun resolveHighlightDay(
            weekGrid: GlanceWeekGrid,
            pulse: GlancePulse,
            nowEpochSec: Long,
        ): Int {
            val parsedStart = GlanceTime.parseIsoDate(weekGrid.weekStartDate)
            if (parsedStart != null) {
                val startSerial = GlanceTime.daysFromCivil(
                    parsedStart.first,
                    parsedStart.second,
                    parsedStart.third,
                )
                val todaySerial = GlanceTime.localDaySerial(nowEpochSec)
                val diff = todaySerial - startSerial
                if (diff in 0L..6L) {
                    return (diff + 1L).toInt()
                }
            }
            val todayWeek = pulse.todayDay?.teachingWeek
            if (todayWeek != null && todayWeek == weekGrid.teachingWeek) {
                return pulse.todayWeekday
            }
            return -1
        }
    }
}
