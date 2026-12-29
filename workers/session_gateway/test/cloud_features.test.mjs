import assert from "node:assert/strict";
import crypto from "node:crypto";
import http from "node:http";
import test from "node:test";

import worker, { PortalSessionVault } from "../src/index.js";
import { bytesToBase64, safeJsonParse } from "../src/protocol.js";

function createDurableObjectHarness(envRef) {
  const backingMap = new Map();
  let scheduledAlarmMs = null;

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
    getVault: () => activeVault,
    evictAndRecreateVault: () => {
      activeVault = new PortalSessionVault({ storage }, envRef);
      return activeVault;
    },
  };
}

async function startLocalMockServer(handler) {
  const server = http.createServer(handler);
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const addr = server.address();
  return {
    origin: `http://127.0.0.1:${addr.port}`,
    port: addr.port,
    close: () =>
      new Promise((resolve) => {
        if (typeof server.closeAllConnections === "function") {
          server.closeAllConnections();
        }
        server.close(resolve);
      }),
  };
}

function readReqBody(req) {
  return new Promise((resolve) => {
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
  });
}

test("Cloud Task Center defaults ALL periodic tasks OFF, preserves lazy keep-alive, and supports task list/detail/monitors", async (t) => {
  let gradeHitCount = 0;
  let examHitCount = 0;
  let loginSeedHits = 0;
  let publishedGrades = [
    { xnm: "2025", xqm: "3", kch: "CS101", kcmc: "程序设计基础", cj: "91", jd: "4.1", xf: "4.0" },
  ];
  let publishedExams = [
    {
      xnm: "2025",
      xqm: "3",
      kcmc: "高等数学A",
      kssj: "2026-01-12(09:00-11:00)",
      cdxqmc: "崂山校区",
      cdmc: "弘毅楼A201",
      zwh: "15",
    },
  ];
  const webhookDelivered = [];

  const mockServer = await startLocalMockServer(async (req, res) => {
    const u = new URL(req.url, "http://127.0.0.1");
    const cookieHdr = req.headers.cookie || "";

    if (u.pathname === "/webhook/generic" && req.method === "POST") {
      const raw = await readReqBody(req);
      webhookDelivered.push({
        sig: req.headers["x-courselens-signature"] || "",
        ts: req.headers["x-courselens-timestamp"] || "",
        raw,
        json: JSON.parse(raw),
      });
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end('{"ok":true}');
      return;
    }

    if (u.pathname === "/jwglxt/xtgl/index_cxYhxxIndex.html") {
      loginSeedHits += 1;
      if (!cookieHdr.includes("JSESSIONID=VALID_LAZY")) {
        res.writeHead(901);
        res.end("sessionOut");
        return;
      }
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<div class="infoContentTitle">陈同学-20240088</div>');
      return;
    }

    if (u.pathname === "/jwglxt/cjcx/cjcx_cxXsgrcj.html") {
      gradeHitCount += 1;
      if (!cookieHdr.includes("JSESSIONID=VALID_LAZY")) {
        res.writeHead(901);
        res.end("sessionOut");
        return;
      }
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(JSON.stringify({ items: publishedGrades }));
      return;
    }

    if (u.pathname === "/jwglxt/kwgl/kscx_cxXsksxxIndex.html") {
      examHitCount += 1;
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(JSON.stringify({ items: publishedExams }));
      return;
    }

    res.writeHead(404);
    res.end("not found");
  });
  t.after(() => mockServer.close());

  let virtualNow = 1_780_000_000_000;
  const env = {
    COURSELENS_API_KEY: "task-center-key",
    PORTAL_URL: `${mockServer.origin}/jwglxt`,
    PORTAL_USERNAME: "20240088",
    PORTAL_COOKIES: "JSESSIONID=VALID_LAZY",
    ALLOWED_HOSTS: `${mockServer.origin}`,
    __ALLOW_LOOPBACK_FOR_TEST: true,
    __NOW_FN: () => virtualNow,
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer task-center-key",
    "Content-Type": "application/json",
  };

  // 1. Inspect initial GET /v1/tasks -> ALL tasks must be disabled by default and zero alarm scheduled
  const initListRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/tasks", { headers: authHdr }),
    env,
  );
  assert.equal(initListRes.status, 200);
  const initList = await initListRes.json();
  assert.equal(initList.activeTaskCount, 0);
  assert.equal(initList.nextAlarmAt, null);
  assert.equal(harness.getScheduledAlarm(), null);
  for (const tk of initList.tasks) {
    assert.equal(tk.enabled, false, `Task ${tk.taskId} must default to OFF`);
    assert.equal(tk.status, "DISABLED");
  }

  // 2. Lazy re-authentication on /v1/proxy works seamlessly while ALL cloud tasks are OFF!
  const lazyProxyRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/proxy", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({
        method: "POST",
        url: `${mockServer.origin}/jwglxt/cjcx/cjcx_cxXsgrcj.html`,
        bodyBase64: bytesToBase64(new TextEncoder().encode("xnm=2025&xqm=3")),
      }),
    }),
    env,
  );
  assert.equal(lazyProxyRes.status, 200);
  assert.ok(loginSeedHits >= 1);
  assert.equal(harness.getScheduledAlarm(), null, "Lazy proxy must keep zero alarms when tasks are OFF");

  // 3. Configure HMAC-signed Generic Webhook and verify secret encryption + URL masking
  const putWh = await worker.fetch(
    new Request("https://worker.example.dev/v1/webhook", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        url: `${mockServer.origin}/webhook/generic`,
        provider: "generic",
        secret: "hmac_super_secret_999",
      }),
    }),
    env,
  );
  assert.equal(putWh.status, 200);
  const whInfo = await putWh.json();
  assert.equal(whInfo.configured, true);
  assert.equal(whInfo.hasSecret, true);
  const rawStorageDump = JSON.stringify(Array.from(harness.backingMap.entries()));
  assert.equal(rawStorageDump.includes("hmac_super_secret_999"), false, "Webhook secret must be encrypted at rest");

  // 4. Enable ONLY `monitor:grades` via PATCH /v1/tasks/monitor:grades (keep `monitor:exams` OFF)
  const enableGradesRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/tasks/monitor%3Agrades", {
      method: "PATCH",
      headers: authHdr,
      body: JSON.stringify({ enabled: true, intervalSec: 600 }),
    }),
    env,
  );
  assert.equal(enableGradesRes.status, 200);
  const enabledDetail = await enableGradesRes.json();
  assert.equal(enabledDetail.enabled, true);
  assert.equal(enabledDetail.intervalSec, 600);
  assert.equal(harness.getScheduledAlarm(), virtualNow + 600_000);

  // 5. First alarm run -> silent baseline initialization (0 webhook alerts, 0 exam hits because exams is OFF!)
  const examHitsBefore = examHitCount;
  virtualNow += 600_000;
  await harness.getVault().alarm();
  assert.equal(examHitCount, examHitsBefore, "Disabled monitor:exams must never be queried");
  assert.equal(webhookDelivered.length, 0, "First baseline initialization must not spam Webhook");

  const detailAfterBase = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/tasks/monitor:grades", { headers: authHdr }),
      env,
    )
  ).json();
  assert.equal(detailAfterBase.metrics.baselineInitialized, true);
  assert.equal(detailAfterBase.metrics.trackedItemCount, 1);
  assert.equal(detailAfterBase.logs[0].status, "BASELINE_INIT");

  // 6. Publish a new grade and fire second alarm -> detects diff, records recentChanges, sends HMAC Webhook!
  publishedGrades.push({
    xnm: "2025",
    xqm: "3",
    kch: "CS202",
    kcmc: "计算机组成原理",
    cj: "95",
    jd: "4.5",
    xf: "3.5",
  });
  virtualNow += 600_000;
  await harness.getVault().alarm();
  assert.equal(webhookDelivered.length, 1);
  assert.equal(webhookDelivered[0].json.event, "grade_change");
  assert.match(webhookDelivered[0].json.body, /计算机组成原理/);
  const expectedHmac = crypto
    .createHmac("sha256", "hmac_super_secret_999")
    .update(`${webhookDelivered[0].ts}.${webhookDelivered[0].raw}`)
    .digest("hex");
  assert.equal(webhookDelivered[0].sig, `sha256=${expectedHmac}`);

  const detailAfterChange = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/tasks/monitor:grades", { headers: authHdr }),
      env,
    )
  ).json();
  assert.equal(detailAfterChange.metrics.changeCount, 1);
  assert.equal(detailAfterChange.recentChanges.length, 1);
  assert.equal(detailAfterChange.recentChanges[0].courseName, "计算机组成原理");
  assert.equal(detailAfterChange.logs[0].status, "CHANGED");

  // 7. PATCH /v1/monitor scopes intervalSec to targeted monitor and honors top-level resetBaseline
  const scopedPatch = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/monitor", {
        method: "PATCH",
        headers: authHdr,
        body: JSON.stringify({ gradesEnabled: true, intervalSec: 900 }),
      }),
      env,
    )
  ).json();
  assert.equal(scopedPatch.grades.intervalSec, 900);
  assert.equal(scopedPatch.exams.intervalSec, 3600, "Targeted gradesEnabled must not overwrite exams.intervalSec");

  const resetPatch = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/monitor", {
        method: "PATCH",
        headers: authHdr,
        body: JSON.stringify({ resetBaseline: true }),
      }),
      env,
    )
  ).json();
  assert.equal(resetPatch.grades.baselineInitialized, false, "Top-level resetBaseline must clear grades baseline");

  // 8. Turn `monitor:grades` switch back OFF -> pending alarm must be immediately deleted!
  await worker.fetch(
    new Request("https://worker.example.dev/v1/tasks/monitor:grades", {
      method: "PATCH",
      headers: authHdr,
      body: JSON.stringify({ enabled: false }),
    }),
    env,
  );
  assert.equal(harness.getScheduledAlarm(), null, "Disabling last active task must deleteAlarm()");
});

