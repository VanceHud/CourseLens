/**
 * Read-only WebCAL / iCalendar (RFC 5545) subscription engine for `PortalSessionVault`.
 *
 * Security & architecture guarantees:
 * 1. Dedicated high-entropy revocable feed token (`cl_cal_<64 random hex>`) completely
 *    isolated from master `COURSELENS_API_KEY`; ONLY SHA-256 hex digest + masked hint
 *    are stored in DO storage and verified in constant time.
 * 2. Strict PII/credential rejection + allowlist sanitization on snapshot uploads.
 * 3. Zero upstream school portal requests and zero Durable Object alarms on feed pulls.
 * 4. Automatic merge of uploaded snapshot exams with `monitor.exams.latestItems`
 *    keyed by normalized `${termId}|${name}|${examName || "期末"}`.
 * 5. RFC 5545 strict `.ics` output with UTF-8 safe 75-octet CRLF folding, Asia/Shanghai
 *    VTIMEZONE, deterministic FNV-1a 64-bit UIDs matching `lib/core/schedule/ics_export.dart`,
 *    timed & all-day exam VEVENTs, VALARM blocks, and deterministic ETag.
 */

import { PortalProtocolError } from "./protocol.js";

export const CALENDAR_TOKEN_PREFIX = "cl_cal_";
export const CALENDAR_TOKEN_REGEX = /^cl_cal_[0-9a-f]{64}$/;
export const DEFAULT_CALENDAR_NAME = "CourseLens 课表";
export const CALENDAR_TIMEZONE_ID = "Asia/Shanghai";

const MAX_LINE_OCTETS = 75;
const MAX_PERIOD_ITEMS = 30;
const MAX_CLASS_ENTRIES = 500;
const MAX_EXAM_ENTRIES = 300;

const FNV_OFFSET_BASIS = 0xcbf29ce484222325n;
const FNV_PRIME = 0x100000001b3n;
const MASK_64 = 0xffffffffffffffffn;

const UTF8_ENCODER = new TextEncoder();

export const DEFAULT_PERIOD_TIMES = Object.freeze([
  Object.freeze({ period: 1, start: "08:00", end: "08:45" }),
  Object.freeze({ period: 2, start: "08:55", end: "09:40" }),
  Object.freeze({ period: 3, start: "10:00", end: "10:45" }),
  Object.freeze({ period: 4, start: "10:55", end: "11:40" }),
  Object.freeze({ period: 5, start: "14:00", end: "14:45" }),
  Object.freeze({ period: 6, start: "14:55", end: "15:40" }),
  Object.freeze({ period: 7, start: "16:00", end: "16:45" }),
  Object.freeze({ period: 8, start: "16:55", end: "17:40" }),
  Object.freeze({ period: 9, start: "19:00", end: "19:45" }),
  Object.freeze({ period: 10, start: "19:55", end: "20:40" }),
  Object.freeze({ period: 11, start: "20:50", end: "21:35" }),
  Object.freeze({ period: 12, start: "21:45", end: "22:30" }),
]);

/**
 * Normalized (lowercase, stripped `_`/`-`) forbidden PII / credential key names
 * that MUST NEVER appear anywhere inside a WebCAL calendar snapshot payload.
 */
const FORBIDDEN_PII_KEYS = new Set([
  "cookie",
  "cookies",
  "setcookie",
  "password",
  "passwd",
  "pwd",
  "secret",
  "apikey",
  "courselensapikey",
  "token",
  "accesstoken",
  "refreshtoken",
  "authorization",
  "studentid",
  "xh",
  "xhid",
  "username",
  "account",
  "loginname",
  "studentinfo",
  "identity",
  "credentials",
  "session",
  "sessionid",
  "jsessionid",
  "phone",
  "mobile",
  "telephone",
  "email",
  "idcard",
  "sfzh",
  "idnumber",
]);

// ---------------------------------------------------------------------------
// Token Generation, Masking, SHA-256 Hashing & Constant-Time Verification
// ---------------------------------------------------------------------------

function bytesToHex(bytes) {
  let out = "";
  for (let i = 0; i < bytes.length; i++) {
    out += bytes[i].toString(16).padStart(2, "0");
  }
  return out;
}

