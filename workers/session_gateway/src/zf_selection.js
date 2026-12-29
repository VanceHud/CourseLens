/**
 * Server-side Zhengfang jwglxt (v9.0, gnmkdm=N253512) course selection & read-only
 * verification protocol for unattended cloud course grabbing inside Durable Objects.
 *
 * Strictly mirrors `lib/core/selection/zhengfang_selection.dart` and
 * `lib/core/parse/academic_json.dart`.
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

const DEFAULT_COURSE_GNMKDM = "N253512";
const INDEX_PATH = "xsxk/zzxkyzb_cxZzxkYzbIndex.html";
const DISPLAY_PATH = "xsxk/zzxkyzb_cxZzxkYzbDisplay.html";
const PART_LIST_PATH = "xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html";
const SECTION_LIST_PATH = "xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html";
const SELECT_PATH = "xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html";
const SELECTED_LIST_PATH = "xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html";

const CATEGORY_CALL_RE =
  /queryCourse\s*\(\s*(?:this\s*,\s*)?['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]*)['"]\s*,\s*['"]([^'"]*)['"](?:\s*,\s*['"]([^'"]*)['"])?/g;
const OPERATION_CALL_RE = /xsxkFun\s*\(([^)]*)\)/;
const QUOTED_ARG_RE = /['"]([^'"]*)['"]/g;

const CONTROL_FIELD_WHITELIST = [
  "rwlx",
  "xklc",
  "xkly",
  "bklx_id",
  "sfkkjyxdxnxq",
  "kzkcgs",
  "xqh_id",
  "jg_id",
  "njdm_id_1",
  "zyh_id_1",
  "gnjkxdnj",
  "zyh_id",
  "zyfx_id",
  "njdm_id",
  "bh_id",
  "bjgkczxbbjwcx",
  "xbm",
  "xslbdm",
  "mzm",
  "xz",
  "ccdm",
  "xsbj",
  "sfkknj",
  "sfkkzy",
  "kzybkxy",
  "sfznkx",
  "zdkxms",
  "sfkxq",
  "bhbcyxkjxb",
  "sfkcfx",
  "kkbk",
  "kkbkdj",
  "bklbkcj",
  "sfkgbcx",
  "sfrxtgkcxd",
  "xkkz_xh",
  "tykczgxdcs",
  "xkxnm",
  "xkxqm",
  "kklxdm",
  "bbhzxjxb",
  "zxgbxkkg",
  "adzxk",
  "xkkz_id",
  "rlkz",
  "xkzgbj",
];

const SESSION_KEYWORDS = [
  "请先登录",
  "登录超时",
  "会话失效",
  "会话已过期",
  "登录已失效",
  "重新登录",
  "notlogin",
  "sessionout",
];

const CREDIT_LIMIT_KEYWORDS = ["学分上限", "超过学分", "超出学分", "学分限制"];
const ROUND_CLOSED_KEYWORDS = [
  "未开始",
  "未开放",
  "已结束",
  "选课时间已过",
  "不在选课时间",
  "不属于选课阶段",
  "非选课阶段",
  "未到选课",
  "选课未开放",
  "只可退课",
];
const ALREADY_SELECTED_KEYWORDS = ["已选该", "已经选", "重复选课"];
const NO_CAPACITY_KEYWORDS = ["已满", "无余量", "名额不足", "容量不足"];

function textOfVal(v) {
  if (v === null || v === undefined) return "";
  if (typeof v === "string") return v;
  if (typeof v === "number" || typeof v === "boolean") return String(v);
  return JSON.stringify(v);
}

function pickString(row, keys) {
  if (!row || typeof row !== "object") return "";
  for (const k of keys) {
    const val = textOfVal(row[k]).trim();
    if (val && val !== "null") return val;
  }
  return "";
}

function pickInt(row, keys) {
  if (!row || typeof row !== "object") return null;
  for (const k of keys) {
    const val = textOfVal(row[k]).trim();
    if (!val) continue;
    const n = Number.parseInt(val, 10);
    if (!Number.isNaN(n)) return n;
  }
  return null;
}

function extractListObjects(body, preferredKeys = []) {
  const parsed = safeJsonParse(body);
  if (!parsed) return null;
  if (Array.isArray(parsed)) {
    return parsed.filter((x) => x && typeof x === "object" && !Array.isArray(x));
  }
  if (typeof parsed === "object") {
    const containers = [
      parsed,
      parsed.data && typeof parsed.data === "object" && !Array.isArray(parsed.data) ? parsed.data : null,
      parsed.result && typeof parsed.result === "object" && !Array.isArray(parsed.result)
        ? parsed.result
        : null,
    ].filter(Boolean);
    const names = [...preferredKeys, "data", "aaData", "rows", "list", "items"];
    for (const c of containers) {
      for (const name of names) {
        if (Array.isArray(c[name])) {
          return c[name].filter((x) => x && typeof x === "object" && !Array.isArray(x));
        }
      }
    }
  }
  return null;
}

export function extractZfMessage(body) {
  const parsed = safeJsonParse(body);
  let fromJson = "";
  if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
    fromJson = pickString(parsed, ["message", "msg", "msgContent", "error"]);
  }
  const visible = fromJson || stripHtmlToText(String(body || ""));
  return visible.length <= 180 ? visible : visible.slice(0, 180);
}

export function classifyZfResponse(body, httpStatus = 200) {
  if (httpStatus === 401 || httpStatus === 403 || httpStatus === 901) {
    return "SESSION_EXPIRED";
  }
  if (httpStatus === 429) {
    return "NETWORK_RETRYABLE";
  }
  if (httpStatus >= 500) {
    return "RESULT_UNKNOWN";
  }

  let trimmed = String(body || "").trim();
  while (trimmed.startsWith('"')) trimmed = trimmed.slice(1);
  while (trimmed.endsWith('"')) trimmed = trimmed.slice(0, -1);
  if (trimmed === "1" && httpStatus >= 200 && httpStatus <= 299) {
    return "SUCCESS";
  }

  const lower = String(body || "").toLowerCase();
  if (isLoginPageHtml(body) || SESSION_KEYWORDS.some((k) => lower.includes(k))) {
    return "SESSION_EXPIRED";
  }

  const detail = extractZfMessage(body);
  if (detail.includes("验证码") || detail.toLowerCase().includes("verifycode")) {
    return "CAPTCHA_REQUIRED";
  }

  const parsed = safeJsonParse(body);
  if (
    detail.includes("冲突") ||
    (parsed && typeof parsed === "object" && pickString(parsed, ["yxjx0404id"]) !== "")
  ) {
    return "CONFLICT";
  }
  if (CREDIT_LIMIT_KEYWORDS.some((k) => detail.includes(k))) return "CREDIT_LIMIT";
  if (ROUND_CLOSED_KEYWORDS.some((k) => detail.includes(k))) return "ROUND_CLOSED";
  if (ALREADY_SELECTED_KEYWORDS.some((k) => detail.includes(k))) return "ALREADY_SELECTED";
  if (NO_CAPACITY_KEYWORDS.some((k) => detail.includes(k))) return "NO_CAPACITY";

  if (httpStatus < 200 || httpStatus > 299) {
    return "VALIDATION_FAILED";
  }

  if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
    const s = parsed.success;
    if (s === true || String(s).toLowerCase() === "true") return "SUCCESS";
    if (pickString(parsed, ["flag"]) === "1") return "SUCCESS";
    if ("code" in parsed && pickString(parsed, ["code"]) === "0") return "SUCCESS";
  }
  return "VALIDATION_FAILED";
}

function buildQueryControlFields(source, { keyword = "", fromPage = "1", toPage = "200", extra = {} } = {}) {
  const params = {};
  for (const key of CONTROL_FIELD_WHITELIST) {
    if (source[key] !== undefined && source[key] !== null) {
      params[key] = String(source[key]);
    }
  }
  if (source.jg_id_1 !== undefined && source.jg_id_1 !== null) {
    params.jg_id = String(source.jg_id_1);
  }
  if (source.jxbzbkg === "1") {
    params.jxbzb = String(source.jxbzb ?? "");
  }
  if (source.jxbzhkg === "1") {
    params.zh = String(source.jxbzh ?? "");
  }
  if (String(keyword || "").trim()) {
    params["filter_list[0]"] = String(keyword).trim();
  }
  params.kspage = String(fromPage);
  params.jspage = String(toPage);
  for (const [k, v] of Object.entries(extra)) {
    params[k] = String(v ?? "");
  }
  return params;
}

function extractCategoriesFromIndex(html) {
  const out = [];
  const seen = new Set();

  const clickable = findElementsText(
    html,
    (_, attrs) => typeof attrs.onclick === "string" && attrs.onclick.includes("queryCourse"),
  );
  for (const el of clickable) {
    CATEGORY_CALL_RE.lastIndex = 0;
    const m = CATEGORY_CALL_RE.exec(el.attrs.onclick || "");
    if (!m) continue;
    const category = m[1] || "";
    const round = m[2] || "";
    const key = `${category}|${round}`;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push({
      category,
      round,
      grade: m[3] || "",
      major: m[4] || "",
      roundXh: m[5] || "",
      label: (el.text || "").trim(),
    });
  }
  if (out.length > 0) return out;

  CATEGORY_CALL_RE.lastIndex = 0;
  let m;
  while ((m = CATEGORY_CALL_RE.exec(String(html || ""))) !== null) {
    const category = m[1] || "";
    const round = m[2] || "";
    const key = `${category}|${round}`;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push({
      category,
      round,
      grade: m[3] || "",
      major: m[4] || "",
      roundXh: m[5] || "",
      label: "",
    });
  }
  return out;
}

function extractOperationFields(row) {
  const result = {};
  for (const [k, v] of Object.entries(row || {})) {
    result[k] = textOfVal(v);
  }
  const script = pickString(row, ["czOper", "oper", "operation"]);
  const m = OPERATION_CALL_RE.exec(script);
  if (m && m[1]) {
    const args = [];
    QUOTED_ARG_RE.lastIndex = 0;
    let qm;
    while ((qm = QUOTED_ARG_RE.exec(m[1])) !== null) {
      args.push(qm[1] || "");
    }
    const argNames = ["jx0404id", "kcid", "cfbs", "xqid"];
    for (let i = 0; i < argNames.length && i < args.length; i++) {
      result[argNames[i]] = args[i];
    }
  }
  return result;
}

function createTransport({
  effectiveBaseUrl,
  jar,
  policy,
  fetchImpl,
  timeoutMs,
  allowPrivateLoopback,
  nowFn,
  courseGnmkdm = DEFAULT_COURSE_GNMKDM,
}) {
  const root = trimTrailingSlash(effectiveBaseUrl);
  const moduleUrl = (path) => `${root}/${path}?gnmkdm=${encodeURIComponent(courseGnmkdm)}`;
  const indexReferer = `${moduleUrl(INDEX_PATH)}&layout=default`;

  async function request({ method = "GET", url, formObj = null, ajax = false, referer = indexReferer, selectionWrite = false }) {
    const headers = {
      Accept: ajax
        ? "application/json, text/javascript, */*; q=0.01"
        : "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    };
    if (referer) headers.Referer = referer;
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
      followRedirects: !selectionWrite,
      uncertainWrite: selectionWrite,
      jar,
      policy,
      fetchImpl,
      timeoutMs,
      allowPrivateLoopback,
      nowFn,
    });
    const ct = firstHeaderValue(ex.headers, "content-type");
    const text = decodePortalText(ex.bodyBytes, ct);
    const expired = isSessionExpiredExchange(ex) || isLoginPageHtml(text);
    if (selectionWrite && (expired || (ex.status >= 300 && ex.status < 400))) {
      throw new PortalProtocolError("RESULT_UNKNOWN", "选课响应无法确认，请核对已选名单", 504);
    }
    if (expired) {
      throw new PortalProtocolError("SESSION_EXPIRED", "登录状态已失效，请重新登录", 401);
    }
    return { status: ex.status, finalUrl: ex.finalUrl, text };
  }

  return { root, moduleUrl, indexReferer, request };
}

