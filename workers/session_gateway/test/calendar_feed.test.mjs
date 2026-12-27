import assert from "node:assert/strict";
import test from "node:test";

import {
  CALENDAR_TOKEN_REGEX,
  classEventUid,
  examEventUid,
  fnv1a64Hex,
  foldIcalLine,
  hashCalendarToken,
  maskCalendarToken,
} from "../src/calendar_feed.js";
import worker, { PortalSessionVault } from "../src/index.js";

function createDurableObjectHarness(envRef) {
  const backingMap = new Map();
  let scheduledAlarmMs = null;
  let setAlarmCallCount = 0;

  const storage = {
    async get(key) {
      if (!backingMap.has(key)) return undefined;
      return structuredClone(backingMap.get(key));
    },
    async put(key, value) {
      backingMap.set(key, structuredClone(value));
    },
    async delete(key) {
      return backingMap.delete(key);
    },
    async setAlarm(timestampMs) {
      setAlarmCallCount += 1;
      scheduledAlarmMs = Number(timestampMs);
    },
    async getAlarm() {
      return scheduledAlarmMs;
    },
    async deleteAlarm() {
      scheduledAlarmMs = null;
    },
  };

  let activeVault = new PortalSessionVault({ storage }, envRef);

  const namespace = {
    idFromName(name) {
      return `do-id:${name}`;
    },
    get(_id) {
      return {
        fetch(req) {
          return activeVault.fetch(req);
        },
      };
    },
  };

  return {
    storage,
    backingMap,
    namespace,
    getScheduledAlarm: () => scheduledAlarmMs,
    getSetAlarmCallCount: () => setAlarmCallCount,
    getVault: () => activeVault,
    evictAndRecreateVault: () => {
      activeVault = new PortalSessionVault({ storage }, envRef);
      return activeVault;
    },
  };
}

function unfoldIcs(icsText) {
  return icsText.replace(/\r\n /g, "");
}

function sampleSnapshotPayload(overrides = {}) {
  return {
    schemaVersion: 1,
    calendarName: "2026 春季课表 · CourseLens",
    termId: "2025-2026-2",
    semesterStart: "2026-03-02",
    totalWeeks: 20,
    defaultAlarmMinutes: 20,
    periodTimes: [
      { period: 1, start: "08:00", end: "08:45" },
      { period: 2, start: "08:55", end: "09:40" },
      { period: 3, start: "10:00", end: "10:45" },
      { period: 4, start: "10:55", end: "11:40" },
    ],
    entries: [
      {
        name: "编译原理",
        teacher: "王教授",
        location: "信息楼A302",
        day: 1,
        startPeriod: 1,
        endPeriod: 2,
        weeks: [1, 2],
        weeksText: "1-2周",
      },
      {
        name: "超长中文课程名称用于测试RFC5545七十五字节折行边界与特殊字符,分号;反斜杠\\安全转义",
        teacher: "李老师, 赵助教",
        location: "崂山校区弘毅楼东配楼多媒体阶梯教室405室",
        day: 3,
        startPeriod: 3,
        endPeriod: 4,
        weeks: [1],
        weeksText: "第1周",
      },
    ],
    exams: [
      {
        name: "编译原理",
        examName: "期末",
        termId: "2025-2026-2",
        time: "2026-06-20(09:00-11:00)",
        examDate: "2026-06-20",
        startTime: "09:00",
        endTime: "11:00",
        location: "弘毅楼A201",
        seat: "12",
      },
      {
        name: "操作系统实验",
        examName: "上机考查",
        termId: "2025-2026-2",
        time: "2026-12-31",
        examDate: "2026-12-31",
        startTime: "",
        endTime: "",
        location: "实验楼C105",
        seat: "",
      },
    ],
    ...overrides,
  };
}

