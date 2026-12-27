package dev.courselens.courselens.glance

import android.appwidget.AppWidgetManager
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import dev.courselens.courselens.R

class ExamCountdownWidgetProvider : BaseGlanceWidgetProvider() {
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
        private const val DEEP_LINK_REQUEST_CODE = 42005
        private const val WIDE_THRESHOLD_DP = 210

        fun updateWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            snapshot: GlanceSnapshot?,
            nowEpochSec: Long,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_exam_countdown)
            views.setOnClickPendingIntent(
                android.R.id.background,
                GlanceWidgetCommon.createDeepLinkPendingIntent(
                    context,
                    GlanceWidgetCommon.TAB_EXAMS,
                    DEEP_LINK_REQUEST_CODE,
                ),
            )

            val upcomingExams = GlanceSnapshotStore.computeUpcomingExams(snapshot, nowEpochSec)
            if (upcomingExams.isEmpty()) {
                views.setViewVisibility(R.id.exam_content_container, View.GONE)
                views.setViewVisibility(R.id.exam_empty_container, View.VISIBLE)
                views.setTextViewText(R.id.exam_empty_title, "近期暂无考试安排")
                val subtitle = if (snapshot == null || snapshot.isEmptyMode) {
                    "打开 CourseLens 同步考试安排"
                } else {
                    "好好复习，保持好状态"
                }
                views.setTextViewText(R.id.exam_empty_subtitle, subtitle)
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }

            views.setViewVisibility(R.id.exam_content_container, View.VISIBLE)
            views.setViewVisibility(R.id.exam_empty_container, View.GONE)

            val hero = upcomingExams.first()
            val heroUrgent = hero.daysLeft <= 2
            val examAccentColor = GlanceWidgetCommon.color(context, R.color.widget_exam_accent)
            val urgentAccentColor = GlanceWidgetCommon.color(context, R.color.widget_urgent_accent)

            views.setInt(
                R.id.exam_header_badge,
                "setBackgroundResource",
                if (heroUrgent) R.drawable.widget_urgent_pill else R.drawable.widget_exam_pill,
            )
            views.setTextColor(
                R.id.exam_header_badge,
                GlanceWidgetCommon.color(
                    context,
                    if (heroUrgent) R.color.widget_on_urgent_container else R.color.widget_on_exam_container,
                ),
            )
            views.setTextViewText(
                R.id.exam_count_meta,
                if (upcomingExams.size > 1) "共 ${upcomingExams.size} 场" else "",
            )

            views.setTextViewText(
                R.id.exam_hero_days,
                GlanceWidgetCommon.formatExamDaysBadge(hero.daysLeft),
            )
            views.setTextColor(
                R.id.exam_hero_days,
                if (heroUrgent) urgentAccentColor else examAccentColor,
            )
            val heroDateShort = GlanceTime.shortMonthDay(hero.exam.date)
            val heroClock = GlanceWidgetCommon.formatExamClock(hero.exam)
            val heroTimeText = if (heroClock.isEmpty() || heroClock == heroDateShort) {
                "时间待公布"
            } else {
                heroClock
            }
            views.setTextViewText(
                R.id.exam_hero_date_meta,
                heroDateShort,
            )
            views.setTextViewText(
                R.id.exam_hero_name,
                hero.exam.name.ifEmpty { hero.exam.examName.ifEmpty { "待考科目" } },
            )
            views.setTextViewText(
                R.id.exam_hero_time,
                heroTimeText,
            )
            views.setTextViewText(
                R.id.exam_hero_location,
                GlanceWidgetCommon.formatExamLocationAndSeat(hero.exam),
            )

            val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
            val minWidthDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 110)
            val showSideList = minWidthDp >= WIDE_THRESHOLD_DP && upcomingExams.size > 1

            if (showSideList) {
                views.setViewVisibility(R.id.exam_wide_divider, View.VISIBLE)
                views.setViewVisibility(R.id.exam_list_panel, View.VISIBLE)

                bindSecondaryExam(
                    views = views,
                    rowId = R.id.exam_next_1_row,
                    nameId = R.id.exam_next_1_name,
                    daysId = R.id.exam_next_1_days,
                    metaId = R.id.exam_next_1_meta,
                    item = upcomingExams.getOrNull(1),
                    examAccentColor = examAccentColor,
                    urgentAccentColor = urgentAccentColor,
                )
                bindSecondaryExam(
                    views = views,
                    rowId = R.id.exam_next_2_row,
                    nameId = R.id.exam_next_2_name,
                    daysId = R.id.exam_next_2_days,
                    metaId = R.id.exam_next_2_meta,
                    item = upcomingExams.getOrNull(2),
                    examAccentColor = examAccentColor,
                    urgentAccentColor = urgentAccentColor,
                )
            } else {
                views.setViewVisibility(R.id.exam_wide_divider, View.GONE)
                views.setViewVisibility(R.id.exam_list_panel, View.GONE)
            }

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun bindSecondaryExam(
            views: RemoteViews,
            rowId: Int,
            nameId: Int,
            daysId: Int,
            metaId: Int,
            item: GlanceUpcomingExam?,
            examAccentColor: Int,
            urgentAccentColor: Int,
        ) {
            if (item == null) {
                views.setViewVisibility(rowId, View.GONE)
                return
            }
            views.setViewVisibility(rowId, View.VISIBLE)
            views.setTextViewText(
                nameId,
                item.exam.name.ifEmpty { item.exam.examName.ifEmpty { "待考科目" } },
            )
            views.setTextViewText(daysId, GlanceWidgetCommon.formatExamDaysBadge(item.daysLeft))
            views.setTextColor(
                daysId,
                if (item.daysLeft <= 2) urgentAccentColor else examAccentColor,
            )

            val dateShort = GlanceTime.shortMonthDay(item.exam.date)
            val clock = GlanceWidgetCommon.formatExamClock(item.exam)
            val whenText = if (clock.isEmpty() || clock == dateShort) dateShort else "$dateShort $clock".trim()
            val meta = if (item.exam.location.isNotEmpty()) {
                "$whenText · ${item.exam.location}"
            } else {
                whenText
            }
            views.setTextViewText(metaId, meta)
        }
    }
}