export async function loadZfScopes({
  effectiveBaseUrl,
  jar,
  policy,
  fetchImpl = fetch,
  timeoutMs = 18000,
  allowPrivateLoopback = false,
  nowFn = Date.now,
  scopeCache = null,
  forceRefresh = false,
}) {
  const nowMs = nowFn();
  if (
    !forceRefresh &&
    scopeCache &&
    Array.isArray(scopeCache.scopes) &&
    scopeCache.scopes.length > 0 &&
    scopeCache.baseUrl === trimTrailingSlash(effectiveBaseUrl) &&
    scopeCache.expiresAtMs > nowMs
  ) {
    return { ok: true, scopes: scopeCache.scopes };
  }

  const transport = createTransport({
    effectiveBaseUrl,
    jar,
    policy,
    fetchImpl,
    timeoutMs,
    allowPrivateLoopback,
    nowFn,
  });

  const indexRes = await transport.request({
    method: "GET",
    url: transport.indexReferer,
    ajax: false,
    referer: `${transport.root}/xtgl/index_initMenu.html?jsdm=xs`,
  });
  if (indexRes.status < 200 || indexRes.status > 299) {
    return {
      ok: false,
      status: "PAGE_CHANGED",
      message: `选课主页当前不可访问（HTTP ${indexRes.status}）`,
    };
  }

  const indexFields = extractHiddenInputs(indexRes.text);
  const iskxk = String(indexFields.iskxk || "").trim();
  if (
    iskxk === "0" ||
    indexRes.text.includes("不属于选课阶段") ||
    indexRes.text.includes("非选课阶段") ||
    indexRes.text.includes("未到选课") ||
    indexRes.text.includes("选课未开放")
  ) {
    return {
      ok: false,
      status: "ROUND_CLOSED",
      message: "当前不属于选课阶段（教务轮次未开放或已关闭）",
    };
  }

  let rows = extractCategoriesFromIndex(indexRes.text);
  if (rows.length === 0) {
    const firstCat = String(indexFields.firstKklxdm || "").trim();
    const firstRound = String(indexFields.firstXkkzId || "").trim();
    if (firstCat && firstRound) {
      rows = [
        {
          category: firstCat,
          round: firstRound,
          grade: String(indexFields.firstNjdmId || indexFields.njdm_id || "").trim(),
          major: String(indexFields.firstZyhId || indexFields.zyh_id || "").trim(),
          roundXh: String(indexFields.firstXkkzXh || "").trim(),
          label: String(indexFields.firstKklxmc || "").trim(),
        },
      ];
    }
  }

  const contexts = [];
  if (rows.length > 0) {
    for (const row of rows) {
      const merged = {
        ...indexFields,
        kklxdm: row.category,
        xkkz_id: row.round,
        njdm_id: row.grade,
        zyh_id: row.major,
      };
      const displayRes = await transport.request({
        method: "POST",
        url: transport.moduleUrl(DISPLAY_PATH),
        ajax: true,
        referer: indexRes.finalUrl || transport.indexReferer,
        formObj: {
          xkkz_id: row.round,
          kklxdm: row.category,
          xszxzt: "1",
          njdm_id: row.grade,
          zyh_id: row.major,
          kspage: "0",
          jspage: "0",
        },
      });
      if (displayRes.status >= 200 && displayRes.status <= 299) {
        Object.assign(merged, extractHiddenInputs(displayRes.text));
      }
      if (row.roundXh) {
        merged.xkkz_xh = row.roundXh;
      } else if (!String(merged.xkkz_xh || "").trim() && indexFields.firstXkkzXh) {
        merged.xkkz_xh = String(indexFields.firstXkkzXh).trim();
      }
      if (row.label) {
        merged.kklxmc = row.label;
      } else if (
        !String(merged.kklxmc || "").trim() &&
        row.category === String(indexFields.firstKklxdm || "").trim() &&
        indexFields.firstKklxmc
      ) {
        merged.kklxmc = String(indexFields.firstKklxmc).trim();
      }
      contexts.push(merged);
    }
  } else if (String(indexFields.xkkz_id || "").trim() || String(indexFields.kklxdm || "").trim()) {
    contexts.push(indexFields);
  }

  const scopes = contexts.map((params, idx) => {
    const cat = String(params.kklxdm || "").trim() || "default";
    const name = String(params.kklxmc || "").trim() || cat;
    return {
      id: `zf-${idx}-${cat}`,
      name,
      term: String(params.xkxnm || ""),
      listUrl: transport.moduleUrl(PART_LIST_PATH),
      selectUrl: transport.moduleUrl(SELECT_PATH),
      params,
    };
  });

  if (scopes.length === 0) {
    return {
      ok: false,
      status: "ROUND_CLOSED",
      message: "未发现开放的选课轮次页签",
    };
  }

  if (scopeCache && typeof scopeCache === "object") {
    scopeCache.baseUrl = trimTrailingSlash(effectiveBaseUrl);
    scopeCache.scopes = scopes;
    scopeCache.expiresAtMs = nowFn() + 30_000;
  }

  return { ok: true, scopes };
}