test("FNV-1a 64-bit hashes and UTF-8 75-octet RFC 5545 line folding match lib/core/schedule/ics_export.dart", () => {
  // Known standard FNV-1a 64-bit vectors
  assert.equal(fnv1a64Hex(""), "cbf29ce484222325");
  assert.equal(fnv1a64Hex("a"), "af63dc4c8601ec8c");
  assert.equal(fnv1a64Hex("foobar"), "85944171f73967e8");

  const entry = {
    name: "编译原理",
    teacher: "王教授",
    location: "信息楼A302",
    day: 1,
    startPeriod: 1,
    endPeriod: 2,
    weeksText: "1-2周",
  };
  const expectedFp = fnv1a64Hex("编译原理|王教授|信息楼A302|1|1|2|1-2周");
  assert.equal(classEventUid(entry, "20260302"), `courselens-${expectedFp}-20260302@courselens`);

  // Fold long multi-byte Chinese + emoji line without exceeding 75 UTF-8 bytes or splitting runes
  const longLine = "SUMMARY:📚超长多字节中文课程标题，包含逗号\\,分号\\;与表情符号🎓用于严格校验七十五字节折行规则";
  const folded = foldIcalLine(longLine);
  assert.ok(folded.endsWith("\r\n"));
  const physicalLines = folded.slice(0, -2).split("\r\n");
  assert.ok(physicalLines.length >= 2);
  const enc = new TextEncoder();
  for (let i = 0; i < physicalLines.length; i++) {
    const octets = enc.encode(physicalLines[i]).byteLength;
    assert.ok(octets <= 75, `Line ${i} exceeded 75 octets: ${octets}`);
    if (i > 0) {
      assert.ok(physicalLines[i].startsWith(" "), "Continuation line must begin with single space");
    }
  }
  assert.equal(unfoldIcs(folded).trimEnd(), longLine);
});