function hexToBytes(hex) {
  if (typeof hex !== "string" || hex.length % 2 !== 0 || !/^[0-9a-f]+$/i.test(hex)) {
    return null;
  }
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function constantTimeBytesEqual(a, b) {
  if (!a || !b || a.byteLength !== b.byteLength) return false;
  if (typeof crypto.subtle.timingSafeEqual === "function") {
    return crypto.subtle.timingSafeEqual(a, b);
  }
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

export function generateCalendarFeedToken() {
  const randomBytes = new Uint8Array(32);
  crypto.getRandomValues(randomBytes);
  return `${CALENDAR_TOKEN_PREFIX}${bytesToHex(randomBytes)}`;
}

export function maskCalendarToken(token) {
  const s = String(token || "");
  if (!s.startsWith(CALENDAR_TOKEN_PREFIX)) return "";
  const hex = s.slice(CALENDAR_TOKEN_PREFIX.length);
  if (hex.length < 8) return `${CALENDAR_TOKEN_PREFIX}...`;
  return `${CALENDAR_TOKEN_PREFIX}${hex.slice(0, 4)}...${hex.slice(-4)}`;
}

export async function hashCalendarToken(token) {
  const digest = await crypto.subtle.digest("SHA-256", UTF8_ENCODER.encode(String(token || "")));
  return bytesToHex(new Uint8Array(digest));
}

export async function verifyCalendarToken(candidateToken, config) {
  if (!config || config.enabled !== true || typeof config.tokenHash !== "string") {
    return false;
  }
  const storedBytes = hexToBytes(config.tokenHash);
  if (!storedBytes || storedBytes.byteLength !== 32) {
    return false;
  }
  if (typeof candidateToken !== "string" || candidateToken.length === 0 || candidateToken.length > 256) {
    return false;
  }
  const candidateDigest = new Uint8Array(
    await crypto.subtle.digest("SHA-256", UTF8_ENCODER.encode(candidateToken)),
  );
  return constantTimeBytesEqual(candidateDigest, storedBytes);
}

export function buildCalendarFeedUrls(origin, token) {
  const cleanOrigin = String(origin || "").replace(/\/+$/, "");
  const feedPath = `/v1/calendar/${token}.ics`;
  const all = `${cleanOrigin}${feedPath}`;
  const classes = `${all}?include=classes`;
  const exams = `${all}?include=exams`;
  const toWebcal = (u) => u.replace(/^https?:\/\//i, "webcal://");
  return {
    feedPath,
    urls: { all, classes, exams },
    webcalUrls: {
      all: toWebcal(all),
      classes: toWebcal(classes),
      exams: toWebcal(exams),
    },
  };
}

// ---------------------------------------------------------------------------
// Pure Integer Civil Date & Clock Utilities (matching lib/core/parse/civil_date.dart)
// ---------------------------------------------------------------------------

export function daysFromCivil(year, month, day) {
  const y = month <= 2 ? year - 1 : year;
  const era = Math.trunc((y >= 0 ? y : y - 399) / 400);
  const yearOfEra = y - era * 400;
  const dayOfYear = Math.trunc((153 * (month > 2 ? month - 3 : month + 9) + 2) / 5) + day - 1;
  const dayOfEra =
    yearOfEra * 365 + Math.trunc(yearOfEra / 4) - Math.trunc(yearOfEra / 100) + dayOfYear;
  return era * 146097 + dayOfEra - 719468;
}

export function civilFromDays(days) {
  const z = days + 719468;
  const era = Math.trunc((z >= 0 ? z : z - 146096) / 146097);
  const dayOfEra = z - era * 146097;
  const yearOfEra = Math.trunc(
    (dayOfEra -
      Math.trunc(dayOfEra / 1460) +
      Math.trunc(dayOfEra / 36524) -
      Math.trunc(dayOfEra / 146096)) /
      365,
  );
  const y = yearOfEra + era * 400;
  const dayOfYear =
    dayOfEra - (365 * yearOfEra + Math.trunc(yearOfEra / 4) - Math.trunc(yearOfEra / 100));
  const mp = Math.trunc((5 * dayOfYear + 2) / 153);
  const day = dayOfYear - Math.trunc((153 * mp + 2) / 5) + 1;
  const month = mp < 10 ? mp + 3 : mp - 9;
  const year = month <= 2 ? y + 1 : y;
  return { year, month, day };
}

export function compactDate(year, month, day) {
  return (
    String(year).padStart(4, "0") +
    String(month).padStart(2, "0") +
    String(day).padStart(2, "0")
  );
}

export function compactUtcStamp(epochSeconds) {
  const sec = Number.isFinite(epochSeconds) ? Math.trunc(epochSeconds) : 0;
  const days = sec >= 0 ? Math.trunc(sec / 86400) : -Math.trunc((-sec + 86399) / 86400);
  const secondOfDay = sec - days * 86400;
  const { year, month, day } = civilFromDays(days);
  const hour = Math.trunc(secondOfDay / 3600);
  const minute = Math.trunc((secondOfDay % 3600) / 60);
  const second = secondOfDay % 60;
  return (
    `${compactDate(year, month, day)}T` +
    `${String(hour).padStart(2, "0")}` +
    `${String(minute).padStart(2, "0")}` +
    `${String(second).padStart(2, "0")}Z`
  );
}

export function parseIsoDateStrict(raw) {
  const s = String(raw || "").trim();
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s);
  if (!m) return null;
  const year = Number.parseInt(m[1], 10);
  const month = Number.parseInt(m[2], 10);
  const day = Number.parseInt(m[3], 10);
  const rt = civilFromDays(daysFromCivil(year, month, day));
  if (rt.year !== year || rt.month !== month || rt.day !== day) return null;
  return { year, month, day };
}

export function parseClockMinutesStrict(raw) {
  const s = String(raw || "").trim();
  const m = /^(\d{2}):(\d{2})$/.exec(s);
  if (!m) return null;
  const hour = Number.parseInt(m[1], 10);
  const minute = Number.parseInt(m[2], 10);
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return hour * 60 + minute;
}

function parseFlexibleClock(raw) {
  const s = String(raw || "").trim();
  const m = /^(\d{1,2})[:：](\d{2})$/.exec(s);
  if (!m) return null;
  const hour = Number.parseInt(m[1], 10);
  const minute = Number.parseInt(m[2], 10);
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return {
    hour,
    minute,
    totalMinutes: hour * 60 + minute,
    clock: `${String(hour).padStart(2, "0")}:${String(minute).padStart(2, "0")}`,
  };
}

export function parseEmbeddedDate(raw) {
  const s = String(raw || "");
  const m = /(\d{4})[-/.年](\d{1,2})[-/.月](\d{1,2})/.exec(s);
  if (!m) return null;
  const year = Number.parseInt(m[1], 10);
  const month = Number.parseInt(m[2], 10);
  const day = Number.parseInt(m[3], 10);
  const rt = civilFromDays(daysFromCivil(year, month, day));
  if (rt.year !== year || rt.month !== month || rt.day !== day) return null;
  return { year, month, day };
}

export function parseExamDate(exam) {
  if (!exam || typeof exam !== "object") return null;
  return parseEmbeddedDate(exam.examDate) || parseEmbeddedDate(exam.time);
}

export function parseExamTimeRange(exam) {
  if (!exam || typeof exam !== "object") return null;
  const explicitStart = parseFlexibleClock(exam.startTime);
  const explicitEnd = parseFlexibleClock(exam.endTime);
  if (explicitStart && explicitEnd && explicitStart.totalMinutes < explicitEnd.totalMinutes) {
    return {
      startClock: explicitStart.clock,
      endClock: explicitEnd.clock,
    };
  }
  const timeText = String(exam.time || "");
  const m = /(\d{1,2})[:：](\d{2})\s*[-~～–—至到]\s*(\d{1,2})[:：](\d{2})/.exec(timeText);
  if (!m) return null;
  const start = parseFlexibleClock(`${m[1]}:${m[2]}`);
  const end = parseFlexibleClock(`${m[3]}:${m[4]}`);
  if (!start || !end || start.totalMinutes >= end.totalMinutes) return null;
  return {
    startClock: start.clock,
    endClock: end.clock,
  };
}

// ---------------------------------------------------------------------------
// Snapshot Validation, PII Guard & Sanitization
// ---------------------------------------------------------------------------

function normalizeKeyForPiiCheck(key) {
  return String(key || "")
    .toLowerCase()
    .replace(/[_-]/g, "");
}

function findForbiddenPiiKey(value, depth = 0) {
  if (depth > 16) {
    throw new PortalProtocolError("VALIDATION_FAILED", "日历快照 JSON 嵌套层级超过安全上限", 400);
  }
  if (value === null || value === undefined || typeof value !== "object") {
    return null;
  }
  if (Array.isArray(value)) {
    for (const item of value) {
      const found = findForbiddenPiiKey(item, depth + 1);
      if (found) return found;
    }
    return null;
  }
  for (const [k, v] of Object.entries(value)) {
    if (FORBIDDEN_PII_KEYS.has(normalizeKeyForPiiCheck(k))) {
      return k;
    }
    const nested = findForbiddenPiiKey(v, depth + 1);
    if (nested) return nested;
  }
  return null;
}

function sanitizeText(raw, maxLen = 160) {
  if (raw === null || raw === undefined) return "";
  return String(raw)
    .replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, "")
    .replace(/\r\n?/g, " ")
    .replace(/\n/g, " ")
    .trim()
    .slice(0, maxLen);
}

function parseStrictInt(raw) {
  if (typeof raw === "number") {
    return Number.isInteger(raw) ? raw : null;
  }
  if (typeof raw === "string" && /^-?\d+$/.test(raw.trim())) {
    const n = Number.parseInt(raw.trim(), 10);
    return Number.isSafeInteger(n) ? n : null;
  }
  return null;
}

export function validateAndSanitizeCalendarSnapshot(body, nowMs = Date.now()) {
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw new PortalProtocolError("VALIDATION_FAILED", "日历快照请求体必须是 JSON 对象", 400);
  }

  const forbiddenKey = findForbiddenPiiKey(body);
  if (forbiddenKey) {
    throw new PortalProtocolError(
      "VALIDATION_FAILED",
      `日历快照禁止包含个人隐私或凭据字段：${forbiddenKey}`,
      400,
    );
  }

  const schemaVersion = body.schemaVersion === undefined ? 1 : parseStrictInt(body.schemaVersion);
  if (schemaVersion !== 1) {
    throw new PortalProtocolError("VALIDATION_FAILED", "仅支持 schemaVersion: 1 的日历快照格式", 400);
  }

  const calendarName = sanitizeText(body.calendarName, 120) || DEFAULT_CALENDAR_NAME;
  const termId = sanitizeText(body.termId, 64);

  const totalWeeksRaw = body.totalWeeks === undefined || body.totalWeeks === null
    ? 20
    : parseStrictInt(body.totalWeeks);
  if (totalWeeksRaw === null || totalWeeksRaw < 1 || totalWeeksRaw > 52) {
    throw new PortalProtocolError("VALIDATION_FAILED", "totalWeeks 必须是 1..52 之间的整数", 400);
  }

  const defaultAlarmsEnabledRaw = body.defaultAlarmsEnabled;
  if (
    defaultAlarmsEnabledRaw !== undefined &&
    defaultAlarmsEnabledRaw !== null &&
    typeof defaultAlarmsEnabledRaw !== "boolean"
  ) {
    throw new PortalProtocolError(
      "VALIDATION_FAILED",
      "defaultAlarmsEnabled 必须是布尔值",
      400,
    );
  }
  const defaultAlarmsEnabled = defaultAlarmsEnabledRaw !== false;

  const defaultAlarmRaw =
    body.defaultAlarmMinutes === undefined || body.defaultAlarmMinutes === null
      ? 15
      : parseStrictInt(body.defaultAlarmMinutes);
  if (defaultAlarmRaw === null || defaultAlarmRaw < 0 || defaultAlarmRaw > 120) {
    throw new PortalProtocolError(
      "VALIDATION_FAILED",
      "defaultAlarmMinutes 必须是 0..120 之间的整数",
      400,
    );
  }

  // Validate periodTimes (optional; falls back to DEFAULT_PERIOD_TIMES when omitted/empty)
  let periodTimes = DEFAULT_PERIOD_TIMES.map((p) => ({ ...p }));
  if (body.periodTimes !== undefined && body.periodTimes !== null) {
    if (!Array.isArray(body.periodTimes)) {
      throw new PortalProtocolError("VALIDATION_FAILED", "periodTimes 必须是数组", 400);
    }
    if (body.periodTimes.length > MAX_PERIOD_ITEMS) {
      throw new PortalProtocolError(
        "VALIDATION_FAILED",
        `periodTimes 最多允许 ${MAX_PERIOD_ITEMS} 条作息记录`,
        400,
      );
    }
    if (body.periodTimes.length > 0) {
      const seenPeriods = new Set();
      const cleanedPeriods = [];
      for (const item of body.periodTimes) {
        if (!item || typeof item !== "object" || Array.isArray(item)) {
          throw new PortalProtocolError("VALIDATION_FAILED", "periodTimes 条目格式无效", 400);
        }
        const period = parseStrictInt(item.period);
        if (period === null || period < 1 || period > MAX_PERIOD_ITEMS) {
          throw new PortalProtocolError(
            "VALIDATION_FAILED",
            `period 必须是 1..${MAX_PERIOD_ITEMS} 之间的整数`,
            400,
          );
        }
        const start = sanitizeText(item.start, 10);
        const end = sanitizeText(item.end, 10);
        const startMin = parseClockMinutesStrict(start);
        const endMin = parseClockMinutesStrict(end);
        if (startMin === null || endMin === null || startMin >= endMin) {
          throw new PortalProtocolError(
            "VALIDATION_FAILED",
            `第 ${period} 节作息时间格式非法（需为 HH:mm 且开始早于结束）`,
            400,
          );
        }
        if (seenPeriods.has(period)) continue;
        seenPeriods.add(period);
        cleanedPeriods.push({ period, start, end });
      }
      cleanedPeriods.sort((a, b) => a.period - b.period);
      periodTimes = cleanedPeriods;
    }
  }

  // Validate entries
  if (body.entries !== undefined && !Array.isArray(body.entries)) {
    throw new PortalProtocolError("VALIDATION_FAILED", "entries 必须是数组", 400);
  }
  const rawEntries = Array.isArray(body.entries) ? body.entries : [];
  if (rawEntries.length > MAX_CLASS_ENTRIES) {
    throw new PortalProtocolError(
      "VALIDATION_FAILED",
      `entries 数量超过安全上限（${MAX_CLASS_ENTRIES}）`,
      400,
    );
  }

  const entries = [];
  for (const item of rawEntries) {
    if (!item || typeof item !== "object" || Array.isArray(item)) {
      throw new PortalProtocolError("VALIDATION_FAILED", "entries 中存在非法的课程条目", 400);
    }
    const name = sanitizeText(item.name, 160);
    if (!name) {
      throw new PortalProtocolError("VALIDATION_FAILED", "课程条目缺少有效的 name 字段", 400);
    }
    const day = parseStrictInt(item.day);
    if (day === null || day < 1 || day > 7) {
      throw new PortalProtocolError("VALIDATION_FAILED", `课程「${name}」的 day 必须为 1..7`, 400);
    }
    const startPeriod = parseStrictInt(item.startPeriod);
    const endPeriod = parseStrictInt(item.endPeriod);
    if (
      startPeriod === null ||
      endPeriod === null ||
      startPeriod < 1 ||
      endPeriod < startPeriod ||
      endPeriod > MAX_PERIOD_ITEMS
    ) {
      throw new PortalProtocolError(
        "VALIDATION_FAILED",
        `课程「${name}」的节次范围（startPeriod..endPeriod）无效`,
        400,
      );
    }
    if (!Array.isArray(item.weeks)) {
      throw new PortalProtocolError("VALIDATION_FAILED", `课程「${name}」缺少合法的 weeks 数组`, 400);
    }
    const weekSet = new Set();
    for (const wRaw of item.weeks) {
      const w = parseStrictInt(wRaw);
      if (w === null || w < 1 || w > 52) {
        throw new PortalProtocolError(
          "VALIDATION_FAILED",
          `课程「${name}」包含非法周次值`,
          400,
        );
      }
      weekSet.add(w);
    }
    const weeks = Array.from(weekSet).sort((a, b) => a - b);
    entries.push({
      name,
      teacher: sanitizeText(item.teacher, 120),
      location: sanitizeText(item.location, 160),
      day,
      startPeriod,
      endPeriod,
      weeks,
      weeksText: sanitizeText(item.weeksText, 120),
      ...(item.isCustom === true ? { isCustom: true } : {}),
    });
  }

  // Validate semesterStart
  const semesterStart = sanitizeText(body.semesterStart, 32);
  if (semesterStart) {
    if (!parseIsoDateStrict(semesterStart)) {
      throw new PortalProtocolError(
        "VALIDATION_FAILED",
        "semesterStart 必须是合法的 YYYY-MM-DD 公历日期",
        400,
      );
    }
  } else if (entries.length > 0) {
    throw new PortalProtocolError(
      "VALIDATION_FAILED",
      "包含课表条目时必须提供合法的 semesterStart（YYYY-MM-DD）",
      400,
    );
  }

  // Validate exams
  if (body.exams !== undefined && !Array.isArray(body.exams)) {
    throw new PortalProtocolError("VALIDATION_FAILED", "exams 必须是数组", 400);
  }
  const rawExams = Array.isArray(body.exams) ? body.exams : [];
  if (rawExams.length > MAX_EXAM_ENTRIES) {
    throw new PortalProtocolError(
      "VALIDATION_FAILED",
      `exams 数量超过安全上限（${MAX_EXAM_ENTRIES}）`,
      400,
    );
  }

  const exams = [];
  for (const item of rawExams) {
    if (!item || typeof item !== "object" || Array.isArray(item)) {
      throw new PortalProtocolError("VALIDATION_FAILED", "exams 中存在非法的考试条目", 400);
    }
    const name = sanitizeText(item.name, 160);
    if (!name) {
      throw new PortalProtocolError("VALIDATION_FAILED", "考试条目缺少有效的 name 字段", 400);
    }
    exams.push({
      name,
      examName: sanitizeText(item.examName, 120),
      termId: sanitizeText(item.termId, 64) || termId,
      time: sanitizeText(item.time, 160),
      examDate: sanitizeText(item.examDate, 32),
      startTime: sanitizeText(item.startTime, 16),
      endTime: sanitizeText(item.endTime, 16),
      campus: sanitizeText(item.campus, 120),
      location: sanitizeText(item.location, 160),
      seat: sanitizeText(item.seat, 64),
    });
  }

  // Validate optional dateOverrides (holiday cancellation & makeup day mappings)
  if (body.dateOverrides !== undefined && !Array.isArray(body.dateOverrides)) {
    throw new PortalProtocolError("VALIDATION_FAILED", "dateOverrides 必须是数组", 400);
  }
  const rawDateOverrides = Array.isArray(body.dateOverrides) ? body.dateOverrides : [];
  if (rawDateOverrides.length > 120) {
    throw new PortalProtocolError("VALIDATION_FAILED", "dateOverrides 数量超过安全上限（120）", 400);
  }
  const dateOverrides = [];
  for (const item of rawDateOverrides) {
    if (!item || typeof item !== "object" || Array.isArray(item)) {
      throw new PortalProtocolError("VALIDATION_FAILED", "dateOverrides 中存在非法规则", 400);
    }
    const dateRaw = sanitizeText(item.date, 32);
    const parsedTarget = parseIsoDateStrict(dateRaw);
    if (!parsedTarget) {
      throw new PortalProtocolError("VALIDATION_FAILED", "dateOverrides.date 必须是合法的 YYYY-MM-DD", 400);
    }
    const normalizedDate = `${String(parsedTarget.year).padStart(4, "0")}-${String(parsedTarget.month).padStart(2, "0")}-${String(parsedTarget.day).padStart(2, "0")}`;
    const kind = String(item.kind || "holiday").trim().toLowerCase() === "makeup" ? "makeup" : "holiday";
    let normalizedSourceDate = "";
    if (item.sourceDate) {
      const parsedSrc = parseIsoDateStrict(sanitizeText(item.sourceDate, 32));
      if (parsedSrc) {
        normalizedSourceDate = `${String(parsedSrc.year).padStart(4, "0")}-${String(parsedSrc.month).padStart(2, "0")}-${String(parsedSrc.day).padStart(2, "0")}`;
      }
    }
    const rawSrcWeek = parseStrictInt(item.sourceWeek);
    const rawSrcDay = parseStrictInt(item.sourceWeekday);
    dateOverrides.push({
      id: sanitizeText(item.id, 80) || `ovr_${normalizedDate}_${kind}`,
      date: normalizedDate,
      kind,
      label: sanitizeText(item.label, 120),
      ...(normalizedSourceDate ? { sourceDate: normalizedSourceDate } : {}),
      ...(rawSrcWeek !== null && rawSrcWeek >= 1 && rawSrcWeek <= 52 ? { sourceWeek: rawSrcWeek } : {}),
      ...(rawSrcDay !== null && rawSrcDay >= 1 && rawSrcDay <= 7 ? { sourceWeekday: rawSrcDay } : {}),
      enabled: item.enabled !== false,
    });
  }

  return {
    schemaVersion: 1,
    calendarName,
    termId,
    semesterStart,
    totalWeeks: totalWeeksRaw,
    defaultAlarmsEnabled,
    defaultAlarmMinutes: defaultAlarmRaw,
    periodTimes,
    entries,
    exams,
    ...(dateOverrides.length > 0 ? { dateOverrides } : {}),
    updatedAtMs: nowMs,
  };
}

