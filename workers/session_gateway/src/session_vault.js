import { isReadOnlyProxyRequest, isSelectionWrite } from "./proxy_policy.js";
/**
 * PortalSessionVault Durable Object (SQLite-backed).
 *
 * Responsibilities:
 * 1. Persist server-side RFC 6265 CookieJar & Webhook secrets (encrypted at rest via AES-256-GCM);
 * 2. Deduplicate concurrent cold-start or expired-session logins via generation-aware single-flight lock;
 * 3. Fence destructive lifecycle operations (`DELETE /v1/session` / secret rotation) via vault epoch
 *    so in-flight requests can never resurrect cleared sessions;
 * 4. Detect Upstream HTTP 901 / 401 / login redirects on `/v1/proxy` and transparently re-authenticate
 *    once before replaying safe exchanges (lazy keep-alive on traffic, zero idle wakeups);
 * 5. Multiplex a single Durable Object `alarm()` across opt-in cloud tasks:
 *    - `grab:<id>`         (Unattended cloud course grabbing, requires explicit `confirmed: true`)
 *    - `monitor:grades`    (Periodic grade publication check, strictly OFF by default)
 *    - `monitor:exams`     (Periodic exam schedule/seat check, strictly OFF by default)
 *    - `session:keepalive` (Active cookie heartbeat for QR/SSO-only sessions, strictly OFF by default)
 *    When all background tasks are disabled/paused, `deleteAlarm()` is called for 0 idle wakeups.
 */

import {
  DEFAULT_CALENDAR_NAME,
  buildCalendarFeedUrls,
  generateCalendarFeedToken,
  hashCalendarToken,
  isIfNoneMatchSatisfied,
  maskCalendarToken,
  mergeSnapshotAndMonitorExams,
  parseCalendarFeedQuery,
  renderCalendarFeed,
  validateAndSanitizeCalendarSnapshot,
  verifyCalendarToken,
} from "./calendar_feed.js";
import { ServerCookieJar } from "./cookie_jar.js";
import {
  appendGrabLog,
  applyGrabQueueUpdate,
  computeNextGrabWakeMs,
  createInitialGrabState,
  formatGrabSnapshot,
  isGrabTaskDone,
  reconcileLiveGrabTickResult,
  stepCloudGrabEngine,
} from "./grab_engine.js";
import {
  applyMonitorDigestResult,
  applyMonitorError,
  clampMonitorIntervalSec,
  computeNextSubMonitorWakeMs,
  createInitialMonitorState,
  createInitialSingleMonitorState,
  fetchPortalExamsDigest,
  fetchPortalGradesDigest,
  fetchPortalScheduleDigest,
  formatSingleMonitorView,
  normalizeMonitorState,
} from "./monitor.js";
import {
  PortalProtocolError,
  authenticatePortalSession,
  base64ToBytes,
  bytesToBase64,
  computeConfigFingerprint,
  executeWithCookieJar,
  isHostAllowed,
  isPrivateOrLoopbackHost,
  isSessionExpiredExchange,
  parsePortalEnvConfig,
  probeSessionAlive,
  readBoundedResponseBytes,
} from "./protocol.js";
import {
  ProxyResponseCache,
  classifyProxyCacheRequest,
  computeProxyCacheKey,
  sanitizeCachedHeaders,
} from "./proxy_cache.js";
import {
  createDefaultWebhookConfig,
  dispatchWebhookNotification,
  sanitizeWebhookConfigForClient,
  shouldSendWebhookForEvent,
  validateWebhookUrl,
} from "./webhook.js";
import {
  loadZfScopes,
  submitZfGrabSelection,
  verifyZfTargetInChosenList,
} from "./zf_selection.js";

export const MAX_PROXY_REQUEST_BYTES = 2 * 1024 * 1024;
export const MAX_CONTROL_JSON_BYTES = 256 * 1024;
const MAX_KEEPALIVE_LOGS = 40;

const STORAGE_KEYS = {
  fingerprint: "v1:fingerprint",
  cookies: "v1:cookies",
  meta: "v1:meta",
  grab: "v1:grab",
  webhook: "v1:webhook",
  monitor: "v1:monitor",
  keepalive: "v1:keepalive",
  calendarConfig: "v1:calendar:config",
  calendarSnapshot: "v1:calendar:snapshot",
  cookiesUnreadable: "v1:cookies:unreadable",
  webhookUnreadable: "v1:webhook:unreadable",
};

const UNREADABLE_ENVELOPE_KEYS = {
  cookies: STORAGE_KEYS.cookiesUnreadable,
  webhook: STORAGE_KEYS.webhookUnreadable,
};

function createInitialKeepaliveTaskState() {
  return {
    overrideEnabled: null, // null = follow env.KEEPALIVE_INTERVAL_SEC (default 0 = OFF)
    intervalSec: 600,
    lastRunAtMs: null,
    lastDurationMs: null,
    totalRuns: 0,
    lastError: "",
    lastSummary: "",
    logs: [],
  };
}

async function deriveVaultAesKey(config, env = {}) {
  const primaryApiKey = String(env.COURSELENS_API_KEY || env.API_KEY || "")
    .split(",")[0]
    .trim();
  // Preserve exact key derivation for static-credential vaults while mixing API key entropy
  // when neither password nor seedCookies is statically configured.
  const material = config.hasStaticCredentials
    ? JSON.stringify([
        "courselens-do-cookie-vault-v1",
        config.portalUrl,
        config.casUrl,
        config.username,
        config.password,
        config.seedCookies,
      ])
    : JSON.stringify([
        "courselens-do-cookie-vault-v1-dynamic",
        config.portalUrl,
        config.casUrl,
        primaryApiKey,
      ]);
  const rawKey = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(material));
  return crypto.subtle.importKey("raw", rawKey, { name: "AES-GCM" }, false, [
    "encrypt",
    "decrypt",
  ]);
}

async function encryptJsonForStorage(payloadObj, config, env) {
  const key = await deriveVaultAesKey(config, env);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const plaintext = new TextEncoder().encode(JSON.stringify(payloadObj));
  const cipherBuf = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, plaintext);
  return {
    v: 1,
    alg: "AES-256-GCM",
    iv: bytesToBase64(iv),
    ct: bytesToBase64(new Uint8Array(cipherBuf)),
  };
}

function isEncryptedEnvelope(value) {
  return (
    typeof value === "object" &&
    value.v === 1 &&
    (value.alg === "AES-256-GCM" || value.alg === "AES-GCM") &&
    typeof value.iv === "string" &&
    typeof value.ct === "string"
  );
}

/**
 * Reads a stored encrypted envelope and reports why it could not be used, so callers can tell
 * "nothing stored" (`absent`) apart from "stored but undecryptable" (`unreadable`, e.g. after a
 * vault key change or storage corruption).
 */
async function readJsonFromStorage(savedEnvelope, config, env, { allowLegacyArray = false } = {}) {
  if (savedEnvelope === undefined || savedEnvelope === null) return { status: "absent" };
  if (allowLegacyArray && Array.isArray(savedEnvelope)) {
    return { status: "ok", value: savedEnvelope };
  }
  if (!isEncryptedEnvelope(savedEnvelope)) {
    return { status: "unreadable", reason: "UNRECOGNIZED_ENVELOPE" };
  }
  let plainBuf;
  try {
    const key = await deriveVaultAesKey(config, env);
    const iv = base64ToBytes(savedEnvelope.iv);
    const ct = base64ToBytes(savedEnvelope.ct);
    plainBuf = await crypto.subtle.decrypt({ name: "AES-GCM", iv }, key, ct);
  } catch {
    return { status: "unreadable", reason: "DECRYPT_FAILED" };
  }
  try {
    return { status: "ok", value: JSON.parse(new TextDecoder().decode(plainBuf)) };
  } catch {
    return { status: "unreadable", reason: "INVALID_PAYLOAD" };
  }
}

