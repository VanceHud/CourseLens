package dev.courselens.courselens.glance

import android.content.Context
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.util.Locale

data class GlanceGrabStatus(
    val running: Boolean = false,
    val activeCount: Int = 0,
    val summary: String = "",
)

data class GlanceClassItem(
    val id: String,
    val name: String,
    val location: String,
    val teacher: String,
    val startPeriod: Int,
    val endPeriod: Int,
    val startEpochSec: Long,
    val endEpochSec: Long,
    val startClock: String,
    val endClock: String,
    val colorIndex: Int,
    val isCustom: Boolean,
)

data class GlanceDay(
    val date: String,
    val weekday: Int,
    val teachingWeek: Int?,
    val inTerm: Boolean,
    val classes: List<GlanceClassItem>,
)

data class GlanceWeekSlot(
    val id: String,
    val name: String,
    val location: String,
    val day: Int,
    val startPeriod: Int,
    val endPeriod: Int,
    val colorIndex: Int,
    val isCustom: Boolean,
)

data class GlanceWeekGrid(
    val teachingWeek: Int = 0,
    val weekStartDate: String = "",
    val maxPeriod: Int = 12,
    val slots: List<GlanceWeekSlot> = emptyList(),
)

data class GlanceExamItem(
    val id: String,
    val name: String,
    val examName: String,
    val date: String,
    val startEpochSec: Long?,
    val endEpochSec: Long?,
    val timeText: String,
    val location: String,
    val seat: String,
)

data class GlanceSnapshot(
    val schemaVersion: Int,
    val generatedAtEpochSec: Long,
    val timezone: String,
    val mode: String,
    val schoolLabel: String,
    val termId: String,
    val semesterStart: String,
    val totalWeeks: Int,
    val grabStatus: GlanceGrabStatus,
    val days: List<GlanceDay>,
    val weekGrid: GlanceWeekGrid,
    val upcomingExams: List<GlanceExamItem>,
) {
    val isEmptyMode: Boolean
        get() = mode.equals("empty", ignoreCase = true)
}

enum class GlancePulseState {
    NO_SNAPSHOT,
    ONGOING,
    UPCOMING,
    FINISHED_TODAY,
    NO_CLASSES_TODAY,
}

data class GlanceUpcomingExam(
    val exam: GlanceExamItem,
    val daysLeft: Int,
)

data class GlancePulse(
    val state: GlancePulseState,
    val todayDate: String,
    val todayWeekday: Int,
    val todayMonth: Int,
    val todayDayOfMonth: Int,
    val todayDay: GlanceDay?,
    val tomorrowDay: GlanceDay?,
    val nextScheduledDay: GlanceDay?,
    val currentClass: GlanceClassItem?,
    val nextClass: GlanceClassItem?,
    val remainingMinutes: Int?,
    val startsInMinutes: Int?,
    val progressPercent: Int?,
    val completedCount: Int,
    val totalTodayCount: Int,
    val upcomingExams: List<GlanceUpcomingExam>,
) {
    val nearestExam: GlanceUpcomingExam?
        get() = upcomingExams.firstOrNull()
}

object GlanceTime {
    const val ASIA_SHANGHAI_OFFSET_SEC: Long = 8L * 3600L
    private const val SECONDS_PER_DAY: Long = 86400L

    fun localDaySerial(
        epochSec: Long,
        utcOffsetSec: Long = ASIA_SHANGHAI_OFFSET_SEC,
    ): Long = floorDiv(epochSec + utcOffsetSec, SECONDS_PER_DAY)

    fun nextMidnightEpochSec(
        epochSec: Long,
        utcOffsetSec: Long = ASIA_SHANGHAI_OFFSET_SEC,
    ): Long {
        val todaySerial = localDaySerial(epochSec, utcOffsetSec)
        return (todaySerial + 1L) * SECONDS_PER_DAY - utcOffsetSec
    }

    /** 1970-01-01 is Thursday (ISO weekday = 4). Returns 1 (Mon) .. 7 (Sun). */
    fun isoWeekdayFromSerial(daySerial: Long): Int =
        ((((daySerial + 3L) % 7L) + 7L) % 7L).toInt() + 1