// ---------------------------------------------------------------------------
// Exam Merging (`snapshot.exams` + `monitor.exams.latestItems`)
// ---------------------------------------------------------------------------

function normalizeKeySegment(str) {
  return String(str || "")
    .trim()
    .replace(/\s+/g, " ");
}

export function normalizeExamMergeKey(exam, fallbackTermId = "") {
  const termId = normalizeKeySegment(exam?.termId || exam?.term || fallbackTermId || "");
  const name = normalizeKeySegment(exam?.name || exam?.courseName || "");
  const examName = normalizeKeySegment(exam?.examName || "") || "期末";
  return `${termId}|${name}|${examName}`;
}

function normalizeMonitorExamItem(raw, fallbackTermId = "") {
  if (!raw || typeof raw !== "object") return null;
  const name = sanitizeText(raw.name || raw.courseName, 160);
  if (!name) return null;
  return {
    name,
    examName: sanitizeText(raw.examName, 120),
    termId: sanitizeText(raw.termId || raw.term, 64) || fallbackTermId,
    time: sanitizeText(raw.time, 160),
    examDate: sanitizeText(raw.examDate, 32),
    startTime: sanitizeText(raw.startTime, 16),
    endTime: sanitizeText(raw.endTime, 16),
    campus: sanitizeText(raw.campus, 120),
    location: sanitizeText(raw.location, 160),
    seat: sanitizeText(raw.seat, 64),
  };
}

