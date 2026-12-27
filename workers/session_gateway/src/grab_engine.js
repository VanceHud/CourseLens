/**
 * Pure cloud course-grabbing state machine for `PortalSessionVault` Durable Object.
 *
 * Enforces:
 * - Modes: `IMMEDIATE`, `SCHEDULED` (with 15s session pre-warm before `startAtEpochSeconds`), `SCAVENGE`;
 * - Multi-candidate priority & automatic fallback on `CONFLICT`;
 * - Security Redline #3: `RESULT_UNKNOWN` transitions target into `NEEDS_CONFIRMATION`
 *   (read-only verification only, circuit-breaker stop after `MAX_CONFIRMATIONS = 4`);
 * - Bounded ring-buffer logs (global 150 entries, filterable per `taskId` for `/v1/tasks/grab:<id>`).
 */

export const MAX_CONFIRMATIONS = 4;
export const MAX_GRAB_LOGS = 150;
export const PREWARM_LEAD_MS = 15_000;

const VALID_MODES = new Set(["IMMEDIATE", "SCHEDULED", "SCAVENGE"]);
const TERMINAL_OUTCOMES = new Set([
  "SUCCEEDED",
  "ALREADY_SELECTED",
  "ROUND_CLOSED",
  "EXHAUSTED",
  "FAILED",
]);

export function createInitialGrabState() {
  return {
    running: false,
    stopped: false,
    stopReason: "",
    pollIntervalSec: 2,
    scavengeIntervalSec: 10,
    maxAttemptsPerTarget: 0, // 0 = unlimited polite polling while round is open
    totalTicks: 0,
    createdAtMs: null,
    updatedAtMs: null,
    lastTickAtMs: null,
    nextWakeAtMs: null,
    prewarmedMarks: {}, // taskId -> startAtEpochSeconds already prewarmed
    tasks: [],
    logs: [],
  };
}

function clampInt(raw, min, max, fallback) {
  const parsed = Number.parseInt(String(raw ?? ""), 10);
  if (Number.isNaN(parsed)) return fallback;
  return Math.min(max, Math.max(min, parsed));
}

export function normalizeGrabTarget(raw, idx = 0) {
  if (!raw || typeof raw !== "object") return null;
  const courseCode = String(raw.courseCode || raw.courseId || "").trim();
  const teachingClassId = String(raw.teachingClassId || raw.sectionId || "").trim();
  if (!courseCode && !teachingClassId) return null;
  const id = String(raw.id || `${courseCode || "cls"}-${teachingClassId || idx + 1}`).trim();
  const priority = clampInt(raw.priority, 1, 999, idx + 1);
  return {
    id,
    courseCode,
    courseName: String(raw.courseName || raw.name || "").trim(),
    teachingClassId,
    scopeId: String(raw.scopeId || "").trim(),
    teacher: String(raw.teacher || "").trim(),
    timeSlot: String(raw.timeSlot || raw.time || "").trim(),
    priority,
    outcome: String(raw.outcome || "PENDING"),
    attempts: clampInt(raw.attempts, 0, 1_000_000, 0),
    confirmations: clampInt(raw.confirmations, 0, 100, 0),
    resolvedSectionId: String(raw.resolvedSectionId || "").trim(),
    lastMessage: String(raw.lastMessage || ""),
    updatedAtMs: typeof raw.updatedAtMs === "number" ? raw.updatedAtMs : null,
  };
}