test("WebCAL auth boundaries, token hashing/rotation/revocation, zero upstream calls, and zero DO alarms", async () => {
  let upstreamFetchCount = 0;
  let virtualNow = 1_780_000_000_000;
  const masterKey = "master-secret-key-do-not-reuse";
  const env = {
    COURSELENS_API_KEY: masterKey,
    PORTAL_URL: "https://jwglxt.qust.edu.cn/jwglxt",
    PORTAL_USERNAME: "20240001",
    PORTAL_PASSWORD: "COOKIE_ONLY",
    __NOW_FN: () => virtualNow,
    __FETCH_IMPL: async () => {
      upstreamFetchCount += 1;
      throw new Error("Upstream portal fetch must NEVER be called for WebCAL endpoints!");
    },
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: `Bearer ${masterKey}`,
    "Content-Type": "application/json",
  };

  // 1. All control routes MUST reject missing or invalid master API Key with 401
  for (const [method, path] of [
    ["GET", "/v1/calendar/config"],
    ["POST", "/v1/calendar/token/rotate"],
    ["PUT", "/v1/calendar/snapshot"],
    ["DELETE", "/v1/calendar"],
    ["POST", "/v1/calendar/fake.ics"],
    ["DELETE", "/v1/calendar/fake.ics"],
  ]) {
    const res = await worker.fetch(
      new Request(`https://worker.example.dev${path}`, { method }),
      env,
    );
    assert.equal(res.status, 401, `${method} ${path} must require master API key`);
  }

  // 2. Public feed returns 404 JSON when disabled / before any token exists (without needing master API key)
  const preFeedRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/cl_cal_nonexistent.ics"),
    env,
  );
  assert.equal(preFeedRes.status, 404);
  assert.deepEqual(await preFeedRes.json(), {
    status: "NOT_FOUND",
    error: "订阅链接无效或已失效",
  });
  assert.equal(preFeedRes.headers.get("cache-control"), "no-store");

  // 3. Initial GET /v1/calendar/config
  const initCfgRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/config", { headers: authHdr }),
    env,
  );
  assert.equal(initCfgRes.status, 200);
  const initCfg = await initCfgRes.json();
  assert.deepEqual(initCfg, {
    ok: true,
    enabled: false,
    hasToken: false,
    tokenHint: "",
    hasSnapshot: false,
    snapshotUpdatedAt: null,
    classCount: 0,
    examCount: 0,
    mergedMonitorExamCount: 0,
    calendarName: "CourseLens 课表",
    termId: "",
    etag: "",
  });

  // 4. POST /v1/calendar/token/rotate mints dedicated cl_cal_<64hex>, stores ONLY SHA-256 hash + hint
  const rotateRes1 = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/token/rotate", {
      method: "POST",
      headers: authHdr,
    }),
    env,
  );
  assert.equal(rotateRes1.status, 200);
  const rot1 = await rotateRes1.json();
  assert.equal(rot1.ok, true);
  assert.equal(rot1.enabled, true);
  assert.match(rot1.token, CALENDAR_TOKEN_REGEX);
  assert.equal(rot1.tokenHint, maskCalendarToken(rot1.token));
  assert.match(rot1.tokenHint, /^cl_cal_[0-9a-f]{4}\.\.\.[0-9a-f]{4}$/);
  assert.equal(rot1.feedPath, `/v1/calendar/${rot1.token}.ics`);
  assert.deepEqual(rot1.urls, {
    all: `https://worker.example.dev/v1/calendar/${rot1.token}.ics`,
    classes: `https://worker.example.dev/v1/calendar/${rot1.token}.ics?include=classes`,
    exams: `https://worker.example.dev/v1/calendar/${rot1.token}.ics?include=exams`,
  });
  assert.deepEqual(rot1.webcalUrls, {
    all: `webcal://worker.example.dev/v1/calendar/${rot1.token}.ics`,
    classes: `webcal://worker.example.dev/v1/calendar/${rot1.token}.ics?include=classes`,
    exams: `webcal://worker.example.dev/v1/calendar/${rot1.token}.ics?include=exams`,
  });

  // Verify raw token NEVER persisted in DO storage; only SHA-256 hash is stored
  const storedCalCfg = harness.backingMap.get("v1:calendar:config");
  assert.ok(storedCalCfg);
  assert.equal(storedCalCfg.tokenHash, await hashCalendarToken(rot1.token));
  assert.equal(storedCalCfg.tokenHint, rot1.tokenHint);
  const fullStorageDump = JSON.stringify(Array.from(harness.backingMap.entries()));
  assert.equal(fullStorageDump.includes(rot1.token), false, "Plaintext feed token must NEVER be stored");

  // 5. Master API Key MUST NOT work as feed token, and feed token MUST NOT work as master API Key!
  const masterAsFeed = await worker.fetch(
    new Request(`https://worker.example.dev/v1/calendar/${masterKey}.ics`),
    env,
  );
  assert.equal(masterAsFeed.status, 404);

  const feedAsMaster = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/config", {
      headers: { Authorization: `Bearer ${rot1.token}` },
    }),
    env,
  );
  assert.equal(feedAsMaster.status, 401);

  // 6. Valid public feed pull works without snapshot (empty valid VCALENDAR) and survives DO eviction
  harness.evictAndRecreateVault();
  const emptyFeedRes = await worker.fetch(new Request(rot1.urls.all), env);
  assert.equal(emptyFeedRes.status, 200);
  assert.equal(emptyFeedRes.headers.get("content-type"), "text/calendar; charset=utf-8");
  assert.equal(emptyFeedRes.headers.get("cache-control"), "private, max-age=300");
  const emptyIcs = await emptyFeedRes.text();
  assert.match(emptyIcs, /BEGIN:VCALENDAR\r\n/);
  assert.match(emptyIcs, /END:VCALENDAR\r\n$/);
  assert.equal(emptyIcs.includes("BEGIN:VEVENT"), false);

  // 7. Rotate token -> old token immediately revoked (404), new token works (200)
  virtualNow += 5_000;
  const rotateRes2 = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/token/rotate", {
      method: "POST",
      headers: authHdr,
    }),
    env,
  );
  const rot2 = await rotateRes2.json();
  assert.notEqual(rot2.token, rot1.token);

  const oldTokenRes = await worker.fetch(new Request(rot1.urls.all), env);
  assert.equal(oldTokenRes.status, 404);
  const newTokenRes = await worker.fetch(new Request(rot2.urls.all), env);
  assert.equal(newTokenRes.status, 200);

  // 8. DELETE /v1/calendar revokes token and deletes both config & snapshot
  const delRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar", {
      method: "DELETE",
      headers: authHdr,
    }),
    env,
  );
  assert.equal(delRes.status, 200);
  assert.deepEqual(await delRes.json(), { ok: true, cleared: true });
  assert.equal(harness.backingMap.has("v1:calendar:config"), false);
  assert.equal(harness.backingMap.has("v1:calendar:snapshot"), false);

  const revokedAfterDelete = await worker.fetch(new Request(rot2.urls.all), env);
  assert.equal(revokedAfterDelete.status, 404);

  // Zero upstream portal requests and zero DO alarms across entire flow!
  assert.equal(upstreamFetchCount, 0);
  assert.equal(harness.getScheduledAlarm(), null);
  assert.equal(harness.getSetAlarmCallCount(), 0);
});