test("Dynamic Cookie Push (POST /v1/session/cookies) and COOKIE_ONLY sentinel work without static credentials and enforce HostPolicy", async (t) => {
  const mockPortal = await startLocalMockServer((req, res) => {
    const u = new URL(req.url, "http://127.0.0.1");
    const cookieHdr = req.headers.cookie || "";
    if (u.pathname === "/jwglxt/xtgl/index_cxYhxxIndex.html") {
      if (cookieHdr.includes("JSESSIONID=QR_SSO_SESSION_777")) {
        res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
        res.end('<div class="infoContentTitle">扫码同学-20250999</div><p>学院：信息学院</p>');
        return;
      }
      res.writeHead(901);
      res.end("sessionOut");
      return;
    }
    res.writeHead(200);
    res.end("ok");
  });
  t.after(() => mockPortal.close());

  // Notice: PORTAL_PASSWORD="COOKIE_ONLY" sentinel must be treated as empty (zero password auth attempts)
  const env = {
    COURSELENS_API_KEY: "dynamic-cookie-key",
    PORTAL_URL: `${mockPortal.origin}/jwglxt`,
    PORTAL_USERNAME: "20250999",
    PORTAL_PASSWORD: "COOKIE_ONLY",
    __ALLOW_LOOPBACK_FOR_TEST: true,
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer dynamic-cookie-key",
    "Content-Type": "application/json",
  };

  // 1. Before cookie push, GET /v1/session returns clear 401 SESSION_EXPIRED guidance (not 500 crash)
  const preSession = await worker.fetch(
    new Request("https://worker.example.dev/v1/session", { headers: authHdr }),
    env,
  );
  assert.equal(preSession.status, 401);
  assert.equal((await preSession.json()).status, "SESSION_EXPIRED");

  // 2. Untrusted portalUrl injection is blocked by HostPolicy (403 UNTRUSTED_URL)
  const evilPush = await worker.fetch(
    new Request("https://worker.example.dev/v1/session/cookies", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({
        portalUrl: "https://evil.attacker.example/jwglxt",
        cookies: "JSESSIONID=QR_SSO_SESSION_777",
      }),
    }),
    env,
  );
  assert.equal(evilPush.status, 403);

  // 3. Valid cookie push establishes session, encrypts cookies at rest, and survives DO eviction
  const okPush = await worker.fetch(
    new Request("https://worker.example.dev/v1/session/cookies", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({
        cookies: "JSESSIONID=QR_SSO_SESSION_777; route=node2",
      }),
    }),
    env,
  );
  assert.equal(okPush.status, 200);
  const pushJson = await okPush.json();
  assert.equal(pushJson.authenticated, true);
  assert.equal(pushJson.alive, true);
  assert.equal(pushJson.studentInfo.name, "扫码同学");
  assert.equal(pushJson.injectedCookieCount, 2);

  const rawDump = JSON.stringify(Array.from(harness.backingMap.entries()));
  assert.equal(rawDump.includes("QR_SSO_SESSION_777"), false, "Injected cookie must be encrypted at rest");

  harness.evictAndRecreateVault();
  const postEvict = await worker.fetch(
    new Request("https://worker.example.dev/v1/session", { headers: authHdr }),
    env,
  );
  assert.equal(postEvict.status, 200);
  assert.equal((await postEvict.json()).studentInfo.studentId, "20250999");
});

