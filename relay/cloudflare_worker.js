/**
 * CourseLens Web 同源静态托管 + 无状态 HTTP 转发网关 + CLI 网页凭据桥接（Cloudflare Workers 版）。
 *
 * 路由契约：
 * - `GET` / `HEAD` / `OPTIONS` `/health` -> 中继健康探测 JSON；
 * - `GET` / `HEAD` `/cli-auth`（及 `/cli-auth/`） -> 100% 无状态内存态网页凭据桥接页（适配密码保险箱类 AI Agent 与 CLI 会话导入）；
 * - `POST` / `OPTIONS` `/v1/forward` -> 与 `tools/relay_server.dart` 完全一致的无状态转发：
 *   - 零持久化（不绑定 KV / D1 / R2，不打印请求体或 Cookie）；
 *   - 阻断指向内网 / 环回 / 链路本地地址的 SSRF 请求；
 *   - 逐跳执行学校域名白名单（HostPolicy）与可选 HTTPS 严格模式校验；
 *   - 通过 `headers.getSetCookie()` 完整回传多值 `Set-Cookie` 与所属跳 URL；
 * - 其余非 `/v1/*` 的 `GET` / `HEAD` 请求 -> 若存在 `env.ASSETS`，委托 `env.ASSETS.fetch(request)`
 *   提供 Flutter Web (Wasm + JS) 静态资源；若无 `env.ASSETS`（独立中继模式）则返回 `404`。
 */

import { CLI_AUTH_HTML } from "./cli_auth_html.js";
import {
  base64ToBytes,
  bytesToBase64,
  cookieDomainMatch,
  cookiePathMatch,
  isHostAllowed,
  isPrivateOrLoopbackHost,
  parseSetCookieLine,
  upgradeSameHostHttpRedirect,
} from "../workers/session_gateway/src/net_policy.js";

const MAX_REDIRECTS = 12;
const BLOCKED_REDIRECT_HEADER = "X-CourseLens-Blocked-Redirect";
const DEFAULT_USER_AGENT =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

const CLI_AUTH_CSP =
  "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:; form-action 'none'; base-uri 'none'; frame-ancestors 'none'";

const CLI_AUTH_HEADERS = {
  "Content-Type": "text/html; charset=utf-8",
  "Cache-Control": "no-store",
  "Referrer-Policy": "no-referrer",
  "X-Frame-Options": "DENY",
  "X-Content-Type-Options": "nosniff",
  "Content-Security-Policy": CLI_AUTH_CSP,
};

const MAX_FORWARD_REQUEST_BYTES = 2 * 1024 * 1024;
const MAX_UPSTREAM_RESPONSE_BYTES = 16 * 1024 * 1024;

const STRIPPED_FORWARD_HEADERS = new Set([
  "cookie",
  "host",
  "content-length",
  "connection",
  "keep-alive",
  "proxy-authenticate",
  "proxy-authorization",
  "te",
  "trailer",
  "transfer-encoding",
  "upgrade",
  "forwarded",
  "x-forwarded-for",
  "x-forwarded-host",
  "x-forwarded-proto",
  "x-real-ip",
]);

