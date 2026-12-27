/**
 * Periodic read-only monitors for grade publication (`monitor:grades`),
 * exam schedule / seat changes (`monitor:exams`), and course timetable / classroom
 * changes (`monitor:schedule`) inside `PortalSessionVault`.
 *
 * Key guarantees:
 * 1. ALL monitors are strictly DISABLED (`enabled: false`) by default -> zero background
 *    wakeups and zero impact on lazy session re-authentication unless explicitly enabled!
 * 2. First check silently establishes a digest baseline (`baselineInitialized: true`)
 *    without firing historic notifications.
 * 3. Subsequent checks record item-level diffs into `recentChanges` (bounded 50 items)
 *    and per-run diagnostics into `logs` (bounded 50 items).
 */

import {
  PortalProtocolError,
  decodePortalText,
  encodeFormBytes,
  executeWithCookieJar,
  extractHiddenInputs,
  findElementsText,
  firstHeaderValue,
  isLoginPageHtml,
  isSessionExpiredExchange,
  safeJsonParse,
  stripHtmlToText,
  trimTrailingSlash,
} from "./protocol.js";

export const MAX_MONITOR_CHANGES = 50;
export const MAX_MONITOR_LOGS = 50;
export const MAX_LATEST_EXAM_ITEMS = 200;
export const MAX_LATEST_SCHEDULE_ENTRIES = 500;

const XQM_CODE_MAP = {
  "3": "1",
  "1": "1",
  "12": "2",
  "2": "2",
  "16": "3",
  "32": "4",
};

const SEM_TO_ZF_XQM = {
  "1": "3",
  "2": "12",
  "3": "16",
  "4": "32",
};

const WEEKDAY_LABELS = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"];

export function createInitialSingleMonitorState(kind) {
  const isGrades = kind === "grades";
  const base = {
    kind,
    enabled: false, // Strictly OFF by default!
    intervalSec: isGrades ? 1800 : 3600,
    baselineInitialized: false,
    baselineMap: {},
    latestItems: [],
    trackedItemCount: 0,
    lastRunAtMs: null,
    lastDurationMs: null,
    totalRuns: 0,
    changeCount: 0,
    lastError: "",
    lastSummary: "未开启（默认关闭）",
    recentChanges: [],
    logs: [],
  };
  if (kind === "schedule") {
    return {
      ...base,
      autoSyncWebcal: true,
      baselineMeta: {},
      latestEntries: [],
      latestTermId: "",
      latestSemesterStart: "",
      latestTotalWeeks: 0,
    };
  }
  return base;
}

export function createInitialMonitorState() {
  return {
    grades: createInitialSingleMonitorState("grades"),
    exams: createInitialSingleMonitorState("exams"),
    schedule: createInitialSingleMonitorState("schedule"),
  };
}

export function normalizeMonitorState(saved) {
  const def = createInitialMonitorState();
  if (!saved || typeof saved !== "object") return def;
  const savedSchedule = saved.schedule && typeof saved.schedule === "object" ? saved.schedule : {};
  return {
    grades: {
      ...def.grades,
      ...(saved.grades && typeof saved.grades === "object" ? saved.grades : {}),
      kind: "grades",
      enabled: Boolean(saved.grades && saved.grades.enabled === true),
    },
    exams: {
      ...def.exams,
      ...(saved.exams && typeof saved.exams === "object" ? saved.exams : {}),
      kind: "exams",
      enabled: Boolean(saved.exams && saved.exams.enabled === true),
      latestItems: Array.isArray(saved.exams && saved.exams.latestItems)
        ? saved.exams.latestItems
        : (saved.exams && saved.exams.latestItems && typeof saved.exams.latestItems === "object"
            ? Object.values(saved.exams.latestItems)
            : []),
    },
    schedule: {
      ...def.schedule,
      ...savedSchedule,
      kind: "schedule",
      enabled: Boolean(savedSchedule.enabled === true),
      autoSyncWebcal: savedSchedule.autoSyncWebcal !== false,
      baselineMeta:
        savedSchedule.baselineMeta && typeof savedSchedule.baselineMeta === "object"
          ? savedSchedule.baselineMeta
          : {},
      latestEntries: Array.isArray(savedSchedule.latestEntries) ? savedSchedule.latestEntries : [],
      latestTermId: String(savedSchedule.latestTermId || ""),
      latestSemesterStart: String(savedSchedule.latestSemesterStart || ""),
      latestTotalWeeks: Number.isInteger(savedSchedule.latestTotalWeeks)
        ? savedSchedule.latestTotalWeeks
        : 0,
    },
  };
}

export function clampMonitorIntervalSec(raw, fallback = 1800) {
  const n = Number.parseInt(String(raw ?? ""), 10);
  if (Number.isNaN(n)) return fallback;
  return Math.min(86400, Math.max(300, n));
}

export function computeNextSubMonitorWakeMs(sub, nowMs = Date.now()) {
  if (!sub || sub.enabled !== true) return null;
  const defaultSec = sub.kind === "grades" ? 1800 : 3600;
  const intervalMs = clampMonitorIntervalSec(sub.intervalSec, defaultSec) * 1000;
  if (!sub.lastRunAtMs) {
    return nowMs + intervalMs;
  }
  return Math.max(nowMs + 1000, sub.lastRunAtMs + intervalMs);
}

function pickStr(row, keys) {
  if (!row || typeof row !== "object") return "";
  for (const k of keys) {
    const v = row[k];
    if (v === null || v === undefined) continue;
    const s = String(v).trim();
    if (s && s !== "null" && s !== "-") return s;
  }
  return "";
}