test("Cloud Unattended Grab Engine enforces Redline #2 & #3, conflict fallback, and SCHEDULED 15s pre-warm", async (t) => {
  let selectSubmitHits = 0;
  let chosenVerifyHits = 0;
  let indexScopeHits = 0;
  let modeBehavior = "no_capacity"; // "no_capacity" -> "conflict_first_succeed_second" -> "timeout"
  const barkAlerts = [];

  const mockPortal = await startLocalMockServer(async (req, res) => {
    const u = new URL(req.url, "http://127.0.0.1");
    const bodyText = await readReqBody(req);

    if (u.pathname === "/bark/devkey123" && req.method === "POST") {
      barkAlerts.push(JSON.parse(bodyText));
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end('{"code":200}');
      return;
    }

    if (u.pathname === "/jwglxt/xtgl/index_cxYhxxIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<div class="infoContentTitle">抢课测试-20240001</div>');
      return;
    }

    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbIndex.html") {
      indexScopeHits += 1;
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end(`
        <html><body>
          <input type="hidden" id="xkxnm" name="xkxnm" value="2025" />
          <input type="hidden" id="xkxqm" name="xkxqm" value="3" />
          <input type="hidden" id="firstKklxdm" value="01" />
          <input type="hidden" id="firstXkkzId" value="ROUND_1" />
          <input type="hidden" id="firstNjdmId" value="2024" />
          <input type="hidden" id="firstZyhId" value="CS01" />
          <input type="hidden" id="firstKklxmc" value="主修课程" />
        </body></html>
      `);
      return;
    }

    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbDisplay.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<input type="hidden" name="rlkz" value="1" />');
      return;
    }

    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html") {
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          tmpList: [
            { kch_id: "MATH101", kcmc: "高等数学A", xf: "5.0" },
            { kch_id: "PE101", kcmc: "体育篮球", xf: "1.0" },
          ],
        }),
      );
      return;
    }

    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html") {
      const params = new URLSearchParams(bodyText);
      const kch = params.get("kch_id");
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      if (kch === "MATH101") {
        res.end(
          JSON.stringify({
            tmpList: [
              { do_jxb_id: "JXB_CONFLICT", jxb_id: "JXB_CONFLICT", jxbmc: "高数01班", jsxm: "张老师", jxbrl: 60, yxzrs: 60 },
              { do_jxb_id: "JXB_BACKUP_OK", jxb_id: "JXB_BACKUP_OK", jxbmc: "高数02班", jsxm: "李老师", jxbrl: 60, yxzrs: 59 },
            ],
          }),
        );
      } else {
        res.end(
          JSON.stringify({
            tmpList: [
              { do_jxb_id: "JXB_PE_TIMEOUT", jxb_id: "JXB_PE_TIMEOUT", jxbmc: "篮球01班", jsxm: "王老师", jxbrl: 30, yxzrs: 29 },
            ],
          }),
        );
      }
      return;
    }

    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html" && req.method === "POST") {
      selectSubmitHits += 1;
      const params = new URLSearchParams(bodyText);
      const jxbIds = params.get("jxb_ids");
      if (modeBehavior === "timeout") {
        // Hang past __UPSTREAM_TIMEOUT_MS (60ms) to trigger Redline #3 RESULT_UNKNOWN!
        setTimeout(() => {
          res.writeHead(200, { "Content-Type": "application/json" });
          res.end('{"flag":"1"}');
        }, 250);
        return;
      }
      if (modeBehavior === "no_capacity") {
        res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
        res.end('{"flag":"0","msg":"该教学班已无余量"}');
        return;
      }
      if (jxbIds === "JXB_CONFLICT") {
        res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
        res.end('{"flag":"0","msg":"上课时间与其他已选课程冲突"}');
        return;
      }
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end('{"flag":"1"}');
      return;
    }

    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html") {
      chosenVerifyHits += 1;
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      // Return empty chosen list so 4 consecutive confirmations trip circuit breaker!
      res.end(JSON.stringify({ tmpList: [] }));
      return;
    }

    res.writeHead(404);
    res.end("not found");
  });
  t.after(() => mockPortal.close());

  let virtualNow = 1_790_000_000_000;
  const env = {
    COURSELENS_API_KEY: "grab-key",
    GRAB_ENABLED: "true",
    PORTAL_URL: `${mockPortal.origin}/jwglxt`,
    PORTAL_USERNAME: "20240001",
    PORTAL_COOKIES: "JSESSIONID=GRAB_SID",
    __ALLOW_LOOPBACK_FOR_TEST: true,
    __UPSTREAM_TIMEOUT_MS: 60,
    __NOW_FN: () => virtualNow,
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer grab-key",
    "Content-Type": "application/json",
  };

  await worker.fetch(
    new Request("https://worker.example.dev/v1/webhook", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({ url: `${mockPortal.origin}/bark/devkey123`, provider: "bark" }),
    }),
    env,
  );

  // 1. Upload queue via PUT /v1/grab/queue -> ZERO write requests dispatched!
  const putQueueRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/queue", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        pollIntervalSec: 3,
        tasks: [
          {
            id: "math",
            name: "高等数学志愿组",
            mode: "IMMEDIATE",
            targets: [
              { id: "m1", courseCode: "MATH101", teachingClassId: "JXB_CONFLICT", priority: 1 },
              { id: "m2", courseCode: "MATH101", teachingClassId: "JXB_BACKUP_OK", priority: 2 },
            ],
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(putQueueRes.status, 200);
  assert.equal(selectSubmitHits, 0, "Uploading queue must dispatch ZERO selection POSTs");
  assert.equal(harness.getScheduledAlarm(), null);

  // 2. Starting grab WITHOUT `confirmed: true` is strictly blocked with 400 VALIDATION_FAILED (Redline #2)
  const unconfirmedStart = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/start", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({}),
    }),
    env,
  );
  assert.equal(unconfirmedStart.status, 400);
  assert.equal(selectSubmitHits, 0);

  // 3. Confirmed start: tick 1 gets NO_CAPACITY on m1 -> schedules alarm at +3s
  const startRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/start", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ confirmed: true }),
    }),
    env,
  );
  assert.equal(startRes.status, 200);
  const snap1 = await startRes.json();
  assert.equal(snap1.running, true);
  assert.equal(snap1.tasks[0].targets[0].outcome, "NO_CAPACITY");
  assert.equal(harness.getScheduledAlarm(), virtualNow + 3000);

  // 4. Tick 2: m1 returns CONFLICT -> Tick 3 automatically falls back to m2 and SUCCEEDS + pushes Bark Webhook!
  modeBehavior = "conflict_first_succeed_second";
  virtualNow += 3000;
  await harness.getVault().alarm();
  const detailMid = await (
    await worker.fetch(new Request("https://worker.example.dev/v1/tasks/grab:math", { headers: authHdr }), env)
  ).json();
  assert.equal(detailMid.targets[0].outcome, "CONFLICT");

  virtualNow += 3000;
  await harness.getVault().alarm();
  const detailWon = await (
    await worker.fetch(new Request("https://worker.example.dev/v1/tasks/grab:math", { headers: authHdr }), env)
  ).json();
  assert.equal(detailWon.status, "SUCCEEDED");
  assert.equal(detailWon.targets[1].outcome, "SUCCEEDED");
  assert.equal(barkAlerts.length, 1);
  assert.match(barkAlerts[0].title, /云端抢课成功/);
  assert.equal(harness.getScheduledAlarm(), null, "Engine auto-stops and deletes alarm once all tasks succeed");

  // 5. SCHEDULED mode pre-warm + Redline #3 RESULT_UNKNOWN read-only verification & 4-try circuit breaker!
  const targetStartEpochSec = Math.floor(virtualNow / 1000) + 120; // 2 minutes in the future
  const scopesBeforeSchedule = indexScopeHits;
  await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/start", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({
        confirmed: true,
        pollIntervalSec: 2,
        tasks: [
          {
            id: "pe",
            name: "体育定时抢课",
            mode: "SCHEDULED",
            startAtEpochSeconds: targetStartEpochSec,
            targets: [{ id: "p1", courseCode: "PE101", teachingClassId: "JXB_PE_TIMEOUT", priority: 1 }],
          },
        ],
      }),
    }),
    env,
  );
  // Alarm must be scheduled at exact `startAtMs - 15_000` (zero wakeups during the 105s wait!)
  assert.equal(harness.getScheduledAlarm(), targetStartEpochSec * 1000 - 15_000);

  // Advance to T - 15s -> pre-warm runs once, zero selection POSTs yet, next alarm at exact T!
  virtualNow = targetStartEpochSec * 1000 - 15_000;
  const submitsBeforePrewarm = selectSubmitHits;
  await harness.getVault().alarm();
  assert.equal(selectSubmitHits, submitsBeforePrewarm, "Pre-warm must NOT send write selection POST before startAt");
  assert.ok(indexScopeHits > scopesBeforeSchedule, "Pre-warm should warm selection scopes at T - 15s");
  assert.equal(harness.getScheduledAlarm(), targetStartEpochSec * 1000);

  // Advance to T = startAtMs with upstream POST hanging -> RESULT_UNKNOWN -> NEEDS_CONFIRMATION!
  modeBehavior = "timeout";
  virtualNow = targetStartEpochSec * 1000;
  await harness.getVault().alarm();
  assert.equal(selectSubmitHits, submitsBeforePrewarm + 1, "Exactly 1 selection POST sent at T = startAt");

  let peDetail = await (
    await worker.fetch(new Request("https://worker.example.dev/v1/tasks/grab:pe", { headers: authHdr }), env)
  ).json();
  assert.equal(peDetail.status, "NEEDS_CONFIRMATION");
  assert.equal(peDetail.targets[0].outcome, "NEEDS_CONFIRMATION");

  // Next 4 alarms MUST ONLY call read-only chosen list (`chosenVerifyHits`), ZERO new write POSTs, then trip circuit breaker!
  for (let i = 1; i <= 4; i++) {
    virtualNow += 2000;
    await harness.getVault().alarm();
  }
  assert.equal(
    selectSubmitHits,
    submitsBeforePrewarm + 1,
    "Redline #3: ZERO duplicate write POSTs allowed while in NEEDS_CONFIRMATION!",
  );
  assert.equal(chosenVerifyHits, 4);

  peDetail = await (
    await worker.fetch(new Request("https://worker.example.dev/v1/tasks/grab:pe", { headers: authHdr }), env)
  ).json();
  assert.equal(peDetail.status, "STOPPED_ERROR");
  assert.equal(harness.getScheduledAlarm(), null, "Circuit breaker stop must clear alarm");
  assert.equal(barkAlerts.length, 2, "Circuit breaker must dispatch error alert to Bark Webhook");
});