export default {
  async fetch(request, env) {
    const cors = resolveCorsPolicy(request, env);
    const corsHeaders = buildCorsHeaders(cors);

    if (request.method === "OPTIONS") {
      if (!cors.allowed) {
        return jsonResponse(
          403,
          { status: "FORBIDDEN_ORIGIN", error: "请求来源不在 CORS_ORIGIN 允许列表内" },
          corsHeaders,
        );
      }
      return new Response(null, { status: 204, headers: corsHeaders });
    }

    const reqUrl = new URL(request.url);
    if (reqUrl.pathname === "/health") {
      if (request.method === "GET") {
        return jsonResponse(200, { ok: true, service: "courselens-relay" }, corsHeaders);
      }
      if (request.method === "HEAD") {
        return new Response(null, {
          status: 200,
          headers: {
            ...corsHeaders,
            "Content-Type": "application/json; charset=utf-8",
          },
        });
      }
      return jsonResponse(404, { error: "Not Found" }, corsHeaders);
    }

    if (reqUrl.pathname === "/cli-auth" || reqUrl.pathname === "/cli-auth/") {
      if (request.method === "GET") {
        const portalUrl = String(env?.CLI_AUTH_PORTAL_URL || "").trim();
        const casUrl = String(env?.CLI_AUTH_CAS_URL || "").trim();
        const hosts = parseEnvAllowedHosts(env);
        const config = isHostAllowed(portalUrl, hosts, true) &&
          (!casUrl || isHostAllowed(casUrl, hosts, true))
          ? { portalUrl, casUrl }
          : null;
        const html = config ? CLI_AUTH_HTML.replace(
          "/* COURSELENS_BRIDGE_CONFIG */ null",
          () => JSON.stringify(config).replace(/</g, "\\u003c"),
        ) : CLI_AUTH_HTML;
        return new Response(html, {
          status: 200,
          headers: CLI_AUTH_HEADERS,
        });
      }
      if (request.method === "HEAD") {
        return new Response(null, {
          status: 200,
          headers: CLI_AUTH_HEADERS,
        });
      }
      return jsonResponse(404, { error: "Not Found" }, corsHeaders);
    }

    if (
      (request.method === "GET" || request.method === "HEAD") &&
      !reqUrl.pathname.startsWith("/v1/") &&
      env &&
      env.ASSETS &&
      typeof env.ASSETS.fetch === "function"
    ) {
      return env.ASSETS.fetch(request);
    }

    if (request.method !== "POST" || reqUrl.pathname !== "/v1/forward") {
      return jsonResponse(404, { error: "Not Found" }, corsHeaders);
    }

    if (!cors.allowed) {
      return jsonResponse(
        403,
        { status: "FORBIDDEN_ORIGIN", error: "请求来源不在 CORS_ORIGIN 允许列表内" },
        corsHeaders,
      );
    }

    let rawRequestBytes;
    try {
      rawRequestBytes = await readBoundedBytes(request, MAX_FORWARD_REQUEST_BYTES);
    } catch (err) {
      if (err && err.code === "BODY_TOO_LARGE") {
        return jsonResponse(
          413,
          { status: "NETWORK_ERROR", error: "请求体超过 2MB 限制" },
          corsHeaders,
        );
      }
      return jsonResponse(400, { status: "NETWORK_ERROR", error: "读取请求体失败" }, corsHeaders);
    }

    let payload;
    try {
      payload = JSON.parse(new TextDecoder().decode(rawRequestBytes));
    } catch {
      return jsonResponse(400, { status: "NETWORK_ERROR", error: "无效的 JSON 请求体" }, corsHeaders);
    }
    if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
      return jsonResponse(400, { status: "NETWORK_ERROR", error: "无效的 JSON 请求体结构" }, corsHeaders);
    }

    const method = String(payload.method || "GET").toUpperCase();
    if (method !== "GET" && method !== "POST") {
      return jsonResponse(400, { status: "UNTRUSTED_URL", error: "仅支持 GET / POST" }, corsHeaders);
    }

    const initialUrl = String(payload.url || "");
    const followRedirects = payload.followRedirects !== false;
    const requireSecure = payload.requireSecure === true;
    const clientAllowedHosts = Array.isArray(payload.allowedHosts)
      ? payload.allowedHosts.map(String)
      : [];
    const serverAllowedHosts = parseEnvAllowedHosts(env);
    if (serverAllowedHosts.length === 0) {
      return jsonResponse(503, {
        status: "CONFIG_ERROR",
        error: "中继未配置服务端 ALLOWED_HOSTS，转发已禁用",
      }, corsHeaders);
    }
    if (env.RELAY_RATE_LIMIT) {
      const key = request.headers.get("CF-Connecting-IP") || "unknown";
      if (!(await env.RELAY_RATE_LIMIT.limit({ key })).success) {
        return jsonResponse(429, {
          status: "RATE_LIMITED",
          error: "中继请求过于频繁，请稍后重试",
        }, { ...corsHeaders, "Retry-After": "60" });
      }
    }
    const baseHeaders =
      payload.headers && typeof payload.headers === "object" && !Array.isArray(payload.headers)
        ? payload.headers
        : {};
    let bypassCache = payload.bypassCache === true;
    if (!bypassCache) {
      for (const [k, v] of Object.entries(baseHeaders)) {
        if (k.toLowerCase() === "cache-control") {
          const directive = String(v || "").toLowerCase();
          if (directive.includes("no-cache") || directive.includes("no-store")) {
            bypassCache = true;
            break;
          }
        }
      }
    }

    let currentBody = null;
    if (payload.bodyBase64) {
      try {
        currentBody = base64ToBytes(String(payload.bodyBase64));
      } catch {
        return jsonResponse(
          400,
          { status: "NETWORK_ERROR", error: "无效的 Base64 编码请求体" },
          corsHeaders,
        );
      }
    }

    if (
      !isHostAllowed(initialUrl, serverAllowedHosts, requireSecure) ||
      (clientAllowedHosts.length > 0 && !isHostAllowed(initialUrl, clientAllowedHosts, requireSecure))
    ) {
      return jsonResponse(
        403,
        { status: "UNTRUSTED_URL", error: `目标域名不在学校白名单内：${initialUrl}` },
        corsHeaders,
      );
    }

    const startedWithPost = method === "POST";
    const timeoutMs =
      env && Number.isFinite(Number(env.__UPSTREAM_TIMEOUT_MS)) && Number(env.__UPSTREAM_TIMEOUT_MS) > 0
        ? Number(env.__UPSTREAM_TIMEOUT_MS)
        : 22000;
    const maxResponseBytes =
      env && Number.isFinite(Number(env.__MAX_UPSTREAM_RESPONSE_BYTES)) && Number(env.__MAX_UPSTREAM_RESPONSE_BYTES) > 0
        ? Number(env.__MAX_UPSTREAM_RESPONSE_BYTES)
        : MAX_UPSTREAM_RESPONSE_BYTES;

    let initialOrigin = "";
    try {
      initialOrigin = new URL(initialUrl).origin;
    } catch {
      initialOrigin = "";
    }

    let currentUrl = initialUrl;
    let currentMethod = method;
    let convertedPostToGet = false;
    const hopCookies = [];
    const hopJar = new Map();
    let nextCookieSeq = 0;

    for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
      let parsed;
      try {
        parsed = new URL(currentUrl);
      } catch {
        return jsonResponse(400, { status: "UNTRUSTED_URL", error: `非法 URL：${currentUrl}` }, corsHeaders);
      }
      if ((parsed.protocol !== "http:" && parsed.protocol !== "https:") || parsed.username || parsed.password) {
        return jsonResponse(403, { status: "UNTRUSTED_URL", error: `拒绝危险 URL：${currentUrl}` }, corsHeaders);
      }
      if (isPrivateOrLoopbackHost(parsed.hostname)) {
        return jsonResponse(403, { status: "UNTRUSTED_URL", error: `拒绝访问内网或环回地址：${parsed.hostname}` }, corsHeaders);
      }

      const isCrossOriginHop = hop > 0 && initialOrigin && parsed.origin !== initialOrigin;
      const outgoingHeaders = new Headers();
      let initialCookie = "";
      let hasUserAgent = false;
      for (const [k, v] of Object.entries(baseHeaders)) {
        if (v == null) continue;
        const lower = k.toLowerCase();
        if (lower === "cookie") {
          if (!isCrossOriginHop) initialCookie = String(v);
          continue;
        }
        if (STRIPPED_FORWARD_HEADERS.has(lower) || lower.startsWith("cf-")) continue;
        if (convertedPostToGet && lower === "content-type") continue;
        if (isCrossOriginHop && (lower === "origin" || lower === "authorization" || lower === "referer")) continue;
        if (lower === "user-agent") hasUserAgent = true;
        outgoingHeaders.set(k, String(v));
      }
      if (!hasUserAgent) {
        outgoingHeaders.set("User-Agent", DEFAULT_USER_AGENT);
      }
      if (bypassCache) {
        if (!outgoingHeaders.has("cache-control")) {
          outgoingHeaders.set("Cache-Control", "no-cache");
        }
        if (!outgoingHeaders.has("pragma")) {
          outgoingHeaders.set("Pragma", "no-cache");
        }
      }

      const mergedCookie = mergeCookiesForUrl(initialCookie, hopJar, parsed, Date.now());
      if (mergedCookie) outgoingHeaders.set("Cookie", mergedCookie);

      const controller = new AbortController();
      const timer = timeoutMs > 0
        ? setTimeout(() => controller.abort(new Error("UPSTREAM_TIMEOUT")), timeoutMs)
        : null;

      let upstream;
      try {
        const fetchInit = {
          method: currentMethod,
          headers: outgoingHeaders,
          body: currentBody && currentMethod === "POST" ? currentBody : undefined,
          redirect: "manual",
          signal: controller.signal,
        };
        if (bypassCache) {
          fetchInit.cf = { cacheTtl: 0, cacheEverything: false };
        }
        upstream = await fetch(currentUrl, fetchInit);
      } catch (err) {
        const isTimeout =
          controller.signal.aborted ||
          String(err && err.name) === "AbortError" ||
          String(err && err.message).includes("UPSTREAM_TIMEOUT");
        if (startedWithPost && (isTimeout || hop > 0)) {
          return jsonResponse(
            504,
            {
              status: "RESULT_UNKNOWN",
              error: "连接上游教务写接口超时或重定向中断，结果未知（已阻断自动重发）",
            },
            corsHeaders,
          );
        }
        return jsonResponse(
          502,
          {
            status: "NETWORK_ERROR",
            error: isTimeout ? `连接上游超时：${currentUrl}` : `连接上游失败：${err}`,
          },
          corsHeaders,
        );
      } finally {
        if (timer !== null) clearTimeout(timer);
      }

      const setCookies = typeof upstream.headers.getSetCookie === "function"
        ? upstream.headers.getSetCookie()
        : (upstream.headers.get("set-cookie") ? [upstream.headers.get("set-cookie")] : []);

      const nowMs = Date.now();
      for (const line of setCookies) {
        if (!line) continue;
        hopCookies.push({ url: currentUrl, setCookie: line });
        const parsedCookie = parseSetCookieLine(line, parsed, nowMs);
        if (parsedCookie) {
          const key = `${parsedCookie.domain}|${parsedCookie.path}|${parsedCookie.name}`;
          const prev = hopJar.get(key);
          parsedCookie.seq = prev ? prev.seq : nextCookieSeq++;
          hopJar.set(key, parsedCookie);
        }
      }

      const status = upstream.status;
      const location = upstream.headers.get("location");
      const isRedirect = status === 301 || status === 302 || status === 303 || status === 307 || status === 308;

      if (!followRedirects || !isRedirect || !location) {
        let bodyBuf;
        try {
          bodyBuf = await readBoundedBytes(upstream, maxResponseBytes);
        } catch {
          return jsonResponse(
            502,
            { status: "NETWORK_ERROR", error: "上游响应体超过安全大小上限" },
            corsHeaders,
          );
        }
        return jsonResponse(
          200,
          {
            status,
            finalUrl: currentUrl,
            headers: serializeHeaders(upstream.headers, setCookies),
            bodyBase64: bytesToBase64(bodyBuf),
            hopCookies,
          },
          corsHeaders,
        );
      }

      if (hop === MAX_REDIRECTS) {
        if (startedWithPost) {
          return jsonResponse(
            504,
            { status: "RESULT_UNKNOWN", error: "写请求后重定向次数超过上限，结果未知" },
            corsHeaders,
          );
        }
        return jsonResponse(502, { status: "NETWORK_ERROR", error: "重定向次数超过上限" }, corsHeaders);
      }

      let resolvedNextUrl;
      try {
        resolvedNextUrl = new URL(location, currentUrl).toString();
      } catch {
        return jsonResponse(400, { status: "UNTRUSTED_URL", error: `非法重定向地址：${location}` }, corsHeaders);
      }
      const nextUrl = upgradeSameHostHttpRedirect(currentUrl, resolvedNextUrl);
      if (
        !isHostAllowed(nextUrl, serverAllowedHosts, requireSecure) ||
        (clientAllowedHosts.length > 0 && !isHostAllowed(nextUrl, clientAllowedHosts, requireSecure)) ||
        ((status === 307 || status === 308) && currentMethod === "POST" &&
          new URL(nextUrl).origin !== parsed.origin) ||
        isPrivateOrLoopbackHost(new URL(nextUrl).hostname)
      ) {
        let bodyBuf;
        try {
          bodyBuf = await readBoundedBytes(upstream, maxResponseBytes);
        } catch {
          return jsonResponse(
            502,
            { status: "NETWORK_ERROR", error: "上游响应体超过安全大小上限" },
            corsHeaders,
          );
        }
        const outHeaders = serializeHeaders(upstream.headers, setCookies);
        outHeaders[BLOCKED_REDIRECT_HEADER] = [nextUrl];
        return jsonResponse(
          200,
          {
            status,
            finalUrl: currentUrl,
            headers: outHeaders,
            bodyBase64: bytesToBase64(bodyBuf),
            hopCookies,
          },
          corsHeaders,
        );
      }

      if (upstream.body && typeof upstream.body.cancel === "function") {
        try {
          await upstream.body.cancel();
        } catch {
          // Ignore cancel error.
        }
      }

      if (status === 301 || status === 302 || status === 303) {
        if (currentMethod === "POST") {
          convertedPostToGet = true;
        }
        currentMethod = "GET";
        currentBody = null;
      }
      currentUrl = nextUrl;
    }

    return jsonResponse(502, { status: "NETWORK_ERROR", error: "重定向异常终止" }, corsHeaders);
  },
};