function invalidateScopeCache(scopeCache) {
  if (scopeCache && typeof scopeCache === "object") {
    scopeCache.scopes = null;
    scopeCache.expiresAtMs = 0;
  }
}

async function findOfferInScope(transport, scope, courseCode) {
  const code = String(courseCode || "").trim();
  if (!code) return null;

  const parseRow = (row) => {
    const op = extractOperationFields(row);
    const id =
      pickString(row, ["kch_id", "kch"]) || pickString(row, ["kcid", "jx0404id"]);
    const name = pickString(row, ["kcmc", "kc_mc", "fzmc", "ktmc"]);
    const raw = { ...scope.params };
    for (const [k, v] of Object.entries(op)) {
      if (String(v || "").trim()) raw[k] = String(v);
    }
    return { id, name, raw };
  };

  const firstParams = buildQueryControlFields(scope.params, {
    keyword: "",
    fromPage: "1",
    toPage: "200",
  });
  const firstRes = await transport.request({
    method: "POST",
    url: scope.listUrl,
    formObj: firstParams,
    ajax: true,
  });
  const firstRows = extractListObjects(firstRes.text, ["tmpList", "courses", "items"]) || [];
  for (const row of firstRows) {
    const offer = parseRow(row);
    if (offer.id === code) return offer;
  }

  if (firstRows.length >= 200) {
    const filteredParams = buildQueryControlFields(scope.params, {
      keyword: code,
      fromPage: "1",
      toPage: "200",
    });
    const filteredRes = await transport.request({
      method: "POST",
      url: scope.listUrl,
      formObj: filteredParams,
      ajax: true,
    });
    const filteredRows =
      extractListObjects(filteredRes.text, ["tmpList", "courses", "items"]) || [];
    for (const row of filteredRows) {
      const offer = parseRow(row);
      if (offer.id === code) return offer;
    }
  }
  return null;
}