test("PUT /v1/calendar/snapshot enforces PII guard, schema validation, and 256 KiB payload limit", async () => {
  const env = {
    COURSELENS_API_KEY: "snap-guard-key",
    PORTAL_URL: "https://jwglxt.qust.edu.cn/jwglxt",
    PORTAL_PASSWORD: "COOKIE_ONLY",
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer snap-guard-key",
    "Content-Type": "application/json",
  };

  // 1. Reject PII / credential fields at top-level or nested
  for (const piiPatch of [
    { studentId: "20240001" },
    { cookies: "JSESSIONID=abc" },
    { password: "secret" },
    { email: "student@example.edu.cn" },
    { entries: [{ ...sampleSnapshotPayload().entries[0], phone: "13800000000" }] },
  ]) {
    const res = await worker.fetch(
      new Request("https://worker.example.dev/v1/calendar/snapshot", {
        method: "PUT",
        headers: authHdr,
        body: JSON.stringify(sampleSnapshotPayload(piiPatch)),
      }),
      env,
    );
    assert.equal(res.status, 400, `PII payload ${JSON.stringify(Object.keys(piiPatch))} must be rejected`);
    assert.equal((await res.json()).status, "VALIDATION_FAILED");
  }

  // 2. Reject invalid schemaVersion / invalid semesterStart / oversized (> 256 KiB) payload
  const badVer = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/snapshot", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify(sampleSnapshotPayload({ schemaVersion: 2 })),
    }),
    env,
  );
  assert.equal(badVer.status, 400);

  const badDate = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/snapshot", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify(sampleSnapshotPayload({ semesterStart: "2026-02-30" })),
    }),
    env,
  );
  assert.equal(badDate.status, 400);

  const hugePayload = JSON.stringify({
    ...sampleSnapshotPayload(),
    padding: "x".repeat(260 * 1024),
  });
  const hugeRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/snapshot", {
      method: "PUT",
      headers: authHdr,
      body: hugePayload,
    }),
    env,
  );
  assert.equal(hugeRes.status, 413);
  assert.equal((await hugeRes.json()).status, "PAYLOAD_TOO_LARGE");
});