export function mergeSnapshotAndMonitorExams(snapshotExams = [], monitorLatestItems = [], fallbackTermId = "") {
  const byKey = new Map();
  const order = [];

  for (const raw of Array.isArray(snapshotExams) ? snapshotExams : []) {
    if (!raw || typeof raw !== "object") continue;
    const name = sanitizeText(raw.name, 160);
    if (!name) continue;
    const item = {
      name,
      examName: sanitizeText(raw.examName, 120),
      termId: sanitizeText(raw.termId, 64) || fallbackTermId,
      time: sanitizeText(raw.time, 160),
      examDate: sanitizeText(raw.examDate, 32),
      startTime: sanitizeText(raw.startTime, 16),
      endTime: sanitizeText(raw.endTime, 16),
      campus: sanitizeText(raw.campus, 120),
      location: sanitizeText(raw.location, 160),
      seat: sanitizeText(raw.seat, 64),
    };
    const key = normalizeExamMergeKey(item, fallbackTermId);
    if (!byKey.has(key)) {
      order.push(key);
    }
    byKey.set(key, item);
  }

  const monitorList = Array.isArray(monitorLatestItems)
    ? monitorLatestItems
    : (monitorLatestItems && typeof monitorLatestItems === "object"
        ? Object.values(monitorLatestItems)
        : []);

  let mergedMonitorExamCount = 0;

  for (const rawMon of monitorList) {
    const mon = normalizeMonitorExamItem(rawMon, fallbackTermId);
    if (!mon) continue;
    mergedMonitorExamCount += 1;

    const key = normalizeExamMergeKey(mon, fallbackTermId);
    const existing = byKey.get(key);
    if (!existing) {
      byKey.set(key, mon);
      order.push(key);
      continue;
    }

    // Merge latest monitor exam fields onto snapshot exam without clobbering populated fields with blanks.
    const monTimeChanged = Boolean(mon.time && mon.time !== existing.time);
    const monParsedDate = parseEmbeddedDate(mon.examDate) || parseEmbeddedDate(mon.time);
    const monParsedRange = parseExamTimeRange(mon);

    const mergedTime = mon.time || existing.time;
    const mergedExamDate = mon.examDate
      ? mon.examDate
      : (monTimeChanged && monParsedDate
          ? `${String(monParsedDate.year).padStart(4, "0")}-${String(monParsedDate.month).padStart(2, "0")}-${String(monParsedDate.day).padStart(2, "0")}`
          : existing.examDate);
    const mergedStartTime = mon.startTime
      ? mon.startTime
      : (monTimeChanged && monParsedRange ? monParsedRange.startClock : existing.startTime);
    const mergedEndTime = mon.endTime
      ? mon.endTime
      : (monTimeChanged && monParsedRange ? monParsedRange.endClock : existing.endTime);

    byKey.set(key, {
      name: existing.name || mon.name,
      examName: existing.examName || mon.examName,
      termId: existing.termId || mon.termId,
      time: mergedTime,
      examDate: mergedExamDate,
      startTime: mergedStartTime,
      endTime: mergedEndTime,
      campus: mon.campus || existing.campus,
      location: mon.location || existing.location,
      seat: mon.seat || existing.seat,
    });
  }

  return {
    exams: order.map((k) => byKey.get(k)),
    mergedMonitorExamCount,
  };
}