test("Cloud Grab defaults OFF (GRAB_ENABLED=false/unset): blocks /v1/grab*, /v1/tasks/grab:*, skips legacy alarms, preserves manual /v1/selection", async (t) => {
  let manualSelectionHits = 0;
  let grabSubmitHits = 0;

  const mockPortal = await startLocalMockServer(async (req, res) => {
    const u = new URL(req.url, "http://127.0.0.1");
    const bodyText = await readReqBody(req);
    if (u.pathname === "/jwglxt/xtgl/index_cxYhxxIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<div class="infoContentTitle">开关测试-20240002</div>');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html") {
      if (bodyText.includes("manual=1")) {
        manualSelectionHits += 1;
      } else {
        grabSubmitHits += 1;
      }
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(JSON.stringify({ flag: "1", msg: "选课成功" }));
      return;
    }
    res.writeHead(404);
    res.end("not found");
  });
  t.after(() => mockPortal.close());

  let virtualNow = 1_790_000_000_000;
  const env = {
    COURSELENS_API_KEY: "flag-key",
    PORTAL_URL: `${mockPortal.origin}/jwglxt`,
    PORTAL_USERNAME: "20240002",
    PORTAL_COOKIES: "JSESSIONID=FLAG_SID",
    __ALLOW_LOOPBACK_FOR_TEST: true,
    __NOW_FN: () => virtualNow,
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer flag-key",
    "Content-Type": "application/json",
  };

  // Seed legacy running grab state directly in DO storage to simulate upgrading from an older deploy
  await harness.storage.put("v1:grab", {
    running: true,
    stopped: false,
    stopReason: "",
    pollIntervalSec: 2,
    scavengeIntervalSec: 10,
    tasks: [
      {
        id: "legacy",
        name: "遗留抢课任务",
        mode: "IMMEDIATE",
        enabled: true,
        targets: [
          {
            id: "t1",
            courseCode: "MATH101",
            teachingClassId: "JXB1",
            priority: 1,
            outcome: "PENDING",
            attempts: 0,
          },
        ],
      },
    ],
    logs: [],
  });

  // 1. /v1/session omits cloud-grab capability and reports grabEnabled=false & grabRunning=false
  const sessRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/session", { headers: authHdr }),
    env,
  );
  assert.equal(sessRes.status, 200);
  const sessBody = await sessRes.json();
  assert.equal(sessBody.grabEnabled, false);
  assert.equal(sessBody.grabRunning, false);
  assert.equal(sessBody.capabilities.includes("cloud-grab"), false);
  assert.equal(sessBody.activeTaskCount, 0);
  assert.equal(harness.getScheduledAlarm(), null, "Must not schedule DO alarm for legacy grab tasks when GRAB_ENABLED=false");

  // 2. /v1/tasks hides legacy grab:* tasks
  const tasksRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/tasks", { headers: authHdr }),
    env,
  );
  assert.equal(tasksRes.status, 200);
  const tasksBody = await tasksRes.json();
  assert.equal(tasksBody.grabEnabled, false);
  assert.equal(tasksBody.grabRunning, false);
  assert.equal(tasksBody.tasks.some((item) => item.taskId.startsWith("grab:")), false);

  // 3. All /v1/grab* and /v1/tasks/grab:* endpoints return 403 FEATURE_DISABLED
  const blockedReqs = [
    new Request("https://worker.example.dev/v1/grab", { headers: authHdr }),
    new Request("https://worker.example.dev/v1/grab/queue", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({ tasks: [] }),
    }),
    new Request("https://worker.example.dev/v1/grab/start", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ confirmed: true }),
    }),
    new Request("https://worker.example.dev/v1/grab/pause", {
      method: "POST",
      headers: authHdr,
    }),
    new Request("https://worker.example.dev/v1/grab/step", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ confirmed: true }),
    }),
    new Request("https://worker.example.dev/v1/grab", {
      method: "DELETE",
      headers: authHdr,
    }),
    new Request("https://worker.example.dev/v1/tasks/grab:legacy", { headers: authHdr }),
    new Request("https://worker.example.dev/v1/tasks/grab:legacy", {
      method: "PATCH",
      headers: authHdr,
      body: JSON.stringify({ enabled: false }),
    }),
    new Request("https://worker.example.dev/v1/tasks/grab:legacy/run", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ confirmed: true }),
    }),
    new Request("https://worker.example.dev/v1/tasks/grab:legacy", {
      method: "DELETE",
      headers: authHdr,
    }),
  ];
  for (const req of blockedReqs) {
    const res = await worker.fetch(req, env);
    assert.equal(res.status, 403, `Expected 403 for ${req.method} ${req.url}`);
    const body = await res.json();
    assert.equal(body.status, "FEATURE_DISABLED");
  }

  // 4. alarm() ignores legacy grab state and dispatches zero grab submits
  virtualNow += 5000;
  await harness.getVault().alarm();
  assert.equal(grabSubmitHits, 0);
  assert.equal(harness.getScheduledAlarm(), null);

  // 5. Ordinary manual confirmed selection (/v1/selection) remains unaffected
  const manualRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/selection", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({
        confirmed: true,
        method: "POST",
        url: `${mockPortal.origin}/jwglxt/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html`,
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        bodyBase64: Buffer.from("jxb_ids=JXB1&manual=1", "utf8").toString("base64"),
      }),
    }),
    env,
  );
  assert.equal(manualRes.status, 200);
  assert.equal(manualSelectionHits, 1);
  assert.equal(grabSubmitHits, 0);
});

test("safeJsonParse returns parsed JSON or null without throwing", () => {
  assert.deepEqual(safeJsonParse('{"flag":"1"}'), { flag: "1" });
  assert.deepEqual(safeJsonParse("[1,2]"), [1, 2]);
  assert.equal(safeJsonParse("<html>login</html>"), null);
  assert.equal(safeJsonParse(""), null);
  assert.equal(safeJsonParse(null), null);
  assert.equal(safeJsonParse(undefined), null);
});


test("monitor:schedule defaults OFF (lazy keep-alive), detects room/time/drop changes, and auto-refreshes WebCAL + dateOverrides", async (t) => {
  let scheduleHits = 0;
  let publishedKbList = [
    {
      kch_id: "CS301",
      kcmc: "编译原理",
      jxbmc: "计科2401班",
      xm: "周教授",
      xqmc: "崂山校区",
      cdmc: "信息楼A302",
      xqj: "3",
      jcs: "1-2",
      zcd: "1-16周",
    },
    {
      kch_id: "MA201",
      kcmc: "概率论与数理统计",
      jxbmc: "理学院02班",
      xm: "林老师",
      xqmc: "崂山校区",
      cdmc: "弘毅楼B105",
      xqj: "5",
      jcs: "3-4",
      zcd: "1-16周",
    },
  ];
  let publishedSjkList = [
    {
      kch_id: "PR901",
      kcmc: "编译课程设计",
      jsxm: "周教授",
      qsjsz: "17-18周",
      xf: "2.0",
    },
  ];
  const webhookEvents = [];

  const mockServer = await startLocalMockServer(async (req, res) => {
    const u = new URL(req.url, "http://127.0.0.1");
    if (u.pathname === "/webhook" && req.method === "POST") {
      const body = await readReqBody(req);
      webhookEvents.push(JSON.parse(body));
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end('{"ok":true}');
      return;
    }
    if (u.pathname === "/jwglxt/xtgl/index_cxYhxxIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<div class="infoContentTitle">测试生-20240099</div>');
      return;
    }
    if (u.pathname === "/jwglxt/xtgl/index_cxAreaOne.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end(
        '<input type="hidden" id="xnm" name="xnm" value="2025"/>' +
          '<input type="hidden" id="xqm" name="xqm" value="3"/>' +
          '<span id="xlyq">2025-09-01 至 2026-01-18</span>',
      );
      return;
    }
    if (u.pathname === "/jwglxt/kbcx/xskbcx_cxXsgrkb.html") {
      scheduleHits += 1;
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          xsxx: { XNM: "2025", XQM: "3" },
          kbList: publishedKbList,
          sjkList: publishedSjkList,
        }),
      );
      return;
    }
    res.writeHead(404);
    res.end("not found");
  });
  t.after(() => mockServer.close());

  let virtualNow = 1_785_000_000_000;
  const env = {
    COURSELENS_API_KEY: "sched-monitor-key",
    PORTAL_URL: `${mockServer.origin}/jwglxt`,
    PORTAL_USERNAME: "20240099",
    PORTAL_COOKIES: "JSESSIONID=SCHED_OK",
    ALLOWED_HOSTS: `${mockServer.origin}`,
    __ALLOW_LOOPBACK_FOR_TEST: true,
    __NOW_FN: () => virtualNow,
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer sched-monitor-key",
    "Content-Type": "application/json",
  };

  // 1. Default state: monitor:schedule MUST be OFF and zero DO alarm scheduled (lazy keep-alive)
  const monInit = await (
    await worker.fetch(new Request("https://worker.example.dev/v1/monitor", { headers: authHdr }), env)
  ).json();
  assert.equal(monInit.schedule.enabled, false);
  assert.equal(monInit.schedule.taskId, "monitor:schedule");
  assert.equal(harness.getScheduledAlarm(), null);
  assert.equal(scheduleHits, 0);

  // 2. Enable WebCAL token & upload initial snapshot with custom course + holiday/makeup dateOverrides
  const rotRes = await (
    await worker.fetch(
      new Request("https://worker.example.dev/v1/calendar/token/rotate", {
        method: "POST",
        headers: authHdr,
      }),
      env,
    )
  ).json();
  const calToken = rotRes.token;

  const snapPutRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/calendar/snapshot", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        schemaVersion: 1,
        calendarName: "调休与动态同步课表",
        termId: "2025-2026-1",
        semesterStart: "2025-09-01",
        totalWeeks: 20,
        defaultAlarmsEnabled: true,
        defaultAlarmMinutes: 15,
        entries: [
          {
            name: "编译原理",
            teacher: "周教授",
            location: "崂山校区 信息楼A302",
            day: 3,
            startPeriod: 1,
            endPeriod: 2,
            weeks: [1, 2, 3, 4, 5],
            weeksText: "1-5周",
          },
          {
            name: "物理实验自选",
            teacher: "王老师",
            location: "实验楼201",
            day: 2,
            startPeriod: 5,
            endPeriod: 6,
            weeks: [2],
            weeksText: "第2周",
            isCustom: true,
          },
        ],
        exams: [],
        dateOverrides: [
          {
            id: "ovr_nd_1001",
            date: "2025-10-01", // Week 5 Wednesday -> holiday cancelled!
            kind: "holiday",
            label: "国庆节放假",
            enabled: true,
          },
          {
            id: "ovr_nd_1011",
            date: "2025-10-11", // Saturday makes up Week 5 Wednesday!
            kind: "makeup",
            label: "国庆调休补周三课",
            sourceWeek: 5,
            sourceWeekday: 3,
            enabled: true,
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(snapPutRes.status, 200);

  // Verify WebCAL honors holiday cancellation (no 20251001T class) and emits makeup on 20251011T!
  const feedRes1 = await worker.fetch(
    new Request(`https://worker.example.dev/v1/calendar/${calToken}.ics?include=classes`),
    env,
  );
  assert.equal(feedRes1.status, 200);
  const etag1 = feedRes1.headers.get("etag");
  const ics1 = await feedRes1.text();
  assert.equal(ics1.includes("DTSTART;TZID=Asia/Shanghai:20251001T"), false, "Holiday 2025-10-01 must be skipped");
  assert.equal(ics1.includes("DTSTART;TZID=Asia/Shanghai:20251011T080000"), true, "Makeup 2025-10-11 must be emitted");
  assert.match(ics1, /编译原理（调休）/);

  // Configure Webhook
  await worker.fetch(
    new Request("https://worker.example.dev/v1/webhook", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({ url: `${mockServer.origin}/webhook`, provider: "generic" }),
    }),
    env,
  );

  // 3. Enable monitor:schedule -> schedules alarm -> run 1 establishes silent baseline
  await worker.fetch(
    new Request("https://worker.example.dev/v1/tasks/monitor:schedule", {
      method: "PATCH",
      headers: authHdr,
      body: JSON.stringify({ enabled: true, intervalSec: 1200 }),
    }),
    env,
  );
  assert.equal(harness.getScheduledAlarm(), virtualNow + 1_200_000);

  virtualNow += 1_200_000;
  await harness.getVault().alarm();
  assert.equal(webhookEvents.length, 0, "Baseline init must be silent");

  // Run 2 with NO_CHANGE -> ETag must remain stable (304 Not Modified)!
  const feedAfterBase = await worker.fetch(
    new Request(`https://worker.example.dev/v1/calendar/${calToken}.ics?include=classes`),
    env,
  );
  const etagBase = feedAfterBase.headers.get("etag");

  virtualNow += 1_200_000;
  await harness.getVault().alarm();
  const notModifiedRes = await worker.fetch(
    new Request(`https://worker.example.dev/v1/calendar/${calToken}.ics?include=classes`, {
      headers: { "If-None-Match": etagBase },
    }),
    env,
  );
  assert.equal(notModifiedRes.status, 304, "Unchanged schedule run must keep ETag stable for 304");

  // 4. Mutate portal schedule: room change on CS301, drop MA201, add AI402 -> alarm detects UPDATED + REMOVED + ADDED, fires Webhook, and refreshes WebCAL while preserving custom course & dateOverrides!
  publishedKbList = [
    {
      kch_id: "CS301",
      kcmc: "编译原理",
      jxbmc: "计科2401班",
      xm: "周教授",
      xqmc: "崂山校区",
      cdmc: "信息楼B508",
      xqj: "3",
      jcs: "1-2",
      zcd: "1-16周",
    },
    {
      kch_id: "AI402",
      kcmc: "深度学习导论",
      jxbmc: "智能01班",
      xm: "赵教授",
      xqmc: "崂山校区",
      cdmc: "南苑C202",
      xqj: "4",
      jcs: "7-8",
      zcd: "1-16周",
    },
  ];
  virtualNow += 1_200_000;
  await harness.getVault().alarm();

  assert.equal(webhookEvents.length, 1);
  assert.equal(webhookEvents[0].event, "schedule_change");
  assert.match(webhookEvents[0].body, /编译原理/);
  assert.match(webhookEvents[0].body, /概率论与数理统计/);
  assert.match(webhookEvents[0].body, /深度学习导论/);

  const feedUpdated = await worker.fetch(
    new Request(`https://worker.example.dev/v1/calendar/${calToken}.ics?include=classes`),
    env,
  );
  assert.equal(feedUpdated.status, 200);
  assert.notEqual(feedUpdated.headers.get("etag"), etag1);
  const icsUpdated = await feedUpdated.text();
  assert.match(icsUpdated, /信息楼B508/, "Updated room must appear in WebCAL");
  assert.match(icsUpdated, /深度学习导论/, "Newly added course must appear in WebCAL");
  assert.equal(icsUpdated.includes("概率论与数理统计"), false, "Dropped course must be removed from WebCAL");
  assert.match(icsUpdated, /物理实验自选/, "User custom course must be preserved across auto-refresh");
  assert.equal(icsUpdated.includes("DTSTART;TZID=Asia/Shanghai:20251011T080000"), true, "Makeup dateOverride must be preserved across auto-refresh");

  // 5. Disable monitor:schedule -> zero scheduled alarm (back to pure lazy keep-alive!)
  await worker.fetch(
    new Request("https://worker.example.dev/v1/tasks/monitor:schedule", {
      method: "PATCH",
      headers: authHdr,
      body: JSON.stringify({ enabled: false }),
    }),
    env,
  );
  assert.equal(harness.getScheduledAlarm(), null, "Turning monitor:schedule OFF must deleteAlarm()");
});

