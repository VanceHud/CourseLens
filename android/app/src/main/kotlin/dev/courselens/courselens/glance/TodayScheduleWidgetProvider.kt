package dev.courselens.courselens.glance

import android.appwidget.AppWidgetManager
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import dev.courselens.courselens.R

class TodayScheduleWidgetProvider : BaseGlanceWidgetProvider() {
    override fun renderWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        snapshot: GlanceSnapshot?,
        nowEpochSec: Long,
    ) {
        updateWidget(context, appWidgetManager, appWidgetId, snapshot, nowEpochSec)
    }

    private data class RowIds(
        val container: Int,
        val bar: Int,
        val time: Int,
        val name: Int,
        val trailing: Int,
    )

    companion object {
        private const val SCHEDULE_REQUEST_CODE = 42002
        private const val EXAMS_REQUEST_CODE = 42003

        private val ROW_SLOTS = arrayOf(
            RowIds(
                R.id.today_row_0,
                R.id.today_row_0_bar,
                R.id.today_row_0_time,
                R.id.today_row_0_name,
                R.id.today_row_0_trailing,
            ),
            RowIds(
                R.id.today_row_1,
                R.id.today_row_1_bar,
                R.id.today_row_1_time,
                R.id.today_row_1_name,
                R.id.today_row_1_trailing,
            ),
            RowIds(
                R.id.today_row_2,
                R.id.today_row_2_bar,
                R.id.today_row_2_time,
                R.id.today_row_2_name,
                R.id.today_row_2_trailing,
            ),
            RowIds(
                R.id.today_row_3,
                R.id.today_row_3_bar,
                R.id.today_row_3_time,
                R.id.today_row_3_name,
                R.id.today_row_3_trailing,
            ),
        )

        fun updateWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            snapshot: GlanceSnapshot?,
            nowEpochSec: Long,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_today_schedule)
            val pulse = GlanceSnapshotStore.computePulse(snapshot, nowEpochSec)
            val isDark = GlanceWidgetCommon.isDarkMode(context)

            views.setOnClickPendingIntent(
                android.R.id.background,
                GlanceWidgetCommon.createDeepLinkPendingIntent(
                    context,
                    GlanceWidgetCommon.TAB_SCHEDULE,
                    SCHEDULE_REQUEST_CODE,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.today_exam_pill,
                GlanceWidgetCommon.createDeepLinkPendingIntent(
                    context,
                    GlanceWidgetCommon.TAB_EXAMS,
                    EXAMS_REQUEST_CODE,
                ),
            )

            bindExamPill(context, views, pulse.nearestExam)

            if (pulse.state == GlancePulseState.NO_SNAPSHOT) {
                views.setTextViewText(R.id.today_header_title, "今日课表")
                views.setTextViewText(
                    R.id.today_header_meta,
                    "${pulse.todayMonth}月${pulse.todayDayOfMonth}日 ${GlanceTime.chineseWeekday(pulse.todayWeekday)}",
                )
                showEmpty(
                    views,
                    title = "未同步课表",
                    subtitle = "点击打开 CourseLens 登录后即可同步",
                )
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            val todayClasses = pulse.todayDay?.classes.orEmpty()
            val hasRemainingToday = todayClasses.any { it.endEpochSec > nowEpochSec }

            val headerTitle: String
            val headerMeta: String
            val displayClasses: List<GlanceClassItem>
            val isTodayList: Boolean

            when {
                hasRemainingToday -> {
                    val weekPrefix = pulse.todayDay?.teachingWeek?.let { "第${it}周 · " } ?: ""
                    headerTitle = "今日课表"
                    headerMeta = "$weekPrefix${pulse.todayMonth}月${pulse.todayDayOfMonth}日 ${GlanceTime.chineseWeekday(pulse.todayWeekday)}"
                    displayClasses = todayClasses
                    isTodayList = true
                }

                !pulse.tomorrowDay?.classes.isNullOrEmpty() -> {
                    val tomorrow = pulse.tomorrowDay!!
                    val weekPrefix = tomorrow.teachingWeek?.let { "第${it}周 · " } ?: ""
                    headerTitle = "明日预告"
                    headerMeta = "$weekPrefix${GlanceTime.shortMonthDay(tomorrow.date)} ${GlanceTime.chineseWeekday(tomorrow.weekday)}"
                    displayClasses = tomorrow.classes
                    isTodayList = false
                }

                !pulse.nextScheduledDay?.classes.isNullOrEmpty() -> {
                    val nextDay = pulse.nextScheduledDay!!
                    val weekPrefix = nextDay.teachingWeek?.let { "第${it}周 · " } ?: ""
                    headerTitle = "近期预告"
                    headerMeta = "$weekPrefix${GlanceTime.shortMonthDay(nextDay.date)} ${GlanceTime.chineseWeekday(nextDay.weekday)}"
                    displayClasses = nextDay.classes
                    isTodayList = false
                }

                else -> {
                    val weekPrefix = pulse.todayDay?.teachingWeek?.let { "第${it}周 · " } ?: ""
                    headerTitle = "今日课表"
                    headerMeta = "$weekPrefix${pulse.todayMonth}月${pulse.todayDayOfMonth}日 ${GlanceTime.chineseWeekday(pulse.todayWeekday)}"
                    displayClasses = emptyList()
                    isTodayList = true
                }
            }

            views.setTextViewText(R.id.today_header_title, headerTitle)
            val countSuffix = if (displayClasses.size > ROW_SLOTS.size) {
                " · 共${displayClasses.size}节"
            } else {
                ""
            }
            views.setTextViewText(R.id.today_header_meta, headerMeta + countSuffix)

            if (displayClasses.isEmpty()) {
                val emptyTitle = if (pulse.state == GlancePulseState.FINISHED_TODAY) {
                    "今日课程已全部结束"
                } else {
                    "今日与近期均无课程"
                }
                val emptySub = if (pulse.state == GlancePulseState.FINISHED_TODAY) {
                    "已完成 ${pulse.completedCount} 节课 · 明日暂无课程"
                } else {
                    snapshot?.schoolLabel?.ifEmpty { "点击查看完整学期课表" } ?: "点击查看完整学期课表"
                }
                showEmpty(views, title = emptyTitle, subtitle = emptySub)
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            views.setViewVisibility(R.id.today_rows_container, View.VISIBLE)
            views.setViewVisibility(R.id.today_empty_container, View.GONE)

            val windowClasses = selectDisplayWindow(displayClasses, isTodayList, nowEpochSec)
            val colorPrimary = GlanceWidgetCommon.color(context, R.color.widget_text_primary)
            val colorSecondary = GlanceWidgetCommon.color(context, R.color.widget_text_secondary)
            val colorMuted = GlanceWidgetCommon.color(context, R.color.widget_text_muted)
            val colorAccent = GlanceWidgetCommon.color(context, R.color.widget_accent)
            val colorLive = GlanceWidgetCommon.color(context, R.color.widget_live_accent)

            for (i in ROW_SLOTS.indices) {
                val row = ROW_SLOTS[i]
                val cls = windowClasses.getOrNull(i)
                if (cls == null) {
                    views.setViewVisibility(row.container, View.GONE)
                    continue
                }

                views.setViewVisibility(row.container, View.VISIBLE)
                val isCompleted = isTodayList && cls.endEpochSec <= nowEpochSec
                val isOngoing = isTodayList && cls.startEpochSec <= nowEpochSec && nowEpochSec < cls.endEpochSec
                val isNext = isTodayList && pulse.nextClass?.id == cls.id && !isOngoing

                val courseAccent = GlanceWidgetCommon.courseStyle(cls.colorIndex, isDark).accent
                views.setInt(row.bar, "setColorFilter", if (isCompleted) colorMuted else courseAccent)

                val clockText = cls.startClock.ifEmpty {
                    GlanceWidgetCommon.formatPeriod(cls.startPeriod, cls.endPeriod)
                }
                views.setTextViewText(row.time, clockText)
                views.setTextViewText(row.name, cls.name.ifEmpty { "未命名课程" })

                val trailingText = when {
                    isOngoing && cls.location.isNotEmpty() -> "上课中 · ${cls.location}"
                    isOngoing -> "上课中"
                    cls.location.isNotEmpty() -> cls.location
                    else -> GlanceWidgetCommon.formatPeriod(cls.startPeriod, cls.endPeriod)
                }
                views.setTextViewText(row.trailing, trailingText)

                when {
                    isCompleted -> {
                        views.setTextColor(row.time, colorMuted)
                        views.setTextColor(row.name, colorMuted)
                        views.setTextColor(row.trailing, colorMuted)
                    }

                    isOngoing -> {
                        views.setTextColor(row.time, colorLive)
                        views.setTextColor(row.name, colorPrimary)
                        views.setTextColor(row.trailing, colorLive)
                    }

                    isNext -> {
                        views.setTextColor(row.time, colorAccent)
                        views.setTextColor(row.name, colorPrimary)
                        views.setTextColor(row.trailing, colorAccent)
                    }

                    else -> {
                        views.setTextColor(row.time, colorSecondary)
                        views.setTextColor(row.name, colorPrimary)
                        views.setTextColor(row.trailing, colorMuted)
                    }
                }
            }

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun bindExamPill(
            context: Context,
            views: RemoteViews,
            nearestExam: GlanceUpcomingExam?,
        ) {
            if (nearestExam == null) {
                views.setViewVisibility(R.id.today_exam_pill, View.GONE)
                return
            }
            views.setViewVisibility(R.id.today_exam_pill, View.VISIBLE)
            val shortName = GlanceWidgetCommon.truncateName(nearestExam.exam.name, 5)
            val badge = GlanceWidgetCommon.formatExamDaysBadge(nearestExam.daysLeft)
            views.setTextViewText(R.id.today_exam_pill, "$shortName · $badge")

            val isUrgent = nearestExam.daysLeft <= 2
            views.setInt(
                R.id.today_exam_pill,
                "setBackgroundResource",
                if (isUrgent) R.drawable.widget_urgent_pill else R.drawable.widget_exam_pill,
            )
            views.setTextColor(
                R.id.today_exam_pill,
                GlanceWidgetCommon.color(
                    context,
                    if (isUrgent) R.color.widget_on_urgent_container else R.color.widget_on_exam_container,
                ),
            )
        }

        private fun showEmpty(views: RemoteViews, title: String, subtitle: String) {
            views.setViewVisibility(R.id.today_rows_container, View.GONE)
            views.setViewVisibility(R.id.today_empty_container, View.VISIBLE)
            views.setTextViewText(R.id.today_empty_title, title)
            views.setTextViewText(R.id.today_empty_subtitle, subtitle)
        }

        private fun selectDisplayWindow(
            classes: List<GlanceClassItem>,
            isTodayList: Boolean,
            nowEpochSec: Long,
        ): List<GlanceClassItem> {
            val capacity = ROW_SLOTS.size
            if (classes.size <= capacity) return classes
            if (!isTodayList) return classes.take(capacity)

            val firstActive = classes.indexOfFirst { it.endEpochSec > nowEpochSec }
                .takeIf { it >= 0 } ?: (classes.size - capacity)
            val startIndex = minOf(firstActive, classes.size - capacity).coerceAtLeast(0)
            return classes.subList(startIndex, startIndex + capacity)
        }
    }
}