async function loadSectionsForOffer(transport, offer) {
  const params = buildQueryControlFields(offer.raw, {
    keyword: "",
    fromPage: "1",
    toPage: "200",
    extra: { kch_id: offer.id },
  });
  const res = await transport.request({
    method: "POST",
    url: transport.moduleUrl(SECTION_LIST_PATH),
    formObj: params,
    ajax: true,
  });
  const rows = extractListObjects(res.text, ["tmpList", "data", "courses", "jxbList"]) || [];
  return rows.map((row) => {
    const raw = {};
    for (const [k, v] of Object.entries(row)) {
      raw[k] = textOfVal(v);
    }
    const id = pickString(row, ["do_jxb_id", "jxb_id", "jx0404id", "jx02id", "kcid", "kch"]);
    const doJxbId = String(raw.do_jxb_id || "").trim() || id;
    const capacity = pickInt(row, ["jxbrl", "capacity"]);
    const selected = pickInt(row, ["yxzrs", "yxrs", "selected"]);
    return {
      id,
      doJxbId,
      jxbId: String(raw.jxb_id || "").trim(),
      name: pickString(row, ["jxbmc", "ktmc", "fzmc"]),
      teacher: pickString(row, ["jsxm", "skls", "xm", "jsxx"]),
      time: pickString(row, ["sksj", "sksjmc"]),
      capacity,
      selected,
      remaining:
        capacity !== null && selected !== null ? Math.max(0, capacity - selected) : null,
      raw,
    };
  });
}