// ---------------------------------------------------------------------------
// RFC 5545 Formatting, FNV-1a 64-bit UIDs & ICS Generation
// ---------------------------------------------------------------------------

export function fnv1a64Hex(material) {
  const bytes = UTF8_ENCODER.encode(String(material ?? ""));
  let hash = FNV_OFFSET_BASIS;
  for (let i = 0; i < bytes.length; i++) {
    hash = (hash ^ BigInt(bytes[i] & 0xff)) & MASK_64;
    hash = (hash * FNV_PRIME) & MASK_64;
  }
  return hash.toString(16).padStart(16, "0");
}

export function classEntryFingerprint(entry) {
  const material = [
    entry.name || "",
    entry.teacher || "",
    entry.location || "",
    String(entry.day),
    String(entry.startPeriod),
    String(entry.endPeriod),
    entry.weeksText || "",
  ].join("|");
  return fnv1a64Hex(material);
}

export function classEventUid(entry, compactDateStr) {
  return `courselens-${classEntryFingerprint(entry)}-${compactDateStr}@courselens`;
}

export function examEventUid(exam, compactDateStr) {
  const material = [
    normalizeKeySegment(exam.termId || ""),
    normalizeKeySegment(exam.name || ""),
    normalizeKeySegment(exam.examName || "") || "期末",
    compactDateStr,
  ].join("|");
  return `courselens-exam-${fnv1a64Hex(material)}@courselens`;
}