export function normalizeGrabTask(raw, idx = 0) {
  if (!raw || typeof raw !== "object") return null;
  const id = String(raw.id || `g-${idx + 1}`).trim();
  if (!id) return null;
  const rawMode = String(raw.mode || "IMMEDIATE").trim().toUpperCase();
  const mode = VALID_MODES.has(rawMode) ? rawMode : "IMMEDIATE";
  let startAtEpochSeconds = null;
  if (raw.startAtEpochSeconds !== undefined && raw.startAtEpochSeconds !== null && raw.startAtEpochSeconds !== "") {
    const parsedEpoch = Number.parseInt(String(raw.startAtEpochSeconds), 10);
    if (!Number.isNaN(parsedEpoch) && parsedEpoch > 0) {
      startAtEpochSeconds = parsedEpoch;
    }
  }
  const rawTargets = Array.isArray(raw.targets) ? raw.targets : [];
  const targets = rawTargets
    .map((t, tIdx) => normalizeGrabTarget(t, tIdx))
    .filter(Boolean)
    .sort((a, b) => a.priority - b.priority);
  if (targets.length === 0) return null;

  const fallbackName = targets[0].courseName || targets[0].courseCode || id;
  return {
    id,
    name: String(raw.name || fallbackName).trim() || fallbackName,
    mode,
    startAtEpochSeconds,
    requireExactMatch: raw.requireExactMatch !== false,
    enabled: raw.enabled !== false,
    lastRunAtMs: typeof raw.lastRunAtMs === "number" ? raw.lastRunAtMs : null,
    lastSummary: String(raw.lastSummary || "排队待命"),
    targets,
  };
}

export function applyGrabQueueUpdate(prevState, payload = {}, nowMs = Date.now()) {
  const base = prevState ? structuredClone(prevState) : createInitialGrabState();
  if (payload.pollIntervalSec !== undefined) {
    base.pollIntervalSec = clampInt(payload.pollIntervalSec, 2, 60, base.pollIntervalSec || 2);
  }
  if (payload.scavengeIntervalSec !== undefined) {
    base.scavengeIntervalSec = clampInt(
      payload.scavengeIntervalSec,
      5,
      120,
      base.scavengeIntervalSec || 10,
    );
  }
  if (payload.maxAttemptsPerTarget !== undefined) {
    base.maxAttemptsPerTarget = clampInt(payload.maxAttemptsPerTarget, 0, 100000, 0);
  }
  if (Array.isArray(payload.tasks)) {
    const prevById = new Map((base.tasks || []).map((t) => [t.id, t]));
    base.tasks = payload.tasks
      .map((rawTask, idx) => {
        const normalized = normalizeGrabTask(rawTask, idx);
        if (!normalized) return null;
        // Preserve in-flight `NEEDS_CONFIRMATION` state if client re-syncs the same target ID!
        const existingTask = prevById.get(normalized.id);
        if (existingTask && payload.resetOutcomes !== true) {
          const prevTargetMap = new Map(existingTask.targets.map((ct) => [ct.id, ct]));
          normalized.targets = normalized.targets.map((nt) => {
            const pt = prevTargetMap.get(nt.id);
            if (pt && pt.outcome === "NEEDS_CONFIRMATION") {
              return {
                ...nt,
                outcome: pt.outcome,
                attempts: pt.attempts,
                confirmations: pt.confirmations,
                resolvedSectionId: pt.resolvedSectionId,
                lastMessage: pt.lastMessage,
                updatedAtMs: pt.updatedAtMs,
              };
            }
            return nt;
          });
          normalized.lastRunAtMs = existingTask.lastRunAtMs;
          if (existingTask.lastSummary && existingTask.lastSummary !== "排队待命") {
            normalized.lastSummary = existingTask.lastSummary;
          }
        }
        return normalized;
      })
      .filter(Boolean);
  }

  base.createdAtMs = base.createdAtMs || nowMs;
  base.updatedAtMs = nowMs;
  if (base.tasks.length === 0) {
    base.running = false;
    base.nextWakeAtMs = null;
  }
  return base;
}

export function appendGrabLog(state, entry, nowMs = Date.now()) {
  const record = {
    atMs: nowMs,
    at: new Date(nowMs).toISOString(),
    taskId: entry.taskId || "",
    taskName: entry.taskName || "",
    targetId: entry.targetId || "",
    status: entry.status || "INFO",
    durationMs: typeof entry.durationMs === "number" ? entry.durationMs : null,
    message: String(entry.message || "").slice(0, 240),
  };
  state.logs = [record, ...(state.logs || [])].slice(0, MAX_GRAB_LOGS);
}