test("WebCAL RFC 5545 output, query filters (include/alarms/lead), HEAD, ETag & 304 Not Modified", async () => {
  let virtualNow = 1_781_000_000_000;
  const env = {
    COURSELENS_API_KEY: "ics-render-key",
    PORTAL_URL: "https://jwglxt.qust.edu.cn/jwglxt",
    PORTAL_PASSWORD: "COOKIE_ONLY",
    __NOW_FN: () => virtualNow,
    __FETCH_IMPL: async () => {
      throw new Error("Zero upstream portal requests expected");
    },
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer ics-render-key",
    "Content-Type": "application/json",
  };

  const rot = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/calendar/token/rotate", {
        method: "POST",
        headers: authHdr,
      }),
      env,
    )
  ).json();

  // Upload snapshot
  const putRes1 = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/snapshot", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify(sampleSnapshotPayload()),
    }),
    env,
  );
  assert.equal(putRes1.status, 200);
  const snapMeta1 = await putRes1.json();
  assert.equal(snapMeta1.ok, true);
  assert.equal(snapMeta1.classCount, 2);
  assert.equal(snapMeta1.examCount, 2);
  assert.equal(snapMeta1.mergedMonitorExamCount, 0);
  assert.equal(snapMeta1.updatedAt, new Date(virtualNow).toISOString());
  assert.match(snapMeta1.etag, /^"[0-9a-f]{32}"$/);

  // Re-uploading identical snapshot later produces identical deterministic ETag
  virtualNow += 30_000;
  const putRes2 = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/snapshot", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify(sampleSnapshotPayload()),
    }),
    env,
  );
  const snapMeta2 = await putRes2.json();
  assert.equal(snapMeta2.etag, snapMeta1.etag);

  // Config reflects snapshot stats & matching ETag
  const cfg = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/calendar/config", { headers: authHdr }),
      env,
    )
  ).json();
  assert.equal(cfg.enabled, true);
  assert.equal(cfg.hasToken, true);
  assert.equal(cfg.hasSnapshot, true);
  assert.equal(cfg.classCount, 2);
  assert.equal(cfg.examCount, 2);
  assert.equal(cfg.mergedMonitorExamCount, 0);
  assert.equal(cfg.calendarName, "2026 春季课表 · CourseLens");
  assert.equal(cfg.termId, "2025-2026-2");
  assert.equal(cfg.etag, snapMeta1.etag);

  // Default GET feed (include=all, alarms=1, lead=20 from snapshot defaultAlarmMinutes)
  const feedRes = await worker.fetch(new Request(rot.urls.all), env);
  assert.equal(feedRes.status, 200);
  assert.equal(feedRes.headers.get("content-type"), "text/calendar; charset=utf-8");
  assert.equal(feedRes.headers.get("cache-control"), "private, max-age=300");
  assert.equal(feedRes.headers.get("etag"), snapMeta1.etag);
  const icsRaw = await feedRes.text();

  // Verify strict CRLF & <= 75 UTF-8 octets on every physical line
  assert.equal(icsRaw.replace(/\r\n/g, "").includes("\n"), false, "No bare LF allowed");
  const encoder = new TextEncoder();
  for (const physLine of icsRaw.slice(0, -2).split("\r\n")) {
    assert.ok(
      encoder.encode(physLine).byteLength <= 75,
      `Physical ICS line exceeded 75 octets: ${physLine}`,
    );
  }

  const unfolded = unfoldIcs(icsRaw);
  assert.ok(unfolded.includes("PRODID:-//CourseLens//CN\r\n"));
  assert.ok(unfolded.includes("X-WR-CALNAME:2026 春季课表 · CourseLens\r\n"));
  assert.ok(unfolded.includes("X-WR-TIMEZONE:Asia/Shanghai\r\n"));
  assert.ok(unfolded.includes("REFRESH-INTERVAL;VALUE=DURATION:PT6H\r\n"));
  assert.ok(unfolded.includes("BEGIN:VTIMEZONE\r\nTZID:Asia/Shanghai\r\n"));
  assert.ok(unfolded.includes("TZOFFSETFROM:+0800\r\nTZOFFSETTO:+0800\r\n"));

  // 2 weeks of class 1 + 1 week of class 2 + 2 exams = 5 VEVENTs
  const eventCount = (unfolded.match(/BEGIN:VEVENT\r\n/g) || []).length;
  assert.equal(eventCount, 5);

  // Check timed class event & default 20m VALARM
  assert.ok(unfolded.includes("DTSTART;TZID=Asia/Shanghai:20260302T080000\r\n"));
  assert.ok(unfolded.includes("DTEND;TZID=Asia/Shanghai:20260302T094000\r\n"));
  assert.ok(unfolded.includes("DTSTART;TZID=Asia/Shanghai:20260309T080000\r\n"));
  assert.ok(unfolded.includes("TRIGGER:-PT20M\r\n"));

  // Check timed exam + all-day exam (year rollover 20261231 -> 20270101) + exam VALARMs (-P1D & -PT1H)
  assert.ok(unfolded.includes("SUMMARY:【考试】编译原理（期末）\r\n"));
  assert.ok(unfolded.includes("DTSTART;TZID=Asia/Shanghai:20260620T090000\r\n"));
  assert.ok(unfolded.includes("DTEND;TZID=Asia/Shanghai:20260620T110000\r\n"));
  assert.ok(unfolded.includes("LOCATION:弘毅楼A201 座号12\r\n"));
  assert.ok(unfolded.includes("SUMMARY:【考试】操作系统实验（上机考查）\r\n"));
  assert.ok(unfolded.includes("DTSTART;VALUE=DATE:20261231\r\n"));
  assert.ok(unfolded.includes("DTEND;VALUE=DATE:20270101\r\n"));
  assert.ok(unfolded.includes("TRIGGER:-P1D\r\n"));
  assert.ok(unfolded.includes("TRIGGER:-PT1H\r\n"));

  // Check If-None-Match -> 304 Not Modified (both exact & weak W/ ETag)
  const notModRes = await worker.fetch(
    new Request(rot.urls.all, { headers: { "If-None-Match": snapMeta1.etag } }),
    env,
  );
  assert.equal(notModRes.status, 304);
  assert.equal(notModRes.headers.get("etag"), snapMeta1.etag);
  assert.equal(notModRes.headers.get("cache-control"), "private, max-age=300");
  assert.equal(await notModRes.text(), "");

  const weakNotMod = await worker.fetch(
    new Request(rot.urls.all, { headers: { "If-None-Match": `W/${snapMeta1.etag}` } }),
    env,
  );
  assert.equal(weakNotMod.status, 304);

  // Check HEAD request (200 with empty body + matching Content-Length & ETag; 304 with If-None-Match; 404 bad token)
  const headRes = await worker.fetch(new Request(rot.urls.all, { method: "HEAD" }), env);
  assert.equal(headRes.status, 200);
  assert.equal(headRes.headers.get("content-type"), "text/calendar; charset=utf-8");
  assert.equal(headRes.headers.get("etag"), snapMeta1.etag);
  assert.equal(headRes.headers.get("cache-control"), "private, max-age=300");
  assert.equal(
    Number(headRes.headers.get("content-length")),
    encoder.encode(icsRaw).byteLength,
  );
  assert.equal(await headRes.text(), "");

  const headBad = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/cl_cal_bad.ics", { method: "HEAD" }),
    env,
  );
  assert.equal(headBad.status, 404);
  assert.equal(await headBad.text(), "");

  // Query param: include=classes & lead=45, lead=0, lead=999 (clamped to 120)
  const classesOnlyRes = await worker.fetch(
    new Request(`${rot.urls.classes}&lead=45`),
    env,
  );
  assert.equal(classesOnlyRes.status, 200);
  assert.notEqual(classesOnlyRes.headers.get("etag"), snapMeta1.etag);
  const classesIcs = unfoldIcs(await classesOnlyRes.text());
  assert.equal((classesIcs.match(/BEGIN:VEVENT\r\n/g) || []).length, 3);
  assert.equal(classesIcs.includes("【考试】"), false);
  assert.ok(classesIcs.includes("TRIGGER:-PT45M\r\n"));
  assert.equal(classesIcs.includes("TRIGGER:-PT20M\r\n"), false);

  const leadZeroIcs = unfoldIcs(
    await (await worker.fetch(new Request(`${rot.urls.classes}&lead=0`), env)).text(),
  );
  assert.ok(leadZeroIcs.includes("TRIGGER:-PT0M\r\n"));

  const leadClampedIcs = unfoldIcs(
    await (await worker.fetch(new Request(`${rot.urls.classes}&lead=999`), env)).text(),
  );
  assert.ok(leadClampedIcs.includes("TRIGGER:-PT120M\r\n"));

  // Query param: include=exams & alarms=0
  const examsNoAlarmRes = await worker.fetch(
    new Request(`${rot.urls.exams}&alarms=0`),
    env,
  );
  assert.equal(examsNoAlarmRes.status, 200);
  const examsIcs = unfoldIcs(await examsNoAlarmRes.text());
  assert.equal((examsIcs.match(/BEGIN:VEVENT\r\n/g) || []).length, 2);
  assert.equal(examsIcs.includes("BEGIN:VALARM"), false);
  assert.equal(examsIcs.includes("SUMMARY:编译原理\r\n"), false);
  assert.ok(examsIcs.includes("SUMMARY:【考试】编译原理（期末）\r\n"));

  assert.equal(harness.getScheduledAlarm(), null);
});