function parseEnvAllowedHosts(env) {
  const raw = String((env && env.ALLOWED_HOSTS) || "").trim();
  if (!raw) return [];
  return raw
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
}

function resolveCorsPolicy(request, env) {
  const rawCfg = String(env?.CORS_ORIGIN || "").trim() || new URL(request.url).origin;
  if (rawCfg === "*") {
    return { allowed: true, allowOrigin: "*", varyOrigin: false };
  }
  const allowlist = rawCfg
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
  if (allowlist.length === 0 || allowlist.includes("*")) {
    return { allowed: true, allowOrigin: "*", varyOrigin: false };
  }
  const reqOrigin = (request.headers.get("origin") || "").trim();
  if (!reqOrigin) {
    return { allowed: true, allowOrigin: allowlist[0], varyOrigin: true };
  }
  if (allowlist.includes(reqOrigin)) {
    return { allowed: true, allowOrigin: reqOrigin, varyOrigin: true };
  }
  return { allowed: false, allowOrigin: null, varyOrigin: true };
}

function buildCorsHeaders(cors) {
  const headers = {
    "Access-Control-Allow-Methods": "GET, HEAD, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type",
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "X-Frame-Options": "DENY",
  };
  if (cors.allowOrigin) {
    headers["Access-Control-Allow-Origin"] = cors.allowOrigin;
  }
  if (cors.varyOrigin) {
    headers["Vary"] = "Origin";
  }
  return headers;
}