export class PortalSessionVault {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env || {};
    this._hydrated = false;
    this._hydratePromise = null;
    this._loginPromise = null;
    this._grabStepPromise = null;
    this._grabRevision = 0;
    this._jar = new ServerCookieJar();
    this._fingerprint = "";
    this._meta = null;
    this._grab = createInitialGrabState();
    this._webhook = createDefaultWebhookConfig();
    this._monitor = createInitialMonitorState();
    this._keepaliveTask = createInitialKeepaliveTaskState();
    this._calendarConfig = null;
    this._calendarSnapshot = null;
    this._scopeCache = { baseUrl: "", scopes: null, expiresAtMs: 0 };
    this._authGeneration = 0;
    this._vaultEpoch = 0;
    this._nextAlarmMs = null;
    this._unreadableEnvelopes = { cookies: null, webhook: null };
    this._inFlightProxy = new Map();
    this._proxyCacheWriteEpoch = 0;
    this._proxyCacheKeyVersions = new Map();
    this._proxyCache = new ProxyResponseCache({
      storage: ctx.storage,
      encryptFn: (obj, cfg) => encryptJsonForStorage(obj, cfg, this.env),
      decryptFn: (envelope, cfg) => readJsonFromStorage(envelope, cfg, this.env),
      getEpochFn: () => this._vaultEpoch,
    });
  }

  _now() {
    return typeof this.env.__NOW_FN === "function" ? this.env.__NOW_FN() : Date.now();
  }

  _fetchImpl() {
    return typeof this.env.__FETCH_IMPL === "function" ? this.env.__FETCH_IMPL : fetch;
  }

  _allowLoopback() {
    return this.env.__ALLOW_LOOPBACK_FOR_TEST === true;
  }

  _timeoutMs() {
    const custom = Number(this.env.__UPSTREAM_TIMEOUT_MS);
    return Number.isFinite(custom) && custom > 0 ? custom : 22000;
  }

  _maxUpstreamResponseBytes() {
    const custom = Number(this.env.__MAX_UPSTREAM_RESPONSE_BYTES);
    return Number.isFinite(custom) && custom > 0 ? custom : undefined;
  }

  _effectiveKeepaliveMs(config) {
    if (this._keepaliveTask.overrideEnabled === true) {
      return Math.max(60, Number(this._keepaliveTask.intervalSec || 600)) * 1000;
    }
    if (this._keepaliveTask.overrideEnabled === false) {
      return 0;
    }
    return config.keepaliveMs || 0;
  }

  async _ensureHydrated(config) {
    const currentFp = await computeConfigFingerprint(config);
    if (!this._hydratePromise) {
      this._hydratePromise = (async () => {
        const [
          savedFp,
          savedCookies,
          savedMeta,
          savedGrab,
          savedWebhook,
          savedMonitor,
          savedKeepalive,
          savedCalendarConfig,
          savedCalendarSnapshot,
          savedCookiesUnreadable,
          savedWebhookUnreadable,
          existingAlarm,
        ] = await Promise.all([
          this.ctx.storage.get(STORAGE_KEYS.fingerprint),
          this.ctx.storage.get(STORAGE_KEYS.cookies),
          this.ctx.storage.get(STORAGE_KEYS.meta),
          this.ctx.storage.get(STORAGE_KEYS.grab),
          this.ctx.storage.get(STORAGE_KEYS.webhook),
          this.ctx.storage.get(STORAGE_KEYS.monitor),
          this.ctx.storage.get(STORAGE_KEYS.keepalive),
          this.ctx.storage.get(STORAGE_KEYS.calendarConfig),
          this.ctx.storage.get(STORAGE_KEYS.calendarSnapshot),
          this.ctx.storage.get(STORAGE_KEYS.cookiesUnreadable),
          this.ctx.storage.get(STORAGE_KEYS.webhookUnreadable),
          typeof this.ctx.storage.getAlarm === "function"
            ? this.ctx.storage.getAlarm()
            : Promise.resolve(null),
        ]);

        this._fingerprint = typeof savedFp === "string" ? savedFp : "";
        const priorConfigChanged =
          Boolean(this._fingerprint) && this._fingerprint !== currentFp;
        this._unreadableEnvelopes = {
          cookies: summarizeUnreadableRecord(savedCookiesUnreadable),
          webhook: summarizeUnreadableRecord(savedWebhookUnreadable),
        };
        if (priorConfigChanged) {
          // Static portal config changed: savedCookies belonged to the previous config
          // and will be cleared by the fingerprint migration right below.
          this._jar = new ServerCookieJar();
          this._meta = null;
          this._authGeneration = 0;
        } else {
          const cookiesRead = await readJsonFromStorage(savedCookies, config, this.env, {
            allowLegacyArray: true,
          });
          if (cookiesRead.status === "unreadable") {
            await this._preserveUnreadableEnvelope(
              "cookies",
              savedCookies,
              cookiesRead.reason,
              savedCookiesUnreadable,
            );
          }
          this._jar = ServerCookieJar.fromJSON(
            cookiesRead.status === "ok" && Array.isArray(cookiesRead.value) ? cookiesRead.value : [],
            this._now(),
          );
          this._meta = savedMeta && typeof savedMeta === "object" ? savedMeta : null;
          this._authGeneration =
            Number.isInteger(this._meta?.authGeneration) && this._meta.authGeneration > 0
              ? this._meta.authGeneration
              : (this._meta ? 1 : 0);
        }

        this._grab =
          savedGrab && typeof savedGrab === "object"
            ? { ...createInitialGrabState(), ...savedGrab }
            : createInitialGrabState();

        const webhookRead = await readJsonFromStorage(savedWebhook, config, this.env);
        if (webhookRead.status === "unreadable") {
          await this._preserveUnreadableEnvelope(
            "webhook",
            savedWebhook,
            webhookRead.reason,
            savedWebhookUnreadable,
          );
        }
        const decryptedWebhook = webhookRead.status === "ok" ? webhookRead.value : null;
        if (decryptedWebhook && typeof decryptedWebhook === "object") {
          this._webhook = { ...createDefaultWebhookConfig(), ...decryptedWebhook };
        } else if (this.env.NOTIFY_WEBHOOK_URL) {
          this._webhook = {
            ...createDefaultWebhookConfig(),
            enabled: true,
            url: String(this.env.NOTIFY_WEBHOOK_URL).trim(),
            secret: String(this.env.NOTIFY_WEBHOOK_SECRET || "").trim(),
          };
        } else {
          this._webhook = createDefaultWebhookConfig();
        }

        this._monitor = normalizeMonitorState(savedMonitor);
        this._keepaliveTask =
          savedKeepalive && typeof savedKeepalive === "object"
            ? { ...createInitialKeepaliveTaskState(), ...savedKeepalive }
            : createInitialKeepaliveTaskState();
        this._calendarConfig =
          savedCalendarConfig && typeof savedCalendarConfig === "object"
            ? savedCalendarConfig
            : null;
        this._calendarSnapshot =
          savedCalendarSnapshot && typeof savedCalendarSnapshot === "object"
            ? savedCalendarSnapshot
            : null;
        this._nextAlarmMs = typeof existingAlarm === "number" ? existingAlarm : null;
        this._hydrated = true;
      })().catch((err) => {
        this._hydratePromise = null;
        throw err;
      });
    }
    await this._hydratePromise;

    if (this._fingerprint !== currentFp) {
      const hadPriorFp = Boolean(this._fingerprint);
      this._fingerprint = currentFp;
      await this.ctx.storage.put(STORAGE_KEYS.fingerprint, currentFp);
      // Only wipe session cookies when migrating from a DIFFERENT prior static config fingerprint.
      if (hadPriorFp) {
        this._vaultEpoch += 1;
        this._loginPromise = null;
        this._jar = new ServerCookieJar();
        this._meta = null;
        this._scopeCache = { baseUrl: "", scopes: null, expiresAtMs: 0 };
        this._bumpProxyCacheGlobalVersion();
        await this.ctx.storage.delete(STORAGE_KEYS.cookies);
        await this.ctx.storage.delete(STORAGE_KEYS.meta);
        await this._clearUnreadableEnvelope("cookies");
        await this._proxyCache.clearAll();
      }
    }
  }

  /**
   * Copies an envelope that exists but cannot be decrypted/parsed to a side key before the
   * hydrated fallback value can overwrite it, logs a non-secret reason and surfaces it in
   * `/v1/session` (and `/v1/webhook`) so operators can restore the previous key or reset.
   */
  async _preserveUnreadableEnvelope(name, envelope, reason, existingRecord = null) {
    const alreadyPreserved =
      existingRecord &&
      typeof existingRecord === "object" &&
      existingRecord.reason === reason &&
      Number.isFinite(existingRecord.detectedAtMs) &&
      sameSerializedValue(existingRecord.envelope, envelope);
    const detectedAtMs = alreadyPreserved ? existingRecord.detectedAtMs : this._now();
    if (!alreadyPreserved) {
      await this.ctx.storage.put(UNREADABLE_ENVELOPE_KEYS[name], {
        reason,
        detectedAtMs,
        envelope,
      });
    }
    this._unreadableEnvelopes[name] = { reason, detectedAtMs };
    console.warn(
      `[PortalSessionVault] Stored ${name} envelope is unreadable (${reason}); ` +
        `preserved under "${UNREADABLE_ENVELOPE_KEYS[name]}" and continuing without it. ` +
        "Restore the previous API key / portal config to recover it, or reset explicitly.",
    );
  }

  async _clearUnreadableEnvelope(name) {
    this._unreadableEnvelopes[name] = null;
    await this.ctx.storage.delete(UNREADABLE_ENVELOPE_KEYS[name]);
  }

  _formatUnreadableEnvelope(name) {
    const info = this._unreadableEnvelopes[name];
    if (!info) return null;
    return {
      reason: info.reason,
      detectedAt: info.detectedAtMs ? new Date(info.detectedAtMs).toISOString() : null,
    };
  }

  async _persistState(config, expectedEpoch = this._vaultEpoch) {
    if (this._vaultEpoch !== expectedEpoch || !this._meta) {
      return false;
    }
    const nowMs = this._now();
    const metaSnapshot = { ...this._meta };
    const encryptedCookies = await encryptJsonForStorage(
      this._jar.toJSON(nowMs),
      config,
      this.env,
    );
    if (this._vaultEpoch !== expectedEpoch || !this._meta) {
      return false;
    }
    await Promise.all([
      this.ctx.storage.put(STORAGE_KEYS.cookies, encryptedCookies),
      this.ctx.storage.put(STORAGE_KEYS.meta, metaSnapshot),
    ]);
    return true;
  }

  async _persistGrab(expectedEpoch = this._vaultEpoch) {
    if (this._vaultEpoch !== expectedEpoch) return false;
    await this.ctx.storage.put(STORAGE_KEYS.grab, this._grab);
    return true;
  }

  async _persistMonitor(expectedEpoch = this._vaultEpoch) {
    if (this._vaultEpoch !== expectedEpoch) return false;
    await this.ctx.storage.put(STORAGE_KEYS.monitor, this._monitor);
    return true;
  }

  async _persistKeepaliveTask(expectedEpoch = this._vaultEpoch) {
    if (this._vaultEpoch !== expectedEpoch) return false;
    await this.ctx.storage.put(STORAGE_KEYS.keepalive, this._keepaliveTask);
    return true;
  }

  async _persistWebhook(config, expectedEpoch = this._vaultEpoch) {
    if (this._vaultEpoch !== expectedEpoch) return false;
    const enc = await encryptJsonForStorage(this._webhook, config, this.env);
    if (this._vaultEpoch !== expectedEpoch) return false;
    await this.ctx.storage.put(STORAGE_KEYS.webhook, enc);
    return true;
  }

  /**
   * Unified Durable Object single-alarm multiplexer.
   * Schedules `min(grabWake, gradesWake, examsWake, keepaliveWake)` or deletes any
   * pending alarm when all background tasks are OFF/idle (zero Free Plan background wakeups).
   */
  async _scheduleNextAlarm(config, expectedEpoch = this._vaultEpoch) {
    if (this._vaultEpoch !== expectedEpoch) return;
    const nowMs = this._now();
    const candidates = [];

    if (config.grabEnabled) {
      const grabWake = computeNextGrabWakeMs(this._grab, nowMs);
      if (grabWake !== null) candidates.push(grabWake);
    }

    const gradesWake = computeNextSubMonitorWakeMs(this._monitor.grades, nowMs);
    if (gradesWake !== null) candidates.push(gradesWake);

    const examsWake = computeNextSubMonitorWakeMs(this._monitor.exams, nowMs);
    if (examsWake !== null) candidates.push(examsWake);

    const scheduleWake = computeNextSubMonitorWakeMs(this._monitor.schedule, nowMs);
    if (scheduleWake !== null) candidates.push(scheduleWake);

    const keepaliveMs = this._effectiveKeepaliveMs(config);
    let pausedByKeepaliveMaxIdle = false;
    if (keepaliveMs > 0 && this._meta && this._jar.hasActiveCookies(nowMs)) {
      const lastAccess = this._meta.lastClientAccessAtMs || this._meta.authenticatedAtMs || nowMs;
      const withinIdleLimit =
        config.keepaliveMaxIdleMs <= 0 || nowMs - lastAccess <= config.keepaliveMaxIdleMs;
      if (withinIdleLimit) {
        candidates.push(nowMs + keepaliveMs);
      } else {
        pausedByKeepaliveMaxIdle = true;
      }
    }

    if (candidates.length === 0) {
      this._nextAlarmMs = null;
      if (!pausedByKeepaliveMaxIdle && typeof this.ctx.storage.deleteAlarm === "function") {
        await this.ctx.storage.deleteAlarm();
      }
      return;
    }

    const earliest = Math.min(...candidates);
    this._nextAlarmMs = earliest;
    await this.ctx.storage.setAlarm(earliest);
  }

  async _notifyEvents(config, notifications = []) {
    if (!Array.isArray(notifications) || notifications.length === 0) return;
    for (const n of notifications) {
      if (!shouldSendWebhookForEvent(this._webhook, n.event)) continue;
      const res = await dispatchWebhookNotification({
        cfg: this._webhook,
        event: n.event,
        title: n.title,
        body: n.body,
        meta: {
          schoolId: config.schoolId,
          schoolName: config.schoolName,
          taskId: n.taskId || "",
        },
        fetchImpl: this._fetchImpl(),
        allowPrivateLoopback: this._allowLoopback(),
        nowFn: () => this._now(),
      });
      this._webhook.lastSentAtMs = this._now();
      this._webhook.lastError = res.ok ? "" : (res.error || "");
      await this._persistWebhook(config, this._vaultEpoch);
    }
  }

  async _ensureAuthenticated(config, { force = false, staleGeneration = null } = {}) {
    await this._ensureHydrated(config);
    if (this._loginPromise) {
      return this._loginPromise;
    }
    if (
      force &&
      staleGeneration !== null &&
      this._authGeneration > staleGeneration &&
      this._meta &&
      this._jar.hasActiveCookies(this._now())
    ) {
      return this._meta;
    }
    if (!force && this._meta && this._jar.hasActiveCookies(this._now())) {
      return this._meta;
    }

    const generationBeforeLogin = this._authGeneration;
    const loginEpoch = this._vaultEpoch;
    const promise = (async () => {
      const nowMs = this._now();
      const authResult = await authenticatePortalSession({
        config,
        jar: null,
        fetchImpl: this._fetchImpl(),
        timeoutMs: this._timeoutMs(),
        allowPrivateLoopback: this._allowLoopback(),
        nowFn: () => this._now(),
      });

      if (this._vaultEpoch !== loginEpoch) {
        throw new PortalProtocolError(
          "SESSION_EXPIRED",
          "云端托管会话已在认证期间被主动注销或轮换，请重试",
          401,
        );
      }

      const commitMs = this._now();
      const previousId = this._meta?.studentInfo?.studentId;
      const nextId = authResult.identity.studentId || config.username;
      if (this._meta?.cookieInjected && previousId && previousId !== nextId) {
        throw new PortalProtocolError("SESSION_EXPIRED", "上报会话已失效，请重新上报该账号的 Cookie", 401);
      }
      this._jar.replaceFrom(authResult.jar, commitMs);
      const cacheScope = previousId && previousId === nextId
        ? this._meta.cacheScope
        : crypto.randomUUID();
      const nextGen = Math.max(this._authGeneration, generationBeforeLogin) + 1;
      this._authGeneration = nextGen;
      this._meta = {
        effectiveBaseUrl: authResult.effectiveBaseUrl,
        systemId: authResult.systemId,
        username: config.username || authResult.identity.studentId || "",
        studentInfo: {
          name: authResult.identity.name || "",
          studentId: authResult.identity.studentId || config.username || "",
          department: authResult.identity.department || "",
          className: authResult.identity.className || "",
        },
        authGeneration: nextGen,
        cacheScope,
        cookieInjected: this._meta?.cookieInjected === true,
        authenticatedAtMs: nowMs,
        lastVerifiedAtMs: commitMs,
        lastClientAccessAtMs: this._meta?.lastClientAccessAtMs || commitMs,
      };
      await this._persistState(config, loginEpoch);
      await this._scheduleNextAlarm(config, loginEpoch);
      return this._meta;
    })().finally(() => {
      if (this._loginPromise === promise) {
        this._loginPromise = null;
      }
    });

    this._loginPromise = promise;
    return promise;
  }

  _requireGrabEnabled(config) {
    if (!config.grabEnabled) {
      throw new PortalProtocolError(
        "FEATURE_DISABLED",
        "云端抢课功能当前已关闭（如需开启，请在 Worker 环境变量中设置 GRAB_ENABLED=true）",
        403,
      );
    }
  }

  _countActiveCloudTasks(config) {
    let count = 0;
    if (this._monitor.grades.enabled) count += 1;
    if (this._monitor.exams.enabled) count += 1;
    if (this._monitor.schedule.enabled) count += 1;
    if (this._effectiveKeepaliveMs(config) > 0) count += 1;
    if (config.grabEnabled && this._grab.running && !this._grab.stopped) {
      count += (this._grab.tasks || []).filter((t) => t.enabled && !isGrabTaskDone(t)).length;
    }
    return count;
  }

  _formatSessionResponse(config, { alive }) {
    const nowMs = this._now();
    const meta = this._meta;
    const effectiveBaseUrl = meta?.effectiveBaseUrl || config.portalUrl;
    const systemId =
      meta?.systemId ||
      (config.system === "auto"
        ? (effectiveBaseUrl.toLowerCase().includes("/jsxsd") ? "QZ" : "ZF")
        : config.system);

    const identityObj = meta?.studentInfo || {
      name: "",
      studentId: config.username || "",
      department: "",
      className: "",
    };

    const keepaliveIntervalSec = Math.floor(this._effectiveKeepaliveMs(config) / 1000);
    return {
      ok: true,
      authenticated: Boolean(meta && this._jar.hasActiveCookies(nowMs)),
      alive,
      schoolId: config.schoolId,
      schoolName: config.schoolName,
      baseUrl: effectiveBaseUrl,
      casBaseUrl: config.casUrl || "",
      systemId,
      allowedHosts: config.allowedHosts,
      requireSecure: config.requireSecure,
      hasPasswordAuth: Boolean(config.hasPasswordAuth),
      hasStaticCredentials: Boolean(config.hasStaticCredentials),
      username: meta?.username || config.username || "",
      identity: identityObj,
      studentInfo: identityObj,
      authenticatedAt: meta?.authenticatedAtMs
        ? new Date(meta.authenticatedAtMs).toISOString()
        : null,
      lastVerifiedAt: meta?.lastVerifiedAtMs
        ? new Date(meta.lastVerifiedAtMs).toISOString()
        : null,
      keepaliveMode: keepaliveIntervalSec > 0 ? "alarm" : "lazy",
      keepaliveIntervalSec,
      capabilities: [
        "proxy",
        "proxy-cache",
        "cookie-push",
        "cloud-tasks",
        ...(config.grabEnabled ? ["cloud-grab"] : []),
        "webhook",
        "monitor",
        "webcal",
      ],
      grabEnabled: Boolean(config.grabEnabled),
      grabRunning: config.grabEnabled ? Boolean(this._grab.running && !this._grab.stopped) : false,
      monitorGradesEnabled: Boolean(this._monitor.grades.enabled),
      monitorExamsEnabled: Boolean(this._monitor.exams.enabled),
      monitorScheduleEnabled: Boolean(this._monitor.schedule.enabled),
      activeTaskCount: this._countActiveCloudTasks(config),
      nextAlarmAt: this._nextAlarmMs ? new Date(this._nextAlarmMs).toISOString() : null,
      unreadableVault: {
        cookies: this._formatUnreadableEnvelope("cookies"),
        webhook: this._formatUnreadableEnvelope("webhook"),
      },
    };
  }

  async _readJsonBody(request, maxBytes = MAX_CONTROL_JSON_BYTES) {
    let raw;
    try {
      raw = await readBoundedResponseBytes(request, maxBytes);
    } catch (err) {
      if (err instanceof PortalProtocolError) {
        throw new PortalProtocolError(
          "PAYLOAD_TOO_LARGE",
          `请求体超过安全大小上限（${maxBytes} bytes）`,
          413,
        );
      }
      throw new PortalProtocolError("VALIDATION_FAILED", "读取请求体失败", 400);
    }
    if (raw.byteLength === 0) return {};
    let parsed;
    try {
      parsed = JSON.parse(new TextDecoder().decode(raw));
    } catch {
      throw new PortalProtocolError("VALIDATION_FAILED", "无效的 JSON 请求体", 400);
    }
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      throw new PortalProtocolError("VALIDATION_FAILED", "请求体必须是 JSON 对象", 400);
    }
    return parsed;
  }

  async fetch(request) {
    try {
      const config = parsePortalEnvConfig(this.env);
      const url = new URL(request.url);
      const path = url.pathname;
      const method = request.method.toUpperCase();

      // --- Session Management ---
      if (path === "/v1/session" && method === "GET") {
        return await this._handleGetSession(url, config);
      }
      if (path === "/v1/session/refresh" && method === "POST") {
        await this._ensureAuthenticated(config, { force: true });
        const refreshEpoch = this._vaultEpoch;
        this._bumpProxyCacheGlobalVersion();
        await this._proxyCache.clearAll();
        if (this._meta) {
          this._meta.lastClientAccessAtMs = this._now();
          await this._persistState(config, refreshEpoch);
          await this._scheduleNextAlarm(config, refreshEpoch);
        }
        return jsonOut(200, this._formatSessionResponse(config, { alive: true }));
      }
      if (path === "/v1/session/cookies" && method === "POST") {
        return await this._handlePushCookies(request, config);
      }
      if (path === "/v1/session" && method === "DELETE") {
        await this._ensureHydrated(config);
        this._vaultEpoch += 1;
        this._loginPromise = null;
        this._jar = new ServerCookieJar();
        this._meta = null;
        this._scopeCache = { baseUrl: "", scopes: null, expiresAtMs: 0 };
        this._bumpProxyCacheGlobalVersion();
        // Also pause running cloud grab if session is explicitly wiped by user.
        if (this._grab.running) {
          this._grab.running = false;
          await this.ctx.storage.put(STORAGE_KEYS.grab, this._grab);
        }
        await this.ctx.storage.delete(STORAGE_KEYS.cookies);
        await this.ctx.storage.delete(STORAGE_KEYS.meta);
        await this._clearUnreadableEnvelope("cookies");
        await this._proxyCache.clearAll();
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, { ok: true, cleared: true });
      }

      // --- Stateful Portal Proxy & Proxy Cache Management ---
      if (path === "/v1/proxy" && method === "POST") {
        return await this._handleProxy(request, config);
      }
      if (path === "/v1/selection" && method === "POST") {
        return await this._handleProxy(request, config, true);
      }
      if (path === "/v1/cache" && method === "GET") {
        await this._ensureHydrated(config);
        return jsonOut(200, await this._proxyCache.getStatsPayload(config, this._now()));
      }
      if (path === "/v1/cache" && method === "DELETE") {
        await this._ensureHydrated(config);
        const queryCat = (url.searchParams.get("category") || "").trim().toLowerCase();
        let category = queryCat;
        if (!category) {
          try {
            const body = await this._readJsonBody(request);
            if (typeof body.category === "string") {
              category = body.category.trim().toLowerCase();
            }
          } catch {
            // Empty or non-JSON DELETE body clears all cache entries.
          }
        }
        this._bumpProxyCacheGlobalVersion();
        const clearedCount = category
          ? await this._proxyCache.invalidateCategories([category])
          : await this._proxyCache.clearAll();
        return jsonOut(200, {
          ok: true,
          clearedCount,
          category: category || "all",
        });
      }

      // --- Unified Cloud Task Center (/v1/tasks & /v1/tasks/:taskId) ---
      if (path === "/v1/tasks" && method === "GET") {
        await this._ensureHydrated(config);
        return jsonOut(200, this._buildTasksListPayload(config));
      }
      if (path.startsWith("/v1/tasks/")) {
        return await this._handleTaskRoute(request, url, config);
      }

      // --- Cloud Unattended Grab Engine (/v1/grab*) ---
      if (path === "/v1/grab" || path.startsWith("/v1/grab/")) {
        this._requireGrabEnabled(config);
      }
      if (path === "/v1/grab" && method === "GET") {
        await this._ensureHydrated(config);
        return jsonOut(200, {
          ok: true,
          ...formatGrabSnapshot(this._grab, this._now()),
        });
      }
      if (path === "/v1/grab/queue" && (method === "PUT" || method === "POST")) {
        return await this._handleUpdateGrabQueue(request, config);
      }
      if (path === "/v1/grab/start" && method === "POST") {
        return await this._handleStartGrab(request, config);
      }
      if (path === "/v1/grab/pause" && method === "POST") {
        await this._ensureHydrated(config);
        const nowMs = this._now();
        this._grabRevision += 1;
        this._grab.running = false;
        this._grab.updatedAtMs = nowMs;
        appendGrabLog(this._grab, { status: "PAUSED", message: "用户已暂停云端抢课轮询" }, nowMs);
        await this._persistGrab();
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, { ok: true, ...formatGrabSnapshot(this._grab, nowMs) });
      }
      if (path === "/v1/grab/step" && method === "POST") {
        return await this._handleStepGrab(request, config);
      }
      if (path === "/v1/grab" && method === "DELETE") {
        await this._ensureHydrated(config);
        this._grabRevision += 1;
        this._grab = createInitialGrabState();
        await this._persistGrab();
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, { ok: true, ...formatGrabSnapshot(this._grab, this._now()) });
      }

      // --- Multi-provider Webhook Center (/v1/webhook*) ---
      if (path === "/v1/webhook" && method === "GET") {
        await this._ensureHydrated(config);
        return jsonOut(200, {
          ok: true,
          ...sanitizeWebhookConfigForClient(this._webhook),
          unreadableEnvelope: this._formatUnreadableEnvelope("webhook"),
        });
      }
      if (path === "/v1/webhook" && (method === "PUT" || method === "POST")) {
        return await this._handleUpdateWebhook(request, config);
      }
      if (path === "/v1/webhook" && method === "DELETE") {
        await this._ensureHydrated(config);
        this._webhook = createDefaultWebhookConfig();
        if (this.env.NOTIFY_WEBHOOK_URL) {
          await this._persistWebhook(config);
        } else {
          await this.ctx.storage.delete(STORAGE_KEYS.webhook);
        }
        await this._clearUnreadableEnvelope("webhook");
        return jsonOut(200, { ok: true, ...sanitizeWebhookConfigForClient(this._webhook) });
      }
      if (path === "/v1/webhook/test" && method === "POST") {
        return await this._handleTestWebhook(config);
      }

      // --- Periodic Grade, Exam & Schedule Monitor (/v1/monitor*) ---
      if (path === "/v1/monitor" && method === "GET") {
        await this._ensureHydrated(config);
        const nowMs = this._now();
        return jsonOut(200, {
          ok: true,
          grades: formatSingleMonitorView(this._monitor.grades, nowMs),
          exams: formatSingleMonitorView(this._monitor.exams, nowMs),
          schedule: formatSingleMonitorView(this._monitor.schedule, nowMs),
        });
      }
      if (path === "/v1/monitor" && (method === "PUT" || method === "PATCH" || method === "POST")) {
        return await this._handleUpdateMonitor(request, config);
      }
      if (path === "/v1/monitor/check" && method === "POST") {
        return await this._handleManualMonitorCheck(request, config);
      }

      // --- WebCAL Read-Only Calendar Subscription (/v1/calendar*) ---
      if (path === "/v1/calendar/config" && method === "GET") {
        return await this._handleGetCalendarConfig(config);
      }
      if (path === "/v1/calendar/token/rotate" && method === "POST") {
        return await this._handleRotateCalendarToken(url, config);
      }
      if (path === "/v1/calendar/snapshot" && method === "PUT") {
        return await this._handlePutCalendarSnapshot(request, config);
      }
      if (path === "/v1/calendar" && method === "DELETE") {
        return await this._handleDeleteCalendar(config);
      }
      if (
        (method === "GET" || method === "HEAD") &&
        /^\/v1\/calendar\/([^/]+)\.ics$/.test(path)
      ) {
        return await this._handleGetCalendarFeed(request, url, config);
      }

      return jsonOut(404, { status: "NOT_FOUND", error: "Not Found" });
    } catch (err) {
      if (err instanceof PortalProtocolError) {
        return jsonOut(err.httpStatus || 502, {
          status: err.status,
          error: err.message,
        });
      }
      return jsonOut(500, {
        status: "INTERNAL_ERROR",
        error: "网关内部处理异常",
      });
    }
  }

  async _handleGetSession(url, config) {
    await this._ensureHydrated(config);
    const offline = url.searchParams.get("offline") === "1";
    if (offline) {
      await this._scheduleNextAlarm(config, this._vaultEpoch);
      return jsonOut(200, this._formatSessionResponse(config, { alive: null }));
    }

    if (this._loginPromise) {
      await this._loginPromise;
    }

    const reqEpoch = this._vaultEpoch;
    const forceProbe = url.searchParams.get("probe") === "1";
    const nowMs = this._now();
    if (this._meta) {
      this._meta.lastClientAccessAtMs = nowMs;
    }

    const recentlyVerified =
      !forceProbe &&
      config.sessionVerifyTtlMs > 0 &&
      this._meta &&
      this._jar.hasActiveCookies(nowMs) &&
      typeof this._meta.lastVerifiedAtMs === "number" &&
      nowMs - this._meta.lastVerifiedAtMs >= 0 &&
      nowMs - this._meta.lastVerifiedAtMs < config.sessionVerifyTtlMs;

    if (recentlyVerified) {
      if (this._effectiveKeepaliveMs(config) > 0) {
        await this._persistState(config, reqEpoch);
      }
      await this._scheduleNextAlarm(config, reqEpoch);
      return jsonOut(200, this._formatSessionResponse(config, { alive: true }));
    }

    const preProbeGen = this._authGeneration;
    let alive = false;
    if (this._meta && this._jar.hasActiveCookies(nowMs)) {
      const probe = await probeSessionAlive({
        effectiveBaseUrl: this._meta.effectiveBaseUrl,
        systemId: this._meta.systemId,
        jar: this._jar,
        policy: {
          allowedHosts: config.allowedHosts,
          requireSecure: config.requireSecure,
        },
        fetchImpl: this._fetchImpl(),
        timeoutMs: this._timeoutMs(),
        allowPrivateLoopback: this._allowLoopback(),
        nowFn: () => this._now(),
      });
      if (this._vaultEpoch !== reqEpoch) {
        throw new PortalProtocolError(
          "SESSION_EXPIRED",
          "云端托管会话已在探测期间被主动注销",
          401,
        );
      }
      if (probe.alive && this._meta) {
        alive = true;
        this._meta.lastVerifiedAtMs = this._now();
        if (probe.identity.name && !this._meta.studentInfo?.name) {
          this._meta.studentInfo.name = probe.identity.name;
        }
        await this._persistState(config, reqEpoch);
        await this._scheduleNextAlarm(config, reqEpoch);
      }
    }

    if (!alive) {
      await this._ensureAuthenticated(config, {
        force: true,
        staleGeneration: preProbeGen,
      });
      const postAuthEpoch = this._vaultEpoch;
      if (this._meta) {
        this._meta.lastClientAccessAtMs = this._now();
        await this._persistState(config, postAuthEpoch);
        await this._scheduleNextAlarm(config, postAuthEpoch);
      }
      alive = true;
    }

    return jsonOut(200, this._formatSessionResponse(config, { alive: true }));
  }

  async _handlePushCookies(request, config) {
    await this._ensureHydrated(config);
    const body = await this._readJsonBody(request);
    const targetBaseUrl = body.portalUrl
      ? String(body.portalUrl).trim().replace(/\/+$/, "")
      : config.portalUrl;

    if (!isHostAllowed(targetBaseUrl, config.allowedHosts, config.requireSecure)) {
      throw new PortalProtocolError(
        "UNTRUSTED_URL",
        `Cookie 注入目标域名不在当前 Worker 允许列表内：${targetBaseUrl}`,
        403,
      );
    }
    const parsedHost = new URL(targetBaseUrl).hostname;
    if (!this._allowLoopback() && isPrivateOrLoopbackHost(parsedHost)) {
      throw new PortalProtocolError(
        "UNTRUSTED_URL",
        `SSRF 防护拦截：禁止向内网或环回地址注入会话（${parsedHost}）`,
        403,
      );
    }

    const nowMs = this._now();
    const stagingJar = new ServerCookieJar();
    const rawCookies = body.cookies;
    let absorbedCount = 0;

    if (typeof rawCookies === "string") {
      absorbedCount = stagingJar.absorbSeedCookies(rawCookies, targetBaseUrl, nowMs);
    } else if (Array.isArray(rawCookies)) {
      for (const item of rawCookies) {
        if (typeof item === "string") {
          if (item.includes(";") && /\b(?:path|domain|httponly|secure)\b/i.test(item)) {
            if (stagingJar.absorbSetCookie(item, targetBaseUrl, nowMs)) absorbedCount += 1;
          } else {
            absorbedCount += stagingJar.absorbSeedCookies(item, targetBaseUrl, nowMs);
          }
        } else if (item && typeof item === "object" && item.name && item.value !== undefined) {
          absorbedCount += stagingJar.absorbSeedCookies(
            `${item.name}=${item.value}`,
            targetBaseUrl,
            nowMs,
          );
        }
      }
    } else if (rawCookies && typeof rawCookies === "object") {
      absorbedCount = stagingJar.absorbSeedCookies(JSON.stringify(rawCookies), targetBaseUrl, nowMs);
    }

    if (absorbedCount === 0 || !stagingJar.hasActiveCookies(nowMs)) {
      throw new PortalProtocolError(
        "VALIDATION_FAILED",
        "未能从请求中解析到合法的教务会话 Cookie",
        400,
      );
    }

    const resolvedSystem =
      body.systemId && ["ZF", "ZF_OLD", "QZ", "QZ_OLD"].includes(String(body.systemId).toUpperCase())
        ? String(body.systemId).toUpperCase()
        : (config.system === "auto"
            ? (targetBaseUrl.toLowerCase().includes("/jsxsd") ? "QZ" : "ZF")
            : config.system);

    const epochBeforeProbe = this._vaultEpoch;
    const probe = await probeSessionAlive({
      effectiveBaseUrl: targetBaseUrl,
      systemId: resolvedSystem,
      jar: stagingJar,
      policy: {
        allowedHosts: config.allowedHosts,
        requireSecure: config.requireSecure,
      },
      fetchImpl: this._fetchImpl(),
      timeoutMs: this._timeoutMs(),
      allowPrivateLoopback: this._allowLoopback(),
      nowFn: () => this._now(),
    });

    if (!probe.alive) {
      throw new PortalProtocolError(
        "SESSION_EXPIRED",
        "上报的 Cookie 未通过教务在线探活核验，请确认浏览器内已完成教务登录",
        401,
      );
    }
    if (this._vaultEpoch !== epochBeforeProbe) {
      throw new PortalProtocolError("SESSION_EXPIRED", "会话已在探测期间变更，请重试", 401);
    }

    const commitMs = this._now();
    const activeEpoch = ++this._vaultEpoch;
    this._jar = stagingJar;
    this._loginPromise = null;
    this._scopeCache = { baseUrl: "", scopes: null, expiresAtMs: 0 };
    this._inFlightProxy.clear();
    this._authGeneration += 1;
    const resolvedUsername =
      String(body.username || "").trim() ||
      probe.identity.studentId ||
      config.username ||
      this._meta?.username ||
      "";
    this._meta = {
      effectiveBaseUrl: probe.effectiveBaseUrl || targetBaseUrl,
      systemId: probe.systemId || resolvedSystem,
      username: resolvedUsername,
      studentInfo: {
        name: probe.identity.name || "",
        studentId: probe.identity.studentId || resolvedUsername,
        department: probe.identity.department || "",
        className: probe.identity.className || "",
      },
      authGeneration: this._authGeneration,
      cacheScope: crypto.randomUUID(),
      cookieInjected: true,
      authenticatedAtMs: commitMs,
      lastVerifiedAtMs: commitMs,
      lastClientAccessAtMs: commitMs,
    };

    if (this._grab.running) {
      this._grab.running = false;
      await this._persistGrab(activeEpoch);
    }
    if (body.keepaliveIntervalSec !== undefined && body.keepaliveIntervalSec !== null) {
      const sec = Number.parseInt(String(body.keepaliveIntervalSec), 10);
      if (!Number.isNaN(sec) && sec >= 0) {
        if (sec === 0) {
          this._keepaliveTask.overrideEnabled = false;
        } else {
          this._keepaliveTask.overrideEnabled = true;
          this._keepaliveTask.intervalSec = Math.min(7200, Math.max(60, sec));
        }
        await this._persistKeepaliveTask(activeEpoch);
      }
    }

    this._bumpProxyCacheGlobalVersion();
    await this._proxyCache.clearAll();
    await this._persistState(config, activeEpoch);
    await this._scheduleNextAlarm(config, activeEpoch);
    this._requireProxyEpoch(activeEpoch, false);
    return jsonOut(200, {
      ...this._formatSessionResponse(config, { alive: true }),
      injectedCookieCount: this._jar.size(commitMs),
    });
  }

  // -------------------------------------------------------------------------
  // Cloud Grab Engine Handlers & Execution
  // -------------------------------------------------------------------------

  async _handleUpdateGrabQueue(request, config) {
    await this._ensureHydrated(config);
    const body = await this._readJsonBody(request);
    // Serialize queue mutations behind any in-flight tick so newly committed
    // SUCCEEDED / NEEDS_CONFIRMATION outcomes are never lost or clobbered.
    if (this._grabStepPromise) {
      await this._grabStepPromise.catch(() => {});
    }
    const nowMs = this._now();
    // Security Redline #2: Updating queue NEVER auto-starts write loop!
    this._grabRevision += 1;
    this._grab = applyGrabQueueUpdate(this._grab, body, nowMs);
    await this._persistGrab();
    await this._scheduleNextAlarm(config, this._vaultEpoch);
    return jsonOut(200, { ok: true, ...formatGrabSnapshot(this._grab, nowMs) });
  }

  async _handleStartGrab(request, config) {
    await this._ensureHydrated(config);
    const body = await this._readJsonBody(request);
    // Security Redline #2: Require explicit `confirmed === true` before starting write loop!
    if (body.confirmed !== true) {
      throw new PortalProtocolError(
        "VALIDATION_FAILED",
        "启动云端抢课必须显式传入二次确认标记 confirmed: true（红线 #2）",
        400,
      );
    }
    if (this._grabStepPromise) {
      await this._grabStepPromise.catch(() => {});
    }
    const nowMs = this._now();
    if (Array.isArray(body.tasks) || (body.merge === true && Array.isArray(body.localTasks))) {
      this._grabRevision += 1;
      this._grab = applyGrabQueueUpdate(this._grab, body, nowMs);
    }
    const runnable = (this._grab.tasks || []).filter((t) => t.enabled && !isGrabTaskDone(t));
    if (runnable.length === 0) {
      throw new PortalProtocolError(
        "VALIDATION_FAILED",
        "云端抢课队列中没有待执行的启用任务，请先同步候选课程",
        400,
      );
    }

    this._grab.stopped = false;
    this._grab.stopReason = "";
    this._grab.running = true;
    this._grab.updatedAtMs = nowMs;
    appendGrabLog(
      this._grab,
      {
        status: "STARTED",
        message: `用户已二次确认启动云端无人值守抢课（共 ${runnable.length} 项启用任务）`,
      },
      nowMs,
    );

    // Execute first immediate tick if any task is ready now (or needs prewarm now).
    await this._executeGrabTick(config);
    return jsonOut(200, { ok: true, ...formatGrabSnapshot(this._grab, this._now()) });
  }

  async _handleStepGrab(request, config) {
    await this._ensureHydrated(config);
    const body = await this._readJsonBody(request);
    if (body.confirmed !== true) {
      throw new PortalProtocolError(
        "VALIDATION_FAILED",
        "执行云端单拍抢课必须显式传入二次确认标记 confirmed: true（红线 #2）",
        400,
      );
    }
    this._grab.stopped = false;
    this._grab.stopReason = "";
    await this._executeGrabTick(config, { singleStepTaskId: body.taskId || null });
    return jsonOut(200, { ok: true, ...formatGrabSnapshot(this._grab, this._now()) });
  }

  async _executeGrabTick(config, { singleStepTaskId = null } = {}) {
    if (this._grabStepPromise) {
      return this._grabStepPromise;
    }
    const tickEpoch = this._vaultEpoch;
    const tickRevision = this._grabRevision;
    const startLogCount = (this._grab.logs || []).length;
    const promise = (async () => {
      const policy = {
        allowedHosts: config.allowedHosts,
        requireSecure: config.requireSecure,
      };
      const ensureReady = async () => {
        this._requireProxyEpoch(tickEpoch, false);
        const meta = await this._ensureAuthenticated(config, { force: false });
        this._requireProxyEpoch(tickEpoch, false);
        return meta;
      };

      let workingState = structuredClone(this._grab);
      if (singleStepTaskId) {
        workingState.tasks = workingState.tasks.map((t) => ({
          ...t,
          enabled: t.id === singleStepTaskId ? true : false,
        }));
      }

      const { state: advanced, notifications } = await stepCloudGrabEngine({
        state: workingState,
        nowMs: this._now(),
        prewarmFn: async () => {
          const meta = await ensureReady();
          await loadZfScopes({
            effectiveBaseUrl: meta.effectiveBaseUrl,
            jar: this._jar,
            policy,
            fetchImpl: this._fetchImpl(),
            timeoutMs: this._timeoutMs(),
            allowPrivateLoopback: this._allowLoopback(),
            nowFn: () => this._now(),
            scopeCache: this._scopeCache,
            forceRefresh: true,
          });
        },
        selectFn: async (target, task, { beforeWriteGuard } = {}) => {
          let meta;
          try {
            meta = await ensureReady();
          } catch (err) {
            return {
              status: err instanceof PortalProtocolError ? err.status : "SESSION_EXPIRED",
              message: err.message || String(err),
            };
          }
          const preGen = this._authGeneration;
          let res = await submitZfGrabSelection({
            target,
            requireExactMatch: task.requireExactMatch,
            confirmed: true,
            sessionIsCurrent: () => this._vaultEpoch === tickEpoch,
            beforeWriteGuard,
            effectiveBaseUrl: meta.effectiveBaseUrl,
            jar: this._jar,
            policy,
            fetchImpl: this._fetchImpl(),
            timeoutMs: this._timeoutMs(),
            allowPrivateLoopback: this._allowLoopback(),
            nowFn: () => this._now(),
            scopeCache: this._scopeCache,
          });
          if (res.status === "SESSION_EXPIRED" && config.hasPasswordAuth &&
              this._vaultEpoch === tickEpoch) {
            try {
              meta = await this._ensureAuthenticated(config, {
                force: true,
                staleGeneration: preGen,
              });
              this._requireProxyEpoch(tickEpoch, false);
              res = await submitZfGrabSelection({
                target,
                requireExactMatch: task.requireExactMatch,
                confirmed: true,
                sessionIsCurrent: () => this._vaultEpoch === tickEpoch,
                beforeWriteGuard,
                effectiveBaseUrl: meta.effectiveBaseUrl,
                jar: this._jar,
                policy,
                fetchImpl: this._fetchImpl(),
                timeoutMs: this._timeoutMs(),
                allowPrivateLoopback: this._allowLoopback(),
                nowFn: () => this._now(),
                scopeCache: this._scopeCache,
              });
            } catch (reErr) {
              return {
                status: reErr instanceof PortalProtocolError ? reErr.status : "SESSION_EXPIRED",
                message: reErr.message || String(reErr),
              };
            }
          }
          return res;
        },
        verifyFn: async (target) => {
          const meta = await ensureReady();
          return verifyZfTargetInChosenList({
            target,
            effectiveBaseUrl: meta.effectiveBaseUrl,
            jar: this._jar,
            policy,
            fetchImpl: this._fetchImpl(),
            timeoutMs: this._timeoutMs(),
            allowPrivateLoopback: this._allowLoopback(),
            nowFn: () => this._now(),
            scopeCache: this._scopeCache,
          });
        },
      });

      if (this._vaultEpoch !== tickEpoch) return;

      const { state: reconciled, discardedClearedQueue } = reconcileLiveGrabTickResult(
        this._grab,
        advanced,
        {
          singleStepTaskId,
          revisionChanged: this._grabRevision !== tickRevision,
          startLogCount,
          nowMs: this._now(),
        },
      );
      this._grab = reconciled;

      if (this._meta) {
        await this._persistState(config, tickEpoch);
      }
      // If the queue was explicitly cleared while this tick was in flight, avoid overwriting
      // cleared storage with stale state and keep alarm cleared.
      if (!discardedClearedQueue) {
        await this._persistGrab(tickEpoch);
      }
      if (
        Array.isArray(notifications) &&
        notifications.some((n) => n && n.event === "grab_success")
      ) {
        this._bumpProxyCacheGlobalVersion();
        await this._proxyCache.invalidateCategories(["schedule", "enrolled"]);
      }
      await this._scheduleNextAlarm(config, tickEpoch);
      await this._notifyEvents(config, notifications);
    })().finally(() => {
      if (this._grabStepPromise === promise) {
        this._grabStepPromise = null;
      }
    });

    this._grabStepPromise = promise;
    return promise;
  }

  // -------------------------------------------------------------------------
  // Webhook & Monitor Handlers
  // -------------------------------------------------------------------------

  async _handleUpdateWebhook(request, config) {
    await this._ensureHydrated(config);
    const body = await this._readJsonBody(request);
    const next = { ...this._webhook };

    if (body.url !== undefined) {
      const trimmed = String(body.url || "").trim();
      if (trimmed) {
        next.url = validateWebhookUrl(trimmed, {
          allowPrivateLoopback: this._allowLoopback(),
        });
      } else {
        next.url = "";
      }
    }
    if (body.provider !== undefined) {
      next.provider = String(body.provider || "auto").trim().toLowerCase() || "auto";
    }
    if (body.secret !== undefined) {
      next.secret = String(body.secret || "").trim();
    }
    if (body.telegramChatId !== undefined) {
      next.telegramChatId = String(body.telegramChatId || "").trim();
    }
    if (body.enabled !== undefined) {
      next.enabled = Boolean(body.enabled);
    } else if (next.url) {
      next.enabled = true;
    }
    if (body.onGrabSuccess !== undefined) next.onGrabSuccess = Boolean(body.onGrabSuccess);
    if (body.onGrabError !== undefined) next.onGrabError = Boolean(body.onGrabError);
    if (body.onGradeChange !== undefined) next.onGradeChange = Boolean(body.onGradeChange);
    if (body.onExamChange !== undefined) next.onExamChange = Boolean(body.onExamChange);
    if (body.onScheduleChange !== undefined) next.onScheduleChange = Boolean(body.onScheduleChange);

    next.updatedAtMs = this._now();
    this._webhook = next;
    await this._persistWebhook(config);
    return jsonOut(200, {
      ok: true,
      ...sanitizeWebhookConfigForClient(this._webhook),
      unreadableEnvelope: this._formatUnreadableEnvelope("webhook"),
    });
  }

  async _handleTestWebhook(config) {
    await this._ensureHydrated(config);
    if (!String(this._webhook.url || "").trim()) {
      throw new PortalProtocolError("VALIDATION_FAILED", "尚未配置 Webhook URL", 400);
    }
    const res = await dispatchWebhookNotification({
      cfg: { ...this._webhook, enabled: true },
      event: "test",
      title: "🔔 CourseLens 云端网关推送连通性测试",
      body: `学校：${config.schoolName}（${config.schoolId}）\n状态：Webhook 推送通道工作正常！`,
      meta: { schoolId: config.schoolId, schoolName: config.schoolName },
      fetchImpl: this._fetchImpl(),
      allowPrivateLoopback: this._allowLoopback(),
      nowFn: () => this._now(),
    });
    this._webhook.lastSentAtMs = this._now();
    this._webhook.lastError = res.ok ? "" : (res.error || "");
    await this._persistWebhook(config);
    if (!res.ok) {
      return jsonOut(502, {
        ok: false,
        status: "WEBHOOK_FAILED",
        error: res.error || "Webhook 测试发送失败",
      });
    }
    return jsonOut(200, {
      ok: true,
      provider: res.provider,
      ...sanitizeWebhookConfigForClient(this._webhook),
    });
  }

  async _handleUpdateMonitor(request, config) {
    await this._ensureHydrated(config);
    const body = await this._readJsonBody(request);
    const hasGradesTarget =
      (body.grades && typeof body.grades === "object") ||
      body.gradesEnabled !== undefined;
    const hasExamsTarget =
      (body.exams && typeof body.exams === "object") ||
      body.examsEnabled !== undefined;
    const hasScheduleTarget =
      (body.schedule && typeof body.schedule === "object") ||
      body.scheduleEnabled !== undefined;
    const hasAnySpecificTarget = hasGradesTarget || hasExamsTarget || hasScheduleTarget;

    if (body.grades && typeof body.grades === "object") {
      this._applySingleMonitorPatch("grades", body.grades);
    }
    if (body.exams && typeof body.exams === "object") {
      this._applySingleMonitorPatch("exams", body.exams);
    }
    if (body.schedule && typeof body.schedule === "object") {
      this._applySingleMonitorPatch("schedule", body.schedule);
    }
    if (body.gradesEnabled !== undefined) {
      this._applySingleMonitorPatch("grades", { enabled: Boolean(body.gradesEnabled) });
    }
    if (body.examsEnabled !== undefined) {
      this._applySingleMonitorPatch("exams", { enabled: Boolean(body.examsEnabled) });
    }
    if (body.scheduleEnabled !== undefined) {
      this._applySingleMonitorPatch("schedule", { enabled: Boolean(body.scheduleEnabled) });
    }
    if (body.intervalSec !== undefined) {
      if (!hasAnySpecificTarget || hasGradesTarget) {
        this._monitor.grades.intervalSec = clampMonitorIntervalSec(body.intervalSec, 1800);
      }
      if (!hasAnySpecificTarget || hasExamsTarget) {
        this._monitor.exams.intervalSec = clampMonitorIntervalSec(body.intervalSec, 3600);
      }
      if (!hasAnySpecificTarget || hasScheduleTarget) {
        this._monitor.schedule.intervalSec = clampMonitorIntervalSec(body.intervalSec, 3600);
      }
    }
    if (body.resetBaseline === true) {
      if ((!hasAnySpecificTarget || hasGradesTarget) && !(body.grades && body.grades.resetBaseline === true)) {
        this._applySingleMonitorPatch("grades", { resetBaseline: true });
      }
      if ((!hasAnySpecificTarget || hasExamsTarget) && !(body.exams && body.exams.resetBaseline === true)) {
        this._applySingleMonitorPatch("exams", { resetBaseline: true });
      }
      if ((!hasAnySpecificTarget || hasScheduleTarget) && !(body.schedule && body.schedule.resetBaseline === true)) {
        this._applySingleMonitorPatch("schedule", { resetBaseline: true });
      }
    }

    await this._persistMonitor();
    await this._scheduleNextAlarm(config, this._vaultEpoch);
    const nowMs = this._now();
    return jsonOut(200, {
      ok: true,
      grades: formatSingleMonitorView(this._monitor.grades, nowMs),
      exams: formatSingleMonitorView(this._monitor.exams, nowMs),
      schedule: formatSingleMonitorView(this._monitor.schedule, nowMs),
    });
  }

  _applySingleMonitorPatch(kind, patch = {}) {
    const sub = this._monitor[kind];
    if (!sub) return;
    if (kind === "schedule" && patch.autoSyncWebcal !== undefined) {
      sub.autoSyncWebcal = Boolean(patch.autoSyncWebcal);
    }
    if (patch.enabled !== undefined) {
      sub.enabled = Boolean(patch.enabled);
      if (sub.enabled && (!sub.lastSummary || sub.lastSummary.startsWith("未开启"))) {
        sub.lastSummary = sub.baselineInitialized
          ? `已开启定时巡检（当前追踪 ${sub.trackedItemCount} 项）`
          : "已开启，等待首轮基线建立";
      } else if (!sub.enabled) {
        sub.lastSummary = "未开启（默认关闭）";
      }
    }
    if (patch.intervalSec !== undefined) {
      sub.intervalSec = clampMonitorIntervalSec(
        patch.intervalSec,
        kind === "grades" ? 1800 : 3600,
      );
    }
    if (patch.resetBaseline === true) {
      const keepEnabled = sub.enabled;
      const keepInterval = sub.intervalSec;
      const keepAutoWebcal = kind === "schedule" ? sub.autoSyncWebcal !== false : undefined;
      this._monitor[kind] = {
        ...createInitialSingleMonitorState(kind),
        enabled: keepEnabled,
        intervalSec: keepInterval,
        ...(kind === "schedule" ? { autoSyncWebcal: keepAutoWebcal } : {}),
        lastSummary: keepEnabled ? "已重置基线，等待下一次巡检重建" : "未开启（默认关闭）",
      };
    }
  }

  async _autoRefreshWebcalFromScheduleMonitor(nowMs, expectedEpoch) {
    if (this._vaultEpoch !== expectedEpoch) return false;
    const sched = this._monitor.schedule;
    if (!sched || sched.autoSyncWebcal === false) return false;
    if (!this._calendarConfig || this._calendarConfig.enabled !== true || !this._calendarConfig.tokenHash) {
      return false;
    }
    const existing = this._calendarSnapshot;
    const latestEntries = Array.isArray(sched.latestEntries) ? sched.latestEntries : [];
    const effectiveStart = (existing && existing.semesterStart) || sched.latestSemesterStart || "";
    if (!effectiveStart) {
      // Cannot construct a valid VCALENDAR class timeline without semesterStart.
      return false;
    }
    if (
      existing &&
      existing.termId &&
      sched.latestTermId &&
      existing.termId !== sched.latestTermId
    ) {
      // Term mismatch: do not overwrite an explicitly uploaded term snapshot with another term.
      return false;
    }

    const preservedCustom = existing && Array.isArray(existing.entries)
      ? existing.entries.filter((e) => e && e.isCustom === true)
      : [];
    const mergedEntries = [...latestEntries, ...preservedCustom];

    const prevPortalEntries = existing && Array.isArray(existing.entries)
      ? existing.entries.filter((e) => !e || e.isCustom !== true)
      : null;
    if (existing && sameSerializedValue(prevPortalEntries, latestEntries)) {
      return false;
    }

    const candidateBody = {
      schemaVersion: 1,
      calendarName: (existing && existing.calendarName) || DEFAULT_CALENDAR_NAME,
      termId: (existing && existing.termId) || sched.latestTermId || "",
      semesterStart: effectiveStart,
      totalWeeks: (existing && existing.totalWeeks) || sched.latestTotalWeeks || 20,
      defaultAlarmsEnabled: existing ? existing.defaultAlarmsEnabled !== false : true,
      defaultAlarmMinutes:
        existing && Number.isInteger(existing.defaultAlarmMinutes)
          ? existing.defaultAlarmMinutes
          : 15,
      ...(existing && Array.isArray(existing.periodTimes)
        ? { periodTimes: existing.periodTimes }
        : {}),
      entries: mergedEntries,
      exams: existing && Array.isArray(existing.exams) ? existing.exams : [],
      ...(existing && Array.isArray(existing.dateOverrides) && existing.dateOverrides.length > 0
        ? { dateOverrides: existing.dateOverrides }
        : {}),
    };

    try {
      const sanitized = validateAndSanitizeCalendarSnapshot(candidateBody, nowMs);
      if (this._vaultEpoch !== expectedEpoch) return false;
      this._calendarSnapshot = sanitized;
      await this.ctx.storage.put(STORAGE_KEYS.calendarSnapshot, sanitized);
      return true;
    } catch {
      return false;
    }
  }

  async _runSingleMonitorCheck(config, kind) {
    const started = Date.now();
    const runEpoch = this._vaultEpoch;
    const policy = {
      allowedHosts: config.allowedHosts,
      requireSecure: config.requireSecure,
    };
    try {
      let meta = await this._ensureAuthenticated(config, { force: false });
      const preGen = this._authGeneration;
      const runFetch = (m) => {
        if (kind === "grades") {
          return fetchPortalGradesDigest({
            effectiveBaseUrl: m.effectiveBaseUrl,
            systemId: m.systemId,
            jar: this._jar,
            policy,
            fetchImpl: this._fetchImpl(),
            timeoutMs: this._timeoutMs(),
            allowPrivateLoopback: this._allowLoopback(),
            nowFn: () => this._now(),
          });
        }
        if (kind === "schedule") {
          return fetchPortalScheduleDigest({
            effectiveBaseUrl: m.effectiveBaseUrl,
            systemId: m.systemId,
            hintTermId: this._calendarSnapshot?.termId || "",
            jar: this._jar,
            policy,
            fetchImpl: this._fetchImpl(),
            timeoutMs: this._timeoutMs(),
            allowPrivateLoopback: this._allowLoopback(),
            nowFn: () => this._now(),
          });
        }
        return fetchPortalExamsDigest({
          effectiveBaseUrl: m.effectiveBaseUrl,
          systemId: m.systemId,
          jar: this._jar,
          policy,
          fetchImpl: this._fetchImpl(),
          timeoutMs: this._timeoutMs(),
          allowPrivateLoopback: this._allowLoopback(),
          nowFn: () => this._now(),
        });
      };

      let digestPayload;
      try {
        digestPayload = await runFetch(meta);
      } catch (err) {
        if (
          err instanceof PortalProtocolError &&
          err.status === "SESSION_EXPIRED" &&
          config.hasPasswordAuth
        ) {
          meta = await this._ensureAuthenticated(config, {
            force: true,
            staleGeneration: preGen,
          });
          digestPayload = await runFetch(meta);
        } else {
          throw err;
        }
      }

      if (this._vaultEpoch !== runEpoch) return [];
      const nowMs = this._now();
      const { subState, changes, notification } = applyMonitorDigestResult(
        this._monitor[kind],
        digestPayload,
        nowMs,
        Date.now() - started,
      );
      this._monitor[kind] = subState;
      await this._persistState(config, runEpoch);
      await this._persistMonitor(runEpoch);
      if (kind === "schedule") {
        await this._autoRefreshWebcalFromScheduleMonitor(nowMs, runEpoch);
      }
      if (Array.isArray(changes) && changes.length > 0) {
        this._bumpProxyCacheGlobalVersion();
        await this._proxyCache.invalidateCategories(
          kind === "grades"
            ? ["grades", "progress"]
            : kind === "schedule"
              ? ["schedule", "enrolled"]
              : ["exams"],
        );
      }
      if (notification) {
        await this._notifyEvents(config, [notification]);
      }
      return changes;
    } catch (err) {
      if (this._vaultEpoch !== runEpoch) return [];
      this._monitor[kind] = applyMonitorError(
        this._monitor[kind],
        err.message || String(err),
        this._now(),
        Date.now() - started,
      );
      await this._persistMonitor(runEpoch);
      return [];
    }
  }

  async _handleManualMonitorCheck(request, config) {
    await this._ensureHydrated(config);
    const body = await this._readJsonBody(request);
    const targetKind = String(body.kind || "all").toLowerCase();
    if (targetKind === "grades" || targetKind === "all") {
      await this._runSingleMonitorCheck(config, "grades");
    }
    if (targetKind === "exams" || targetKind === "all") {
      await this._runSingleMonitorCheck(config, "exams");
    }
    if (targetKind === "schedule" || targetKind === "all") {
      await this._runSingleMonitorCheck(config, "schedule");
    }
    await this._scheduleNextAlarm(config, this._vaultEpoch);
    const nowMs = this._now();
    return jsonOut(200, {
      ok: true,
      grades: formatSingleMonitorView(this._monitor.grades, nowMs),
      exams: formatSingleMonitorView(this._monitor.exams, nowMs),
      schedule: formatSingleMonitorView(this._monitor.schedule, nowMs),
    });
  }

  // -------------------------------------------------------------------------
  // WebCAL Read-Only Calendar Subscription Handlers (/v1/calendar*)
  // -------------------------------------------------------------------------

  async _handleGetCalendarConfig(config) {
    await this._ensureHydrated(config);
    const calCfg = this._calendarConfig;
    const snap = this._calendarSnapshot;
    const hasSnapshot = Boolean(snap && typeof snap === "object");
    const classCount = hasSnapshot && Array.isArray(snap.entries) ? snap.entries.length : 0;
    const examCount = hasSnapshot && Array.isArray(snap.exams) ? snap.exams.length : 0;
    const monitorItems = this._monitor.exams?.latestItems || [];
    const merged = mergeSnapshotAndMonitorExams(
      hasSnapshot ? snap.exams : [],
      monitorItems,
      hasSnapshot ? snap.termId : "",
    );

    let etag = "";
    if (hasSnapshot || merged.mergedMonitorExamCount > 0) {
      const rendered = await renderCalendarFeed({
        snapshot: snap,
        monitorExamsState: this._monitor.exams,
        include: "all",
        alarms: hasSnapshot ? snap.defaultAlarmsEnabled !== false : true,
        lead: hasSnapshot && Number.isInteger(snap.defaultAlarmMinutes)
          ? snap.defaultAlarmMinutes
          : 15,
      });
      etag = rendered.etag;
    }

    return jsonOut(200, {
      ok: true,
      enabled: Boolean(calCfg && calCfg.enabled === true && calCfg.tokenHash),
      hasToken: Boolean(calCfg && calCfg.tokenHash),
      tokenHint: (calCfg && calCfg.tokenHint) || "",
      hasSnapshot,
      snapshotUpdatedAt:
        hasSnapshot && Number.isFinite(snap.updatedAtMs)
          ? new Date(snap.updatedAtMs).toISOString()
          : null,
      classCount,
      examCount,
      mergedMonitorExamCount: merged.mergedMonitorExamCount,
      calendarName: (hasSnapshot && snap.calendarName) || DEFAULT_CALENDAR_NAME,
      termId: (hasSnapshot && snap.termId) || "",
      etag,
    });
  }

  async _handleRotateCalendarToken(url, config) {
    await this._ensureHydrated(config);
    const nowMs = this._now();
    const token = generateCalendarFeedToken();
    const tokenHash = await hashCalendarToken(token);
    const tokenHint = maskCalendarToken(token);
    const nextConfig = {
      enabled: true,
      tokenHash,
      tokenHint,
      createdAtMs: this._calendarConfig?.createdAtMs || nowMs,
      rotatedAtMs: nowMs,
    };
    this._calendarConfig = nextConfig;
    await this.ctx.storage.put(STORAGE_KEYS.calendarConfig, nextConfig);

    const { feedPath, urls, webcalUrls } = buildCalendarFeedUrls(url.origin, token);
    return jsonOut(200, {
      ok: true,
      enabled: true,
      token,
      tokenHint,
      feedPath,
      urls,
      webcalUrls,
    });
  }

  async _handlePutCalendarSnapshot(request, config) {
    await this._ensureHydrated(config);
    const body = await this._readJsonBody(request, MAX_CONTROL_JSON_BYTES);
    const nowMs = this._now();
    const sanitized = validateAndSanitizeCalendarSnapshot(body, nowMs);
    this._calendarSnapshot = sanitized;
    await this.ctx.storage.put(STORAGE_KEYS.calendarSnapshot, sanitized);

    const rendered = await renderCalendarFeed({
      snapshot: sanitized,
      monitorExamsState: this._monitor.exams,
      include: "all",
      alarms: sanitized.defaultAlarmsEnabled !== false,
      lead: sanitized.defaultAlarmMinutes,
    });

    return jsonOut(200, {
      ok: true,
      classCount: sanitized.entries.length,
      examCount: sanitized.exams.length,
      mergedMonitorExamCount: rendered.mergedMonitorExamCount,
      updatedAt: new Date(sanitized.updatedAtMs).toISOString(),
      etag: rendered.etag,
    });
  }

  async _handleDeleteCalendar(config) {
    await this._ensureHydrated(config);
    this._calendarConfig = null;
    this._calendarSnapshot = null;
    await Promise.all([
      this.ctx.storage.delete(STORAGE_KEYS.calendarConfig),
      this.ctx.storage.delete(STORAGE_KEYS.calendarSnapshot),
    ]);
    return jsonOut(200, { ok: true, cleared: true });
  }

  async _handleGetCalendarFeed(request, url, config) {
    // Public read-only feed: ZERO upstream school portal requests & ZERO Durable Object alarms!
    await this._ensureHydrated(config);
    const method = request.method.toUpperCase();
    const match = /^\/v1\/calendar\/([^/]+)\.ics$/.exec(url.pathname);
    let candidateToken = "";
    if (match && match[1]) {
      try {
        candidateToken = decodeURIComponent(match[1]);
      } catch {
        candidateToken = "";
      }
    }

    const valid = await verifyCalendarToken(candidateToken, this._calendarConfig);
    if (!valid) {
      if (method === "HEAD") {
        return new Response(null, {
          status: 404,
          headers: {
            "Content-Type": "application/json; charset=utf-8",
            "Cache-Control": "no-store",
          },
        });
      }
      return jsonOut(404, {
        status: "NOT_FOUND",
        error: "订阅链接无效或已失效",
      });
    }

    const { include, alarms, lead } = parseCalendarFeedQuery(
      url.searchParams,
      this._calendarSnapshot,
    );
    const rendered = await renderCalendarFeed({
      snapshot: this._calendarSnapshot,
      monitorExamsState: this._monitor.exams,
      include,
      alarms,
      lead,
    });

    const ifNoneMatch = request.headers.get("if-none-match");
    if (isIfNoneMatchSatisfied(ifNoneMatch, rendered.etag)) {
      return new Response(null, {
        status: 304,
        headers: {
          ETag: rendered.etag,
          "Cache-Control": "private, max-age=300",
        },
      });
    }

    const bodyBytes = new TextEncoder().encode(rendered.ics);
    return new Response(method === "HEAD" ? null : bodyBytes, {
      status: 200,
      headers: {
        "Content-Type": "text/calendar; charset=utf-8",
        "Content-Disposition": 'inline; filename="courselens.ics"',
        "Content-Length": String(bodyBytes.byteLength),
        ETag: rendered.etag,
        "Cache-Control": "private, max-age=300",
      },
    });
  }

  async _runKeepaliveHeartbeat(config) {
    const started = Date.now();
    const alarmEpoch = this._vaultEpoch;
    try {
      if (!this._meta) {
        await this._ensureAuthenticated(config, { force: false });
      } else {
        const preGen = this._authGeneration;
        const probe = await probeSessionAlive({
          effectiveBaseUrl: this._meta.effectiveBaseUrl,
          systemId: this._meta.systemId,
          jar: this._jar,
          policy: {
            allowedHosts: config.allowedHosts,
            requireSecure: config.requireSecure,
          },
          fetchImpl: this._fetchImpl(),
          timeoutMs: this._timeoutMs(),
          allowPrivateLoopback: this._allowLoopback(),
          nowFn: () => this._now(),
        });
        if (this._vaultEpoch !== alarmEpoch) return;
        if (probe.alive && this._meta) {
          this._meta.lastVerifiedAtMs = this._now();
          await this._persistState(config, alarmEpoch);
        } else {
          await this._ensureAuthenticated(config, {
            force: true,
            staleGeneration: preGen,
          });
        }
      }
      if (this._vaultEpoch !== alarmEpoch) return;
      const nowMs = this._now();
      const dur = Date.now() - started;
      this._keepaliveTask.lastRunAtMs = nowMs;
      this._keepaliveTask.lastDurationMs = dur;
      this._keepaliveTask.totalRuns = (this._keepaliveTask.totalRuns || 0) + 1;
      this._keepaliveTask.lastError = "";
      this._keepaliveTask.lastSummary = `会话在线探活通过（Cookie ${this._jar.size(nowMs)} 项）`;
      this._keepaliveTask.logs = [
        {
          atMs: nowMs,
          at: new Date(nowMs).toISOString(),
          status: "OK",
          durationMs: dur,
          message: this._keepaliveTask.lastSummary,
        },
        ...(this._keepaliveTask.logs || []),
      ].slice(0, MAX_KEEPALIVE_LOGS);
      await this._persistKeepaliveTask(alarmEpoch);
    } catch (err) {
      if (this._vaultEpoch !== alarmEpoch) return;
      const nowMs = this._now();
      const dur = Date.now() - started;
      this._keepaliveTask.lastRunAtMs = nowMs;
      this._keepaliveTask.lastDurationMs = dur;
      this._keepaliveTask.totalRuns = (this._keepaliveTask.totalRuns || 0) + 1;
      this._keepaliveTask.lastError = String(err.message || err).slice(0, 180);
      this._keepaliveTask.lastSummary = `探活异常：${this._keepaliveTask.lastError}`;
      this._keepaliveTask.logs = [
        {
          atMs: nowMs,
          at: new Date(nowMs).toISOString(),
          status: "ERROR",
          durationMs: dur,
          message: this._keepaliveTask.lastSummary,
        },
        ...(this._keepaliveTask.logs || []),
      ].slice(0, MAX_KEEPALIVE_LOGS);
      await this._persistKeepaliveTask(alarmEpoch);
    }
  }

  // -------------------------------------------------------------------------
  // Unified Cloud Task Center (/v1/tasks & /v1/tasks/:taskId)
  // -------------------------------------------------------------------------

  _buildMonitorTaskSummary(kind, nowMs) {
    const view = formatSingleMonitorView(this._monitor[kind], nowMs);
    const isGrades = kind === "grades";
    const isSchedule = kind === "schedule";
    return {
      taskId: view.taskId,
      type: isGrades ? "MONITOR_GRADES" : isSchedule ? "MONITOR_SCHEDULE" : "MONITOR_EXAMS",
      title: isGrades
        ? "定时成绩出分检测"
        : isSchedule
          ? "定时调停课与教室变动检测"
          : "定时考试与考场变动检测",
      subtitle: isGrades
        ? "默认关闭 · 开启后按周期静默对比成绩单，发现新出分时记录并推送"
        : isSchedule
          ? "默认关闭 · 开启后按周期对比排课与教室变动，启用 WebCAL 时自动同步日历流"
          : "默认关闭 · 开启后按周期检测考试时间、考场与座号变动",
      enabled: view.enabled,
      canToggleDirectly: true,
      requiresWriteConfirmToRun: false,
      status: !view.enabled ? "DISABLED" : (view.lastError ? "ERROR" : "SCHEDULED"),
      intervalSec: view.intervalSec,
      mode: "PERIODIC",
      lastRunAt: view.lastRunAt,
      nextWakeAt: view.nextWakeAt,
      lastSummary: view.lastSummary,
      trackedItemCount: view.trackedItemCount,
      changeCount: view.changeCount,
      ...(isSchedule ? { autoSyncWebcal: view.autoSyncWebcal !== false } : {}),
    };
  }

  _buildKeepaliveTaskSummary(config, nowMs) {
    const effMs = this._effectiveKeepaliveMs(config);
    const enabled = effMs > 0;
    const intervalSec = enabled
      ? Math.floor(effMs / 1000)
      : (this._keepaliveTask.intervalSec || 600);
    const hasSession = Boolean(this._meta && this._jar.hasActiveCookies(nowMs));
    const nextWakeMs =
      enabled && hasSession ? nowMs + effMs : null;
    return {
      taskId: "session:keepalive",
      type: "SESSION_KEEPALIVE",
      title: "Cookie 主动定时心跳",
      subtitle: config.hasPasswordAuth
        ? "默认关闭 · 当前网关已配置账密按需懒重登（零后台唤醒），无需开启此项"
        : "默认关闭 · 仅纯扫码/动态注入 Cookie 且未配账密时按需开启防闲置过期",
      enabled,
      canToggleDirectly: true,
      requiresWriteConfirmToRun: false,
      status: !enabled
        ? "DISABLED"
        : (this._keepaliveTask.lastError ? "ERROR" : (hasSession ? "SCHEDULED" : "WAITING_SESSION")),
      intervalSec,
      mode: "PERIODIC",
      lastRunAt: this._keepaliveTask.lastRunAtMs
        ? new Date(this._keepaliveTask.lastRunAtMs).toISOString()
        : null,
      nextWakeAt: nextWakeMs ? new Date(nextWakeMs).toISOString() : null,
      lastSummary: enabled
        ? (this._keepaliveTask.lastSummary || (hasSession ? "主动心跳已开启" : "等待注入有效会话"))
        : (config.hasPasswordAuth ? "已关闭（按需懒重登始终生效）" : "未开启（默认关闭）"),
      trackedItemCount: this._jar.size(nowMs),
      changeCount: 0,
    };
  }

  _buildGrabTaskSummary(task, nowMs) {
    const done = isGrabTaskDone(task);
    const hasConfirmWait = (task.targets || []).some((t) => t.outcome === "NEEDS_CONFIRMATION");
    const succeeded = (task.targets || []).some(
      (t) => t.outcome === "SUCCEEDED" || t.outcome === "ALREADY_SELECTED",
    );
    let status = "PAUSED";
    if (succeeded) {
      status = "SUCCEEDED";
    } else if (this._grab.stopped) {
      status = "STOPPED_ERROR";
    } else if (hasConfirmWait) {
      status = "NEEDS_CONFIRMATION";
    } else if (done) {
      status = "FINISHED";
    } else if (!task.enabled) {
      status = "DISABLED";
    } else if (this._grab.running) {
      if (
        task.mode === "SCHEDULED" &&
        task.startAtEpochSeconds &&
        nowMs < task.startAtEpochSeconds * 1000
      ) {
        status = "SCHEDULED_WAIT";
      } else {
        status = "RUNNING";
      }
    }

    const nextWakeMs =
      this._grab.running && task.enabled && !done
        ? computeNextGrabWakeMs(
            { ...this._grab, tasks: [task] },
            nowMs,
          )
        : null;

    const intervalSec =
      task.mode === "SCAVENGE"
        ? (this._grab.scavengeIntervalSec || 10)
        : (this._grab.pollIntervalSec || 2);

    return {
      taskId: `grab:${task.id}`,
      rawId: task.id,
      type: "GRAB_COURSE",
      title: `云端抢课 · ${task.name}`,
      subtitle: `模式：${task.mode} · 共 ${(task.targets || []).length} 个候选志愿${this._grab.running ? " · 引擎运行中" : " · 引擎待启动"}`,
      enabled: Boolean(task.enabled),
      canToggleDirectly: true,
      requiresWriteConfirmToRun: true,
      status,
      intervalSec,
      mode: task.mode,
      startAtEpochSeconds: task.startAtEpochSeconds ?? null,
      lastRunAt: task.lastRunAtMs ? new Date(task.lastRunAtMs).toISOString() : null,
      nextWakeAt: nextWakeMs ? new Date(nextWakeMs).toISOString() : null,
      lastSummary: task.lastSummary || "排队待命",
      trackedItemCount: (task.targets || []).length,
      changeCount: succeeded ? 1 : 0,
    };
  }

  _buildTasksListPayload(config) {
    const nowMs = this._now();
    const tasks = [
      this._buildMonitorTaskSummary("grades", nowMs),
      this._buildMonitorTaskSummary("exams", nowMs),
      this._buildMonitorTaskSummary("schedule", nowMs),
      this._buildKeepaliveTaskSummary(config, nowMs),
      ...(config.grabEnabled
        ? (this._grab.tasks || []).map((t) => this._buildGrabTaskSummary(t, nowMs))
        : []),
    ];
    return {
      ok: true,
      lazyKeepaliveActive: Boolean(config.hasPasswordAuth),
      hasPasswordAuth: Boolean(config.hasPasswordAuth),
      grabEnabled: Boolean(config.grabEnabled),
      grabRunning: config.grabEnabled ? Boolean(this._grab.running && !this._grab.stopped) : false,
      grabStopped: config.grabEnabled ? Boolean(this._grab.stopped) : false,
      grabStopReason: config.grabEnabled ? (this._grab.stopReason || "") : "",
      webhookConfigured: Boolean(this._webhook.enabled && String(this._webhook.url || "").trim()),
      activeTaskCount: this._countActiveCloudTasks(config),
      nextAlarmAt: this._nextAlarmMs ? new Date(this._nextAlarmMs).toISOString() : null,
      tasks,
    };
  }

  _buildTaskDetailPayload(taskId, config) {
    const nowMs = this._now();
    if (taskId === "monitor:grades" || taskId === "monitor:exams" || taskId === "monitor:schedule") {
      const kind =
        taskId === "monitor:grades"
          ? "grades"
          : taskId === "monitor:schedule"
            ? "schedule"
            : "exams";
      const summary = this._buildMonitorTaskSummary(kind, nowMs);
      const view = formatSingleMonitorView(this._monitor[kind], nowMs);
      return {
        ok: true,
        ...summary,
        metrics: {
          baselineInitialized: view.baselineInitialized,
          trackedItemCount: view.trackedItemCount,
          totalRuns: view.totalRuns,
          changeCount: view.changeCount,
          lastDurationMs: view.lastDurationMs,
          lastError: view.lastError,
        },
        recentChanges: view.recentChanges,
        targets: [],
        logs: view.logs,
      };
    }

    if (taskId === "session:keepalive") {
      const summary = this._buildKeepaliveTaskSummary(config, nowMs);
      return {
        ok: true,
        ...summary,
        metrics: {
          baselineInitialized: Boolean(this._meta),
          trackedItemCount: this._jar.size(nowMs),
          totalRuns: this._keepaliveTask.totalRuns || 0,
          changeCount: 0,
          lastDurationMs: this._keepaliveTask.lastDurationMs ?? null,
          lastError: this._keepaliveTask.lastError || "",
        },
        sessionInfo: {
          authenticated: Boolean(this._meta && this._jar.hasActiveCookies(nowMs)),
          hasPasswordAuth: Boolean(config.hasPasswordAuth),
          lazyKeepaliveActive: Boolean(config.hasPasswordAuth),
          cookieCount: this._jar.size(nowMs),
          username: this._meta?.username || config.username || "",
          lastVerifiedAt: this._meta?.lastVerifiedAtMs
            ? new Date(this._meta.lastVerifiedAtMs).toISOString()
            : null,
        },
        recentChanges: [],
        targets: [],
        logs: this._keepaliveTask.logs || [],
      };
    }

    if (taskId.startsWith("grab:")) {
      const rawId = taskId.slice(5);
      const task = (this._grab.tasks || []).find((t) => t.id === rawId);
      if (!task) return null;
      const summary = this._buildGrabTaskSummary(task, nowMs);
      const snap = formatGrabSnapshot({ ...this._grab, tasks: [task] }, nowMs);
      const formattedTask = snap.tasks[0];
      const taskLogs = (this._grab.logs || []).filter(
        (l) => !l.taskId || l.taskId === rawId,
      );
      return {
        ok: true,
        ...summary,
        grabEngineRunning: Boolean(this._grab.running && !this._grab.stopped),
        requireExactMatch: Boolean(task.requireExactMatch),
        metrics: {
          baselineInitialized: true,
          trackedItemCount: (task.targets || []).length,
          totalRuns: (task.targets || []).reduce((acc, x) => acc + (x.attempts || 0), 0),
          changeCount: (task.targets || []).filter(
            (x) => x.outcome === "SUCCEEDED" || x.outcome === "ALREADY_SELECTED",
          ).length,
          lastDurationMs: taskLogs.length > 0 ? taskLogs[0].durationMs : null,
          lastError: this._grab.stopped ? this._grab.stopReason : "",
        },
        recentChanges: [],
        targets: formattedTask ? formattedTask.targets : [],
        logs: taskLogs,
      };
    }

    return null;
  }

  async _handleTaskRoute(request, url, config) {
    await this._ensureHydrated(config);
    const method = request.method.toUpperCase();
    const rest = url.pathname.slice("/v1/tasks/".length);
    const isRunAction = rest.endsWith("/run");
    const rawSegment = isRunAction ? rest.slice(0, -4) : rest;
    const taskId = decodeURIComponent(rawSegment);

    if (!taskId) {
      return jsonOut(404, { status: "NOT_FOUND", error: "未指定云端任务 ID" });
    }

    if (taskId.startsWith("grab:")) {
      this._requireGrabEnabled(config);
    }

    if (!isRunAction && method === "GET") {
      const detail = this._buildTaskDetailPayload(taskId, config);
      if (!detail) {
        return jsonOut(404, { status: "NOT_FOUND", error: `未找到云端任务：${taskId}` });
      }
      return jsonOut(200, detail);
    }

    if (!isRunAction && (method === "PATCH" || method === "PUT")) {
      const body = await this._readJsonBody(request);
      if (taskId === "monitor:grades" || taskId === "monitor:exams" || taskId === "monitor:schedule") {
        const kind =
          taskId === "monitor:grades"
            ? "grades"
            : taskId === "monitor:schedule"
              ? "schedule"
              : "exams";
        this._applySingleMonitorPatch(kind, body);
        await this._persistMonitor();
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, this._buildTaskDetailPayload(taskId, config));
      }

      if (taskId === "session:keepalive") {
        if (body.enabled !== undefined) {
          this._keepaliveTask.overrideEnabled = Boolean(body.enabled);
        }
        if (body.intervalSec !== undefined) {
          const sec = Number.parseInt(String(body.intervalSec), 10);
          if (!Number.isNaN(sec) && sec >= 60) {
            this._keepaliveTask.intervalSec = Math.min(7200, sec);
          }
        }
        if (body.resetBaseline === true) {
          this._keepaliveTask.logs = [];
          this._keepaliveTask.totalRuns = 0;
          this._keepaliveTask.lastError = "";
        }
        await this._persistKeepaliveTask();
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, this._buildTaskDetailPayload(taskId, config));
      }

      if (taskId.startsWith("grab:")) {
        const rawId = taskId.slice(5);
        const idx = (this._grab.tasks || []).findIndex((t) => t.id === rawId);
        if (idx < 0) {
          return jsonOut(404, { status: "NOT_FOUND", error: `未找到云端抢课任务：${taskId}` });
        }
        const existing = this._grab.tasks[idx];
        if (body.enabled !== undefined) existing.enabled = Boolean(body.enabled);
        if (body.mode && ["IMMEDIATE", "SCHEDULED", "SCAVENGE"].includes(String(body.mode).toUpperCase())) {
          existing.mode = String(body.mode).toUpperCase();
        }
        if (body.startAtEpochSeconds !== undefined) {
          existing.startAtEpochSeconds =
            body.startAtEpochSeconds === null
              ? null
              : Number.parseInt(String(body.startAtEpochSeconds), 10) || null;
        }
        if (body.requireExactMatch !== undefined) {
          existing.requireExactMatch = Boolean(body.requireExactMatch);
        }
        this._grabRevision += 1;
        this._grab.updatedAtMs = this._now();
        await this._persistGrab();
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, this._buildTaskDetailPayload(taskId, config));
      }

      return jsonOut(404, { status: "NOT_FOUND", error: `未找到云端任务：${taskId}` });
    }

    if (isRunAction && method === "POST") {
      const body = await this._readJsonBody(request);
      if (taskId === "monitor:grades" || taskId === "monitor:exams" || taskId === "monitor:schedule") {
        const kind =
          taskId === "monitor:grades"
            ? "grades"
            : taskId === "monitor:schedule"
              ? "schedule"
              : "exams";
        await this._runSingleMonitorCheck(config, kind);
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, this._buildTaskDetailPayload(taskId, config));
      }
      if (taskId === "session:keepalive") {
        await this._runKeepaliveHeartbeat(config);
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, this._buildTaskDetailPayload(taskId, config));
      }
      if (taskId.startsWith("grab:")) {
        if (body.confirmed !== true) {
          throw new PortalProtocolError(
            "VALIDATION_FAILED",
            "执行抢课写任务必须显式传入 confirmed: true（红线 #2）",
            400,
          );
        }
        const rawId = taskId.slice(5);
        const exists = (this._grab.tasks || []).some((t) => t.id === rawId);
        if (!exists) {
          return jsonOut(404, { status: "NOT_FOUND", error: `未找到云端抢课任务：${taskId}` });
        }
        this._grab.stopped = false;
        this._grab.stopReason = "";
        await this._executeGrabTick(config, { singleStepTaskId: rawId });
        const detail = this._buildTaskDetailPayload(taskId, config);
        return detail
          ? jsonOut(200, detail)
          : jsonOut(200, { ok: true, deleted: true, taskId });
      }
      return jsonOut(404, { status: "NOT_FOUND", error: `未找到云端任务：${taskId}` });
    }

    if (!isRunAction && method === "DELETE") {
      if (taskId.startsWith("grab:")) {
        const rawId = taskId.slice(5);
        this._grabRevision += 1;
        this._grab.tasks = (this._grab.tasks || []).filter((t) => t.id !== rawId);
        if (this._grab.tasks.length === 0) {
          this._grab.running = false;
        }
        this._grab.updatedAtMs = this._now();
        await this._persistGrab();
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, { ok: true, deleted: taskId });
      }
      if (taskId === "monitor:grades" || taskId === "monitor:exams" || taskId === "monitor:schedule") {
        const kind =
          taskId === "monitor:grades"
            ? "grades"
            : taskId === "monitor:schedule"
              ? "schedule"
              : "exams";
        this._monitor[kind] = createInitialSingleMonitorState(kind);
        await this._persistMonitor();
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, this._buildTaskDetailPayload(taskId, config));
      }
      if (taskId === "session:keepalive") {
        this._keepaliveTask = {
          ...createInitialKeepaliveTaskState(),
          overrideEnabled: false,
        };
        await this._persistKeepaliveTask();
        await this._scheduleNextAlarm(config, this._vaultEpoch);
        return jsonOut(200, this._buildTaskDetailPayload(taskId, config));
      }
      return jsonOut(404, { status: "NOT_FOUND", error: `未找到云端任务：${taskId}` });
    }

    return jsonOut(405, { status: "METHOD_NOT_ALLOWED", error: "不支持的请求方法" });
  }

  // -------------------------------------------------------------------------
  // Stateful Portal Proxy (/v1/proxy) — Lazy Re-authentication + Dual-Layer Cache
  // -------------------------------------------------------------------------

  async _executeUpstreamProxyExchange({
    method,
    targetUrl,
    headers,
    bodyBytes,
    followRedirects,
    policy,
    config,
    selectionWrite = false,
    bypassCache = false,
  }) {
    // Ensure an active portal session exists before dispatching the first attempt.
    const epochBeforeAuth = this._vaultEpoch;
    await this._ensureAuthenticated(config, { force: false });
    this._requireProxyEpoch(epochBeforeAuth, false);
    const attemptGen = this._authGeneration;
    const activeEpoch = this._vaultEpoch;
    const maxResponseBytes = this._maxUpstreamResponseBytes();
    const allowRequest = selectionWrite ? null
      : (verb, url) => isReadOnlyProxyRequest(verb, url, policy);

    let exchange = await executeWithCookieJar({
      method,
      url: targetUrl,
      headers,
      bodyBytes,
      followRedirects: followRedirects && !selectionWrite,
      uncertainWrite: selectionWrite,
      allowRequest,
      jar: this._jar,
      policy,
      fetchImpl: this._fetchImpl(),
      timeoutMs: this._timeoutMs(),
      allowPrivateLoopback: this._allowLoopback(),
      nowFn: () => this._now(),
      maxResponseBytes,
      bypassCache,
    });

    this._requireProxyEpoch(activeEpoch, selectionWrite);
    if (selectionWrite && ((exchange.status >= 300 && exchange.status < 400) ||
        isSessionExpiredExchange(exchange))) {
      throw new PortalProtocolError("RESULT_UNKNOWN", "选退课响应无法确认，请核对已选名单", 504);
    }

    // Only read-only proxy requests may re-authenticate and replay.
    const canSafelyReplay =
      method === "GET" ||
      exchange.hopCount === 0 ||
      exchange.firstHopWasLoginRedirect === true;

    if (!selectionWrite && isSessionExpiredExchange(exchange) && canSafelyReplay) {
      await this._ensureAuthenticated(config, {
        force: true,
        staleGeneration: attemptGen,
      });
      this._requireProxyEpoch(activeEpoch, false);
      exchange = await executeWithCookieJar({
        method,
        url: targetUrl,
        headers,
        bodyBytes,
        followRedirects,
        allowRequest,
        jar: this._jar,
        policy,
        fetchImpl: this._fetchImpl(),
        timeoutMs: this._timeoutMs(),
        allowPrivateLoopback: this._allowLoopback(),
        nowFn: () => this._now(),
        maxResponseBytes,
        bypassCache,
      });
    }

    if (this._vaultEpoch === activeEpoch && this._meta) {
      const nowMs = this._now();
      this._meta.lastClientAccessAtMs = nowMs;
      if (!isSessionExpiredExchange(exchange)) {
        this._meta.lastVerifiedAtMs = nowMs;
      }
      await this._persistState(config, activeEpoch);
      await this._scheduleNextAlarm(config, activeEpoch);
    }

    this._requireProxyEpoch(activeEpoch, selectionWrite);
    return { exchange, activeEpoch };
  }

  _bumpProxyCacheGlobalVersion() {
    this._proxyCacheWriteEpoch += 1;
    this._proxyCacheKeyVersions.clear();
    this._inFlightProxy.clear();
  }

  _bumpProxyCacheKeyVersion(cacheKey) {
    const next = (this._proxyCacheKeyVersions.get(cacheKey) || 0) + 1;
    this._proxyCacheKeyVersions.set(cacheKey, next);
    this._inFlightProxy.delete(cacheKey);
    return next;
  }

  _isProxyCacheWriteCurrent(cacheKey, expectedGlobalEpoch, expectedKeyVersion) {
    return (
      this._proxyCacheWriteEpoch === expectedGlobalEpoch &&
      (this._proxyCacheKeyVersions.get(cacheKey) || 0) === expectedKeyVersion
    );
  }

  _computeProxyCacheScope() {
    return JSON.stringify([
      this._meta?.cacheScope || "",
      this._meta?.effectiveBaseUrl || "",
      this._meta?.studentInfo?.studentId || this._meta?.username || "",
    ]);
  }

  _requireProxyEpoch(epoch, selectionWrite) {
    if (epoch === this._vaultEpoch) return;
    if (selectionWrite) {
      throw new PortalProtocolError("RESULT_UNKNOWN", "会话已切换，请核对选退课结果", 504);
    }
    throw new PortalProtocolError("SESSION_EXPIRED", "会话已切换，请重新查询", 401);
  }

  async _handleProxy(request, config, selectionWrite = false) {
    let rawRequestBytes;
    try {
      rawRequestBytes = await readBoundedResponseBytes(request, MAX_PROXY_REQUEST_BYTES);
    } catch (err) {
      if (err instanceof PortalProtocolError) {
        return jsonOut(413, {
          status: "PAYLOAD_TOO_LARGE",
          error: `代理请求体超过安全大小上限（${MAX_PROXY_REQUEST_BYTES} bytes）`,
        });
      }
      return jsonOut(400, { status: "VALIDATION_FAILED", error: "读取请求体失败" });
    }

    let payload;
    try {
      payload = JSON.parse(new TextDecoder().decode(rawRequestBytes));
    } catch {
      return jsonOut(400, { status: "VALIDATION_FAILED", error: "无效的 JSON 请求体" });
    }
    if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
      return jsonOut(400, { status: "VALIDATION_FAILED", error: "无效的 JSON 请求体结构" });
    }

    const method = String(payload.method || "GET").toUpperCase();
    if (method !== "GET" && method !== "POST") {
      throw new PortalProtocolError("UNTRUSTED_URL", "仅支持 GET / POST 请求", 400);
    }
    const targetUrl = String(payload.url || "").trim();
    const followRedirects = payload.followRedirects !== false;
    const allowedHeaders = new Set([
      "accept", "accept-language", "content-type", "origin", "referer", "user-agent", "x-requested-with",
    ]);
    const headers = payload.headers && typeof payload.headers === "object"
      ? Object.fromEntries(Object.entries(payload.headers)
        .filter(([name]) => allowedHeaders.has(name.toLowerCase())))
      : {};
    const bodyBytes = payload.bodyBase64 ? base64ToBytes(String(payload.bodyBase64)) : null;
    const headerCacheDirective = String(request.headers.get("x-courselens-cache") || "")
      .trim()
      .toLowerCase();
    const payloadCacheDirective = String(payload.cache || "")
      .trim()
      .toLowerCase();
    const bypassCache =
      payload.bypassCache === true ||
      payloadCacheDirective === "bypass" ||
      payloadCacheDirective === "no-store" ||
      payloadCacheDirective === "no-cache" ||
      headerCacheDirective === "bypass" ||
      headerCacheDirective === "no-cache" ||
      headerCacheDirective === "no-store";

    const policy = {
      allowedHosts: config.allowedHosts,
      requireSecure: config.requireSecure,
      portalUrl: config.portalUrl,
    };

    // Enforce HostPolicy & SSRF guard BEFORE touching cache or triggering cold-start login.
    if (!isHostAllowed(targetUrl, policy.allowedHosts, policy.requireSecure)) {
      throw new PortalProtocolError(
        "UNTRUSTED_URL",
        `目标域名不在当前 Worker 绑定的高校白名单内：${targetUrl}`,
        403,
      );
    }
    const parsedTarget = new URL(targetUrl);
    if (!this._allowLoopback() && isPrivateOrLoopbackHost(parsedTarget.hostname)) {
      throw new PortalProtocolError(
        "UNTRUSTED_URL",
        `SSRF 防护拦截：禁止访问内网或环回地址 ${parsedTarget.hostname}`,
        403,
      );
    }

    await this._ensureHydrated(config);
    policy.effectiveBaseUrl = this._meta?.effectiveBaseUrl;
    if (selectionWrite) {
      if (method !== "POST" || payload.confirmed !== true || !bodyBytes?.length ||
          !isSelectionWrite(targetUrl, policy)) {
        throw new PortalProtocolError("VALIDATION_FAILED", "选退课写入必须匹配受支持的路径并经显式确认", 400);
      }
    } else if (!isReadOnlyProxyRequest(method, targetUrl, policy)) {
      throw new PortalProtocolError("UNTRUSTED_URL", "通用代理只支持已知的教务查询", 403);
    }
    const requestEpoch = this._vaultEpoch;

    const classification = classifyProxyCacheRequest({
      method,
      url: targetUrl,
      bodyBytes,
      followRedirects,
      cacheConfig: config.cache,
    });

    if (classification.cacheable) {
      if (!this._meta) {
        await this._ensureAuthenticated(config, { force: false });
        this._requireProxyEpoch(requestEpoch, false);
      }
      const scope = this._computeProxyCacheScope();
      const cacheKey = await computeProxyCacheKey({ method, url: targetUrl, bodyBytes, scope });
      this._requireProxyEpoch(requestEpoch, false);
      const ttlSec = Math.floor(classification.ttlMs / 1000);

      if (!bypassCache) {
        const cached = await this._proxyCache.get(cacheKey, config, this._now());
        this._requireProxyEpoch(requestEpoch, false);
        if (cached.hit) {
          return jsonOut(
            200,
            {
              status: cached.entry.status,
              finalUrl: cached.entry.finalUrl,
              headers: cached.entry.headers,
              bodyBase64: cached.entry.bodyBase64,
              cache: {
                status: "HIT",
                layer: cached.layer,
                category: cached.entry.category,
                ageSec: cached.ageSec,
                ttlSec: cached.ttlSec,
              },
            },
            {
              "X-CourseLens-Cache": "HIT",
              "X-CourseLens-Cache-Category": cached.entry.category,
              "X-CourseLens-Cache-Age": String(cached.ageSec),
            },
          );
        }

        // Single-flight deduplication for concurrent identical cacheable requests.
        const existingInFlight = this._inFlightProxy.get(cacheKey);
        if (existingInFlight && existingInFlight.epoch === this._vaultEpoch) {
          const shared = await existingInFlight.promise;
          this._requireProxyEpoch(requestEpoch, false);
          this._proxyCache.recordInFlightHit();
          return jsonOut(
            200,
            {
              status: shared.status,
              finalUrl: shared.finalUrl,
              headers: shared.headers,
              bodyBase64: shared.bodyBase64,
              cache: {
                status: "HIT",
                layer: "INFLIGHT",
                category: classification.category,
                ageSec: 0,
                ttlSec,
              },
            },
            {
              "X-CourseLens-Cache": "HIT",
              "X-CourseLens-Cache-Category": classification.category,
              "X-CourseLens-Cache-Age": "0",
            },
          );
        }

        this._proxyCache.recordMiss();
        const flightEpoch = this._vaultEpoch;
        const flightWriteEpoch = this._proxyCacheWriteEpoch;
        const flightKeyVersion = this._proxyCacheKeyVersions.get(cacheKey) || 0;
        const flightPromise = (async () => {
          const { exchange, activeEpoch } = await this._executeUpstreamProxyExchange({
            method,
            targetUrl,
            headers,
            bodyBytes,
            followRedirects,
            policy,
            config,
            bypassCache: false,
          });
          const cleanHeaders = sanitizeCachedHeaders(exchange.headers);
          const bodyBase64 = bytesToBase64(exchange.bodyBytes);
          const postScope = this._computeProxyCacheScope();
          const effectiveCacheKey = postScope === scope
            ? cacheKey
            : await computeProxyCacheKey({ method, url: targetUrl, bodyBytes, scope: postScope });
          const stillCurrent = effectiveCacheKey === cacheKey
            ? this._isProxyCacheWriteCurrent(cacheKey, flightWriteEpoch, flightKeyVersion)
            : this._proxyCacheWriteEpoch === flightWriteEpoch &&
              (this._proxyCacheKeyVersions.get(effectiveCacheKey) || 0) === 0;
          if (
            exchange.status === 200 &&
            !isSessionExpiredExchange(exchange) &&
            this._vaultEpoch === activeEpoch &&
            stillCurrent
          ) {
            await this._proxyCache.set(
              effectiveCacheKey,
              {
                category: classification.category,
                status: exchange.status,
                finalUrl: exchange.finalUrl,
                headers: cleanHeaders,
                bodyBase64,
                rawByteLength: exchange.bodyBytes.byteLength,
                ttlMs: classification.ttlMs,
              },
              config,
              this._now(),
              activeEpoch,
            );
          }
          return {
            status: exchange.status,
            finalUrl: exchange.finalUrl,
            headers: cleanHeaders,
            bodyBase64,
          };
        })().finally(() => {
          const cur = this._inFlightProxy.get(cacheKey);
          if (cur && cur.promise === flightPromise) {
            this._inFlightProxy.delete(cacheKey);
          }
        });

        this._inFlightProxy.set(cacheKey, { epoch: flightEpoch, promise: flightPromise });
        const result = await flightPromise;
        this._requireProxyEpoch(requestEpoch, false);
        return jsonOut(
          200,
          {
            status: result.status,
            finalUrl: result.finalUrl,
            headers: result.headers,
            bodyBase64: result.bodyBase64,
            cache: {
              status: "MISS",
              category: classification.category,
              ageSec: 0,
              ttlSec,
            },
          },
          {
            "X-CourseLens-Cache": "MISS",
            "X-CourseLens-Cache-Category": classification.category,
            "X-CourseLens-Cache-Age": "0",
          },
        );
      }

      // Explicit bypassCache: supersede any older in-flight write, fetch fresh from upstream
      // (with upstream no-cache + Cloudflare edge bypass), and refresh cache on valid 200.
      const bypassWriteEpoch = this._proxyCacheWriteEpoch;
      const bypassKeyVersion = this._bumpProxyCacheKeyVersion(cacheKey);
      this._proxyCache.recordBypass();
      const { exchange, activeEpoch } = await this._executeUpstreamProxyExchange({
        method,
        targetUrl,
        headers,
        bodyBytes,
        followRedirects,
        policy,
        config,
        bypassCache: true,
      });
      const cleanHeaders = sanitizeCachedHeaders(exchange.headers);
      const bodyBase64 = bytesToBase64(exchange.bodyBytes);
      const postScope = this._computeProxyCacheScope();
      const effectiveCacheKey = postScope === scope
        ? cacheKey
        : await computeProxyCacheKey({ method, url: targetUrl, bodyBytes, scope: postScope });
      const stillCurrent = effectiveCacheKey === cacheKey
        ? this._isProxyCacheWriteCurrent(cacheKey, bypassWriteEpoch, bypassKeyVersion)
        : this._proxyCacheWriteEpoch === bypassWriteEpoch;
      if (
        exchange.status === 200 &&
        !isSessionExpiredExchange(exchange) &&
        this._vaultEpoch === activeEpoch &&
        stillCurrent
      ) {
        const stored = await this._proxyCache.set(
          effectiveCacheKey,
          {
            category: classification.category,
            status: exchange.status,
            finalUrl: exchange.finalUrl,
            headers: cleanHeaders,
            bodyBase64,
            rawByteLength: exchange.bodyBytes.byteLength,
            ttlMs: classification.ttlMs,
          },
          config,
          this._now(),
          activeEpoch,
        );
        if (!stored) {
          await this._proxyCache.delete(effectiveCacheKey, activeEpoch);
        }
      }
      this._requireProxyEpoch(requestEpoch, false);
      return jsonOut(
        200,
        {
          status: exchange.status,
          finalUrl: exchange.finalUrl,
          headers: cleanHeaders,
          bodyBase64,
          cache: {
            status: "BYPASS",
            category: classification.category,
            ageSec: 0,
            ttlSec,
          },
        },
        {
          "X-CourseLens-Cache": "BYPASS",
          "X-CourseLens-Cache-Category": classification.category,
          "X-CourseLens-Cache-Age": "0",
        },
      );
    }

    // Confirmed writes and known uncached queries.
    let exchange;
    try {
      ({ exchange } = await this._executeUpstreamProxyExchange({
        method,
        targetUrl,
        headers,
        bodyBytes,
        followRedirects,
        policy,
        config,
        selectionWrite,
        bypassCache,
      }));
    } catch (err) {
      if (
        selectionWrite &&
        classification.invalidates.length > 0 &&
        this._vaultEpoch === requestEpoch &&
        err?.status === "RESULT_UNKNOWN"
      ) {
        this._bumpProxyCacheGlobalVersion();
        await this._proxyCache.invalidateCategories(classification.invalidates);
      }
      throw err;
    }

    if (classification.invalidates.length > 0 && this._vaultEpoch === requestEpoch) {
      this._bumpProxyCacheGlobalVersion();
      await this._proxyCache.invalidateCategories(classification.invalidates);
    }

    this._requireProxyEpoch(requestEpoch, selectionWrite);
    return jsonOut(
      200,
      {
        status: exchange.status,
        finalUrl: exchange.finalUrl,
        headers: exchange.headers,
        bodyBase64: bytesToBase64(exchange.bodyBytes),
        cache: {
          status: "SKIP",
          category: classification.category,
          ageSec: 0,
          ttlSec: 0,
        },
      },
      {
        "X-CourseLens-Cache": "SKIP",
        "X-CourseLens-Cache-Category": classification.category,
      },
    );
  }

  // -------------------------------------------------------------------------
  // Durable Object `alarm()` Multiplexer Dispatcher
  // -------------------------------------------------------------------------

  async alarm() {
    let config;
    try {
      config = parsePortalEnvConfig(this.env);
    } catch {
      return;
    }
    await this._ensureHydrated(config);
    const nowMs = this._now();

    // 1. Cloud Grab Tick (only if feature enabled, running, and due)
    if (config.grabEnabled) {
      const grabDue = computeNextGrabWakeMs(this._grab, nowMs - 1);
      if (this._grab.running && !this._grab.stopped && grabDue !== null) {
        const hasReadyOrPrewarmTask = (this._grab.tasks || []).some((t) => {
          if (!t.enabled || isGrabTaskDone(t)) return false;
          if (t.mode === "SCHEDULED" && t.startAtEpochSeconds) {
            return nowMs >= t.startAtEpochSeconds * 1000 - 15_000;
          }
          return true;
        });
        if (hasReadyOrPrewarmTask) {
          await this._executeGrabTick(config);
        }
      }
    }

    // 2. Grade Monitor Tick (only if explicitly enabled AND due)
    if (this._monitor.grades.enabled) {
      const intervalMs = clampMonitorIntervalSec(this._monitor.grades.intervalSec, 1800) * 1000;
      if (!this._monitor.grades.lastRunAtMs || nowMs - this._monitor.grades.lastRunAtMs >= intervalMs - 500) {
        await this._runSingleMonitorCheck(config, "grades");
      }
    }

    // 3. Exam Monitor Tick (only if explicitly enabled AND due)
    if (this._monitor.exams.enabled) {
      const intervalMs = clampMonitorIntervalSec(this._monitor.exams.intervalSec, 3600) * 1000;
      if (!this._monitor.exams.lastRunAtMs || nowMs - this._monitor.exams.lastRunAtMs >= intervalMs - 500) {
        await this._runSingleMonitorCheck(config, "exams");
      }
    }

    // 3.5 Schedule Monitor Tick (only if explicitly enabled AND due)
    if (this._monitor.schedule.enabled) {
      const intervalMs = clampMonitorIntervalSec(this._monitor.schedule.intervalSec, 3600) * 1000;
      if (!this._monitor.schedule.lastRunAtMs || nowMs - this._monitor.schedule.lastRunAtMs >= intervalMs - 500) {
        await this._runSingleMonitorCheck(config, "schedule");
      }
    }

    // 4. Optional Active Session Keepalive Heartbeat (only if enabled AND within idle window)
    const effKeepaliveMs = this._effectiveKeepaliveMs(config);
    if (effKeepaliveMs > 0 && this._meta) {
      const lastAccess = this._meta.lastClientAccessAtMs || this._meta.authenticatedAtMs || 0;
      const withinIdle =
        config.keepaliveMaxIdleMs <= 0 || nowMs - lastAccess <= config.keepaliveMaxIdleMs;
      if (withinIdle) {
        const lastKa = this._keepaliveTask.lastRunAtMs || 0;
        if (nowMs - lastKa >= Math.min(effKeepaliveMs - 500, 1000)) {
          await this._runKeepaliveHeartbeat(config);
        }
      }
    }

    // Re-evaluate and schedule next earliest alarm (or deleteAlarm() if all tasks are idle/OFF).
    await this._scheduleNextAlarm(config, this._vaultEpoch);
  }
}

function summarizeUnreadableRecord(record) {
  if (!record || typeof record !== "object") return null;
  return {
    reason: String(record.reason || "UNKNOWN"),
    detectedAtMs: Number.isFinite(record.detectedAtMs) ? record.detectedAtMs : null,
  };
}

function sameSerializedValue(a, b) {
  try {
    return JSON.stringify(a) === JSON.stringify(b);
  } catch {
    return false;
  }
}

function jsonOut(status, body, extraHeaders = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...extraHeaders,
    },
  });
}