export function escapeIcalText(raw) {
  return String(raw ?? "")
    .replace(/\\/g, "\\\\")
    .replace(/\r\n/g, "\n")
    .replace(/\r/g, "\n")
    .replace(/\n/g, "\\n")
    .replace(/,/g, "\\,")
    .replace(/;/g, "\\;");
}

/**
 * RFC 5545 §3.1 75-octet UTF-8 safe line folding with CRLF (`\r\n`) endings.
 * Never splits multi-byte UTF-8 characters or UTF-16 surrogate pairs.
 */
export function foldIcalLine(line) {
  const str = String(line ?? "");
  if (UTF8_ENCODER.encode(str).byteLength <= MAX_LINE_OCTETS) {
    return `${str}\r\n`;
  }

  const out = [];
  let current = "";
  let currentOctets = 0;
  let firstLine = true;

  for (const ch of str) {
    const chOctets = UTF8_ENCODER.encode(ch).byteLength;
    const limit = firstLine ? MAX_LINE_OCTETS : MAX_LINE_OCTETS - 1;
    if (currentOctets + chOctets > limit && currentOctets > 0) {
      out.push(`${firstLine ? "" : " "}${current}\r\n`);
      current = "";
      currentOctets = 0;
      firstLine = false;
    }
    current += ch;
    currentOctets += chOctets;
  }
  if (currentOctets > 0) {
    out.push(`${firstLine ? "" : " "}${current}\r\n`);
  }
  return out.join("");
}

function toIcalClock(clock) {
  return `${clock.replace(":", "")}00`;
}

function describeClassEvent(entry, weekNumber) {
  let out = "";
  if (entry.teacher && entry.teacher.trim()) {
    out += `任课教师: ${entry.teacher}\n`;
  }
  out += `第${weekNumber}周`;
  if (entry.weeksText && entry.weeksText.trim()) {
    out += `（${entry.weeksText}）`;
  }
  return out;
}

function formatExamLocation(exam) {
  const campus = String(exam.campus || "").trim();
  const location = String(exam.location || "").trim();
  const seat = String(exam.seat || "").trim();
  const locParts = [];
  if (campus && !location.includes(campus)) {
    locParts.push(campus);
  }
  if (location) {
    locParts.push(location);
  }
  let full = locParts.join(" ").trim();
  if (seat && !full.includes(seat)) {
    full = full ? `${full} 座号${seat}` : `座号${seat}`;
  }
  return full;
}

function describeExamEvent(exam, dateObj, timeRange) {
  const lines = [];
  if (exam.examName) {
    lines.push(`考试类型: ${exam.examName}`);
  }
  if (exam.time) {
    lines.push(`考试时间: ${exam.time}`);
  } else if (dateObj) {
    const isoDate = `${String(dateObj.year).padStart(4, "0")}-${String(dateObj.month).padStart(2, "0")}-${String(dateObj.day).padStart(2, "0")}`;
    lines.push(
      timeRange
        ? `考试时间: ${isoDate} ${timeRange.startClock}-${timeRange.endClock}`
        : `考试日期: ${isoDate}`,
    );
  }
  const baseLoc = [
    exam.campus && !String(exam.location || "").includes(exam.campus) ? exam.campus : "",
    exam.location || "",
  ]
    .filter(Boolean)
    .join(" ")
    .trim();
  if (baseLoc) {
    lines.push(`考试地点: ${baseLoc}`);
  }
  if (exam.seat) {
    lines.push(`座位号: ${exam.seat}`);
  }
  if (exam.termId) {
    lines.push(`学期: ${exam.termId}`);
  }
  return lines.join("\n");
}

function appendValarm(lines, trigger, description) {
  lines.push("BEGIN:VALARM");
  lines.push("ACTION:DISPLAY");
  lines.push(`TRIGGER:${trigger}`);
  lines.push(`DESCRIPTION:${escapeIcalText(description)}`);
  lines.push("END:VALARM");
}