function extractTermId(row) {
  const direct = pickStr(row, ["xqmmc", "xnxq01id", "xnxqid", "kksj", "term"]);
  if (/^\d{4}-\d{4}-\d$/.test(direct)) return direct;
  const xnm = pickStr(row, ["xnm", "XNM"]);
  const xqm = pickStr(row, ["xqm", "XQM"]);
  if (/^\d{4}$/.test(xnm)) {
    const yr = Number.parseInt(xnm, 10);
    const sem = XQM_CODE_MAP[xqm] || "1";
    return `${yr}-${yr + 1}-${sem}`;
  }
  return direct;
}

function inferCalendarTerm(nowMs = Date.now()) {
  const dt = new Date(nowMs + 8 * 3600 * 1000);
  const year = dt.getUTCFullYear();
  const month = dt.getUTCMonth() + 1;
  const startYear = month >= 8 ? year : year - 1;
  const sem = month >= 8 || month < 2 ? 1 : 2;
  return {
    termId: `${startYear}-${startYear + 1}-${sem}`,
    xnm: String(startYear),
    xqm: sem === 1 ? "3" : "12",
  };
}

function parseTermIdToZfParams(termId) {
  const m = /^(\d{4})-\d{4}-(\d)$/.exec(String(termId || "").trim());
  if (!m) return null;
  return {
    termId: m[0],
    xnm: m[1],
    xqm: SEM_TO_ZF_XQM[m[2]] || "3",
  };
}

export function parseSchedulePeriods(raw) {
  const str = String(raw || "")
    .replace(/（/g, "(")
    .replace(/）/g, ")")
    .replace(/[～~—–]/g, "-");
  if (!str.trim()) return [];
  const spans = [];
  const rangeRegex = /(\d{1,2})\s*-\s*(\d{1,2})/g;
  let m;
  while ((m = rangeRegex.exec(str)) !== null) {
    const s = Number.parseInt(m[1], 10);
    const e = Number.parseInt(m[2], 10);
    if (s >= 1 && e >= s && e <= 30) {
      spans.push({ start: s, end: e });
    }
  }
  if (spans.length > 0) return spans;
  const nums = (str.match(/\d{1,2}/g) || [])
    .map((v) => Number.parseInt(v, 10))
    .filter((n) => n >= 1 && n <= 30)
    .sort((a, b) => a - b);
  if (nums.length === 0) return [];
  const merged = [{ start: nums[0], end: nums[0] }];
  for (let i = 1; i < nums.length; i += 1) {
    const cur = nums[i];
    const last = merged[merged.length - 1];
    if (cur <= last.end + 1) {
      last.end = Math.max(last.end, cur);
    } else {
      merged.push({ start: cur, end: cur });
    }
  }
  return merged;
}

export function parseScheduleWeeks(raw) {
  const normalized = String(raw || "")
    .trim()
    .replace(/（/g, "(")
    .replace(/）/g, ")")
    .replace(/[～~—–]/g, "-")
    .replace(/\(周\)/g, "周");
  if (!normalized) return { weeks: [], text: "" };

  const weekSet = new Set();
  const clauseRegex =
    /(?:第)?(\d+(?:\s*-\s*\d+)*(?:\s*[,，、]\s*\d+(?:\s*-\s*\d+)*)*)\s*(?:\(?(单|双)周?\)?)?\s*周?\s*(?:\(?(单|双)周?\)?)?/g;
  let match;
  while ((match = clauseRegex.exec(normalized)) !== null) {
    const spec = match[1];
    const parity = match[2] || match[3] || "";
    for (const part of spec.split(/[,，、]/)) {
      const trimmed = part.trim();
      if (!trimmed) continue;
      const rm = /^(\d+)\s*-\s*(\d+)$/.exec(trimmed);
      if (rm) {
        const a = Number.parseInt(rm[1], 10);
        const b = Number.parseInt(rm[2], 10);
        const lo = Math.max(1, Math.min(a, b));
        const hi = Math.min(52, Math.max(a, b));
        for (let w = lo; w <= hi; w += 1) {
          if (parity === "单" && w % 2 === 0) continue;
          if (parity === "双" && w % 2 === 1) continue;
          weekSet.add(w);
        }
      } else if (/^\d+$/.test(trimmed)) {
        const w = Number.parseInt(trimmed, 10);
        if (w >= 1 && w <= 52) {
          if (parity === "单" && w % 2 === 0) continue;
          if (parity === "双" && w % 2 === 1) continue;
          weekSet.add(w);
        }
      }
    }
  }

  const weeks = Array.from(weekSet).sort((a, b) => a - b);
  return {
    weeks,
    text: weeks.length > 0 ? normalized : "",
  };
}

function parseWeekdayNumber(raw) {
  const s = String(raw || "").trim();
  if (/^[1-7]$/.test(s)) return Number.parseInt(s, 10);
  const map = {
    星期一: 1, 周一: 1, 一: 1,
    星期二: 2, 周二: 2, 二: 2,
    星期三: 3, 周三: 3, 三: 3,
    星期四: 4, 周四: 4, 四: 4,
    星期五: 5, 周五: 5, 五: 5,
    星期六: 6, 周六: 6, 六: 6,
    星期日: 7, 星期天: 7, 周日: 7, 周天: 7, 日: 7, 天: 7,
  };
  for (const [k, v] of Object.entries(map)) {
    if (s.includes(k)) return v;
  }
  return 0;
}

