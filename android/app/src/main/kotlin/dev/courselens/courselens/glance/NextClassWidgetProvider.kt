package dev.courselens.courselens.glance

import android.appwidget.AppWidgetManager
import android.content.Context
import android.view.View
import android.widget.RemoteViews
import dev.courselens.courselens.R

class NextClassWidgetProvider : BaseGlanceWidgetProvider() {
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
        private const val DEEP_LINK_REQUEST_CODE = 42001

        fun updateWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            snapshot: GlanceSnapshot?,
            nowEpochSec: Long,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_next_class)
            val pulse = GlanceSnapshotStore.computePulse(snapshot, nowEpochSec)

            views.setOnClickPendingIntent(
                android.R.id.background,
                GlanceWidgetCommon.createDeepLinkPendingIntent(
                    context,
                    GlanceWidgetCommon.TAB_SCHEDULE,
                    DEEP_LINK_REQUEST_CODE,
                ),
            )

            when (pulse.state) {
                GlancePulseState.NO_SNAPSHOT -> bindNoSnapshot(context, views)
                GlancePulseState.ONGOING -> bindOngoing(context, views, pulse)
                GlancePulseState.UPCOMING -> bindUpcoming(context, views, pulse)
                GlancePulseState.FINISHED_TODAY,
                GlancePulseState.NO_CLASSES_TODAY,
                -> bindIdleOrFallback(context, views, snapshot, pulse)
            }

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun bindNoSnapshot(context: Context, views: RemoteViews) {
            setPillStyle(
                context,
                views,
                text = "CourseLens",
                bgRes = R.drawable.widget_accent_pill,
                textColorRes = R.color.widget_on_accent_container,
            )
            views.setTextViewText(R.id.next_class_meta, "")
            views.setTextViewText(R.id.next_class_title, "未同步课表")
            views.setTextViewText(R.id.next_class_subtitle, "打开 CourseLens 登录同步")
            views.setTextColor(
                R.id.next_class_subtitle,
                GlanceWidgetCommon.color(context, R.color.widget_accent),
            )
            views.setViewVisibility(R.id.next_class_progress, View.GONE)
            views.setTextViewText(R.id.next_class_footer, "支持离线自动更新")
        }

        private fun bindOngoing(
            context: Context,
            views: RemoteViews,
            pulse: GlancePulse,
        ) {
            val cls = pulse.currentClass ?: return
            setPillStyle(
                context,
                views,
                text = "上课中",
                bgRes = R.drawable.widget_live_pill,
                textColorRes = R.color.widget_on_live_container,
            )
            views.setTextViewText(
                R.id.next_class_meta,
                GlanceWidgetCommon.formatPeriod(cls.startPeriod, cls.endPeriod),
            )
            views.setTextViewText(R.id.next_class_title, cls.name.ifEmpty { "当前课程" })
            views.setTextViewText(
                R.id.next_class_subtitle,
                GlanceWidgetCommon.formatRemaining(pulse.remainingMinutes ?: 1),
            )
            views.setTextColor(
                R.id.next_class_subtitle,
                GlanceWidgetCommon.color(context, R.color.widget_live_accent),
            )
            views.setViewVisibility(R.id.next_class_progress, View.VISIBLE)
            views.setProgressBar(
                R.id.next_class_progress,
                100,
                (pulse.progressPercent ?: 0).coerceIn(0, 100),
                false,
            )
            val clockRange = GlanceWidgetCommon.formatClockRange(cls)
            val footer = if (cls.location.isNotEmpty()) {
                "$clockRange · ${cls.location}"
            } else {
                clockRange
            }
            views.setTextViewText(R.id.next_class_footer, footer)
        }

        private fun bindUpcoming(
            context: Context,
            views: RemoteViews,
            pulse: GlancePulse,
        ) {
            val cls = pulse.nextClass ?: return
            setPillStyle(
                context,
                views,
                text = "下节课",
                bgRes = R.drawable.widget_accent_pill,
                textColorRes = R.color.widget_on_accent_container,
            )
            views.setTextViewText(
                R.id.next_class_meta,
                GlanceWidgetCommon.formatPeriod(cls.startPeriod, cls.endPeriod),
            )
            views.setTextViewText(R.id.next_class_title, cls.name.ifEmpty { "下节课程" })
            val countdown = GlanceWidgetCommon.formatCountdown(pulse.startsInMinutes ?: 1)
            val subtitle = if (cls.startClock.isNotEmpty()) {
                "${cls.startClock} · $countdown"
            } else {
                countdown
            }
            views.setTextViewText(R.id.next_class_subtitle, subtitle)
            views.setTextColor(
                R.id.next_class_subtitle,
                GlanceWidgetCommon.color(context, R.color.widget_accent),
            )
            views.setViewVisibility(R.id.next_class_progress, View.GONE)
            val footer = cls.location.ifEmpty {
                cls.teacher.ifEmpty { GlanceWidgetCommon.formatClockRange(cls) }
            }
            views.setTextViewText(R.id.next_class_footer, footer)
        }

        private fun bindIdleOrFallback(
            context: Context,
            views: RemoteViews,
            snapshot: GlanceSnapshot?,
            pulse: GlancePulse,
        ) {
            views.setViewVisibility(R.id.next_class_progress, View.GONE)

            val tomorrowClasses = pulse.tomorrowDay?.classes.orEmpty()
            val tomorrowFirst = tomorrowClasses.firstOrNull()
            if (tomorrowFirst != null) {
                setPillStyle(
                    context,
                    views,
                    text = "明日首节",
                    bgRes = R.drawable.widget_accent_pill,
                    textColorRes = R.color.widget_on_accent_container,
                )
                views.setTextViewText(
                    R.id.next_class_meta,
                    GlanceWidgetCommon.formatPeriod(
                        tomorrowFirst.startPeriod,
                        tomorrowFirst.endPeriod,
                    ),
                )
                views.setTextViewText(
                    R.id.next_class_title,
                    tomorrowFirst.name.ifEmpty { "明日课程" },
                )
                val timeLabel = if (tomorrowFirst.startClock.isNotEmpty()) {
                    "明日 ${tomorrowFirst.startClock}"
                } else {
                    "明日 ${GlanceWidgetCommon.formatPeriod(tomorrowFirst.startPeriod, tomorrowFirst.endPeriod)}"
                }
                views.setTextViewText(R.id.next_class_subtitle, timeLabel)
                views.setTextColor(
                    R.id.next_class_subtitle,
                    GlanceWidgetCommon.color(context, R.color.widget_accent),
                )
                val footer = if (tomorrowFirst.location.isNotEmpty()) {
                    "${tomorrowFirst.location} · 共${tomorrowClasses.size}节"
                } else {
                    "明日共 ${tomorrowClasses.size} 节课"
                }
                views.setTextViewText(R.id.next_class_footer, footer)
                return
            }

            val nearestExam = pulse.nearestExam
            if (nearestExam != null) {
                val isUrgent = nearestExam.daysLeft <= 2
                setPillStyle(
                    context,
                    views,
                    text = "近期考试",
                    bgRes = if (isUrgent) R.drawable.widget_urgent_pill else R.drawable.widget_exam_pill,
                    textColorRes = if (isUrgent) {
                        R.color.widget_on_urgent_container
                    } else {
                        R.color.widget_on_exam_container
                    },
                )
                views.setTextViewText(
                    R.id.next_class_meta,
                    GlanceWidgetCommon.formatExamDaysBadge(nearestExam.daysLeft),
                )
                views.setTextViewText(
                    R.id.next_class_title,
                    nearestExam.exam.name.ifEmpty { nearestExam.exam.examName },
                )
                val dateShort = GlanceTime.shortMonthDay(nearestExam.exam.date)
                val clock = GlanceWidgetCommon.formatExamClock(nearestExam.exam)
                val examWhen = if (clock.isEmpty() || clock == dateShort) {
                    dateShort
                } else {
                    "$dateShort $clock".trim()
                }
                views.setTextViewText(R.id.next_class_subtitle, examWhen)
                views.setTextColor(
                    R.id.next_class_subtitle,
                    GlanceWidgetCommon.color(
                        context,
                        if (isUrgent) R.color.widget_urgent_accent else R.color.widget_exam_accent,
                    ),
                )
                views.setTextViewText(
                    R.id.next_class_footer,
                    GlanceWidgetCommon.formatExamLocationAndSeat(nearestExam.exam),
                )
                return
            }

            val nextDay = pulse.nextScheduledDay
            val nextDayFirst = nextDay?.classes?.firstOrNull()
            if (nextDay != null && nextDayFirst != null) {
                setPillStyle(
                    context,
                    views,
                    text = "近期课程",
                    bgRes = R.drawable.widget_accent_pill,
                    textColorRes = R.color.widget_on_accent_container,
                )
                views.setTextViewText(
                    R.id.next_class_meta,
                    GlanceTime.chineseWeekday(nextDay.weekday),
                )
                views.setTextViewText(R.id.next_class_title, nextDayFirst.name)
                views.setTextViewText(
                    R.id.next_class_subtitle,
                    "${GlanceTime.shortMonthDay(nextDay.date)} ${nextDayFirst.startClock}".trim(),
                )
                views.setTextColor(
                    R.id.next_class_subtitle,
                    GlanceWidgetCommon.color(context, R.color.widget_accent),
                )
                views.setTextViewText(
                    R.id.next_class_footer,
                    nextDayFirst.location.ifEmpty { "当日共 ${nextDay.classes.size} 节课" },
                )
                return
            }

            if (pulse.state == GlancePulseState.FINISHED_TODAY) {
                setPillStyle(
                    context,
                    views,
                    text = "今日已完",
                    bgRes = R.drawable.widget_live_pill,
                    textColorRes = R.color.widget_on_live_container,
                )
                val weekMeta = pulse.todayDay?.teachingWeek?.let { "第${it}周" }
                    ?: "${pulse.todayMonth}月${pulse.todayDayOfMonth}日"
                views.setTextViewText(R.id.next_class_meta, weekMeta)
                views.setTextViewText(R.id.next_class_title, "今日课程已结束")
                views.setTextViewText(
                    R.id.next_class_subtitle,
                    "已完成 ${pulse.completedCount} 节课",
                )
                views.setTextColor(
                    R.id.next_class_subtitle,
                    GlanceWidgetCommon.color(context, R.color.widget_live_accent),
                )
                views.setTextViewText(
                    R.id.next_class_footer,
                    snapshot?.schoolLabel?.ifEmpty { "好好休息一下" } ?: "好好休息一下",
                )
                return
            }

            val weekText = pulse.todayDay?.teachingWeek?.let { "第${it}周" }
                ?: if (pulse.todayDay != null && !pulse.todayDay.inTerm) "假期" else "无课"
            setPillStyle(
                context,
                views,
                text = weekText,
                bgRes = R.drawable.widget_accent_pill,
                textColorRes = R.color.widget_on_accent_container,
            )
            views.setTextViewText(
                R.id.next_class_meta,
                "${pulse.todayMonth}月${pulse.todayDayOfMonth}日",
            )
            views.setTextViewText(R.id.next_class_title, "今日无课")
            views.setTextViewText(R.id.next_class_subtitle, "近期暂无课程安排")
            views.setTextColor(
                R.id.next_class_subtitle,
                GlanceWidgetCommon.color(context, R.color.widget_text_secondary),
            )
            views.setTextViewText(
                R.id.next_class_footer,
                snapshot?.schoolLabel?.ifEmpty { snapshot.termId.ifEmpty { "CourseLens" } }
                    ?: "CourseLens",
            )
        }

        private fun setPillStyle(
            context: Context,
            views: RemoteViews,
            text: String,
            bgRes: Int,
            textColorRes: Int,
        ) {
            views.setTextViewText(R.id.next_class_status_pill, text)
            views.setInt(R.id.next_class_status_pill, "setBackgroundResource", bgRes)
            views.setTextColor(
                R.id.next_class_status_pill,
                GlanceWidgetCommon.color(context, textColorRes),
            )
        }
    }
}