async function readBoundedBytes(message, maxBytes) {
  const clHeader = message.headers && typeof message.headers.get === "function"
    ? message.headers.get("content-length")
    : null;
  if (clHeader) {
    const declared = Number.parseInt(clHeader, 10);
    if (Number.isFinite(declared) && declared > maxBytes) {
      if (message.body && typeof message.body.cancel === "function") {
        try {
          await message.body.cancel();
        } catch {}
      }
      const err = new Error("BODY_TOO_LARGE");
      err.code = "BODY_TOO_LARGE";
      throw err;
    }
  }

  if (!message.body || typeof message.body.getReader !== "function") {
    const buf = new Uint8Array(await message.arrayBuffer());
    if (buf.byteLength > maxBytes) {
      const err = new Error("BODY_TOO_LARGE");
      err.code = "BODY_TOO_LARGE";
      throw err;
    }
    return buf;
  }

  const reader = message.body.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value && value.byteLength > 0) {
        total += value.byteLength;
        if (total > maxBytes) {
          try {
            await reader.cancel();
          } catch {}
          const err = new Error("BODY_TOO_LARGE");
          err.code = "BODY_TOO_LARGE";
          throw err;
        }
        chunks.push(value);
      }
    }
  } finally {
    try {
      reader.releaseLock();
    } catch {}
  }

  if (chunks.length === 0) return new Uint8Array(0);
  if (chunks.length === 1) return chunks[0];
  const merged = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) {
    merged.set(c, offset);
    offset += c.byteLength;
  }
  return merged;
}