    fun civilFromDays(daySerial: Long): Triple<Int, Int, Int> {
        val z = daySerial + 719468L
        val era = (if (z >= 0L) z else z - 146096L) / 146097L
        val doe = (z - era * 146097L).toInt()
        val yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        val y = yoe.toLong() + era * 400L
        val doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        val mp = (5 * doy + 2) / 153
        val day = doy - (153 * mp + 2) / 5 + 1
        val month = mp + if (mp < 10) 3 else -9
        val year = (y + if (month <= 2) 1L else 0L).toInt()
        return Triple(year, month, day)
    }

    fun daysFromCivil(year: Int, month: Int, day: Int): Long {
        val y = year.toLong() - if (month <= 2) 1L else 0L
        val era = (if (y >= 0L) y else y - 399L) / 400L
        val yoe = y - era * 400L
        val doy = (153L * (month + if (month > 2) -3 else 9) + 2L) / 5L + day.toLong() - 1L
        val doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
        return era * 146097L + doe - 719468L
    }

    fun isoDateFromSerial(daySerial: Long): String {
        val (year, month, day) = civilFromDays(daySerial)
        return formatIsoDate(year, month, day)
    }

    fun formatIsoDate(year: Int, month: Int, day: Int): String =
        String.format(Locale.US, "%04d-%02d-%02d", year, month, day)

    fun parseIsoDate(raw: String): Triple<Int, Int, Int>? {
        val trimmed = raw.trim()
        val parts = trimmed.split('-')
        if (parts.size != 3) return null
        val year = parts[0].toIntOrNull() ?: return null
        val month = parts[1].toIntOrNull() ?: return null
        val day = parts[2].toIntOrNull() ?: return null
        if (month !in 1..12 || day !in 1..31) return null
        return Triple(year, month, day)
    }

    fun chineseWeekday(isoWeekday: Int): String = when (isoWeekday) {
        1 -> "周一"
        2 -> "周二"
        3 -> "周三"
        4 -> "周四"
        5 -> "周五"
        6 -> "周六"
        7 -> "周日"
        else -> ""
    }

    fun shortMonthDay(isoDate: String): String {
        val parsed = parseIsoDate(isoDate) ?: return isoDate
        return "${parsed.second}月${parsed.third}日"
    }

    fun ceilMinutes(seconds: Long): Int =
        if (seconds <= 0L) 0 else ((seconds + 59L) / 60L).toInt()

    private fun floorDiv(a: Long, b: Long): Long {
        val q = a / b
        return if ((a xor b) < 0L && q * b != a) q - 1L else q
    }
}

object GlanceSnapshotStore {
    const val PREFS_NAME: String = "courselens_glance_snapshot"
    const val KEY_SNAPSHOT_V1: String = "snapshot_v1"