function extractItemsArray(body) {
  const parsed = safeJsonParse(body);
  if (!parsed) return null;
  if (Array.isArray(parsed)) return parsed;
  if (typeof parsed === "object") {
    for (const k of ["items", "data", "rows", "list", "aaData"]) {
      if (Array.isArray(parsed[k])) return parsed[k];
    }
    if (parsed.data && typeof parsed.data === "object") {
      for (const k of ["items", "rows", "list"]) {
        if (Array.isArray(parsed.data[k])) return parsed.data[k];
      }
    }
  }
  return null;
}

async function requestPortalText({
  method = "GET",
  url,
  formObj = null,
  ajax = true,
  jar,
  policy,
  fetchImpl,
  timeoutMs,
  allowPrivateLoopback,
  nowFn,
}) {
  const headers = {
    Accept: ajax
      ? "application/json, text/javascript, */*; q=0.01"
      : "text/html,application/xhtml+xml,*/*;q=0.8",
  };
  if (ajax) headers["X-Requested-With"] = "XMLHttpRequest";
  let bodyBytes = null;
  if (formObj && method === "POST") {
    headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8";
    bodyBytes = encodeFormBytes(Object.entries(formObj));
  }
  const ex = await executeWithCookieJar({
    method,
    url,
    headers,
    bodyBytes,
    followRedirects: true,
    jar,
    policy,
    fetchImpl,
    timeoutMs,
    allowPrivateLoopback,
    nowFn,
    bypassCache: true,
  });
  const ct = firstHeaderValue(ex.headers, "content-type");
  const text = decodePortalText(ex.bodyBytes, ct);
  if (isSessionExpiredExchange(ex) || isLoginPageHtml(text)) {
    throw new PortalProtocolError("SESSION_EXPIRED", "会话已过期", 401);
  }
  if (ex.status < 200 || ex.status > 299) {
    throw new PortalProtocolError("NETWORK_ERROR", `上游返回 HTTP ${ex.status}`, 502);
  }
  return text;
}

export async function fetchPortalGradesDigest({
  effectiveBaseUrl,
  systemId = "ZF",
  jar,
  policy,
  fetchImpl = fetch,
  timeoutMs = 18000,
  allowPrivateLoopback = false,
  nowFn = Date.now,
}) {
  const root = trimTrailingSlash(effectiveBaseUrl);
  const sys = String(systemId || "ZF").toUpperCase();
  const rows = [];

  if (sys.startsWith("QZ")) {
    const text = await requestPortalText({
      method: "POST",
      url: `${root}/kscj/cjcx_list`,
      formObj: { kksj: "", kcxz: "", kcmc: "", xsfs: "all" },
      ajax: false,
      jar,
      policy,
      fetchImpl,
      timeoutMs,
      allowPrivateLoopback,
      nowFn,
    });
    const jsonRows = extractItemsArray(text);
    if (jsonRows) {
      rows.push(...jsonRows);
    } else {
      const trs = findElementsText(text, (tag) => tag === "tr");
      for (const tr of trs) {
        const parts = tr.text.split(/\s+/).filter(Boolean);
        if (parts.length >= 5 && /^\d{4}-\d{4}-\d$/.test(parts[1] || "")) {
          rows.push({
            kksj: parts[1],
            kch: parts[2],
            kcmc: parts[3],
            zcj: parts[4],
            xf: parts[5] || "",
            jd: parts[7] || "",
          });
        }
      }
    }
  } else {
    const queryForm = {
      xnm: "",
      xqm: "",
      "queryModel.showCount": "300",
      "queryModel.currentPage": "1",
      "queryModel.sortName": "",
      "queryModel.sortOrder": "asc",
      time: "0",
    };
    let text = "";
    try {
      text = await requestPortalText({
        method: "POST",
        url: `${root}/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005`,
        formObj: queryForm,
        ajax: true,
        jar,
        policy,
        fetchImpl,
        timeoutMs,
        allowPrivateLoopback,
        nowFn,
      });
    } catch (err) {
      if (err instanceof PortalProtocolError && err.status === "SESSION_EXPIRED") throw err;
      text = await requestPortalText({
        method: "POST",
        url: `${root}/cjcx/cjcx_cxDgXscj.html?doType=query&gnmkdm=N305005`,
        formObj: queryForm,
        ajax: true,
        jar,
        policy,
        fetchImpl,
        timeoutMs,
        allowPrivateLoopback,
        nowFn,
      });
    }
    const jsonRows = extractItemsArray(text) || [];
    rows.push(...jsonRows);
  }

  const map = {};
  for (const row of rows) {
    const name = pickStr(row, ["kc_mc", "kcmc", "KCMC", "courseName"]);
    if (!name) continue;
    const term = extractTermId(row);
    const code = pickStr(row, ["kch", "kch_id", "KCH", "KCH_ID"]);
    const nature = pickStr(row, ["ksxz", "KSXZ"]);
    const score = pickStr(row, ["zcjstr", "cj", "zcj", "CJ"]);
    const gpa = pickStr(row, ["jd", "JD"]);
    const credit = pickStr(row, ["xf", "XF"]);
    const key = `${term}|${code || name}|${nature || "正考"}`;
    map[key] = {
      key,
      term,
      courseCode: code,
      courseName: name,
      score,
      gpa,
      credit,
      fingerprint: `${score}|${gpa}|${credit}`,
    };
  }
  return map;
}