function jsonResponse(status, obj, corsHeaders) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}

function serializeHeaders(headers, setCookies) {
  const out = {};
  headers.forEach((value, key) => {
    if (key.toLowerCase() === "set-cookie") return;
    out[key] = [value];
  });
  if (setCookies && setCookies.length > 0) {
    out["set-cookie"] = setCookies;
  }
  return out;
}

function cookieAppliesToUrl(cookie, parsedUrl) {
  const host = parsedUrl.hostname.replace(/\.+$/, "").toLowerCase();
  if (cookie.hostOnly) {
    if (host !== cookie.domain) return false;
  } else if (!cookieDomainMatch(host, cookie.domain)) {
    return false;
  }
  if (cookie.secure && parsedUrl.protocol !== "https:") return false;
  return cookiePathMatch(parsedUrl.pathname || "/", cookie.path);
}

function mergeCookiesForUrl(initialCookie, hopJar, parsedUrl, nowMs) {
  const initialPairs = [];
  if (initialCookie) {
    for (const seg of String(initialCookie).split(";")) {
      const eq = seg.indexOf("=");
      if (eq <= 0) continue;
      const k = seg.slice(0, eq).trim();
      const v = seg.slice(eq + 1).trim();
      if (
        !k ||
        /[\x00-\x20\x7f;="(),/:<>?@[\\\]{}]/.test(k) ||
        /[\x00-\x1f\x7f;]/.test(v) ||
        v.toLowerCase() === "deleteme"
      ) {
        continue;
      }
      initialPairs.push([k, v]);
    }
  }

  const activeHop = [];
  const deletedNames = new Set();
  for (const entry of hopJar.values()) {
    if (!cookieAppliesToUrl(entry, parsedUrl)) continue;
    const expiredNow = entry.expiresMs !== null && entry.expiresMs <= nowMs;
    if (entry.deleted || expiredNow) {
      deletedNames.add(entry.name);
    } else {
      activeHop.push(entry);
    }
  }

  activeHop.sort((a, b) => (b.path.length - a.path.length) || (a.seq - b.seq));
  const activeNames = new Set(activeHop.map((c) => c.name));

  const out = [];
  for (const c of activeHop) {
    out.push(`${c.name}=${c.value}`);
  }
  for (const [k, v] of initialPairs) {
    if (!activeNames.has(k) && !deletedNames.has(k)) {
      out.push(`${k}=${v}`);
    }
  }
  return out.join("; ");
}