test("WebCAL automatically merges monitor:exams latestItems (updated rooms/seats & new exams) into .ics", async () => {
  let virtualNow = 1_782_000_000_000;
  let portalExamRows = [
    {
      xnm: "2025",
      xqm: "12", // -> 2025-2026-2
      kcmc: "编译原理",
      ksccmc: "期末",
      kssj: "2026-06-20(09:00-11:00)",
      cdxqmc: "崂山校区",
      cdmc: "弘毅楼B308",
      zwh: "28",
    },
    {
      xnm: "2025",
      xqm: "12",
      kcmc: "计算机网络",
      kssj: "2026-06-25(14:30-16:30)",
      cdxqmc: "崂山校区",
      cdmc: "信息楼D102",
      zwh: "07",
    },
  ];

  let portalFetchCount = 0;
  const env = {
    COURSELENS_API_KEY: "merge-monitor-key",
    PORTAL_URL: "https://jwglxt.qust.edu.cn/jwglxt",
    PORTAL_USERNAME: "20240001",
    PORTAL_COOKIES: "JSESSIONID=MONITOR_OK",
    __NOW_FN: () => virtualNow,
    __FETCH_IMPL: async (input) => {
      portalFetchCount += 1;
      const u = new URL(typeof input === "string" ? input : input.url);
      if (u.pathname.includes("index_cxYhxxIndex.html")) {
        return new Response('<div class="infoContentTitle">测试同学-20240001</div>', {
          status: 200,
          headers: { "Content-Type": "text/html; charset=utf-8" },
        });
      }
      if (u.pathname.includes("kscx_cxXsksxxIndex.html")) {
        return new Response(JSON.stringify({ items: portalExamRows }), {
          status: 200,
          headers: { "Content-Type": "application/json; charset=utf-8" },
        });
      }
      return new Response("not found", { status: 404 });
    },
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer merge-monitor-key",
    "Content-Type": "application/json",
  };

  // 1. Mint token & upload snapshot where 编译原理 has NO room/seat yet
  const rot = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/calendar/token/rotate", {
        method: "POST",
        headers: authHdr,
      }),
      env,
    )
  ).json();

  const initialSnap = sampleSnapshotPayload({
    entries: [],
    exams: [
      {
        name: "编译原理",
        examName: "期末",
        termId: "2025-2026-2",
        time: "2026-06-20",
        examDate: "2026-06-20",
        startTime: "",
        endTime: "",
        location: "",
        seat: "",
      },
    ],
  });
  const snapBefore = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/calendar/snapshot", {
        method: "PUT",
        headers: authHdr,
        body: JSON.stringify(initialSnap),
      }),
      env,
    )
  ).json();
  assert.equal(snapBefore.examCount, 1);
  assert.equal(snapBefore.mergedMonitorExamCount, 0);

  const icsBefore = unfoldIcs(await (await worker.fetch(new Request(rot.urls.exams), env)).text());
  assert.ok(icsBefore.includes("DTSTART;VALUE=DATE:20260620\r\n"));
  const expectedUid = examEventUid(
    { termId: "2025-2026-2", name: "编译原理", examName: "期末" },
    "20260620",
  );
  assert.ok(icsBefore.includes(`UID:${expectedUid}\r\n`));

  // 2. Run manual exam monitor check -> persists full objects into monitor.exams.latestItems
  const checkRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/monitor/check", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ kind: "exams" }),
    }),
    env,
  );
  assert.equal(checkRes.status, 200);
  const storedMonitor = harness.backingMap.get("v1:monitor");
  assert.equal(storedMonitor.exams.latestItems.length, 2);

  // Evict DO to confirm monitor.exams.latestItems + calendar config/snapshot survive cold restart
  harness.evictAndRecreateVault();

  // 3. Calendar pull triggers ZERO portal fetches and automatically merges updated room/seat + new exam!
  const fetchesBeforePull = portalFetchCount;
  const mergedRes = await worker.fetch(new Request(rot.urls.exams), env);
  assert.equal(mergedRes.status, 200);
  assert.equal(portalFetchCount, fetchesBeforePull, "Calendar pull must trigger ZERO portal fetches");
  assert.equal(harness.getScheduledAlarm(), null, "Calendar pull must trigger ZERO DO alarms");

  const mergedEtag = mergedRes.headers.get("etag");
  assert.notEqual(mergedEtag, snapBefore.etag, "ETag must change when monitor exams update feed");

  const icsAfter = unfoldIcs(await mergedRes.text());
  // Upgraded 编译原理 from all-day to timed + updated room & seat while preserving deterministic UID!
  assert.ok(icsAfter.includes(`UID:${expectedUid}\r\n`));
  assert.ok(icsAfter.includes("DTSTART;TZID=Asia/Shanghai:20260620T090000\r\n"));
  assert.ok(icsAfter.includes("DTEND;TZID=Asia/Shanghai:20260620T110000\r\n"));
  assert.ok(icsAfter.includes("LOCATION:崂山校区 弘毅楼B308 座号28\r\n"));

  // Newly detected 计算机网络 exam automatically appears in .ics!
  assert.ok(icsAfter.includes("SUMMARY:【考试】计算机网络\r\n"));
  assert.ok(icsAfter.includes("DTSTART;TZID=Asia/Shanghai:20260625T143000\r\n"));
  assert.ok(icsAfter.includes("DTEND;TZID=Asia/Shanghai:20260625T163000\r\n"));
  assert.ok(icsAfter.includes("LOCATION:崂山校区 信息楼D102 座号07\r\n"));

  // Config reflects mergedMonitorExamCount = 2
  const cfgAfter = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/calendar/config", { headers: authHdr }),
      env,
    )
  ).json();
  assert.equal(cfgAfter.examCount, 1);
  assert.equal(cfgAfter.mergedMonitorExamCount, 2);
  assert.equal(cfgAfter.etag, mergedEtag);

  // 4. Subsequent NO_CHANGE monitor check keeps ETag unchanged -> If-None-Match still gets 304!
  virtualNow += 3_600_000;
  await worker.fetch(
    new Request("https://worker.example.dev/v1/monitor/check", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ kind: "exams" }),
    }),
    env,
  );
  const notModAfterNoChange = await worker.fetch(
    new Request(rot.urls.exams, { headers: { "If-None-Match": mergedEtag } }),
    env,
  );
  assert.equal(notModAfterNoChange.status, 304);
});