export function isGrabTaskDone(task) {
  if (!task || !Array.isArray(task.targets) || task.targets.length === 0) return true;
  if (
    task.targets.some(
      (t) => t.outcome === "SUCCEEDED" || t.outcome === "ALREADY_SELECTED",
    )
  ) {
    return true;
  }
  return task.targets.every((t) => TERMINAL_OUTCOMES.has(t.outcome));
}

/**
 * Computes the next Durable Object `alarm()` timestamp needed by the grab engine,
 * or `null` when `running === false` or `stopped === true` or no enabled unfinished tasks remain.
 */
export function computeNextGrabWakeMs(state, nowMs = Date.now()) {
  if (!state || !state.running || state.stopped) return null;
  const activeTasks = (state.tasks || []).filter((t) => t.enabled && !isGrabTaskDone(t));
  if (activeTasks.length === 0) return null;

  let earliest = Infinity;
  for (const task of activeTasks) {
    if (task.mode === "SCHEDULED" && task.startAtEpochSeconds) {
      const startMs = task.startAtEpochSeconds * 1000;
      if (nowMs < startMs) {
        const prewarmMs = startMs - PREWARM_LEAD_MS;
        const alreadyPrewarmed =
          state.prewarmedMarks && state.prewarmedMarks[task.id] === task.startAtEpochSeconds;
        const candidateWake = !alreadyPrewarmed && nowMs < prewarmMs
          ? prewarmMs
          : (!alreadyPrewarmed && nowMs >= prewarmMs ? nowMs : startMs);
        if (candidateWake < earliest) earliest = candidateWake;
        continue;
      }
    }
    const intervalMs =
      (task.mode === "SCAVENGE"
        ? state.scavengeIntervalSec || 10
        : state.pollIntervalSec || 2) * 1000;
    const baseMs = state.lastTickAtMs || nowMs;
    const nextMs = Math.max(nowMs + 250, baseMs + intervalMs);
    if (nextMs < earliest) earliest = nextMs;
  }
  return Number.isFinite(earliest) ? earliest : null;
}

/**
 * Advances one cloud grab tick across active tasks.
 *
 * @param {object} params
 * @param {object} params.state - Current mutable/cloned grab state
 * @param {number} params.nowMs
 * @param {Function} params.prewarmFn - `async () => void` warms session + selection scopes
 * @param {Function} params.selectFn - `async (target, task) => { status, message, courseName, sectionId }`
 * @param {Function} params.verifyFn - `async (target, task) => { verified, status, message }`
 */