export async function fetchPortalExamsDigest({
  effectiveBaseUrl,
  systemId = "ZF",
  jar,
  policy,
  fetchImpl = fetch,
  timeoutMs = 18000,
  allowPrivateLoopback = false,
  nowFn = Date.now,
}) {
  const root = trimTrailingSlash(effectiveBaseUrl);
  const sys = String(systemId || "ZF").toUpperCase();
  const rows = [];

  if (sys.startsWith("QZ")) {
    const text = await requestPortalText({
      method: "POST",
      url: `${root}/xsks/xsksap_list`,
      formObj: { xnxqid: "", xqlb: "" },
      ajax: false,
      jar,
      policy,
      fetchImpl,
      timeoutMs,
      allowPrivateLoopback,
      nowFn,
    });
    const jsonRows = extractItemsArray(text);
    if (jsonRows) rows.push(...jsonRows);
  } else {
    const text = await requestPortalText({
      method: "POST",
      url: `${root}/kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105`,
      formObj: {
        xnm: "",
        xqm: "",
        ksmcdmb_id: "",
        "queryModel.showCount": "200",
        "queryModel.currentPage": "1",
      },
      ajax: true,
      jar,
      policy,
      fetchImpl,
      timeoutMs,
      allowPrivateLoopback,
      nowFn,
    });
    const jsonRows = extractItemsArray(text) || [];
    rows.push(...jsonRows);
  }

  const cleanExamVal = (v) =>
    v === "未放开不可查" || v === "不可查" ? "" : v;

  const map = {};
  for (const row of rows) {
    const name = pickStr(row, ["kskcmc", "kcmc", "kc_mc"]);
    if (!name) continue;
    const term = extractTermId(row);
    const examName = pickStr(row, ["ksccmc", "ksmc", "ksxz"]);
    const time = cleanExamVal(pickStr(row, ["kssj", "ksrq", "kssjms"]));
    const examDate = cleanExamVal(pickStr(row, ["ksrq"]));
    const campus = cleanExamVal(pickStr(row, ["cdxqmc", "ksxq", "xqmc"]));
    const room = cleanExamVal(pickStr(row, ["js_mc", "cdmc", "ksdd"]));
    const location = [campus, room].filter(Boolean).join(" ");
    const seat = cleanExamVal(pickStr(row, ["zwh", "zwh_mc"]));
    const key = `${term}|${name}|${examName || "期末"}`;
    map[key] = {
      key,
      term,
      termId: term,
      name,
      courseName: name,
      examName,
      time,
      examDate,
      campus,
      location,
      seat,
      fingerprint: `${time}|${location}|${seat}`,
    };
  }
  return map;
}