export function parseCalendarFeedQuery(searchParams, snapshot = null) {
  const rawInclude = String(searchParams.get("include") || "all")
    .trim()
    .toLowerCase();
  const include =
    rawInclude === "classes" || rawInclude === "exams" ? rawInclude : "all";

  const defaultAlarmsEnabled = snapshot ? snapshot.defaultAlarmsEnabled !== false : true;
  const rawAlarmsParam = searchParams.get("alarms");
  let alarms = defaultAlarmsEnabled;
  if (rawAlarmsParam !== null) {
    const rawAlarms = String(rawAlarmsParam).trim().toLowerCase();
    if (rawAlarms === "0" || rawAlarms === "false" || rawAlarms === "off") {
      alarms = false;
    } else if (rawAlarms === "1" || rawAlarms === "true" || rawAlarms === "on") {
      alarms = true;
    }
  }

  const defaultLead =
    snapshot && Number.isInteger(snapshot.defaultAlarmMinutes)
      ? Math.min(120, Math.max(0, snapshot.defaultAlarmMinutes))
      : 15;

  const rawLead = searchParams.get("lead");
  let lead = defaultLead;
  if (rawLead !== null && rawLead !== "") {
    const parsed = parseStrictInt(rawLead);
    if (parsed !== null) {
      lead = Math.min(120, Math.max(0, parsed));
    }
  }

  return { include, alarms, lead };
}

export function generateCalendarIcs({
  snapshot = null,
  monitorExamItems = [],
  include = "all",
  alarms = true,
  lead = 15,
  stampEpochSeconds = 0,
} = {}) {
  const calendarName = (snapshot && snapshot.calendarName) || DEFAULT_CALENDAR_NAME;
  const stamp = compactUtcStamp(stampEpochSeconds);
  const clampedLead = Math.min(120, Math.max(0, Number.isInteger(lead) ? lead : 15));

  const lines = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//CourseLens//CN",
    "CALSCALE:GREGORIAN",
    "METHOD:PUBLISH",
    `X-WR-CALNAME:${escapeIcalText(calendarName)}`,
    `X-WR-TIMEZONE:${CALENDAR_TIMEZONE_ID}`,
    "REFRESH-INTERVAL;VALUE=DURATION:PT6H",
    "X-PUBLISHED-TTL:PT6H",
    "BEGIN:VTIMEZONE",
    `TZID:${CALENDAR_TIMEZONE_ID}`,
    "BEGIN:STANDARD",
    "DTSTART:19700101T000000",
    "TZOFFSETFROM:+0800",
    "TZOFFSETTO:+0800",
    "END:STANDARD",
    "END:VTIMEZONE",
  ];

  // 1. Class VEVENTs
  if (
    (include === "all" || include === "classes") &&
    snapshot &&
    Array.isArray(snapshot.entries) &&
    snapshot.entries.length > 0 &&
    snapshot.semesterStart
  ) {
    const startDate = parseIsoDateStrict(snapshot.semesterStart);
    if (startDate) {
      const firstMondayDays = daysFromCivil(startDate.year, startDate.month, startDate.day);
      const totalWeeks = Number.isInteger(snapshot.totalWeeks) ? snapshot.totalWeeks : 20;
      const periodSource =
        Array.isArray(snapshot.periodTimes) && snapshot.periodTimes.length > 0
          ? snapshot.periodTimes
          : DEFAULT_PERIOD_TIMES;
      const periodMap = new Map();
      for (const p of periodSource) {
        if (p && Number.isInteger(p.period)) {
          periodMap.set(p.period, p);
        }
      }

      const overriddenSerials = new Set();
      const activeMakeups = [];
      const rawOverrides = Array.isArray(snapshot.dateOverrides) ? snapshot.dateOverrides : [];
      const weekdayLabels = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"];
      for (const ovr of rawOverrides) {
        if (!ovr || ovr.enabled === false) continue;
        const dObj = parseIsoDateStrict(ovr.date);
        if (!dObj) continue;
        const serial = daysFromCivil(dObj.year, dObj.month, dObj.day);
        overriddenSerials.add(serial);
        if (ovr.kind === "makeup") {
          let srcWeek = Number.isInteger(ovr.sourceWeek) ? ovr.sourceWeek : null;
          let srcDay = Number.isInteger(ovr.sourceWeekday) ? ovr.sourceWeekday : null;
          if ((srcWeek === null || srcDay === null) && ovr.sourceDate) {
            const sObj = parseIsoDateStrict(ovr.sourceDate);
            if (sObj) {
              const sDiff = daysFromCivil(sObj.year, sObj.month, sObj.day) - firstMondayDays;
              if (sDiff >= 0 && sDiff < totalWeeks * 7) {
                if (srcWeek === null) srcWeek = Math.floor(sDiff / 7) + 1;
                if (srcDay === null) srcDay = (sDiff % 7) + 1;
              }
            }
          }
          if (srcWeek !== null && srcWeek >= 1 && srcWeek <= totalWeeks && srcDay !== null && srcDay >= 1 && srcDay <= 7) {
            activeMakeups.push({
              daySerial: serial,
              year: dObj.year,
              month: dObj.month,
              day: dObj.day,
              srcWeek,
              srcDay,
              label: ovr.label || `调休补第${srcWeek}周${weekdayLabels[srcDay - 1]}课`,
            });
          }
        }
      }
      activeMakeups.sort((a, b) => a.daySerial - b.daySerial);

      const emitClassEvent = (entry, weekNumber, year, month, day, opening, closing, makeupLabel = "") => {
        const dateStr = compactDate(year, month, day);
        const summaryText = makeupLabel ? `${entry.name}（调休）` : entry.name;
        const baseDesc = describeClassEvent(entry, weekNumber);
        const fullDesc = makeupLabel ? `调休安排: ${makeupLabel}\n${baseDesc}` : baseDesc;

        lines.push("BEGIN:VEVENT");
        lines.push(`UID:${classEventUid(entry, dateStr)}`);
        lines.push(`DTSTAMP:${stamp}`);
        lines.push(`DTSTART;TZID=${CALENDAR_TIMEZONE_ID}:${dateStr}T${toIcalClock(opening.start)}`);
        lines.push(`DTEND;TZID=${CALENDAR_TIMEZONE_ID}:${dateStr}T${toIcalClock(closing.end)}`);
        lines.push(`SUMMARY:${escapeIcalText(summaryText)}`);
        if (entry.location && entry.location.trim()) {
          lines.push(`LOCATION:${escapeIcalText(entry.location)}`);
        }
        lines.push(`DESCRIPTION:${escapeIcalText(fullDesc)}`);
        if (alarms) {
          const alarmDesc = entry.location
            ? `${summaryText} · ${entry.location}`
            : summaryText;
          appendValarm(lines, `-PT${clampedLead}M`, alarmDesc);
        }
        lines.push("END:VEVENT");
      };

      for (const entry of snapshot.entries) {
        if (!entry || entry.day < 1 || entry.day > 7) continue;
        const opening = periodMap.get(entry.startPeriod);
        const closing = periodMap.get(entry.endPeriod);
        if (!opening || !closing) continue;
        if (
          parseClockMinutesStrict(opening.start) === null ||
          parseClockMinutesStrict(closing.end) === null
        ) {
          continue;
        }
        const weeks = Array.from(
          new Set(
            (Array.isArray(entry.weeks) ? entry.weeks : []).filter(
              (w) => Number.isInteger(w) && w >= 1 && w <= totalWeeks,
            ),
          ),
        ).sort((a, b) => a - b);
        if (weeks.length === 0) continue;

        for (const weekNumber of weeks) {
          const offsetDays = (weekNumber - 1) * 7 + (entry.day - 1);
          const nominalSerial = firstMondayDays + offsetDays;
          if (overriddenSerials.has(nominalSerial)) continue;
          const { year, month, day } = civilFromDays(nominalSerial);
          emitClassEvent(entry, weekNumber, year, month, day, opening, closing);
        }

        for (const makeup of activeMakeups) {
          if (makeup.srcDay !== entry.day || !weeks.includes(makeup.srcWeek)) continue;
          emitClassEvent(
            entry,
            makeup.srcWeek,
            makeup.year,
            makeup.month,
            makeup.day,
            opening,
            closing,
            makeup.label,
          );
        }
      }
    }
  }

  // 2. Exam VEVENTs (snapshot exams merged with monitor.exams.latestItems)
  const merged = mergeSnapshotAndMonitorExams(
    snapshot && Array.isArray(snapshot.exams) ? snapshot.exams : [],
    monitorExamItems,
    snapshot ? snapshot.termId : "",
  );

  if (include === "all" || include === "exams") {
    for (const exam of merged.exams) {
      const dateObj = parseExamDate(exam);
      if (!dateObj) continue;

      const dateStr = compactDate(dateObj.year, dateObj.month, dateObj.day);
      const timeRange = parseExamTimeRange(exam);
      const summary =
        exam.examName && !exam.name.includes(exam.examName)
          ? `【考试】${exam.name}（${exam.examName}）`
          : `【考试】${exam.name}`;
      const fullLocation = formatExamLocation(exam);
      const desc = describeExamEvent(exam, dateObj, timeRange);

      lines.push("BEGIN:VEVENT");
      lines.push(`UID:${examEventUid(exam, dateStr)}`);
      lines.push(`DTSTAMP:${stamp}`);
      if (timeRange) {
        lines.push(`DTSTART;TZID=${CALENDAR_TIMEZONE_ID}:${dateStr}T${toIcalClock(timeRange.startClock)}`);
        lines.push(`DTEND;TZID=${CALENDAR_TIMEZONE_ID}:${dateStr}T${toIcalClock(timeRange.endClock)}`);
      } else {
        const nextDay = civilFromDays(daysFromCivil(dateObj.year, dateObj.month, dateObj.day) + 1);
        const nextDateStr = compactDate(nextDay.year, nextDay.month, nextDay.day);
        lines.push(`DTSTART;VALUE=DATE:${dateStr}`);
        lines.push(`DTEND;VALUE=DATE:${nextDateStr}`);
      }
      lines.push(`SUMMARY:${escapeIcalText(summary)}`);
      if (fullLocation) {
        lines.push(`LOCATION:${escapeIcalText(fullLocation)}`);
      }
      if (desc) {
        lines.push(`DESCRIPTION:${escapeIcalText(desc)}`);
      }
      if (alarms) {
        const locSuffix = fullLocation ? ` · ${fullLocation}` : "";
        appendValarm(lines, "-P1D", `明天考试：${exam.name}${locSuffix}`);
        appendValarm(lines, "-PT1H", `1小时后考试：${exam.name}${locSuffix}`);
      }
      lines.push("END:VEVENT");
    }
  }

  lines.push("END:VCALENDAR");
  return {
    ics: lines.map((line) => foldIcalLine(line)).join(""),
    mergedMonitorExamCount: merged.mergedMonitorExamCount,
    totalMergedExamCount: merged.exams.length,
  };
}