test("WebCAL respects defaultAlarmsEnabled: false by default while honoring ?alarms=1 and ?lead=0 overrides", async () => {
  const virtualNow = 1_783_000_000_000;
  const env = {
    COURSELENS_API_KEY: "alarms-default-key",
    PORTAL_URL: "https://jwglxt.qust.edu.cn/jwglxt",
    PORTAL_PASSWORD: "COOKIE_ONLY",
    __NOW_FN: () => virtualNow,
    __FETCH_IMPL: async () => {
      throw new Error("No upstream portal fetch allowed during WebCAL alarm tests");
    },
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer alarms-default-key",
    "Content-Type": "application/json",
  };

  // Mint token
  const rot = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/calendar/token/rotate", {
        method: "POST",
        headers: authHdr,
      }),
      env,
    )
  ).json();

  // Reject non-boolean defaultAlarmsEnabled
  const badBoolRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/snapshot", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify(sampleSnapshotPayload({ defaultAlarmsEnabled: "false" })),
    }),
    env,
  );
  assert.equal(badBoolRes.status, 400);

  // Upload snapshot with defaultAlarmsEnabled: false and defaultAlarmMinutes: 15
  const putDisabledRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/snapshot", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify(
        sampleSnapshotPayload({
          defaultAlarmsEnabled: false,
          defaultAlarmMinutes: 15,
        }),
      ),
    }),
    env,
  );
  assert.equal(putDisabledRes.status, 200);
  const disabledMeta = await putDisabledRes.json();

  // Config ETag must match default feed ETag when defaultAlarmsEnabled is false
  const cfgDisabled = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/calendar/config", { headers: authHdr }),
      env,
    )
  ).json();
  assert.equal(cfgDisabled.etag, disabledMeta.etag);

  // Default pull (no ?alarms=) omits ALL VALARM blocks (classes & exams)
  const defaultFeedRes = await worker.fetch(new Request(rot.urls.all), env);
  assert.equal(defaultFeedRes.status, 200);
  assert.equal(defaultFeedRes.headers.get("etag"), disabledMeta.etag);
  const defaultIcs = unfoldIcs(await defaultFeedRes.text());
  assert.equal((defaultIcs.match(/BEGIN:VEVENT\r\n/g) || []).length, 5);
  assert.equal(defaultIcs.includes("BEGIN:VALARM"), false);

  // If-None-Match with PUT/config ETag returns 304 Not Modified
  const notModDefault = await worker.fetch(
    new Request(rot.urls.all, { headers: { "If-None-Match": disabledMeta.etag } }),
    env,
  );
  assert.equal(notModDefault.status, 304);

  // Explicit ?alarms=1 overrides defaultAlarmsEnabled: false back ON with defaultAlarmMinutes=15
  const overrideOnRes = await worker.fetch(new Request(`${rot.urls.all}?alarms=1`), env);
  assert.equal(overrideOnRes.status, 200);
  assert.notEqual(overrideOnRes.headers.get("etag"), disabledMeta.etag);
  const overrideOnIcs = unfoldIcs(await overrideOnRes.text());
  assert.ok(overrideOnIcs.includes("BEGIN:VALARM\r\n"));
  assert.ok(overrideOnIcs.includes("TRIGGER:-PT15M\r\n"));
  assert.ok(overrideOnIcs.includes("TRIGGER:-P1D\r\n"));
  assert.ok(overrideOnIcs.includes("TRIGGER:-PT1H\r\n"));

  // Explicit ?alarms=1&lead=0 emits TRIGGER:-PT0M
  const overrideLeadZeroIcs = unfoldIcs(
    await (await worker.fetch(new Request(`${rot.urls.classes}&alarms=1&lead=0`), env)).text(),
  );
  assert.ok(overrideLeadZeroIcs.includes("TRIGGER:-PT0M\r\n"));

  // Explicit ?alarms=0 omits VALARM and matches disabled default ETag
  const explicitOffRes = await worker.fetch(new Request(`${rot.urls.all}?alarms=0`), env);
  assert.equal(explicitOffRes.status, 200);
  assert.equal(explicitOffRes.headers.get("etag"), disabledMeta.etag);
  assert.equal(unfoldIcs(await explicitOffRes.text()).includes("BEGIN:VALARM"), false);

  // Backward compatibility: omitting defaultAlarmsEnabled defaults to true (emits VALARM)
  const legacyPayload = sampleSnapshotPayload({ defaultAlarmMinutes: 10 });
  delete legacyPayload.defaultAlarmsEnabled;
  const putLegacyRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/snapshot", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify(legacyPayload),
    }),
    env,
  );
  assert.equal(putLegacyRes.status, 200);
  const legacyIcs = unfoldIcs(await (await worker.fetch(new Request(rot.urls.all), env)).text());
  assert.ok(legacyIcs.includes("TRIGGER:-PT10M\r\n"));
  assert.ok(legacyIcs.includes("TRIGGER:-P1D\r\n"));
});