export async function stepCloudGrabEngine({
  state,
  nowMs = Date.now(),
  prewarmFn,
  selectFn,
  verifyFn,
}) {
  const next = structuredClone(state || createInitialGrabState());
  const notifications = [];

  if (next.stopped) {
    next.running = false;
    next.nextWakeAtMs = null;
    return { state: next, notifications };
  }

  const enabledTasks = (next.tasks || []).filter((t) => t.enabled && !isGrabTaskDone(t));
  if (enabledTasks.length === 0) {
    next.running = false;
    next.nextWakeAtMs = null;
    return { state: next, notifications };
  }

  next.totalTicks = (next.totalTicks || 0) + 1;
  next.lastTickAtMs = nowMs;
  next.updatedAtMs = nowMs;

  for (const task of next.tasks) {
    if (!task.enabled || isGrabTaskDone(task)) continue;

    // 1. Handle SCHEDULED pre-warm window vs start time
    if (task.mode === "SCHEDULED" && task.startAtEpochSeconds) {
      const startMs = task.startAtEpochSeconds * 1000;
      if (nowMs < startMs) {
        const prewarmMs = startMs - PREWARM_LEAD_MS;
        const alreadyPrewarmed =
          next.prewarmedMarks && next.prewarmedMarks[task.id] === task.startAtEpochSeconds;
        if (nowMs >= prewarmMs && !alreadyPrewarmed) {
          const started = Date.now();
          try {
            if (typeof prewarmFn === "function") {
              await prewarmFn();
            }
            next.prewarmedMarks = {
              ...(next.prewarmedMarks || {}),
              [task.id]: task.startAtEpochSeconds,
            };
            task.lastSummary = "已完成开抢前 15 秒会话与轮次参数预热，等待到点发包";
            appendGrabLog(
              next,
              {
                taskId: task.id,
                taskName: task.name,
                status: "PREWARMED",
                durationMs: Date.now() - started,
                message: task.lastSummary,
              },
              nowMs,
            );
          } catch (err) {
            task.lastSummary = `开抢前预热失败：${err.message || err}`;
            appendGrabLog(
              next,
              {
                taskId: task.id,
                taskName: task.name,
                status: "PREWARM_WARN",
                durationMs: Date.now() - started,
                message: task.lastSummary,
              },
              nowMs,
            );
          }
        }
        continue;
      }
    }

    // 2. If any target is in NEEDS_CONFIRMATION, perform strictly READ-ONLY check (Redline #3)
    const pendingConfirmTarget = task.targets.find((t) => t.outcome === "NEEDS_CONFIRMATION");
    if (pendingConfirmTarget) {
      const started = Date.now();
      task.lastRunAtMs = nowMs;
      let verifyRes;
      try {
        verifyRes = await verifyFn(pendingConfirmTarget, task);
      } catch (err) {
        verifyRes = {
          verified: false,
          status: "NETWORK_ERROR",
          message: String(err.message || err),
        };
      }
      const durationMs = Date.now() - started;
      pendingConfirmTarget.updatedAtMs = nowMs;

      if (verifyRes.verified) {
        pendingConfirmTarget.outcome = "SUCCEEDED";
        pendingConfirmTarget.lastMessage = verifyRes.message || "只读核验确认已选入";
        task.lastSummary = `已抢入：${pendingConfirmTarget.courseName || pendingConfirmTarget.courseCode}`;
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: pendingConfirmTarget.id,
            status: "SUCCEEDED",
            durationMs,
            message: `${pendingConfirmTarget.courseCode} 只读核验已入表`,
          },
          nowMs,
        );
        notifications.push({
          event: "grab_success",
          title: `🎉 云端抢课成功：${task.name}`,
          body: `课程 ${pendingConfirmTarget.courseCode}（教学班 ${pendingConfirmTarget.resolvedSectionId || pendingConfirmTarget.teachingClassId}）经只读核验已在已选名单中。`,
          taskId: `grab:${task.id}`,
        });
      } else {
        pendingConfirmTarget.confirmations = (pendingConfirmTarget.confirmations || 0) + 1;
        pendingConfirmTarget.lastMessage =
          verifyRes.message || `待核实第 ${pendingConfirmTarget.confirmations}/${MAX_CONFIRMATIONS} 次`;
        task.lastSummary = `结果未决只读核验中（${pendingConfirmTarget.confirmations}/${MAX_CONFIRMATIONS}）`;
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: pendingConfirmTarget.id,
            status: "NEEDS_CONFIRMATION",
            durationMs,
            message: pendingConfirmTarget.lastMessage,
          },
          nowMs,
        );
        if (pendingConfirmTarget.confirmations >= MAX_CONFIRMATIONS) {
          next.stopped = true;
          next.running = false;
          next.stopReason = `任务「${task.name}」连续 ${MAX_CONFIRMATIONS} 次只读查验仍未确认写操作结果，触发红线 #3 熔断停机`;
          task.lastSummary = next.stopReason;
          appendGrabLog(
            next,
            {
              taskId: task.id,
              taskName: task.name,
              targetId: pendingConfirmTarget.id,
              status: "CIRCUIT_BREAKER",
              durationMs,
              message: next.stopReason,
            },
            nowMs,
          );
          notifications.push({
            event: "grab_error",
            title: `⚠️ 云端抢课安全熔断：${task.name}`,
            body: next.stopReason,
            taskId: `grab:${task.id}`,
          });
          break;
        }
      }
      continue;
    }

    // 3. Pick highest-priority runnable candidate target in this task
    const candidate = task.targets.find(
      (t) => t.outcome === "PENDING" || t.outcome === "NO_CAPACITY",
    );
    if (!candidate) continue;

    const started = Date.now();
    task.lastRunAtMs = nowMs;
    candidate.attempts = (candidate.attempts || 0) + 1;
    candidate.updatedAtMs = nowMs;

    const res = await selectFn(candidate, task);
    const durationMs = Date.now() - started;
    if (res.courseName && !candidate.courseName) {
      candidate.courseName = res.courseName;
    }
    if (res.sectionId) {
      candidate.resolvedSectionId = res.sectionId;
    }
    candidate.lastMessage = res.message || res.status;

    switch (res.status) {
      case "SUCCESS":
      case "ALREADY_SELECTED": {
        candidate.outcome = res.status === "SUCCESS" ? "SUCCEEDED" : "ALREADY_SELECTED";
        task.lastSummary =
          res.status === "SUCCESS"
            ? `抢课成功（${candidate.resolvedSectionId || candidate.teachingClassId || candidate.courseCode}）`
            : `已在已选名单（${candidate.courseCode}）`;
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: candidate.id,
            status: candidate.outcome,
            durationMs,
            message: `${task.lastSummary}：${candidate.lastMessage}`,
          },
          nowMs,
        );
        notifications.push({
          event: "grab_success",
          title: `🎉 云端抢课成功：${task.name}`,
          body: `已成功选入 ${candidate.courseName || candidate.courseCode}（教学班 ${candidate.resolvedSectionId || candidate.teachingClassId || "自动匹配"}）。`,
          taskId: `grab:${task.id}`,
        });
        break;
      }

      case "NO_CAPACITY": {
        if (next.maxAttemptsPerTarget > 0 && candidate.attempts >= next.maxAttemptsPerTarget) {
          candidate.outcome = "EXHAUSTED";
          task.lastSummary = `已达最大尝试次数 (${candidate.attempts})`;
        } else {
          candidate.outcome = "NO_CAPACITY";
          task.lastSummary = `暂无余量，等待下一拍重试（已尝试 ${candidate.attempts} 次）`;
        }
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: candidate.id,
            status: candidate.outcome,
            durationMs,
            message: `${candidate.courseCode} ${task.lastSummary}`,
          },
          nowMs,
        );
        break;
      }

      case "CONFLICT": {
        candidate.outcome = "CONFLICT";
        const hasBackup = task.targets.some(
          (t) => t.id !== candidate.id && (t.outcome === "PENDING" || t.outcome === "NO_CAPACITY"),
        );
        task.lastSummary = hasBackup
          ? `志愿 ${candidate.teachingClassId || candidate.courseCode} 时间冲突，下一拍自动顺延备选志愿`
          : `时间冲突：${candidate.lastMessage}`;
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: candidate.id,
            status: "CONFLICT",
            durationMs,
            message: task.lastSummary,
          },
          nowMs,
        );
        break;
      }

      case "RESULT_UNKNOWN": {
        candidate.outcome = "NEEDS_CONFIRMATION";
        candidate.confirmations = 0;
        task.lastSummary = "写请求响应超时未决，已切换至只读核验模式（禁重发写包）";
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: candidate.id,
            status: "NEEDS_CONFIRMATION",
            durationMs,
            message: `${candidate.courseCode}：${candidate.lastMessage}`,
          },
          nowMs,
        );
        break;
      }

      case "ROUND_CLOSED": {
        candidate.outcome = "ROUND_CLOSED";
        task.lastSummary = `选课轮次未开放或已关闭：${candidate.lastMessage}`;
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: candidate.id,
            status: "ROUND_CLOSED",
            durationMs,
            message: task.lastSummary,
          },
          nowMs,
        );
        break;
      }

      case "CAPTCHA_REQUIRED":
      case "INVALID_CREDENTIALS": {
        candidate.outcome = "FAILED";
        next.stopped = true;
        next.running = false;
        next.stopReason = `教务鉴权或验证码拦截（${res.status}）：${candidate.lastMessage}`;
        task.lastSummary = next.stopReason;
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: candidate.id,
            status: res.status,
            durationMs,
            message: next.stopReason,
          },
          nowMs,
        );
        notifications.push({
          event: "grab_error",
          title: `⚠️ 云端抢课暂停：${task.name}`,
          body: next.stopReason,
          taskId: `grab:${task.id}`,
        });
        break;
      }

      case "CREDIT_LIMIT":
      case "PAGE_CHANGED":
      case "VALIDATION_FAILED": {
        candidate.outcome = "FAILED";
        task.lastSummary = `${res.status}：${candidate.lastMessage}`;
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: candidate.id,
            status: res.status,
            durationMs,
            message: task.lastSummary,
          },
          nowMs,
        );
        break;
      }

      default: {
        // Transient `NETWORK_ERROR` / `NETWORK_RETRYABLE` / `SESSION_EXPIRED` before write commit: keep retryable.
        task.lastSummary = `网络/会话瞬态波动，下一拍重试：${candidate.lastMessage}`;
        appendGrabLog(
          next,
          {
            taskId: task.id,
            taskName: task.name,
            targetId: candidate.id,
            status: res.status || "NETWORK_RETRYABLE",
            durationMs,
            message: task.lastSummary,
          },
          nowMs,
        );
        break;
      }
    }

    if (next.stopped) break;
  }

  // Auto-complete engine if all enabled tasks finished.
  const remaining = (next.tasks || []).filter((t) => t.enabled && !isGrabTaskDone(t));
  if (remaining.length === 0) {
    next.running = false;
  }
  next.nextWakeAtMs = computeNextGrabWakeMs(next, nowMs);
  return { state: next, notifications };
}