export async function computeCalendarEtag(icsText) {
  const canonical = String(icsText || "").replace(/^DTSTAMP:[^\r\n]*\r\n/gm, "");
  const digest = await crypto.subtle.digest("SHA-256", UTF8_ENCODER.encode(canonical));
  const hex = bytesToHex(new Uint8Array(digest)).slice(0, 32);
  return `"${hex}"`;
}

export function isIfNoneMatchSatisfied(ifNoneMatchHeader, currentEtag) {
  if (!ifNoneMatchHeader || !currentEtag) return false;
  const raw = String(ifNoneMatchHeader).trim();
  if (!raw) return false;
  if (raw === "*") return true;
  const normalize = (tag) => tag.trim().replace(/^W\//i, "");
  const target = normalize(currentEtag);
  return raw
    .split(",")
    .map((part) => normalize(part))
    .some((candidate) => candidate === target);
}

export function resolveFeedStampEpochSeconds(snapshot, monitorExamsState) {
  const snapMs = Number.isFinite(snapshot?.updatedAtMs) ? snapshot.updatedAtMs : 0;
  const monMs = Number.isFinite(monitorExamsState?.lastRunAtMs) ? monitorExamsState.lastRunAtMs : 0;
  const latestMs = Math.max(snapMs, monMs);
  return latestMs > 0 ? Math.floor(latestMs / 1000) : 0;
}

export async function renderCalendarFeed({
  snapshot = null,
  monitorExamsState = null,
  include = "all",
  alarms = true,
  lead = 15,
} = {}) {
  const monitorExamItems = monitorExamsState?.latestItems || [];
  const stampEpochSeconds = resolveFeedStampEpochSeconds(snapshot, monitorExamsState);
  const generated = generateCalendarIcs({
    snapshot,
    monitorExamItems,
    include,
    alarms,
    lead,
    stampEpochSeconds,
  });
  const etag = await computeCalendarEtag(generated.ics);
  return {
    ...generated,
    etag,
  };
}