    fun saveSnapshotJson(context: Context, snapshotJson: String) {
        context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_SNAPSHOT_V1, snapshotJson)
            .apply()
    }

    fun clearSnapshot(context: Context) {
        context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_SNAPSHOT_V1)
            .apply()
    }

    fun loadRawSnapshotJson(context: Context): String? =
        context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_SNAPSHOT_V1, null)

    fun loadSnapshot(context: Context): GlanceSnapshot? {
        val raw = loadRawSnapshotJson(context) ?: return null
        return parseSnapshot(raw)
    }

    fun parseSnapshot(rawJson: String): GlanceSnapshot? {
        if (rawJson.isBlank()) return null
        return try {
            val root = JSONObject(rawJson)
            val grabObj = root.optJSONObject("grabStatus")
            val grabStatus = if (grabObj != null) {
                GlanceGrabStatus(
                    running = grabObj.optBoolean("running", false),
                    activeCount = grabObj.optInt("activeCount", 0),
                    summary = grabObj.optString("summary", ""),
                )
            } else {
                GlanceGrabStatus()
            }

            val days = parseDays(root.optJSONArray("days"))
            val weekGrid = parseWeekGrid(root.optJSONObject("weekGrid"))
            val upcomingExams = parseExams(root.optJSONArray("upcomingExams"))

            GlanceSnapshot(
                schemaVersion = root.optInt("schemaVersion", 1),
                generatedAtEpochSec = root.optLong("generatedAtEpochSec", 0L),
                timezone = root.optString("timezone", "Asia/Shanghai").ifBlank { "Asia/Shanghai" },
                mode = root.optString("mode", "empty").ifBlank { "empty" },
                schoolLabel = root.optString("schoolLabel", "").trim(),
                termId = root.optString("termId", "").trim(),
                semesterStart = root.optString("semesterStart", "").trim(),
                totalWeeks = root.optInt("totalWeeks", 20).coerceAtLeast(1),
                grabStatus = grabStatus,
                days = days,
                weekGrid = weekGrid,
                upcomingExams = upcomingExams,
            )
        } catch (_: JSONException) {
            null
        }
    }

    fun computePulse(
        snapshot: GlanceSnapshot?,
        nowEpochSec: Long = System.currentTimeMillis() / 1000L,
    ): GlancePulse {
        val todaySerial = GlanceTime.localDaySerial(nowEpochSec)
        val (_, todayMonth, todayDayOfMonth) = GlanceTime.civilFromDays(todaySerial)
        val todayDate = GlanceTime.isoDateFromSerial(todaySerial)
        val tomorrowDate = GlanceTime.isoDateFromSerial(todaySerial + 1L)
        val todayWeekday = GlanceTime.isoWeekdayFromSerial(todaySerial)

        if (snapshot == null || snapshot.isEmptyMode) {
            return GlancePulse(
                state = GlancePulseState.NO_SNAPSHOT,
                todayDate = todayDate,
                todayWeekday = todayWeekday,
                todayMonth = todayMonth,
                todayDayOfMonth = todayDayOfMonth,
                todayDay = null,
                tomorrowDay = null,
                nextScheduledDay = null,
                currentClass = null,
                nextClass = null,
                remainingMinutes = null,
                startsInMinutes = null,
                progressPercent = null,
                completedCount = 0,
                totalTodayCount = 0,
                upcomingExams = emptyList(),
            )
        }

        val todayDay = snapshot.days.firstOrNull { it.date == todayDate }
        val tomorrowDay = snapshot.days.firstOrNull { it.date == tomorrowDate }
        val nextScheduledDay = snapshot.days.firstOrNull {
            it.date > tomorrowDate && it.classes.isNotEmpty()
        }
        val upcomingExams = computeUpcomingExams(snapshot, nowEpochSec, todaySerial)

        val todayClasses = todayDay?.classes.orEmpty()
        if (todayClasses.isEmpty()) {
            return GlancePulse(
                state = GlancePulseState.NO_CLASSES_TODAY,
                todayDate = todayDate,
                todayWeekday = todayWeekday,
                todayMonth = todayMonth,
                todayDayOfMonth = todayDayOfMonth,
                todayDay = todayDay,
                tomorrowDay = tomorrowDay,
                nextScheduledDay = nextScheduledDay,
                currentClass = null,
                nextClass = null,
                remainingMinutes = null,
                startsInMinutes = null,
                progressPercent = null,
                completedCount = 0,
                totalTodayCount = 0,
                upcomingExams = upcomingExams,
            )
        }

        var ongoing: GlanceClassItem? = null
        var next: GlanceClassItem? = null
        var completedCount = 0

        for (cls in todayClasses) {
            when {
                cls.endEpochSec <= nowEpochSec -> completedCount++
                cls.startEpochSec <= nowEpochSec && nowEpochSec < cls.endEpochSec -> {
                    if (ongoing == null) ongoing = cls
                }
                cls.startEpochSec > nowEpochSec -> {
                    if (next == null) next = cls
                }
            }
        }

        if (ongoing != null) {
            val remainingSec = (ongoing.endEpochSec - nowEpochSec).coerceAtLeast(1L)
            val durationSec = (ongoing.endEpochSec - ongoing.startEpochSec).coerceAtLeast(1L)
            val elapsedSec = (nowEpochSec - ongoing.startEpochSec).coerceIn(0L, durationSec)
            val progressPct = ((elapsedSec * 100L) / durationSec).toInt().coerceIn(0, 100)
            return GlancePulse(
                state = GlancePulseState.ONGOING,
                todayDate = todayDate,
                todayWeekday = todayWeekday,
                todayMonth = todayMonth,
                todayDayOfMonth = todayDayOfMonth,
                todayDay = todayDay,
                tomorrowDay = tomorrowDay,
                nextScheduledDay = nextScheduledDay,
                currentClass = ongoing,
                nextClass = next,
                remainingMinutes = GlanceTime.ceilMinutes(remainingSec).coerceAtLeast(1),
                startsInMinutes = next?.let {
                    GlanceTime.ceilMinutes((it.startEpochSec - nowEpochSec).coerceAtLeast(1L))
                        .coerceAtLeast(1)
                },
                progressPercent = progressPct,
                completedCount = completedCount,
                totalTodayCount = todayClasses.size,
                upcomingExams = upcomingExams,
            )
        }

        if (next != null) {
            val startsInMin = GlanceTime.ceilMinutes(
                (next.startEpochSec - nowEpochSec).coerceAtLeast(1L),
            ).coerceAtLeast(1)
            return GlancePulse(
                state = GlancePulseState.UPCOMING,
                todayDate = todayDate,
                todayWeekday = todayWeekday,
                todayMonth = todayMonth,
                todayDayOfMonth = todayDayOfMonth,
                todayDay = todayDay,
                tomorrowDay = tomorrowDay,
                nextScheduledDay = nextScheduledDay,
                currentClass = null,
                nextClass = next,
                remainingMinutes = null,
                startsInMinutes = startsInMin,
                progressPercent = null,
                completedCount = completedCount,
                totalTodayCount = todayClasses.size,
                upcomingExams = upcomingExams,
            )
        }

        return GlancePulse(
            state = GlancePulseState.FINISHED_TODAY,
            todayDate = todayDate,
            todayWeekday = todayWeekday,
            todayMonth = todayMonth,
            todayDayOfMonth = todayDayOfMonth,
            todayDay = todayDay,
            tomorrowDay = tomorrowDay,
            nextScheduledDay = nextScheduledDay,
            currentClass = null,
            nextClass = null,
            remainingMinutes = null,
            startsInMinutes = null,
            progressPercent = null,
            completedCount = completedCount,
            totalTodayCount = todayClasses.size,
            upcomingExams = upcomingExams,
        )
    }

    fun computeUpcomingExams(
        snapshot: GlanceSnapshot?,
        nowEpochSec: Long = System.currentTimeMillis() / 1000L,
        todaySerialOverride: Long? = null,
    ): List<GlanceUpcomingExam> {
        if (snapshot == null || snapshot.isEmptyMode) return emptyList()
        val todaySerial = todaySerialOverride ?: GlanceTime.localDaySerial(nowEpochSec)
        val out = mutableListOf<GlanceUpcomingExam>()

        for (exam in snapshot.upcomingExams) {
            val parsed = GlanceTime.parseIsoDate(exam.date) ?: continue
            val examSerial = GlanceTime.daysFromCivil(parsed.first, parsed.second, parsed.third)
            if (examSerial < todaySerial) continue
            if (exam.endEpochSec != null && exam.endEpochSec <= nowEpochSec) continue
            val daysLeft = (examSerial - todaySerial).toInt().coerceAtLeast(0)
            out.add(GlanceUpcomingExam(exam = exam, daysLeft = daysLeft))
        }

        out.sortWith(
            compareBy<GlanceUpcomingExam>(
                { it.exam.date },
                { it.exam.startEpochSec ?: Long.MAX_VALUE },
                { it.exam.name },
            ),
        )
        return out
    }

    private fun parseDays(array: JSONArray?): List<GlanceDay> {
        if (array == null) return emptyList()
        val result = ArrayList<GlanceDay>(array.length())
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val classes = parseClasses(obj.optJSONArray("classes"))
            val teachingWeek = if (obj.isNull("teachingWeek")) null else obj.optInt("teachingWeek")
            result.add(
                GlanceDay(
                    date = obj.optString("date", "").trim(),
                    weekday = obj.optInt("weekday", 1).coerceIn(1, 7),
                    teachingWeek = teachingWeek,
                    inTerm = obj.optBoolean("inTerm", false),
                    classes = classes,
                ),
            )
        }
        return result
    }

    private fun parseClasses(array: JSONArray?): List<GlanceClassItem> {
        if (array == null) return emptyList()
        val result = ArrayList<GlanceClassItem>(array.length())
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            result.add(
                GlanceClassItem(
                    id = obj.optString("id", ""),
                    name = obj.optString("name", "").trim(),
                    location = obj.optString("location", "").trim(),
                    teacher = obj.optString("teacher", "").trim(),
                    startPeriod = obj.optInt("startPeriod", 1),
                    endPeriod = obj.optInt("endPeriod", 1),
                    startEpochSec = obj.optLong("startEpochSec", 0L),
                    endEpochSec = obj.optLong("endEpochSec", 0L),
                    startClock = obj.optString("startClock", "").trim(),
                    endClock = obj.optString("endClock", "").trim(),
                    colorIndex = obj.optInt("colorIndex", 0).coerceIn(0, 7),
                    isCustom = obj.optBoolean("isCustom", false),
                ),
            )
        }
        result.sortWith(
            compareBy<GlanceClassItem>(
                { it.startEpochSec },
                { it.endEpochSec },
                { it.startPeriod },
                { it.name },
            ),
        )
        return result
    }

    private fun parseWeekGrid(obj: JSONObject?): GlanceWeekGrid {
        if (obj == null) return GlanceWeekGrid()
        val slotsArray = obj.optJSONArray("slots")
        val slots = ArrayList<GlanceWeekSlot>(slotsArray?.length() ?: 0)
        if (slotsArray != null) {
            for (i in 0 until slotsArray.length()) {
                val item = slotsArray.optJSONObject(i) ?: continue
                slots.add(
                    GlanceWeekSlot(
                        id = item.optString("id", ""),
                        name = item.optString("name", "").trim(),
                        location = item.optString("location", "").trim(),
                        day = item.optInt("day", 1).coerceIn(1, 7),
                        startPeriod = item.optInt("startPeriod", 1),
                        endPeriod = item.optInt("endPeriod", 1),
                        colorIndex = item.optInt("colorIndex", 0).coerceIn(0, 7),
                        isCustom = item.optBoolean("isCustom", false),
                    ),
                )
            }
        }
        slots.sortWith(compareBy<GlanceWeekSlot>({ it.day }, { it.startPeriod }, { it.endPeriod }))
        return GlanceWeekGrid(
            teachingWeek = obj.optInt("teachingWeek", 0),
            weekStartDate = obj.optString("weekStartDate", "").trim(),
            maxPeriod = obj.optInt("maxPeriod", 12).coerceAtLeast(1),
            slots = slots,
        )
    }

    private fun parseExams(array: JSONArray?): List<GlanceExamItem> {
        if (array == null) return emptyList()
        val result = ArrayList<GlanceExamItem>(array.length())
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val startEpoch = if (obj.isNull("startEpochSec")) null else obj.optLong("startEpochSec")
            val endEpoch = if (obj.isNull("endEpochSec")) null else obj.optLong("endEpochSec")
            result.add(
                GlanceExamItem(
                    id = obj.optString("id", ""),
                    name = obj.optString("name", "").trim(),
                    examName = obj.optString("examName", "").trim(),
                    date = obj.optString("date", "").trim(),
                    startEpochSec = startEpoch,
                    endEpochSec = endEpoch,
                    timeText = obj.optString("timeText", "").trim(),
                    location = obj.optString("location", "").trim(),
                    seat = obj.optString("seat", "").trim(),
                ),
            )
        }
        return result
    }
}