function matchSectionCandidate(sections, target, requireExactMatch) {
  const wantedClass = String(target.teachingClassId || "").trim();
  const wantedTeacher = String(target.teacher || "").trim().toLowerCase();
  const wantedTime = String(target.timeSlot || "").trim().toLowerCase();

  if (wantedClass) {
    const exact = sections.find(
      (s) =>
        s.id === wantedClass ||
        s.doJxbId === wantedClass ||
        s.jxbId === wantedClass ||
        s.name === wantedClass,
    );
    if (exact || requireExactMatch) {
      return exact || null;
    }
  }

  const filtered = sections.filter((s) => {
    if (wantedTeacher && !s.teacher.toLowerCase().includes(wantedTeacher)) return false;
    if (wantedTime && !s.time.toLowerCase().includes(wantedTime)) return false;
    return true;
  });
  if (filtered.length === 0) return null;

  filtered.sort((a, b) => {
    const remA = a.remaining === null ? 1 : a.remaining;
    const remB = b.remaining === null ? 1 : b.remaining;
    return remB - remA;
  });
  return filtered[0];
}

/**
 * Executes a single confirmed course-selection attempt against Zhengfang jwglxt.
 * Never auto-retries an in-flight write timeout (`RESULT_UNKNOWN`).
 */
export async function submitZfGrabSelection({
  target,
  requireExactMatch = true,
  confirmed = false,
  sessionIsCurrent = () => true,
  beforeWriteGuard = null,
  effectiveBaseUrl,
  jar,
  policy,
  fetchImpl = fetch,
  timeoutMs = 18000,
  allowPrivateLoopback = false,
  nowFn = Date.now,
  scopeCache = null,
}) {
  // Security Redline #2: Hard server-side confirmation gate on write endpoint.
  if (confirmed !== true) {
    return {
      status: "VALIDATION_FAILED",
      message: "未经二次确认（confirmed=true），已拦截选课写请求",
    };
  }

  let scopeResult;
  try {
    scopeResult = await loadZfScopes({
      effectiveBaseUrl,
      jar,
      policy,
      fetchImpl,
      timeoutMs,
      allowPrivateLoopback,
      nowFn,
      scopeCache,
    });
  } catch (err) {
    invalidateScopeCache(scopeCache);
    if (err instanceof PortalProtocolError) {
      return { status: err.status, message: err.message };
    }
    return { status: "NETWORK_ERROR", message: String(err) };
  }

  if (!scopeResult.ok) {
    return { status: scopeResult.status, message: scopeResult.message };
  }

  const transport = createTransport({
    effectiveBaseUrl,
    jar,
    policy,
    fetchImpl,
    timeoutMs,
    allowPrivateLoopback,
    nowFn,
  });

  const wantedScopeId = String(target.scopeId || "").trim();
  const candidateScopes = wantedScopeId
    ? scopeResult.scopes.filter((s) => s.id === wantedScopeId)
    : scopeResult.scopes;
  const searchScopes =
    candidateScopes.length > 0 ? candidateScopes : scopeResult.scopes;

  let foundOffer = null;
  let foundScope = null;
  try {
    for (const sc of searchScopes) {
      const offer = await findOfferInScope(transport, sc, target.courseCode);
      if (offer) {
        foundOffer = offer;
        foundScope = sc;
        break;
      }
    }
  } catch (err) {
    invalidateScopeCache(scopeCache);
    if (err instanceof PortalProtocolError) {
      return { status: err.status, message: err.message };
    }
    return { status: "NETWORK_ERROR", message: String(err) };
  }

  if (!foundOffer || !foundScope) {
    invalidateScopeCache(scopeCache);
    return {
      status: "PAGE_CHANGED",
      message: `目标课程 ${target.courseCode} 当前不在可选课程列表中`,
    };
  }

  let sections;
  try {
    sections = await loadSectionsForOffer(transport, foundOffer);
  } catch (err) {
    invalidateScopeCache(scopeCache);
    if (err instanceof PortalProtocolError) {
      return { status: err.status, message: err.message };
    }
    return { status: "NETWORK_ERROR", message: String(err) };
  }

  const chosenSection = matchSectionCandidate(sections, target, requireExactMatch);
  if (!chosenSection) {
    return {
      status: "PAGE_CHANGED",
      message: `未找到匹配的教学班（${target.teachingClassId || target.courseCode}）`,
    };
  }

  const selectFields = {
    ...foundOffer.raw,
    ...chosenSection.raw,
    jxb_ids: chosenSection.doJxbId,
    kch_id: foundOffer.id,
    kcmc: foundOffer.name,
    kklxdm: String(foundOffer.raw.kklxdm || ""),
    xkkz_id: String(foundOffer.raw.xkkz_id || ""),
  };

  if (!sessionIsCurrent()) {
    return { status: "SESSION_EXPIRED", message: "会话已切换，选课未提交" };
  }

  const resolvedSectionIds = [
    chosenSection.doJxbId,
    chosenSection.jxbId,
    chosenSection.id,
    chosenSection.name,
  ].filter(Boolean);

  // Write-boundary cross-task guard: once the concrete scope + course + section IDs are resolved,
  // verify no other task in the cloud queue already holds NEEDS_CONFIRMATION or SUCCEEDED/ALREADY_SELECTED
  // for this exact enrollment before firing any HTTP selection POST (Security Redline #3).
  if (typeof beforeWriteGuard === "function") {
    const resolvedGuard = beforeWriteGuard({
      scopeId: foundScope.id,
      courseCode: foundOffer.id,
      sectionIds: resolvedSectionIds,
    });
    if (resolvedGuard?.kind === "NEEDS_CONFIRMATION") {
      return {
        status: "DUPLICATE_NEEDS_CONFIRMATION",
        message: `同教学班在任务「${resolvedGuard.task.name}」存在超时未决写操作，写入边界已拦截重复选课 POST（红线 #3）`,
        courseName: foundOffer.name,
        sectionId: chosenSection.doJxbId,
        sectionIds: resolvedSectionIds,
      };
    }
    if (resolvedGuard?.kind === "COMPLETED") {
      return {
        status: "DUPLICATE_ALREADY_SELECTED",
        message: `同教学班已由任务「${resolvedGuard.task.name}」选入，写入边界已跳过重复选课 POST`,
        courseName: foundOffer.name,
        sectionId: chosenSection.doJxbId,
        sectionIds: resolvedSectionIds,
      };
    }
  }

  try {
    const submitRes = await transport.request({
      method: "POST",
      url: foundScope.selectUrl,
      formObj: selectFields,
      ajax: true,
      selectionWrite: true,
    });
    const classified = classifyZfResponse(submitRes.text, submitRes.status);
    const status = classified === "SESSION_EXPIRED" ? "RESULT_UNKNOWN" : classified;
    if (status === "PAGE_CHANGED" || status === "SESSION_EXPIRED" || status === "ROUND_CLOSED") {
      invalidateScopeCache(scopeCache);
    }
    return {
      status,
      message: status === "SUCCESS" ? "选课成功" : (extractZfMessage(submitRes.text) || status),
      courseName: foundOffer.name,
      sectionId: chosenSection.doJxbId,
      sectionIds: resolvedSectionIds,
    };
  } catch (err) {
    // Security Redline #3: Preserve RESULT_UNKNOWN without retrying write POST!
    if (err instanceof PortalProtocolError) {
      if (err.status === "SESSION_EXPIRED") invalidateScopeCache(scopeCache);
      return {
        status: err.status,
        message: err.message,
        courseName: foundOffer.name,
        sectionId: chosenSection.doJxbId,
        sectionIds: resolvedSectionIds,
      };
    }
    return {
      status: "RESULT_UNKNOWN",
      message: "选课响应无法确认，请核对已选名单",
      courseName: foundOffer.name,
      sectionId: chosenSection.doJxbId,
      sectionIds: resolvedSectionIds,
    };
  }
}