test("Cloud Grab atomic merge (merge: true + localTasks) preserves cloud-only tasks and never reopens completed enrollments across GET->PUT race", async (t) => {
  let selectSubmitHits = 0;

  const mockPortal = await startLocalMockServer(async (req, res) => {
    const u = new URL(req.url, "http://127.0.0.1");
    const bodyText = await readReqBody(req);
    if (u.pathname === "/jwglxt/xtgl/index_cxYhxxIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<div class="infoContentTitle">竞态保护-20240010</div>');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end(`
        <html><body>
          <input type="hidden" id="firstKklxdm" value="01" />
          <input type="hidden" id="firstXkkzId" value="ROUND_1" />
          <input type="hidden" id="firstNjdmId" value="2024" />
          <input type="hidden" id="firstZyhId" value="CS01" />
          <input type="hidden" id="firstKklxmc" value="主修课程" />
        </body></html>
      `);
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbDisplay.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<input type="hidden" name="rlkz" value="1" />');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html") {
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          tmpList: [
            { kch_id: "MATH101", kcmc: "高等数学", xf: "5.0" },
            { kch_id: "PHYS201", kcmc: "大学物理", xf: "4.0" },
          ],
        }),
      );
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html") {
      const params = new URLSearchParams(bodyText);
      const kch = params.get("kch_id");
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      if (kch === "MATH101") {
        res.end(
          JSON.stringify({
            tmpList: [
              { do_jxb_id: "DO_MATH_1", jxb_id: "JXB_MATH_1", jxbmc: "高数01班", jsxm: "李老师", jxbrl: 60, yxzrs: 50 },
            ],
          }),
        );
      } else {
        res.end(
          JSON.stringify({
            tmpList: [
              { do_jxb_id: "DO_PHYS_1", jxb_id: "JXB_PHYS_1", jxbmc: "物理01班", jsxm: "张老师", jxbrl: 60, yxzrs: 50 },
            ],
          }),
        );
      }
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html" && req.method === "POST") {
      selectSubmitHits += 1;
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end('{"flag":"1","msg":"选课成功"}');
      return;
    }
    res.writeHead(404);
    res.end("not found");
  });
  t.after(() => mockPortal.close());

  let virtualNow = 1_795_000_000_000;
  const env = {
    COURSELENS_API_KEY: "merge-race-key",
    GRAB_ENABLED: "true",
    PORTAL_URL: `${mockPortal.origin}/jwglxt`,
    PORTAL_USERNAME: "20240010",
    PORTAL_COOKIES: "JSESSIONID=MERGE_RACE_SID",
    __ALLOW_LOOPBACK_FOR_TEST: true,
    __NOW_FN: () => virtualNow,
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer merge-race-key",
    "Content-Type": "application/json",
  };

  // 1. Seed cloud with Math + cloud-only Physics (both PENDING initially)
  const seedRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/queue", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        pollIntervalSec: 2,
        tasks: [
          {
            id: "task-MATH101-JXB_MATH_1",
            name: "高等数学",
            mode: "IMMEDIATE",
            targets: [{ id: "m1", courseCode: "MATH101", teachingClassId: "JXB_MATH_1", priority: 1 }],
          },
          {
            id: "task-PHYS201-JXB_PHYS_1",
            name: "大学物理（云端独有）",
            mode: "SCAVENGE",
            targets: [{ id: "p1", courseCode: "PHYS201", teachingClassId: "JXB_PHYS_1", priority: 1 }],
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(seedRes.status, 200);

  // 2. Client snapshots GET /v1/grab while both are PENDING (stale snapshot)
  const staleClientSnap = await (
    await worker.fetch(new Request("https://worker.example.dev/v1/grab", { headers: authHdr }), env)
  ).json();
  assert.equal(staleClientSnap.tasks[0].targets[0].outcome, "PENDING");
  assert.equal(staleClientSnap.tasks[1].targets[0].outcome, "PENDING");

  // 3. Before client writes back, cloud grab runs and SUCCEEDS on both Math and Physics!
  const startRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/start", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ confirmed: true }),
    }),
    env,
  );
  assert.equal(startRes.status, 200);
  const afterRun = await startRes.json();
  assert.equal(selectSubmitHits, 2);
  assert.equal(afterRun.tasks[0].targets[0].outcome, "SUCCEEDED");
  assert.equal(afterRun.tasks[1].targets[0].outcome, "SUCCEEDED");

  // 4. Client now submits stale merge sync (merge: true + localTasks=[Math edited] + stale fallback tasks=[Math(PENDING), Physics(PENDING)])
  const mergeRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/queue", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        merge: true,
        localTasks: [
          {
            id: "task-MATH101-JXB_MATH_1",
            name: "高等数学",
            mode: "SCHEDULED",
            startAtEpochSeconds: Math.floor(virtualNow / 1000) + 60,
            targets: [
              { id: "m1", courseCode: "MATH101", teachingClassId: "JXB_MATH_1", priority: 1, outcome: "PENDING" },
            ],
          },
        ],
        tasks: [
          {
            id: "task-MATH101-JXB_MATH_1",
            name: "高等数学",
            mode: "SCHEDULED",
            startAtEpochSeconds: Math.floor(virtualNow / 1000) + 60,
            targets: [
              { id: "m1", courseCode: "MATH101", teachingClassId: "JXB_MATH_1", priority: 1, outcome: "PENDING" },
            ],
          },
          {
            id: "task-PHYS201-JXB_PHYS_1",
            name: "大学物理（云端独有）",
            mode: "SCAVENGE",
            targets: [
              { id: "p1", courseCode: "PHYS201", teachingClassId: "JXB_PHYS_1", priority: 1, outcome: "PENDING" },
            ],
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(mergeRes.status, 200);
  const afterMerge = await mergeRes.json();
  assert.equal(afterMerge.tasks.length, 2);
  const mathAfter = afterMerge.tasks.find((tk) => tk.id === "task-MATH101-JXB_MATH_1");
  const physAfter = afterMerge.tasks.find((tk) => tk.id === "task-PHYS201-JXB_PHYS_1");
  assert.equal(mathAfter.mode, "SCHEDULED", "Local schedule edit must still apply");
  assert.equal(mathAfter.targets[0].outcome, "SUCCEEDED", "Completed Math must NEVER reopen to PENDING");
  assert.equal(physAfter.targets[0].outcome, "SUCCEEDED", "Cloud-only completed Physics must NEVER reopen to PENDING");

  // 5. Even legacy non-merge PUT (without merge: true) must NOT downgrade SUCCEEDED to PENDING!
  const legacyPutRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/queue", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        tasks: [
          {
            id: "task-MATH101-JXB_MATH_1",
            name: "高等数学",
            mode: "IMMEDIATE",
            targets: [{ id: "m1", courseCode: "MATH101", teachingClassId: "JXB_MATH_1", priority: 1, outcome: "PENDING" }],
          },
          {
            id: "task-PHYS201-JXB_PHYS_1",
            name: "大学物理（云端独有）",
            mode: "SCAVENGE",
            targets: [{ id: "p1", courseCode: "PHYS201", teachingClassId: "JXB_PHYS_1", priority: 1, outcome: "NO_CAPACITY" }],
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(legacyPutRes.status, 200);
  const afterLegacy = await legacyPutRes.json();
  assert.equal(afterLegacy.tasks[0].targets[0].outcome, "SUCCEEDED");
  assert.equal(afterLegacy.tasks[1].targets[0].outcome, "SUCCEEDED");

  // 6. Advancing alarm / step must dispatch ZERO extra selection POSTs!
  virtualNow += 5000;
  await harness.getVault().alarm();
  assert.equal(selectSubmitHits, 2, "Completed enrollments must never fire duplicate POSTs after sync");

  // 7. Explicit DELETE /v1/grab still clears queue cleanly
  const delRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab", { method: "DELETE", headers: authHdr }),
    env,
  );
  assert.equal(delRes.status, 200);
  assert.equal((await delRes.json()).tasks.length, 0);
});

test("Cross-task target dedupe & Redline #3 write-boundary guard prevent duplicate POSTs across CLI + App task IDs and auto-scoped sections", async (t) => {
  let selectSubmitHits = 0;
  let chosenVerifyHits = 0;
  let portalBehavior = "timeout";
  let chosenIncludesPe = false;

  const mockPortal = await startLocalMockServer(async (req, res) => {
    const u = new URL(req.url, "http://127.0.0.1");
    if (u.pathname === "/jwglxt/xtgl/index_cxYhxxIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<div class="infoContentTitle">去重红线-20240011</div>');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end(`
        <html><body>
          <input type="hidden" id="firstKklxdm" value="01" />
          <input type="hidden" id="firstXkkzId" value="ROUND_1" />
          <input type="hidden" id="firstNjdmId" value="2024" />
          <input type="hidden" id="firstZyhId" value="CS01" />
          <input type="hidden" id="firstKklxmc" value="主修课程" />
        </body></html>
      `);
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbDisplay.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<input type="hidden" name="rlkz" value="1" />');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html") {
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          tmpList: [{ kch_id: "PE101", kcmc: "体育篮球", xf: "1.0" }],
        }),
      );
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html") {
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      // Note distinct jxb_id ("JXB_PE_ALIAS") vs do_jxb_id ("DO_JXB_PE_999") to test resolved-section guard!
      res.end(
        JSON.stringify({
          tmpList: [
            {
              do_jxb_id: "DO_JXB_PE_999",
              jxb_id: "JXB_PE_ALIAS",
              jxbmc: "篮球01班",
              jsxm: "王老师",
              jxbrl: 30,
              yxzrs: 29,
            },
          ],
        }),
      );
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html" && req.method === "POST") {
      selectSubmitHits += 1;
      if (portalBehavior === "timeout") {
        setTimeout(() => {
          res.writeHead(200, { "Content-Type": "application/json" });
          res.end('{"flag":"1"}');
        }, 250);
        return;
      }
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end('{"flag":"1","msg":"选课成功"}');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html") {
      chosenVerifyHits += 1;
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          tmpList: chosenIncludesPe
            ? [{ kch_id: "PE101", kcmc: "体育篮球", do_jxb_id: "DO_JXB_PE_999", jxb_id: "JXB_PE_ALIAS" }]
            : [],
        }),
      );
      return;
    }
    res.writeHead(404);
    res.end("not found");
  });
  t.after(() => mockPortal.close());

  let virtualNow = 1_796_000_000_000;
  const env = {
    COURSELENS_API_KEY: "dedupe-redline-key",
    GRAB_ENABLED: "true",
    PORTAL_URL: `${mockPortal.origin}/jwglxt`,
    PORTAL_USERNAME: "20240011",
    PORTAL_COOKIES: "JSESSIONID=DEDUPE_SID",
    __ALLOW_LOOPBACK_FOR_TEST: true,
    __UPSTREAM_TIMEOUT_MS: 60,
    __NOW_FN: () => virtualNow,
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer dedupe-redline-key",
    "Content-Type": "application/json",
  };

  // Part 1: Merge deduplication across CLI task ID (`cli-PE101`) & App task ID (`task-PE101-JXB_PE_ALIAS`)
  // preserves NEEDS_CONFIRMATION without keeping two separate writable tasks!
  await harness.storage.put("v1:grab", {
    running: false,
    stopped: false,
    stopReason: "",
    pollIntervalSec: 2,
    scavengeIntervalSec: 10,
    maxAttemptsPerTarget: 0,
    totalTicks: 1,
    tasks: [
      {
        id: "cli-PE101",
        name: "CLI 体育篮球",
        mode: "IMMEDIATE",
        startAtEpochSeconds: null,
        requireExactMatch: true,
        enabled: true,
        lastRunAtMs: virtualNow - 2000,
        lastSummary: "待只读核验",
        targets: [
          {
            id: "cli-PE101-JXB_PE_ALIAS-1",
            courseCode: "PE101",
            courseName: "CLI 体育篮球",
            teachingClassId: "JXB_PE_ALIAS",
            scopeId: "",
            teacher: "王老师",
            timeSlot: "",
            priority: 1,
            outcome: "NEEDS_CONFIRMATION",
            attempts: 1,
            confirmations: 1,
            resolvedSectionId: "DO_JXB_PE_999",
            lastMessage: "写请求超时未决",
            updatedAtMs: virtualNow - 2000,
          },
        ],
      },
    ],
    logs: [],
  });
  harness.evictAndRecreateVault();

  const dedupeRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/queue", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        merge: true,
        localTasks: [
          {
            id: "task-PE101-JXB_PE_ALIAS",
            name: "App 体育篮球",
            mode: "SCAVENGE",
            targets: [
              {
                id: "task-PE101-JXB_PE_ALIAS-JXB_PE_ALIAS-1",
                courseCode: "PE101",
                teachingClassId: "JXB_PE_ALIAS",
                scopeId: "ROUND_1",
                priority: 1,
              },
            ],
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(dedupeRes.status, 200);
  const deduped = await dedupeRes.json();
  assert.equal(deduped.tasks.length, 2, "Merge preserves cloud-only task membership while syncing NEEDS_CONFIRMATION");
  const appTaskAfterMerge = deduped.tasks.find((tk) => tk.id === "task-PE101-JXB_PE_ALIAS");
  const cliTaskAfterMerge = deduped.tasks.find((tk) => tk.id === "cli-PE101");
  assert.equal(appTaskAfterMerge.targets[0].outcome, "NEEDS_CONFIRMATION");
  assert.equal(appTaskAfterMerge.targets[0].confirmations, 1);
  assert.equal(appTaskAfterMerge.targets[0].resolvedSectionId, "DO_JXB_PE_999");
  assert.equal(cliTaskAfterMerge.targets[0].outcome, "NEEDS_CONFIRMATION");

  // Part 2: Write-boundary hard intercept when TWO tasks with different IDs & scopes exist in DO storage:
  // Task 1 (`cli-auto-pe`): auto-scope + no teachingClassId (matched by teacher -> resolves to DO_JXB_PE_999)
  // Task 2 (`task-PE101-JXB_PE_ALIAS`): explicit scope ROUND_1 + teachingClassId JXB_PE_ALIAS (same DO_JXB_PE_999!)
  await harness.storage.put("v1:grab", {
    running: false,
    stopped: false,
    stopReason: "",
    pollIntervalSec: 2,
    scavengeIntervalSec: 10,
    maxAttemptsPerTarget: 0,
    totalTicks: 0,
    tasks: [
      {
        id: "cli-auto-pe",
        name: "CLI 自动匹配篮球",
        mode: "IMMEDIATE",
        startAtEpochSeconds: null,
        requireExactMatch: false,
        enabled: true,
        lastRunAtMs: null,
        lastSummary: "排队待命",
        targets: [
          {
            id: "cli-auto-1",
            courseCode: "PE101",
            courseName: "体育篮球",
            teachingClassId: "",
            scopeId: "",
            teacher: "王老师",
            timeSlot: "",
            priority: 1,
            outcome: "PENDING",
            attempts: 0,
            confirmations: 0,
            resolvedSectionId: "",
            lastMessage: "",
            updatedAtMs: null,
          },
        ],
      },
      {
        id: "task-PE101-JXB_PE_ALIAS",
        name: "App 指定班篮球",
        mode: "IMMEDIATE",
        startAtEpochSeconds: null,
        requireExactMatch: true,
        enabled: true,
        lastRunAtMs: null,
        lastSummary: "排队待命",
        targets: [
          {
            id: "app-alias-1",
            courseCode: "PE101",
            courseName: "体育篮球",
            teachingClassId: "JXB_PE_ALIAS",
            scopeId: "ROUND_1",
            teacher: "王老师",
            timeSlot: "",
            priority: 1,
            outcome: "PENDING",
            attempts: 0,
            confirmations: 0,
            resolvedSectionId: "",
            lastMessage: "",
            updatedAtMs: null,
          },
        ],
      },
    ],
    logs: [],
  });
  harness.evictAndRecreateVault();

  // Tick 1: Task 1 times out -> NEEDS_CONFIRMATION (resolvedSectionId = DO_JXB_PE_999).
  // Task 2 runs in the SAME tick -> resolves to DO_JXB_PE_999 -> write-boundary guard MUST abort before POST!
  const stepRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/start", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ confirmed: true }),
    }),
    env,
  );
  assert.equal(stepRes.status, 200);
  const afterTimeoutTick = await stepRes.json();
  assert.equal(
    selectSubmitHits,
    1,
    "Redline #3: Write-boundary guard must block duplicate selection POST for Task 2 in the SAME tick!",
  );
  assert.equal(afterTimeoutTick.tasks[0].targets[0].outcome, "NEEDS_CONFIRMATION");
  assert.equal(afterTimeoutTick.tasks[0].targets[0].resolvedSectionId, "DO_JXB_PE_999");
  assert.equal(afterTimeoutTick.tasks[1].targets[0].outcome, "NEEDS_CONFIRMATION");
  assert.equal(afterTimeoutTick.tasks[1].targets[0].resolvedSectionId, "DO_JXB_PE_999");

  // Tick 2: Read-only verification finds PE101 in chosen list -> Task 1 SUCCEEDED, Task 2 synced ALREADY_SELECTED, ZERO extra POSTs!
  chosenIncludesPe = true;
  virtualNow += 2000;
  await harness.getVault().alarm();
  const afterVerify = await (
    await worker.fetch(new Request("https://worker.example.dev/v1/grab", { headers: authHdr }), env)
  ).json();
  assert.equal(selectSubmitHits, 1, "Still ZERO duplicate selection POSTs after verification");
  assert.ok(chosenVerifyHits >= 1);
  assert.equal(afterVerify.tasks[0].targets[0].outcome, "SUCCEEDED");
  assert.equal(afterVerify.tasks[1].targets[0].outcome, "ALREADY_SELECTED");

  // Part 3: Same-tick cross-task COMPLETED guard (Task 1 succeeds immediately -> Task 2 skips POST!)
  selectSubmitHits = 0;
  portalBehavior = "success";
  await harness.storage.put("v1:grab", {
    running: false,
    stopped: false,
    stopReason: "",
    pollIntervalSec: 2,
    scavengeIntervalSec: 10,
    maxAttemptsPerTarget: 0,
    totalTicks: 0,
    tasks: [
      {
        id: "cli-pe-ok",
        name: "CLI 篮球",
        mode: "IMMEDIATE",
        startAtEpochSeconds: null,
        requireExactMatch: true,
        enabled: true,
        targets: [
          {
            id: "c1",
            courseCode: "PE101",
            teachingClassId: "JXB_PE_ALIAS",
            scopeId: "",
            priority: 1,
            outcome: "PENDING",
            attempts: 0,
          },
        ],
      },
      {
        id: "app-pe-ok",
        name: "App 篮球",
        mode: "IMMEDIATE",
        startAtEpochSeconds: null,
        requireExactMatch: true,
        enabled: true,
        targets: [
          {
            id: "a1",
            courseCode: "PE101",
            teachingClassId: "JXB_PE_ALIAS",
            scopeId: "ROUND_1",
            priority: 1,
            outcome: "PENDING",
            attempts: 0,
          },
        ],
      },
    ],
    logs: [],
  });
  harness.evictAndRecreateVault();

  const okStartRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/start", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ confirmed: true }),
    }),
    env,
  );
  assert.equal(okStartRes.status, 200);
  const okSnap = await okStartRes.json();
  assert.equal(selectSubmitHits, 1, "Second duplicate task must not send redundant POST once first succeeds");
  assert.equal(okSnap.tasks[0].targets[0].outcome, "SUCCEEDED");
  assert.equal(okSnap.tasks[1].targets[0].outcome, "ALREADY_SELECTED");
});

test("Backup target preservation: CLI task [Math, Physics] + App Math sync completes CLI task when Math succeeds without ever enrolling Physics", async (t) => {
  const submittedJxbIds = [];

  const mockPortal = await startLocalMockServer(async (req, res) => {
    const u = new URL(req.url, "http://127.0.0.1");
    const bodyText = await readReqBody(req);
    if (u.pathname === "/jwglxt/xtgl/index_cxYhxxIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<div class="infoContentTitle">备选志愿-20240012</div>');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end(`
        <html><body>
          <input type="hidden" id="firstKklxdm" value="01" />
          <input type="hidden" id="firstXkkzId" value="ROUND_1" />
          <input type="hidden" id="firstNjdmId" value="2024" />
          <input type="hidden" id="firstZyhId" value="CS01" />
          <input type="hidden" id="firstKklxmc" value="主修课程" />
        </body></html>
      `);
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbDisplay.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<input type="hidden" name="rlkz" value="1" />');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html") {
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          tmpList: [
            { kch_id: "MATH101", kcmc: "高等数学", xf: "5.0" },
            { kch_id: "PHYS201", kcmc: "大学物理", xf: "4.0" },
          ],
        }),
      );
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html") {
      const params = new URLSearchParams(bodyText);
      const kch = params.get("kch_id");
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      if (kch === "MATH101") {
        res.end(
          JSON.stringify({
            tmpList: [
              { do_jxb_id: "DO_MATH_1", jxb_id: "JXB_MATH_1", jxbmc: "高数01班", jsxm: "李老师", jxbrl: 60, yxzrs: 50 },
            ],
          }),
        );
      } else {
        res.end(
          JSON.stringify({
            tmpList: [
              { do_jxb_id: "DO_PHYS_1", jxb_id: "JXB_PHYS_1", jxbmc: "物理01班", jsxm: "张老师", jxbrl: 60, yxzrs: 50 },
            ],
          }),
        );
      }
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html" && req.method === "POST") {
      const params = new URLSearchParams(bodyText);
      submittedJxbIds.push(params.get("jxb_ids"));
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end('{"flag":"1","msg":"选课成功"}');
      return;
    }
    res.writeHead(404);
    res.end("not found");
  });
  t.after(() => mockPortal.close());

  let virtualNow = 1_797_000_000_000;
  const env = {
    COURSELENS_API_KEY: "backup-preserve-key",
    GRAB_ENABLED: "true",
    PORTAL_URL: `${mockPortal.origin}/jwglxt`,
    PORTAL_USERNAME: "20240012",
    PORTAL_COOKIES: "JSESSIONID=BACKUP_SID",
    __ALLOW_LOOPBACK_FOR_TEST: true,
    __NOW_FN: () => virtualNow,
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer backup-preserve-key",
    "Content-Type": "application/json",
  };

  // 1. Seed cloud with a CLI backup-group task: [Math (priority 1), Physics (priority 2)]
  const seedRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/queue", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        pollIntervalSec: 2,
        tasks: [
          {
            id: "cli-backup-group",
            name: "理科首选高数备选大物",
            mode: "IMMEDIATE",
            targets: [
              { id: "b1", courseCode: "MATH101", teachingClassId: "JXB_MATH_1", priority: 1 },
              { id: "b2", courseCode: "PHYS201", teachingClassId: "JXB_PHYS_1", priority: 2 },
            ],
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(seedRes.status, 200);

  // 2. App merges its own Math task (different task.id): CLI task MUST retain BOTH [Math, Physics]
  const mergeRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/queue", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        merge: true,
        localTasks: [
          {
            id: "task-MATH101-JXB_MATH_1",
            name: "高等数学（App）",
            mode: "IMMEDIATE",
            targets: [
              { id: "app-m1", courseCode: "MATH101", teachingClassId: "JXB_MATH_1", scopeId: "ROUND_1", priority: 1 },
            ],
          },
        ],
      }),
    }),
    env,
  );
  assert.equal(mergeRes.status, 200);
  const afterMerge = await mergeRes.json();
  assert.equal(afterMerge.tasks.length, 2);
  const cliBackup = afterMerge.tasks.find((tk) => tk.id === "cli-backup-group");
  assert.equal(cliBackup.targets.length, 2, "CLI task must retain both Math and Physics backup targets");
  assert.deepEqual(
    cliBackup.targets.map((tg) => tg.courseCode),
    ["MATH101", "PHYS201"],
  );

  // 3. Start cloud grab -> App Math succeeds -> CLI Math syncs to ALREADY_SELECTED -> CLI task is DONE -> Physics NEVER submitted!
  const startRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/start", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ confirmed: true }),
    }),
    env,
  );
  assert.equal(startRes.status, 200);
  const snap = await startRes.json();
  assert.deepEqual(submittedJxbIds, ["DO_MATH_1"], "Only Math must be submitted; backup Physics must NEVER be enrolled!");
  const appTaskDone = snap.tasks.find((tk) => tk.id === "task-MATH101-JXB_MATH_1");
  const cliTaskDone = snap.tasks.find((tk) => tk.id === "cli-backup-group");
  assert.equal(appTaskDone.done, true);
  assert.equal(cliTaskDone.done, true, "CLI backup task must complete once first-choice Math succeeds");
  assert.equal(cliTaskDone.targets[0].outcome, "ALREADY_SELECTED");
  assert.equal(cliTaskDone.targets[1].outcome, "PENDING");
  assert.equal(harness.getScheduledAlarm(), null, "All tasks done -> zero further alarms");

  // Extra alarm tick still submits zero Physics requests
  virtualNow += 5000;
  await harness.getVault().alarm();
  assert.deepEqual(submittedJxbIds, ["DO_MATH_1"]);
});

test("Concurrent DELETE /v1/grab during in-flight single-step never resurrects cleared queue", async (t) => {
  let releaseSlowPortalPost;
  const portalPostStarted = new Promise((resolve) => {
    releaseSlowPortalPost = { notifyStarted: resolve, release: null };
  });
  const portalPostGate = new Promise((resolve) => {
    releaseSlowPortalPost.release = resolve;
  });

  const mockPortal = await startLocalMockServer(async (req, res) => {
    const u = new URL(req.url, "http://127.0.0.1");
    if (u.pathname === "/jwglxt/xtgl/index_cxYhxxIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<div class="infoContentTitle">清空防复活-20240013</div>');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbIndex.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end(`
        <html><body>
          <input type="hidden" id="firstKklxdm" value="01" />
          <input type="hidden" id="firstXkkzId" value="ROUND_1" />
          <input type="hidden" id="firstNjdmId" value="2024" />
          <input type="hidden" id="firstZyhId" value="CS01" />
          <input type="hidden" id="firstKklxmc" value="主修课程" />
        </body></html>
      `);
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbDisplay.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end('<input type="hidden" name="rlkz" value="1" />');
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html") {
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          tmpList: [{ kch_id: "MATH101", kcmc: "高等数学", xf: "5.0" }],
        }),
      );
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html") {
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end(
        JSON.stringify({
          tmpList: [
            { do_jxb_id: "DO_MATH_1", jxb_id: "JXB_MATH_1", jxbmc: "高数01班", jsxm: "李老师", jxbrl: 60, yxzrs: 50 },
          ],
        }),
      );
      return;
    }
    if (u.pathname === "/jwglxt/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html" && req.method === "POST") {
      releaseSlowPortalPost.notifyStarted();
      await portalPostGate;
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
      res.end('{"flag":"0","msg":"暂无余量"}');
      return;
    }
    res.writeHead(404);
    res.end("not found");
  });
  t.after(() => mockPortal.close());

  let virtualNow = 1_798_000_000_000;
  const env = {
    COURSELENS_API_KEY: "clear-race-key",
    GRAB_ENABLED: "true",
    PORTAL_URL: `${mockPortal.origin}/jwglxt`,
    PORTAL_USERNAME: "20240013",
    PORTAL_COOKIES: "JSESSIONID=CLEAR_SID",
    __ALLOW_LOOPBACK_FOR_TEST: true,
    __NOW_FN: () => virtualNow,
  };
  const harness = createDurableObjectHarness(env);
  env.SESSION_VAULT = harness.namespace;
  const authHdr = {
    Authorization: "Bearer clear-race-key",
    "Content-Type": "application/json",
  };

  // Seed two tasks in the cloud queue
  await worker.fetch(
    new Request("https://worker.example.dev/v1/grab/queue", {
      method: "PUT",
      headers: authHdr,
      body: JSON.stringify({
        pollIntervalSec: 2,
        tasks: [
          {
            id: "step-target",
            name: "单步目标高数",
            mode: "IMMEDIATE",
            targets: [{ id: "m1", courseCode: "MATH101", teachingClassId: "JXB_MATH_1", priority: 1 }],
          },
          {
            id: "other-task",
            name: "其他任务大物",
            mode: "SCAVENGE",
            targets: [{ id: "p1", courseCode: "PHYS201", teachingClassId: "JXB_PHYS_1", priority: 1 }],
          },
        ],
      }),
    }),
    env,
  );

  // Start a single-step request targeting `step-target`; wait until its portal POST is in flight
  const stepPromise = worker.fetch(
    new Request("https://worker.example.dev/v1/grab/step", {
      method: "POST",
      headers: authHdr,
      body: JSON.stringify({ confirmed: true, taskId: "step-target" }),
    }),
    env,
  );
  await portalPostStarted;

  // While single-step is suspended awaiting upstream response, user clears the entire cloud queue!
  const deleteRes = await worker.fetch(
    new Request("https://worker.example.dev/v1/grab", {
      method: "DELETE",
      headers: authHdr,
    }),
    env,
  );
  assert.equal(deleteRes.status, 200);
  assert.equal((await deleteRes.json()).tasks.length, 0);

  // Release the slow portal response so the in-flight single-step completes
  releaseSlowPortalPost.release();
  const stepRes = await stepPromise;
  assert.equal(stepRes.status, 200);
  const stepBody = await stepRes.json();
  assert.equal(stepBody.tasks.length, 0, "Cleared queue must NOT be resurrected when in-flight single-step completes");
  assert.equal(stepBody.running, false);
  assert.equal(harness.getScheduledAlarm(), null);

  // Evict Durable Object and verify persisted storage is ALSO empty
  harness.evictAndRecreateVault();
  const persistedSnap = await (
    await worker.fetch(new Request("https://worker.example.dev/v1/grab", { headers: authHdr }), env)
  ).json();
  assert.equal(persistedSnap.tasks.length, 0, "Persisted DO storage must remain empty after eviction");
  assert.equal(persistedSnap.running, false);
});