export function formatGrabSnapshot(state, nowMs = Date.now()) {
  const s = state || createInitialGrabState();
  const nextWake = computeNextGrabWakeMs(s, nowMs);
  return {
    running: Boolean(s.running && !s.stopped),
    stopped: Boolean(s.stopped),
    stopReason: s.stopReason || "",
    pollIntervalSec: s.pollIntervalSec || 2,
    scavengeIntervalSec: s.scavengeIntervalSec || 10,
    maxAttemptsPerTarget: s.maxAttemptsPerTarget || 0,
    totalTicks: s.totalTicks || 0,
    lastTickAt: s.lastTickAtMs ? new Date(s.lastTickAtMs).toISOString() : null,
    nextWakeAt: nextWake ? new Date(nextWake).toISOString() : null,
    taskCount: (s.tasks || []).length,
    tasks: (s.tasks || []).map((t) => ({
      id: t.id,
      taskId: `grab:${t.id}`,
      name: t.name,
      mode: t.mode,
      startAtEpochSeconds: t.startAtEpochSeconds,
      requireExactMatch: Boolean(t.requireExactMatch),
      enabled: Boolean(t.enabled),
      done: isGrabTaskDone(t),
      lastRunAt: t.lastRunAtMs ? new Date(t.lastRunAtMs).toISOString() : null,
      lastSummary: t.lastSummary || "",
      targets: (t.targets || []).map((tg) => ({
        id: tg.id,
        courseCode: tg.courseCode,
        courseName: tg.courseName || "",
        teachingClassId: tg.teachingClassId,
        resolvedSectionId: tg.resolvedSectionId || "",
        scopeId: tg.scopeId,
        teacher: tg.teacher,
        timeSlot: tg.timeSlot,
        priority: tg.priority,
        outcome: tg.outcome,
        attempts: tg.attempts || 0,
        confirmations: tg.confirmations || 0,
        lastMessage: tg.lastMessage || "",
        updatedAt: tg.updatedAtMs ? new Date(tg.updatedAtMs).toISOString() : null,
      })),
    })),
    logs: s.logs || [],
  };
}