/**
 * Strictly READ-ONLY verification against `zzxkyzb_cxZzxkYzbChoosedDisplay.html`
 * used when a previous write POST ended in `RESULT_UNKNOWN` (Security Redline #3).
 */
export async function verifyZfTargetInChosenList({
  target,
  effectiveBaseUrl,
  jar,
  policy,
  fetchImpl = fetch,
  timeoutMs = 18000,
  allowPrivateLoopback = false,
  nowFn = Date.now,
  scopeCache = null,
}) {
  const scopeResult = await loadZfScopes({
    effectiveBaseUrl,
    jar,
    policy,
    fetchImpl,
    timeoutMs,
    allowPrivateLoopback,
    nowFn,
    scopeCache,
  });
  if (!scopeResult.ok) {
    return {
      verified: false,
      status: scopeResult.status,
      message: scopeResult.message,
    };
  }

  const transport = createTransport({
    effectiveBaseUrl,
    jar,
    policy,
    fetchImpl,
    timeoutMs,
    allowPrivateLoopback,
    nowFn,
  });
  const firstScope = scopeResult.scopes[0];
  const params = buildQueryControlFields(firstScope.params, {
    keyword: "",
    fromPage: "1",
    toPage: "1000",
  });
  const res = await transport.request({
    method: "POST",
    url: transport.moduleUrl(SELECTED_LIST_PATH),
    formObj: params,
    ajax: true,
  });
  if (res.status < 200 || res.status > 299) {
    return {
      verified: false,
      status: "NETWORK_ERROR",
      message: `查询已选课程返回 HTTP ${res.status}`,
    };
  }
  const rows = extractListObjects(res.text, ["tmpList", "courses", "items", "data"]) || [];
  const wantedCourse = String(target.courseCode || "").trim();
  const wantedSection = String(target.resolvedSectionId || target.teachingClassId || "").trim();

  for (const row of rows) {
    const rowCourse = pickString(row, ["kch_id", "kcid", "jx02id", "kch"]);
    const doJxb = pickString(row, ["do_jxb_id"]);
    const jxb = pickString(row, ["jxb_id", "jx0404id", "jx0501id"]);
    if (wantedSection) {
      if (doJxb === wantedSection || jxb === wantedSection) {
        return { verified: true, status: "SUCCESS", message: "只读核验已确认该教学班在已选列表中" };
      }
    } else if (wantedCourse && rowCourse === wantedCourse) {
      return { verified: true, status: "SUCCESS", message: "只读核验已确认该课程在已选列表中" };
    }
  }

  return {
    verified: false,
    status: "NOT_IN_CHOSEN",
    message: "已选课程列表中暂未出现该教学班",
  };
}