function parseHtmlScheduleCells(html) {
  const entries = [];
  const tableMatch = /<table\b[^>]*>[\s\S]*?(?:星期一|周一)[\s\S]*?<\/table>/i.exec(html);
  if (!tableMatch) return entries;
  const trRegex = /<tr\b[^>]*>([\s\S]*?)<\/tr>/gi;
  let trMatch;
  let dayColMap = new Map();
  while ((trMatch = trRegex.exec(tableMatch[0])) !== null) {
    const rowHtml = trMatch[1];
    const cellRegex = /<(td|th)\b([^>]*)>([\s\S]*?)<\/\1>/gi;
    const cells = [];
    let cMatch;
    while ((cMatch = cellRegex.exec(rowHtml)) !== null) {
      cells.push({ attrs: cMatch[2], inner: cMatch[3], text: stripHtmlToText(cMatch[3]) });
    }
    if (dayColMap.size === 0) {
      cells.forEach((cell, idx) => {
        const d = parseWeekdayNumber(cell.text);
        if (d >= 1 && d <= 7) dayColMap.set(idx, d);
      });
      if (dayColMap.size >= 5) continue;
    }
    if (dayColMap.size === 0) continue;

    cells.forEach((cell, colIdx) => {
      const day = dayColMap.get(colIdx);
      if (!day) return;
      const blocks = cell.inner
        .split(/(?:<br\s*\/?>\s*){2,}|<hr\b[^>]*>|<div\b[^>]*class=["'][^"']*kbcontent[^"']*["'][^>]*>/i)
        .map((b) =>
          b
            .replace(/<br\s*\/?>/gi, "\n")
            .replace(/<\/div>|<\/p>/gi, "\n"),
        )
        .map((b) => stripHtmlToText(b))
        .filter((b) => b.length >= 2 && !/^[\s\-nbsp&;]+$/i.test(b));

      for (const block of blocks) {
        const lines = block
          .split(/\n+/)
          .map((l) => l.trim())
          .filter(Boolean);
        if (lines.length < 2) continue;
        const name = lines[0];
        const joined = lines.slice(1).join(" ");
        const periods = parseSchedulePeriods(joined);
        const { weeks, text: weeksText } = parseScheduleWeeks(joined);
        if (periods.length === 0 || weeks.length === 0) continue;
        const teacherLine = lines.find((l, i) => i > 0 && /教师|老师/.test(l)) || lines[1] || "";
        const teacher = teacherLine.replace(/^(?:任课)?(?:教师|老师)[:：]\s*/, "").trim();
        const locationLine = lines.find((l, i) => i > 1 && !l.includes("周") && !l.includes("节")) || lines[lines.length - 1] || "";
        const location = locationLine.replace(/^(?:上课)?(?:地点|教室)[:：]\s*/, "").trim();
        for (const span of periods) {
          entries.push({
            name,
            courseCode: "",
            teachingClass: "",
            teacher,
            location,
            day,
            startPeriod: span.start,
            endPeriod: span.end,
            weeks,
            weeksText: weeksText || `${weeks[0]}-${weeks[weeks.length - 1]}周`,
          });
        }
      }
    });
  }
  return entries;
}

export async function fetchPortalScheduleDigest({
  effectiveBaseUrl,
  systemId = "ZF",
  hintTermId = "",
  jar,
  policy,
  fetchImpl = fetch,
  timeoutMs = 18000,
  allowPrivateLoopback = false,
  nowFn = Date.now,
}) {
  const root = trimTrailingSlash(effectiveBaseUrl);
  const sys = String(systemId || "ZF").toUpperCase();
  const parsedHint = parseTermIdToZfParams(hintTermId);
  const inferred = inferCalendarTerm(nowFn());
  let termId = parsedHint ? parsedHint.termId : inferred.termId;
  let xnm = parsedHint ? parsedHint.xnm : inferred.xnm;
  let xqm = parsedHint ? parsedHint.xqm : inferred.xqm;
  let semesterStart = "";
  let totalWeeks = 0;

  const classRows = [];
  const practicalRows = [];

  if (sys.startsWith("QZ")) {
    const text = await requestPortalText({
      method: hintTermId ? "POST" : "GET",
      url: `${root}/xskb/xskb_list.do`,
      formObj: hintTermId ? { xnxq01id: hintTermId, zc: "" } : null,
      ajax: false,
      jar,
      policy,
      fetchImpl,
      timeoutMs,
      allowPrivateLoopback,
      nowFn,
    });
    const selectedTermMatch = /<option\b[^>]*selected[^>]*value=["'](\d{4}-\d{4}-\d)["']/i.exec(text);
    if (selectedTermMatch) {
      termId = selectedTermMatch[1];
    }
    const jsonRows = extractItemsArray(text);
    if (jsonRows && jsonRows.length > 0) {
      for (const r of jsonRows) {
        const name = pickStr(r, ["kcmc", "kc_mc", "name"]);
        const day = parseWeekdayNumber(pickStr(r, ["xqj", "xq", "day"]));
        const periods = parseSchedulePeriods(pickStr(r, ["jcs", "jc", "jcor", "periods"]));
        const parsedWeeks = parseScheduleWeeks(pickStr(r, ["zcd", "zc", "qsjsz", "weeks"]));
        if (!name || !day || periods.length === 0 || parsedWeeks.weeks.length === 0) continue;
        for (const span of periods) {
          classRows.push({
            name,
            courseCode: pickStr(r, ["kch", "kch_id"]),
            teachingClass: pickStr(r, ["jxbmc", "ktmc"]),
            teacher: pickStr(r, ["jsxm", "xm", "teacher"]),
            location: pickStr(r, ["jsmc", "cdmc", "location"]),
            day,
            startPeriod: span.start,
            endPeriod: span.end,
            weeks: parsedWeeks.weeks,
            weeksText: parsedWeeks.text,
          });
        }
      }
    } else {
      classRows.push(...parseHtmlScheduleCells(text));
    }
  } else {
    // Optional lightweight ZF home probe when no explicit hintTermId is provided
    if (!parsedHint) {
      try {
        const homeHtml = await requestPortalText({
          method: "POST",
          url: `${root}/xtgl/index_cxAreaOne.html?localeKey=zh_CN&gnmkdm=index`,
          formObj: {},
          ajax: true,
          jar,
          policy,
          fetchImpl,
          timeoutMs,
          allowPrivateLoopback,
          nowFn,
        });
        const hidden = extractHiddenInputs(homeHtml);
        const hXnm = String(hidden.xnm || hidden.dqxnm || "").trim();
        const hXqm = String(hidden.xqm || hidden.dqxqm || "").trim();
        if (/^\d{4}$/.test(hXnm) && hXqm) {
          xnm = hXnm;
          xqm = hXqm;
          const yr = Number.parseInt(hXnm, 10);
          termId = `${yr}-${yr + 1}-${XQM_CODE_MAP[hXqm] || "1"}`;
        }
        const rangeMatch = /(\d{4}-\d{2}-\d{2})\s*至\s*(\d{4}-\d{2}-\d{2})/.exec(homeHtml);
        if (rangeMatch) {
          semesterStart = rangeMatch[1];
          const sMs = Date.parse(`${rangeMatch[1]}T00:00:00Z`);
          const eMs = Date.parse(`${rangeMatch[2]}T00:00:00Z`);
          if (Number.isFinite(sMs) && Number.isFinite(eMs) && eMs > sMs) {
            totalWeeks = Math.min(30, Math.max(1, Math.ceil((eMs - sMs + 86400000) / (7 * 86400000))));
          }
        }
      } catch (err) {
        if (err instanceof PortalProtocolError && err.status === "SESSION_EXPIRED") throw err;
      }
    }

    let text = "";
    try {
      text = await requestPortalText({
        method: "POST",
        url: `${root}/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151`,
        formObj: { xnm, xqm, kzlx: "ck", xsdm: "" },
        ajax: true,
        jar,
        policy,
        fetchImpl,
        timeoutMs,
        allowPrivateLoopback,
        nowFn,
      });
    } catch (err) {
      if (err instanceof PortalProtocolError && err.status === "SESSION_EXPIRED") throw err;
      text = await requestPortalText({
        method: "POST",
        url: `${root}/kbcx/xskbcx_cxXsKb.html?gnmkdm=N253508`,
        formObj: { xnm, xqm },
        ajax: true,
        jar,
        policy,
        fetchImpl,
        timeoutMs,
        allowPrivateLoopback,
        nowFn,
      });
    }

    const payload = safeJsonParse(text) || {};
    if (payload.xsxx && typeof payload.xsxx === "object") {
      const xsTerm = extractTermId(payload.xsxx);
      if (xsTerm) termId = xsTerm;
    }
    const kbList = Array.isArray(payload.kbList)
      ? payload.kbList
      : (extractItemsArray(text) || []);
    const sjkList = Array.isArray(payload.sjkList) ? payload.sjkList : [];

    for (const row of kbList) {
      const name = pickStr(row, ["kcmc", "kc_mc", "courseName"]);
      if (!name) continue;
      const code = pickStr(row, ["kch_id", "kch", "courseCode"]);
      const teachingClass = pickStr(row, ["jxbmc", "jxb_id"]);
      const teacher = pickStr(row, ["xm", "jsxm", "teacher"]);
      const campus = pickStr(row, ["xqmc", "cdxqmc"]);
      const room = pickStr(row, ["cdmc", "jxcdmc", "location"]);
      const location = campus && room && !room.includes(campus) ? `${campus} ${room}` : (room || campus);
      const day = parseWeekdayNumber(pickStr(row, ["xqj", "xqjmc", "day"]));
      const periods = parseSchedulePeriods(pickStr(row, ["jcs", "jcor", "jc", "periods"]));
      const parsedWeeks = parseScheduleWeeks(pickStr(row, ["zcd", "qsjsz", "weeks"]));

      if (!day || periods.length === 0 || parsedWeeks.weeks.length === 0) {
        practicalRows.push({
          name,
          courseCode: code,
          teachingClass,
          teacher,
          weeksText: pickStr(row, ["zcd", "qsjsz"]),
          summary: pickStr(row, ["sjkcgs", "bz", "xkbz"]),
          credits: pickStr(row, ["xf"]),
        });
        continue;
      }

      for (const span of periods) {
        classRows.push({
          name,
          courseCode: code,
          teachingClass,
          teacher,
          location,
          day,
          startPeriod: span.start,
          endPeriod: span.end,
          weeks: parsedWeeks.weeks,
          weeksText: parsedWeeks.text,
        });
      }
    }

    for (const row of sjkList) {
      const name = pickStr(row, ["kcmc", "sjkcmc", "qtkcmc"]);
      if (!name) continue;
      practicalRows.push({
        name,
        courseCode: pickStr(row, ["kch_id", "kch"]),
        teachingClass: pickStr(row, ["jxbmc", "jxb_id"]),
        teacher: pickStr(row, ["jsxm", "xm"]),
        weeksText: pickStr(row, ["qsjsz", "zcd"]),
        summary: pickStr(row, ["sjkcgs", "qtkcgs", "bz"]),
        credits: pickStr(row, ["xf"]),
      });
    }
  }

  // Build grouped course-level digest map + sanitized IcsEntry[] for WebCAL refresh
  const grouped = new Map();
  const sanitizedEntries = [];

  for (const slot of classRows.slice(0, MAX_LATEST_SCHEDULE_ENTRIES)) {
    sanitizedEntries.push({
      name: slot.name,
      teacher: slot.teacher || "",
      location: slot.location || "",
      day: slot.day,
      startPeriod: slot.startPeriod,
      endPeriod: slot.endPeriod,
      weeks: slot.weeks,
      weeksText: slot.weeksText || "",
    });
    const groupKey = `${termId}|class|${slot.courseCode || slot.name}|${slot.teachingClass || slot.teacher || "default"}`;
    if (!grouped.has(groupKey)) {
      grouped.set(groupKey, {
        key: groupKey,
        term: termId,
        courseCode: slot.courseCode || "",
        courseName: slot.name,
        teachingClass: slot.teachingClass || "",
        teacher: slot.teacher || "",
        isPractical: false,
        slots: [],
      });
    }
    grouped.get(groupKey).slots.push(slot);
  }

  const map = {};
  for (const [key, g] of grouped.entries()) {
    g.slots.sort((a, b) => {
      if (a.day !== b.day) return a.day - b.day;
      if (a.startPeriod !== b.startPeriod) return a.startPeriod - b.startPeriod;
      return String(a.weeksText).localeCompare(String(b.weeksText));
    });
    const slotSummaries = g.slots.map((s) => {
      const dayLabel = WEEKDAY_LABELS[Math.max(0, Math.min(6, s.day - 1))];
      const loc = s.location ? ` @ ${s.location}` : "";
      const wks = s.weeksText ? ` (${s.weeksText})` : "";
      return `${dayLabel}${s.startPeriod}-${s.endPeriod}节${loc}${wks}`;
    });
    const scheduleSummary = slotSummaries.join("；");
    const weeksText = Array.from(new Set(g.slots.map((s) => s.weeksText).filter(Boolean))).join(" / ");
    const fingerprint = g.slots
      .map((s) => `${s.day}:${s.startPeriod}-${s.endPeriod}:${s.weeks.join(",")}:${s.location}:${s.teacher}`)
      .join("||");
    map[key] = {
      key,
      term: g.term,
      courseCode: g.courseCode,
      courseName: g.courseName,
      teachingClass: g.teachingClass,
      teacher: g.teacher,
      location: Array.from(new Set(g.slots.map((s) => s.location).filter(Boolean))).join(" / "),
      weeksText,
      scheduleSummary,
      isPractical: false,
      fingerprint,
    };
  }

  for (const p of practicalRows) {
    const key = `${termId}|practical|${p.courseCode || p.name}|${p.teachingClass || p.teacher || "default"}`;
    const scheduleSummary = [
      "实践课",
      p.weeksText || "",
      p.summary || "",
    ]
      .filter(Boolean)
      .join(" · ");
    map[key] = {
      key,
      term: termId,
      courseCode: p.courseCode || "",
      courseName: p.name,
      teachingClass: p.teachingClass || "",
      teacher: p.teacher || "",
      location: "",
      weeksText: p.weeksText || "",
      scheduleSummary,
      isPractical: true,
      fingerprint: `practical|${p.teacher}|${p.weeksText}|${p.summary}|${p.credits}`,
    };
  }

  return {
    map,
    entries: sanitizedEntries,
    termId,
    semesterStart,
    totalWeeks,
  };
}

export function applyMonitorDigestResult(subState, currentPayload, nowMs = Date.now(), durationMs = 0) {
  const next = structuredClone(subState);
  const isSchedule = next.kind === "schedule";
  const currentMap =
    isSchedule && currentPayload && typeof currentPayload === "object" && currentPayload.map
      ? currentPayload.map
      : (currentPayload || {});
  const items = Object.values(currentMap);
  const newBaseline = {};
  const newMeta = {};
  for (const it of items) {
    newBaseline[it.key] = it.fingerprint;
    if (isSchedule) {
      newMeta[it.key] = {
        term: String(it.term || ""),
        courseCode: String(it.courseCode || ""),
        courseName: String(it.courseName || ""),
        teachingClass: String(it.teachingClass || ""),
        teacher: String(it.teacher || ""),
        location: String(it.location || ""),
        weeksText: String(it.weeksText || ""),
        scheduleSummary: String(it.scheduleSummary || ""),
        isPractical: Boolean(it.isPractical),
      };
    }
  }

  next.lastRunAtMs = nowMs;
  next.lastDurationMs = durationMs;
  next.totalRuns = (next.totalRuns || 0) + 1;
  next.trackedItemCount = items.length;
  next.lastError = "";

  if (next.kind === "exams") {
    next.latestItems = items.slice(0, MAX_LATEST_EXAM_ITEMS).map((it) => ({
      key: String(it.key || ""),
      term: String(it.term || it.termId || ""),
      termId: String(it.termId || it.term || ""),
      name: String(it.name || it.courseName || ""),
      courseName: String(it.courseName || it.name || ""),
      examName: String(it.examName || ""),
      time: String(it.time || ""),
      examDate: String(it.examDate || ""),
      startTime: String(it.startTime || ""),
      endTime: String(it.endTime || ""),
      campus: String(it.campus || ""),
      location: String(it.location || ""),
      seat: String(it.seat || ""),
      fingerprint: String(it.fingerprint || ""),
    }));
  } else if (isSchedule) {
    if (currentPayload && Array.isArray(currentPayload.entries)) {
      next.latestEntries = currentPayload.entries.slice(0, MAX_LATEST_SCHEDULE_ENTRIES);
    }
    if (currentPayload && currentPayload.termId) {
      next.latestTermId = String(currentPayload.termId);
    }
    if (currentPayload && currentPayload.semesterStart) {
      next.latestSemesterStart = String(currentPayload.semesterStart);
    }
    if (currentPayload && Number.isInteger(currentPayload.totalWeeks) && currentPayload.totalWeeks > 0) {
      next.latestTotalWeeks = currentPayload.totalWeeks;
    }
  }

  if (!next.baselineInitialized) {
    next.baselineInitialized = true;
    next.baselineMap = newBaseline;
    if (isSchedule) next.baselineMeta = newMeta;
    next.lastSummary =
      next.kind === "grades"
        ? `已建立初始成绩基线（共 ${items.length} 门课程）`
        : next.kind === "exams"
          ? `已建立初始考试基线（共 ${items.length} 场考试）`
          : `已建立初始课表基线（共 ${items.length} 门课程）`;
    next.logs = [
      {
        atMs: nowMs,
        at: new Date(nowMs).toISOString(),
        status: "BASELINE_INIT",
        durationMs,
        message: next.lastSummary,
      },
      ...(next.logs || []),
    ].slice(0, MAX_MONITOR_LOGS);
    return { subState: next, changes: [], notification: null };
  }

  const prevBaseline = next.baselineMap || {};
  const prevMeta = next.baselineMeta || {};
  const activeTerm = isSchedule ? String(next.latestTermId || items[0]?.term || "") : "";
  const detected = [];

  for (const item of items) {
    const oldFp = prevBaseline[item.key];
    if (oldFp === undefined) {
      detected.push({
        changeType: "ADDED",
        detectedAt: new Date(nowMs).toISOString(),
        ...item,
        previousFingerprint: "",
        previousSummary: "",
      });
    } else if (oldFp !== item.fingerprint) {
      detected.push({
        changeType: "UPDATED",
        detectedAt: new Date(nowMs).toISOString(),
        ...item,
        previousFingerprint: oldFp,
        previousSummary: isSchedule ? String(prevMeta[item.key]?.scheduleSummary || "") : "",
      });
    }
  }

  if (isSchedule) {
    for (const [oldKey, oldFp] of Object.entries(prevBaseline)) {
      if (newBaseline[oldKey] !== undefined) continue;
      const meta = prevMeta[oldKey] || {};
      const keyTerm = meta.term || oldKey.split("|")[0] || "";
      if (activeTerm && keyTerm && keyTerm !== activeTerm) {
        // Semester rolled over: do not report previous term's courses as mass REMOVED.
        continue;
      }
      detected.push({
        changeType: "REMOVED",
        detectedAt: new Date(nowMs).toISOString(),
        key: oldKey,
        term: keyTerm,
        courseCode: meta.courseCode || "",
        courseName: meta.courseName || oldKey.split("|")[2] || "已移除课程",
        teachingClass: meta.teachingClass || "",
        teacher: meta.teacher || "",
        location: meta.location || "",
        weeksText: meta.weeksText || "",
        scheduleSummary: meta.scheduleSummary || "",
        isPractical: Boolean(meta.isPractical),
        fingerprint: "",
        previousFingerprint: oldFp,
        previousSummary: meta.scheduleSummary || "",
      });
    }
  }

  next.baselineMap = newBaseline;
  if (isSchedule) next.baselineMeta = newMeta;

  if (detected.length === 0) {
    next.lastSummary =
      next.kind === "grades"
        ? `未发现新出分（当前追踪 ${items.length} 门成绩）`
        : next.kind === "exams"
          ? `未发现考场变动（当前追踪 ${items.length} 场考试）`
          : `未发现调停课或教室变动（当前追踪 ${items.length} 门课程）`;
    next.logs = [
      {
        atMs: nowMs,
        at: new Date(nowMs).toISOString(),
        status: "NO_CHANGE",
        durationMs,
        message: next.lastSummary,
      },
      ...(next.logs || []),
    ].slice(0, MAX_MONITOR_LOGS);
    return { subState: next, changes: [], notification: null };
  }

  next.changeCount = (next.changeCount || 0) + detected.length;
  next.recentChanges = [...detected, ...(next.recentChanges || [])].slice(0, MAX_MONITOR_CHANGES);

  let title;
  let bodyLines;
  let eventName;
  if (next.kind === "grades") {
    eventName = "grade_change";
    title = `📢 检测到 ${detected.length} 门新成绩/成绩更新`;
    bodyLines = detected.map(
      (d) =>
        `• ${d.courseName}：成绩 ${d.score || "已更新"}${d.gpa ? `（绩点 ${d.gpa}）` : ""}${d.credit ? ` · ${d.credit} 学分` : ""}`,
    );
  } else if (next.kind === "exams") {
    eventName = "exam_change";
    title = `📅 检测到 ${detected.length} 场考试安排/考场更新`;
    bodyLines = detected.map(
      (d) =>
        `• ${d.courseName}：${d.time || "时间待定"} @ ${d.location || "地点待定"}${d.seat ? `（座号 ${d.seat}）` : ""}`,
    );
  } else {
    eventName = "schedule_change";
    title = `📆 检测到 ${detected.length} 门课程排课/调课变动`;
    bodyLines = detected.map((d) => {
      if (d.changeType === "REMOVED") {
        return `• [停选/移除] ${d.courseName}${d.previousSummary ? `（原：${d.previousSummary}）` : ""}`;
      }
      if (d.changeType === "ADDED") {
        return `• [新增排课] ${d.courseName}：${d.scheduleSummary || "已加入课表"}`;
      }
      return `• [排课变更] ${d.courseName}：${d.scheduleSummary || "已更新"}${d.previousSummary ? `（原：${d.previousSummary}）` : ""}`;
    });
  }

  next.lastSummary = title;
  next.logs = [
    {
      atMs: nowMs,
      at: new Date(nowMs).toISOString(),
      status: "CHANGED",
      durationMs,
      message: `${title}：${detected.map((d) => d.courseName).join("、")}`,
    },
    ...(next.logs || []),
  ].slice(0, MAX_MONITOR_LOGS);

  return {
    subState: next,
    changes: detected,
    notification: {
      event: eventName,
      title,
      body: bodyLines.slice(0, 8).join("\n"),
      taskId: `monitor:${next.kind}`,
    },
  };
}

export function applyMonitorError(subState, errorMessage, nowMs = Date.now(), durationMs = 0) {
  const next = structuredClone(subState);
  next.lastRunAtMs = nowMs;
  next.lastDurationMs = durationMs;
  next.totalRuns = (next.totalRuns || 0) + 1;
  next.lastError = String(errorMessage || "巡检请求失败").slice(0, 200);
  next.lastSummary = `异常：${next.lastError}`;
  next.logs = [
    {
      atMs: nowMs,
      at: new Date(nowMs).toISOString(),
      status: "ERROR",
      durationMs,
      message: next.lastSummary,
    },
    ...(next.logs || []),
  ].slice(0, MAX_MONITOR_LOGS);
  return next;
}

export function formatSingleMonitorView(sub, nowMs = Date.now()) {
  const s = sub || createInitialSingleMonitorState("grades");
  const nextWake = computeNextSubMonitorWakeMs(s, nowMs);
  const view = {
    taskId: `monitor:${s.kind}`,
    kind: s.kind,
    enabled: Boolean(s.enabled),
    intervalSec: clampMonitorIntervalSec(s.intervalSec, s.kind === "grades" ? 1800 : 3600),
    baselineInitialized: Boolean(s.baselineInitialized),
    trackedItemCount: s.trackedItemCount || 0,
    totalRuns: s.totalRuns || 0,
    changeCount: s.changeCount || 0,
    lastDurationMs: s.lastDurationMs ?? null,
    lastRunAt: s.lastRunAtMs ? new Date(s.lastRunAtMs).toISOString() : null,
    nextWakeAt: nextWake ? new Date(nextWake).toISOString() : null,
    lastError: s.lastError || "",
    lastSummary: s.enabled ? (s.lastSummary || "待命") : "未开启（默认关闭）",
    recentChanges: s.recentChanges || [],
    logs: s.logs || [],
  };
  if (s.kind === "schedule") {
    view.autoSyncWebcal = s.autoSyncWebcal !== false;
  }
  return view;
}
