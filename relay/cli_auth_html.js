// GENERATED FILE - DO NOT EDIT. Source: relay/cli_auth.html
// Regenerate with: npm run cli-auth:gen

export const CLI_AUTH_HTML = String.raw`<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="referrer" content="no-referrer">
  <title>CourseLens CLI 网页凭据桥接 (/cli-auth)</title>
  <style>
    :root {
      color-scheme: light dark;
      --bg: #ffffff;
      --card: #ffffff;
      --muted-bg: #f4f4f5;
      --border: #e4e4e7;
      --input-border: #d4d4d8;
      --text: #09090b;
      --muted: #71717a;
      --accent: #18181b;
      --accent-fg: #fafafa;
      --accent-hover: #27272a;
      --ring: rgba(161, 161, 170, 0.45);
      --ok-bg: #f0fdf4;
      --ok-border: #bbf7d0;
      --ok-text: #166534;
      --err-bg: #fef2f2;
      --err-border: #fecaca;
      --err-text: #991b1b;
      --work-bg: #f4f4f5;
      --work-border: #d4d4d8;
      --work-text: #18181b;
      --code-bg: #09090b;
      --code-text: #fafafa;
      --input-bg: #ffffff;
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --bg: #09090b;
        --card: #111113;
        --muted-bg: #1e1e22;
        --border: #27272a;
        --input-border: #3f3f46;
        --text: #fafafa;
        --muted: #a1a1aa;
        --accent: #fafafa;
        --accent-fg: #18181b;
        --accent-hover: #e4e4e7;
        --ring: rgba(113, 113, 122, 0.5);
        --ok-bg: #0d2618;
        --ok-border: #166534;
        --ok-text: #86efac;
        --err-bg: #2a1215;
        --err-border: #7f1d1d;
        --err-text: #fca5a5;
        --work-bg: #18181b;
        --work-border: #3f3f46;
        --work-text: #fafafa;
        --code-bg: #09090b;
        --code-text: #e4e4e7;
        --input-bg: #09090b;
      }
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      padding: 28px 16px 48px;
      font-family: -apple-system, BlinkMacSystemFont, "Inter", "Segoe UI", "PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.55;
      -webkit-font-smoothing: antialiased;
    }
    .shell {
      max-width: 680px;
      margin: 0 auto;
    }
    .card {
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 24px;
      box-shadow: 0 1px 2px rgba(9, 9, 11, 0.05);
    }
    h1 {
      margin: 0 0 6px;
      font-size: 20px;
      font-weight: 600;
      letter-spacing: -0.025em;
    }
    .subtitle {
      margin: 0 0 14px;
      font-size: 13.5px;
      color: var(--muted);
    }
    .badges {
      display: flex;
      flex-wrap: wrap;
      gap: 6px;
      margin-bottom: 18px;
    }
    .badge {
      font-size: 11.5px;
      padding: 2px 8px;
      border-radius: 6px;
      background: var(--muted-bg);
      border: 1px solid var(--border);
      color: var(--text);
      font-weight: 500;
    }
    .config-section {
      padding: 16px;
      border: 1px solid var(--border);
      border-radius: 8px;
      margin-bottom: 16px;
    }
    .section-title {
      font-size: 12px;
      font-weight: 500;
      letter-spacing: 0.02em;
      color: var(--muted);
      margin: 0 0 12px;
    }
    .field {
      margin-bottom: 14px;
    }
    .field:last-child {
      margin-bottom: 0;
    }
    label {
      display: block;
      font-size: 13px;
      font-weight: 500;
      margin-bottom: 5px;
    }
    input[type="url"],
    input[type="text"],
    input[type="password"],
    select {
      width: 100%;
      padding: 9px 12px;
      font-size: 13.5px;
      border: 1px solid var(--input-border);
      border-radius: 6px;
      background: var(--input-bg);
      color: var(--text);
      outline: none;
    }
    input:focus, select:focus {
      border-color: var(--accent);
      box-shadow: 0 0 0 3px var(--ring);
    }
    .copy-btn {
      padding: 4px 10px;
      font-size: 12px;
      font-weight: 500;
      border-radius: 6px;
      border: 1px solid var(--input-border);
      background: var(--input-bg);
      color: var(--text);
      cursor: pointer;
    }
    .copy-btn:hover {
      background: var(--muted-bg);
    }
    details.cas-collapse {
      margin: 12px 0;
      font-size: 13px;
    }
    details.cas-collapse summary {
      cursor: pointer;
      color: var(--muted);
      font-weight: 500;
      user-select: none;
    }
    .cas-inner {
      margin-top: 10px;
    }
    .checkbox-row {
      display: flex;
      align-items: center;
      gap: 8px;
      font-size: 13px;
      font-weight: 500;
      margin-top: 10px;
      cursor: pointer;
    }
    .checkbox-row input[type="checkbox"] {
      width: 16px;
      height: 16px;
      margin: 0;
      accent-color: var(--accent);
    }
    .captcha-box {
      margin-top: 12px;
      padding: 12px;
      border: 1px dashed var(--input-border);
      border-radius: 8px;
    }
    .captcha-row {
      display: flex;
      align-items: center;
      gap: 10px;
    }
    .captcha-row img {
      height: 38px;
      border-radius: 6px;
      border: 1px solid var(--border);
    }
    #login-form {
      padding: 16px;
      border: 1px solid var(--border);
      border-radius: 8px;
      margin-bottom: 16px;
    }
    #login-submit {
      width: 100%;
      padding: 10px 16px;
      font-size: 14px;
      font-weight: 500;
      color: var(--accent-fg);
      background: var(--accent);
      border: none;
      border-radius: 6px;
      cursor: pointer;
      margin-top: 4px;
    }
    #login-submit:hover:not(:disabled) {
      background: var(--accent-hover);
    }
    #login-submit:disabled {
      opacity: 0.6;
      cursor: wait;
    }
    #auth-status {
      padding: 11px 14px;
      border-radius: 8px;
      font-size: 13px;
      border: 1px solid var(--border);
      color: var(--muted);
      word-break: break-word;
    }
    #auth-status[data-state="working"] {
      background: var(--work-bg);
      border-color: var(--work-border);
      color: var(--work-text);
    }
    #auth-status[data-state="authenticated"] {
      background: var(--ok-bg);
      border-color: var(--ok-border);
      color: var(--ok-text);
      font-weight: 600;
    }
    #auth-status[data-state="error"] {
      background: var(--err-bg);
      border-color: var(--err-border);
      color: var(--err-text);
    }
    #auth-result {
      margin-top: 16px;
    }
    #cli-session-meta {
      padding: 12px 14px;
      border: 1px solid var(--border);
      border-radius: 8px;
      font-size: 13px;
      margin-bottom: 14px;
    }
    .meta-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
      gap: 6px 14px;
    }
    .result-block {
      margin-bottom: 14px;
    }
    .result-block:last-child {
      margin-bottom: 0;
    }
    .result-header {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-bottom: 6px;
      font-size: 13px;
      font-weight: 600;
    }
    pre {
      margin: 0;
      padding: 12px 14px;
      background: var(--code-bg);
      color: var(--code-text);
      border: 1px solid var(--border);
      border-radius: 8px;
      font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
      font-size: 12.5px;
      overflow-x: auto;
      white-space: pre-wrap;
      word-break: break-all;
    }
    [hidden] { display: none !important; }
  </style>
</head>
<body>
  <main class="shell">
    <div class="card">
      <h1>CourseLens CLI 网页凭据桥接</h1>
      <p class="subtitle">纯前端内存态高校教务登录桥接器（支持全国任意新旧正方 / 强智高校）：专为密码管理器与零明文密码暴露的 AI Agent 设计，通过同源无状态中继提取 HttpOnly 会话并导入本地 CLI。</p>
      <div class="badges">
        <span class="badge">零持久化内存态</span>
        <span class="badge">CSP connect-src 'self'</span>
        <span class="badge">提交瞬间擦除 DOM 密码</span>
        <span class="badge">RSA PKCS#1 v1.5</span>
      </div>

      <section class="config-section" aria-label="教务系统入口配置">
        <p class="section-title">中继配置的教务入口</p>
        <div class="field">
          <label for="portal-url">教务系统地址 (Portal URL)</label>
          <input id="portal-url" type="url" readonly autocomplete="off" spellcheck="false" placeholder="https://jwglxt.example.edu.cn/jwglxt">

        </div>

        <div class="field">
          <label for="portal-system">教务系统类型</label>
          <select id="portal-system" autocomplete="off">
            <option value="auto">自动识别 (auto)</option>
            <option value="ZF">正方教务 (ZF)</option>
            <option value="QZ">强智教务 (QZ)</option>
          </select>
        </div>

        <details id="cas-details" class="cas-collapse">
          <summary>可选：统一身份认证 (CAS) 地址</summary>
          <div class="cas-inner">
            <label for="cas-url">学校 CAS 地址</label>
            <input id="cas-url" type="url" readonly autocomplete="off" spellcheck="false" placeholder="https://sso.example.edu.cn">
          </div>
        </details>

        <label class="checkbox-row" for="include-relay">
          <input id="include-relay" type="checkbox" autocomplete="off">
          <span>在生成的 CLI 导入命令中附带当前中继地址 (--relay)</span>
        </label>

        <div id="captcha-box" class="captcha-box" hidden>
          <label for="captcha-code">图片验证码（该账号触发验证码校验）</label>
          <div class="captcha-row">
            <img id="captcha-img" alt="图片验证码">
            <input id="captcha-code" type="text" autocomplete="off" spellcheck="false" placeholder="请输入验证码后再次点击登录" disabled>
          </div>
        </div>
      </section>

      <form id="login-form" autocomplete="on" hidden>
        <div class="field">
          <label for="username">学号 / 教务账号</label>
          <input id="username" name="username" type="text" autocomplete="username" placeholder="请输入学号或工号" required>
        </div>
        <div class="field">
          <label for="password">教务密码</label>
          <input id="password" name="password" type="password" autocomplete="current-password" placeholder="请输入登录密码（提交即刻从页面擦除）" required>
        </div>
        <button id="login-submit" type="submit" disabled>安全登录并生成 CLI 会话凭证</button>
      </form>

      <div id="auth-status" data-state="idle" role="status" aria-live="polite">待登录：填写教务地址与账号密码后点击登录，密码在提交瞬间立即从 DOM 擦除。</div>

      <div id="auth-result" hidden>
        <div id="cli-session-meta"></div>
        <div class="result-block">
          <div class="result-header">
            <span>活跃会话 Cookie JSON（执行导入命令后粘贴到标准输入并按回车）</span>
            <button id="copy-json-btn" class="copy-btn" type="button">复制 Cookie JSON</button>
          </div>
          <pre id="cli-cookie-json"></pre>
        </div>
        <div class="result-block">
          <div class="result-header">
            <span>一键导入 CLI 命令</span>
            <button id="copy-cmd-btn" class="copy-btn" type="button">复制导入命令</button>
          </div>
          <pre id="cli-import-cmd"></pre>
        </div>
      </div>
    </div>
  </main>

  <script>
  (function () {
    'use strict';

    var DESKTOP_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
    var BLOCKED_REDIRECT_HEADER = 'x-courselens-blocked-redirect';

    var portalUrlEl = document.getElementById('portal-url');
    var portalSystemEl = document.getElementById('portal-system');
    var casDetailsEl = document.getElementById('cas-details');
    var casUrlEl = document.getElementById('cas-url');
    var includeRelayEl = document.getElementById('include-relay');
    var captchaBoxEl = document.getElementById('captcha-box');
    var captchaImgEl = document.getElementById('captcha-img');
    var captchaCodeEl = document.getElementById('captcha-code');
    var loginFormEl = document.getElementById('login-form');
    var usernameEl = document.getElementById('username');
    var passwordEl = document.getElementById('password');
    var loginSubmitEl = document.getElementById('login-submit');
    var authStatusEl = document.getElementById('auth-status');
    var authResultEl = document.getElementById('auth-result');
    var sessionMetaEl = document.getElementById('cli-session-meta');
    var cookieJsonEl = document.getElementById('cli-cookie-json');
    var importCmdEl = document.getElementById('cli-import-cmd');
    var copyJsonBtn = document.getElementById('copy-json-btn');
    var copyCmdBtn = document.getElementById('copy-cmd-btn');

    var bridgeConfig = /* COURSELENS_BRIDGE_CONFIG */ null;
    var trustedPortalUrl = '';
    var trustedCasUrl = '';
    var lastVerifiedExport = null;
    var reqCounter = 0;

    function nextStamp() {
      reqCounter += 1;
      return Date.now() * 10 + (reqCounter % 10);
    }

    function setHidden(el, flag) {
      if (!el) return;
      el.hidden = Boolean(flag);
      if (flag) {
        el.setAttribute('hidden', '');
      } else {
        el.removeAttribute('hidden');
      }
    }

    function setStatus(state, text) {
      if (!authStatusEl) return;
      authStatusEl.setAttribute('data-state', state);
      if (authStatusEl.dataset) {
        authStatusEl.dataset.state = state;
      }
      authStatusEl.textContent = text;
    }

    function trimTrailingSlash(url) {
      var out = String(url || '').trim();
      while (out.length > 1 && out.endsWith('/')) {
        out = out.slice(0, -1);
      }
      return out;
    }

    function normalizeInputUrl(raw, label) {
      var trimmed = String(raw || '').trim();
      if (!trimmed) return '';
      if (!/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(trimmed)) {
        trimmed = 'https://' + trimmed;
      }
      var parsed;
      try {
        parsed = new URL(trimmed);
      } catch (_) {
        throw new Error(label + ' 格式无效：' + raw);
      }
      if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
        throw new Error(label + ' 仅支持 http:// 或 https:// 协议');
      }
      if (parsed.username || parsed.password) {
        throw new Error(label + ' 不允许内嵌账号或密码字段');
      }
      parsed.hash = '';
      parsed.search = '';
      var path = parsed.pathname || '';
      var knownSuffixes = [
        '/xtgl/login_slogin.html',
        '/xtgl/index_initMenu.html',
        '/xk/LoginToXk',
        '/default2.aspx'
      ];
      for (var i = 0; i < knownSuffixes.length; i++) {
        var sfx = knownSuffixes[i];
        if (path.toLowerCase().endsWith(sfx.toLowerCase())) {
          parsed.pathname = path.slice(0, path.length - sfx.length) || '/';
          break;
        }
      }
      return trimTrailingSlash(parsed.toString());
    }

    function buildAllowedPolicy(portalBaseUrl, casBaseUrl) {
      var pUrl = new URL(portalBaseUrl);
      var hosts = [pUrl.origin];
      var requireSecure = pUrl.protocol === 'https:';
      if (casBaseUrl) {
        var cUrl = new URL(casBaseUrl);
        if (hosts.indexOf(cUrl.origin) < 0) hosts.push(cUrl.origin);
        if (cUrl.protocol !== 'https:') requireSecure = false;
      }
      return { allowedHosts: hosts, requireSecure: requireSecure };
    }

    function bytesToBase64(bytes) {
      var bin = '';
      var chunk = 0x8000;
      for (var i = 0; i < bytes.length; i += chunk) {
        var sub = bytes.subarray(i, i + chunk);
        for (var j = 0; j < sub.length; j++) {
          bin += String.fromCharCode(sub[j]);
        }
      }
      return btoa(bin);
    }

    function base64ToBytes(b64) {
      var clean = String(b64 || '').replace(/\s+/g, '').replace(/-/g, '+').replace(/_/g, '/');
      if (!clean) return new Uint8Array(0);
      while (clean.length % 4 !== 0) {
        clean += '=';
      }
      var bin = atob(clean);
      var out = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) {
        out[i] = bin.charCodeAt(i);
      }
      return out;
    }

    function bytesToBigInt(bytes) {
      var hex = '';
      for (var i = 0; i < bytes.length; i++) {
        var b = bytes[i] & 0xff;
        hex += (b < 16 ? '0' : '') + b.toString(16);
      }
      return hex ? BigInt('0x' + hex) : 0n;
    }

    function bigIntToFixedBytes(num, length) {
      var hex = num.toString(16);
      if (hex.length > length * 2) {
        throw new Error('RSA 密文长度超出分组上限');
      }
      while (hex.length < length * 2) {
        hex = '0' + hex;
      }
      var out = new Uint8Array(length);
      for (var i = 0; i < length; i++) {
        out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
      }
      return out;
    }

    function modPow(base, exp, mod) {
      if (mod <= 0n) throw new Error('RSA 模数必须为正整数');
      if (mod === 1n) return 0n;
      var result = 1n;
      var b = ((base % mod) + mod) % mod;
      var e = exp;
      while (e > 0n) {
        if ((e & 1n) === 1n) {
          result = (result * b) % mod;
        }
        e >>= 1n;
        if (e > 0n) {
          b = (b * b) % mod;
        }
      }
      return result;
    }

    function stripLeadingZeroBytes(bytes) {
      var idx = 0;
      while (idx < bytes.length && bytes[idx] === 0) {
        idx += 1;
      }
      return bytes.subarray(idx);
    }

    function fillNonZeroRandom(target, offset, length) {
      var filled = 0;
      var scratch = new Uint8Array(Math.max(length * 2, 32));
      while (filled < length) {
        crypto.getRandomValues(scratch);
        for (var i = 0; i < scratch.length && filled < length; i++) {
          if (scratch[i] !== 0) {
            target[offset + filled] = scratch[i];
            filled += 1;
          }
        }
      }
      scratch.fill(0);
    }

    function rsaEncryptPkcs1(password, modulusBase64, exponentBase64) {
      var modBytes = stripLeadingZeroBytes(base64ToBytes(modulusBase64));
      var expBytes = stripLeadingZeroBytes(base64ToBytes(exponentBase64));
      if (modBytes.length < 11) {
        throw new Error('教务公钥模数过短，无法执行 PKCS#1 v1.5 填充');
      }
      if (expBytes.length === 0) {
        throw new Error('教务公钥指数为空');
      }
      var modulus = bytesToBigInt(modBytes);
      var exponent = bytesToBigInt(expBytes);
      if (modulus <= 0n || exponent <= 0n) {
        throw new Error('教务公钥参数非法');
      }
      var blockSize = modBytes.length;
      var plainBytes = new TextEncoder().encode(password);
      if (plainBytes.length === 0) {
        throw new Error('登录密码不能为空');
      }
      if (plainBytes.length > blockSize - 11) {
        plainBytes.fill(0);
        throw new Error('登录密码字节长度超出当前教务 RSA 密钥上限');
      }
      var padLength = blockSize - plainBytes.length - 3;
      var block = new Uint8Array(blockSize);
      try {
        block[0] = 0x00;
        block[1] = 0x02;
        fillNonZeroRandom(block, 2, padLength);
        block[2 + padLength] = 0x00;
        block.set(plainBytes, 3 + padLength);
        var messageInt = bytesToBigInt(block);
        var cipherInt = modPow(messageInt, exponent, modulus);
        var cipherBytes = bigIntToFixedBytes(cipherInt, blockSize);
        return bytesToBase64(cipherBytes);
      } finally {
        plainBytes.fill(0);
        block.fill(0);
      }
    }

    function zhengfangRsaEncrypt(password, modulusHex, exponentHex) {
      var cleanMod = String(modulusHex || '').trim();
      var cleanExp = String(exponentHex || '').trim();
      if (!/^[0-9a-fA-F]+$/.test(cleanMod) || !/^[0-9a-fA-F]+$/.test(cleanExp)) {
        throw new Error('CAS 公钥不是合法的十六进制串');
      }
      var modulus = BigInt('0x' + cleanMod);
      var exponent = BigInt('0x' + cleanExp);
      if (modulus <= 0n || exponent <= 0n) {
        throw new Error('CAS 公钥模数与指数必须为正数');
      }
      var bitLength = modulus.toString(2).length;
      var unitCount = Math.floor((bitLength + 15) / 16);
      var blockUnits = 2 * (unitCount - 1);
      if (blockUnits <= 0) {
        throw new Error('CAS 公钥模数过短');
      }
      var units = [];
      for (var i = password.length - 1; i >= 0; i--) {
        units.push(password.charCodeAt(i));
      }
      var rem = units.length % blockUnits;
      if (rem !== 0) {
        var pad = blockUnits - rem;
        for (var p = 0; p < pad; p++) units.push(0);
      }
      try {
        var blocks = [];
        for (var offset = 0; offset < units.length; offset += blockUnits) {
          var acc = 0n;
          for (var pairIdx = offset + blockUnits - 2; pairIdx >= offset; pairIdx -= 2) {
            var digit = units[pairIdx] + (units[pairIdx + 1] << 8);
            acc = (acc << 16n) + BigInt(digit);
          }
          blocks.push(modPow(acc, exponent, modulus).toString(16));
        }
        return blocks.join(' ');
      } finally {
        for (var k = 0; k < units.length; k++) units[k] = 0;
      }
    }

    function encodeQingzhiScode(username, password, scode, sxh) {
      var code = username + '%%%' + password;
      var encoded = '';
      var sc = String(scode || '');
      var sx = String(sxh || '');
      for (var i = 0; i < code.length; i++) {
        if (i < 20) {
          var step = parseInt(sx.slice(i, i + 1), 10);
          if (Number.isNaN(step) || step < 0) step = 0;
          encoded += code.slice(i, i + 1) + sc.slice(0, step);
          sc = sc.slice(step);
        } else {
          encoded += code.slice(i);
          break;
        }
      }
      return encoded;
    }

    function encodeUtf8Base64(text) {
      return bytesToBase64(new TextEncoder().encode(text));
    }

    function defaultCookiePath(pathname) {
      if (!pathname || !pathname.startsWith('/')) return '/';
      if (pathname === '/') return '/';
      var lastSlash = pathname.lastIndexOf('/');
      if (lastSlash <= 0) return '/';
      return pathname.slice(0, lastSlash);
    }

    function cookieDomainMatch(host, domain) {
      if (host === domain) return true;
      if (!domain || host.length <= domain.length) return false;
      return host.endsWith(domain) && host.charAt(host.length - domain.length - 1) === '.';
    }

    function cookiePathMatch(urlPath, cookiePath) {
      var target = urlPath || '/';
      if (target === cookiePath) return true;
      if (!target.startsWith(cookiePath)) return false;
      if (cookiePath.endsWith('/')) return true;
      return target.length > cookiePath.length && target.charAt(cookiePath.length) === '/';
    }

    function createMemoryCookieJar() {
      var store = new Map();
      var seqCounter = 0;

      function parseSetCookie(line, sourceUrlStr, nowMs) {
        var sourceUrl;
        try {
          sourceUrl = new URL(sourceUrlStr);
        } catch (_) {
          return null;
        }
        var parts = String(line || '').split(';');
        var head = parts[0] || '';
        var eq = head.indexOf('=');
        if (eq <= 0) return null;
        var name = head.slice(0, eq).trim();
        if (!name || name.charAt(0) === '$') return null;
        var value = head.slice(eq + 1).trim();
        while (value.startsWith('"')) value = value.slice(1);
        while (value.endsWith('"')) value = value.slice(0, -1);

        var attrDomain = null;
        var attrPath = null;
        var secure = false;
        var maxAgeSec = null;
        var expiresMs = null;

        for (var i = 1; i < parts.length; i++) {
          var seg = parts[i];
          var sep = seg.indexOf('=');
          var attrName = (sep < 0 ? seg : seg.slice(0, sep)).trim().toLowerCase();
          var attrVal = sep < 0 ? '' : seg.slice(sep + 1).trim();
          if (attrName === 'domain') {
            var cleaned = attrVal.replace(/^\.+/, '').toLowerCase();
            if (cleaned) attrDomain = cleaned;
          } else if (attrName === 'path') {
            if (attrVal.startsWith('/')) attrPath = attrVal;
          } else if (attrName === 'secure') {
            secure = true;
          } else if (attrName === 'max-age') {
            var parsedSec = parseInt(attrVal, 10);
            if (!Number.isNaN(parsedSec)) maxAgeSec = parsedSec;
          } else if (attrName === 'expires') {
            var parsedTime = Date.parse(attrVal);
            if (!Number.isNaN(parsedTime)) expiresMs = parsedTime;
          }
        }

        var reqHost = sourceUrl.hostname.toLowerCase();
        var hostOnly = attrDomain === null;
        var domain = attrDomain || reqHost;
        if (!hostOnly && !cookieDomainMatch(reqHost, domain)) {
          return null;
        }

        var effectiveExpiresMs = maxAgeSec !== null
          ? (maxAgeSec <= 0 ? nowMs - 1000 : nowMs + maxAgeSec * 1000)
          : expiresMs;
        var deleted = value.toLowerCase() === 'deleteme' ||
          (effectiveExpiresMs !== null && effectiveExpiresMs <= nowMs);

        return {
          name: name,
          value: value,
          domain: domain,
          path: attrPath || defaultCookiePath(sourceUrl.pathname),
          hostOnly: hostOnly,
          secure: secure,
          expiresMs: effectiveExpiresMs,
          deleted: deleted,
          seq: 0,
          updatedSeq: 0
        };
      }

      function absorbSetCookie(line, sourceUrlStr) {
        var nowMs = Date.now();
        var parsed = parseSetCookie(line, sourceUrlStr, nowMs);
        if (!parsed) return;
        var key = parsed.domain + '|' + parsed.path + '|' + parsed.name;
        if (parsed.deleted) {
          store.delete(key);
          return;
        }
        var prev = store.get(key);
        parsed.seq = prev ? prev.seq : (seqCounter++);
        parsed.updatedSeq = seqCounter++;
        store.set(key, parsed);
      }

      function absorbResponse(hopCookies, finalUrl, headers) {
        if (Array.isArray(hopCookies) && hopCookies.length > 0) {
          for (var i = 0; i < hopCookies.length; i++) {
            var item = hopCookies[i];
            if (item && item.setCookie) {
              absorbSetCookie(item.setCookie, item.url || finalUrl);
            }
          }
          return;
        }
        if (headers && typeof headers === 'object') {
          var keys = Object.keys(headers);
          for (var k = 0; k < keys.length; k++) {
            if (keys[k].toLowerCase() === 'set-cookie') {
              var list = headers[keys[k]];
              if (Array.isArray(list)) {
                for (var j = 0; j < list.length; j++) {
                  absorbSetCookie(list[j], finalUrl);
                }
              }
            }
          }
        }
      }

      function matchingEntries(targetUrlStr, ignorePath) {
        var u;
        try {
          u = new URL(targetUrlStr);
        } catch (_) {
          return [];
        }
        var nowMs = Date.now();
        var host = u.hostname.toLowerCase();
        var isHttps = u.protocol === 'https:';
        var path = u.pathname || '/';
        var matched = [];
        store.forEach(function (entry, key) {
          if (entry.expiresMs !== null && entry.expiresMs <= nowMs) {
            store.delete(key);
            return;
          }
          if (entry.hostOnly) {
            if (host !== entry.domain) return;
          } else if (!cookieDomainMatch(host, entry.domain)) {
            return;
          }
          if (entry.secure && !isHttps) return;
          if (!ignorePath && !cookiePathMatch(path, entry.path)) return;
          matched.push(entry);
        });
        matched.sort(function (a, b) {
          return (b.path.length - a.path.length) || (a.seq - b.seq);
        });
        return matched;
      }

      function cookieHeaderFor(targetUrlStr) {
        return matchingEntries(targetUrlStr, false)
          .map(function (c) { return c.name + '=' + c.value; })
          .join('; ');
      }

      function exportForPortal(portalBaseUrl) {
        var probeUrl = portalBaseUrl.endsWith('/') ? portalBaseUrl : (portalBaseUrl + '/');
        var list = matchingEntries(probeUrl, false);
        if (list.length === 0) {
          list = matchingEntries(portalBaseUrl, false);
        }
        if (list.length === 0) {
          list = matchingEntries(probeUrl, true);
        }
        var prioritized = list.slice().sort(function (a, b) {
          if (b.path.length !== a.path.length) return b.path.length - a.path.length;
          if (a.hostOnly !== b.hostOnly) return a.hostOnly ? -1 : 1;
          return b.updatedSeq - a.updatedSeq;
        });
        var out = {};
        for (var i = 0; i < prioritized.length; i++) {
          var c = prioritized[i];
          if (!Object.prototype.hasOwnProperty.call(out, c.name)) {
            out[c.name] = c.value;
          }
        }
        return out;
      }

      return {
        absorbResponse: absorbResponse,
        cookieHeaderFor: cookieHeaderFor,
        exportForPortal: exportForPortal
      };
    }

    function firstHeaderValue(headers, targetLower) {
      if (!headers || typeof headers !== 'object') return '';
      var keys = Object.keys(headers);
      for (var i = 0; i < keys.length; i++) {
        if (keys[i].toLowerCase() === targetLower) {
          var v = headers[keys[i]];
          if (Array.isArray(v) && v.length > 0) return String(v[0]);
          if (typeof v === 'string') return v;
        }
      }
      return '';
    }

    function decodeResponseBody(bytes, contentType) {
      var charset = 'utf-8';
      var ctMatch = /charset\s*=\s*["']?([A-Za-z0-9_-]+)/i.exec(contentType || '');
      if (ctMatch) {
        charset = ctMatch[1].toLowerCase();
      } else {
        var headLen = Math.min(bytes.length, 2048);
        var ascii = '';
        for (var i = 0; i < headLen; i++) {
          ascii += String.fromCharCode(bytes[i]);
        }
        var metaMatch = /charset\s*=\s*["']?([A-Za-z0-9_-]+)/i.exec(ascii);
        if (metaMatch) charset = metaMatch[1].toLowerCase();
      }
      if (charset === 'gb2312' || charset === 'gbk' || charset === 'gb18030') {
        try {
          return new TextDecoder('gbk', { fatal: false }).decode(bytes);
        } catch (_) {
          return new TextDecoder('utf-8', { fatal: false }).decode(bytes);
        }
      }
      return new TextDecoder('utf-8', { fatal: false }).decode(bytes);
    }

    function decodeHtmlEntities(str) {
      return String(str || '')
        .replace(/&nbsp;/gi, ' ')
        .replace(/&amp;/gi, '&')
        .replace(/&lt;/gi, '<')
        .replace(/&gt;/gi, '>')
        .replace(/&quot;/gi, '"')
        .replace(/&#39;|&apos;/gi, "'")
        .replace(/&#(\d+);/g, function (_, dec) {
          var code = parseInt(dec, 10);
          return Number.isNaN(code) ? _ : String.fromCharCode(code);
        })
        .replace(/&#x([0-9a-fA-F]+);/g, function (_, hex) {
          var code = parseInt(hex, 16);
          return Number.isNaN(code) ? _ : String.fromCharCode(code);
        });
    }

    var SCRIPT_BLOCK_RE = new RegExp('<script\\b[^>]*>[\\s\\S]*?<' + '/script>', 'gi');
    var STYLE_BLOCK_RE = new RegExp('<style\\b[^>]*>[\\s\\S]*?<' + '/style>', 'gi');

    function stripScriptsAndClosedComments(html) {
      return String(html || '')
        .replace(/<!--[\s\S]*?-->/g, '')
        .replace(SCRIPT_BLOCK_RE, '')
        .replace(STYLE_BLOCK_RE, '');
    }

    function stripHtmlToText(fragment) {
      var withoutScripts = stripScriptsAndClosedComments(fragment)
        .replace(/<br\s*\/?>/gi, ' ')
        .replace(/<\/?(?:p|div|tr|td|th|li|ul|ol|h[1-6])\b[^>]*>/gi, ' ')
        .replace(/<[^>]+>/g, '');
      return decodeHtmlEntities(withoutScripts).replace(/\s+/g, ' ').trim();
    }

    function parseAttrs(attrText) {
      var attrs = {};
      var re = /([A-Za-z_:][-A-Za-z0-9_:.]*)(?:\s*=(?:\s*(?:"([^"]*)"|'([^']*)'|(?![A-Za-z_:][-A-Za-z0-9_:.]*\s*=)([^\s"'=<>]+)))?)?/g;
      var m;
      while ((m = re.exec(attrText)) !== null) {
        var key = m[1].toLowerCase();
        var rawVal = m[2] !== undefined ? m[2] : (m[3] !== undefined ? m[3] : (m[4] !== undefined ? m[4] : ''));
        attrs[key] = decodeHtmlEntities(rawVal);
      }
      return attrs;
    }

    function findTags(html, tagName) {
      var cleaned = stripScriptsAndClosedComments(html);
      var re = new RegExp('<' + tagName + '\\b([^>]*)>', 'gi');
      var list = [];
      var m;
      while ((m = re.exec(cleaned)) !== null) {
        list.push({
          attrs: parseAttrs(m[1] || ''),
          index: m.index
        });
      }
      return list;
    }

    function findElementsText(html, predicate) {
      var cleaned = stripScriptsAndClosedComments(html);
      var openRe = /<([A-Za-z][A-Za-z0-9:-]*)\b([^>]*)>/g;
      var results = [];
      var m;
      while ((m = openRe.exec(cleaned)) !== null) {
        var tag = m[1].toLowerCase();
        var rawAttr = m[2] || '';
        var selfClosing = rawAttr.trim().endsWith('/') || tag === 'input' || tag === 'img' || tag === 'br' || tag === 'meta' || tag === 'hr';
        var attrs = parseAttrs(rawAttr);
        if (!predicate(tag, attrs)) continue;
        if (selfClosing) {
          results.push({ tag: tag, attrs: attrs, text: '' });
          continue;
        }
        var depth = 1;
        var scanRe = new RegExp('<(\\/?)' + tag + '\\b([^>]*)>', 'gi');
        scanRe.lastIndex = openRe.lastIndex;
        var closeIdx = cleaned.length;
        var sm;
        while ((sm = scanRe.exec(cleaned)) !== null) {
          var isClose = sm[1] === '/';
          var innerSelfClose = !isClose && (sm[2] || '').trim().endsWith('/');
          if (isClose) {
            depth -= 1;
            if (depth === 0) {
              closeIdx = sm.index;
              break;
            }
          } else if (!innerSelfClose) {
            depth += 1;
          }
        }
        var innerHtml = cleaned.slice(openRe.lastIndex, closeIdx);
        results.push({
          tag: tag,
          attrs: attrs,
          text: stripHtmlToText(innerHtml)
        });
      }
      return results;
    }

    function getElementTextById(html, targetId) {
      var matches = findElementsText(html, function (_, attrs) {
        return attrs.id === targetId;
      });
      return matches.length > 0 ? matches[0].text : '';
    }

    function hasClassToken(attrs, className) {
      var cls = (attrs['class'] || '').trim();
      if (!cls) return false;
      return cls.split(/\s+/).indexOf(className) >= 0;
    }

    function isHiddenControlAttrs(attrs) {
      if ('disabled' in attrs || 'hidden' in attrs) return true;
      if ((attrs.type || '').toLowerCase() === 'hidden') return true;
      var style = attrs.style || '';
      return /(?:^|;)\s*(?:display\s*:\s*none|visibility\s*:\s*hidden)\b/i.test(style);
    }

    function extractMetaRefreshTarget(html, baseUrl) {
      var metas = findTags(html, 'meta');
      for (var i = 0; i < metas.length; i++) {
        var attrs = metas[i].attrs;
        if ((attrs['http-equiv'] || '').trim().toLowerCase() !== 'refresh') continue;
        var content = attrs.content || '';
        var m = /url\s*=\s*(?:['"]([^'"]+)['"]|([^\s;>]+))/i.exec(content);
        var rawTarget = ((m && (m[1] || m[2])) || '').trim();
        if (rawTarget) {
          try {
            return baseUrl ? new URL(rawTarget, baseUrl).toString() : rawTarget;
          } catch (_) {
            return rawTarget;
          }
        }
      }
      return null;
    }

    function extractScriptVar(html, varName) {
      var re = new RegExp('(?:var\\s+)?' + varName + '\\s*=\\s*[\'"]([^\'"]*)[\'"]');
      var m = re.exec(String(html || ''));
      return m ? m[1] : null;
    }

    function extractContextBeforeModule(urlPath) {
      if (!urlPath) return null;
      var markers = ['/xtgl/', '/kbcx/', '/cjcx/', '/xsxk/', '/kwgl/', '/xsxy/', '/cdjy/', '/xkcx/'];
      for (var i = 0; i < markers.length; i++) {
        var idx = urlPath.indexOf(markers[i]);
        if (idx > 0) return urlPath.slice(0, idx);
      }
      return null;
    }

    function normalizeContextPath(raw) {
      var p = String(raw || '').trim();
      if (!p || p === '/') return null;
      var fromMod = extractContextBeforeModule(p);
      if (fromMod) return fromMod;
      if (!p.startsWith('/')) p = '/' + p;
      while (p.length > 1 && p.endsWith('/')) p = p.slice(0, -1);
      if (p.indexOf('?') >= 0 || p.indexOf('.html') >= 0 || p.indexOf('.aspx') >= 0) return null;
      return p;
    }

    function detectJwglxtContextPath(html, finalUrl) {
      var scriptNames = ['_path', '_systemPath'];
      for (var i = 0; i < scriptNames.length; i++) {
        var v = extractScriptVar(html, scriptNames[i]);
        var norm = normalizeContextPath(v);
        if (norm) return norm;
      }
      var refresh = extractMetaRefreshTarget(html, '');
      if (refresh) {
        var candidatePath = refresh;
        try {
          candidatePath = new URL(refresh, 'https://placeholder.local').pathname;
        } catch (_) {}
        var normRefresh = normalizeContextPath(candidatePath);
        if (normRefresh) return normRefresh;
      }
      if (finalUrl) {
        try {
          return extractContextBeforeModule(new URL(finalUrl).pathname);
        } catch (_) {}
      }
      return null;
    }

    function hasNoContextPath(urlStr) {
      try {
        var p = new URL(urlStr).pathname;
        return !p || p === '/';
      } catch (_) {
        return false;
      }
    }

    function isLoginPageHtml(html) {
      var inputs = findTags(html, 'input');
      for (var i = 0; i < inputs.length; i++) {
        var a = inputs[i].attrs;
        var t = (a.type || '').toLowerCase();
        var n = a.name || '';
        if (t === 'password' || n === 'mm' || n === 'TextBox2' || n === 'userPassword') {
          return true;
        }
      }
      return /(?:top\.|window\.|parent\.)?location(?:\.href)?\s*=\s*['"][^'"]*(?:login_slogin|default2\.aspx|LoginToXk)/i.test(String(html || ''));
    }

    function detectSystemFromHtml(html) {
      var lower = String(html || '').toLowerCase();
      if (lower.indexOf('login_getpublickey') >= 0 || (lower.indexOf('csrftoken') >= 0 && lower.indexOf('xtgl') >= 0)) {
        return 'ZF';
      }
      if (lower.indexOf('var scode') >= 0 && lower.indexOf('var sxh') >= 0 && lower.indexOf('logintoxk') >= 0) {
        return 'QZ';
      }
      if (lower.indexOf('flag=sess') >= 0 || (lower.indexOf('encodeinp') >= 0 && lower.indexOf('%%%') >= 0)) {
        return 'QZ';
      }
      return null;
    }

    function parseJwglxtLoginPage(html) {
      var inputs = findTags(html, 'input');
      var csrfToken = '';
      var language = 'zh_CN';
      var mmsfjm = '1';
      var dlsfbxyzm = '0';
      var yzmVisible = false;

      for (var i = 0; i < inputs.length; i++) {
        var a = inputs[i].attrs;
        var name = a.name || '';
        var id = a.id || '';
        if ((name === 'csrftoken' || id === 'csrftoken') && !csrfToken) {
          csrfToken = (a.value || '').trim();
        }
        if (name === 'language' && (a.value || '').trim()) {
          language = a.value.trim();
        }
        if (name === 'mmsfjm') {
          mmsfjm = (a.value || '').trim();
        }
        if (name === 'dlsfbxyzm') {
          dlsfbxyzm = (a.value || '').trim();
        }
        if ((name === 'yzm' || id === 'yzm') && !isHiddenControlAttrs(a)) {
          yzmVisible = true;
        }
      }

      if (!csrfToken) {
        return null;
      }

      if (!yzmVisible) {
        var yzmDivs = findElementsText(html, function (_, attrs) {
          return attrs.id === 'yzmDiv' && !isHiddenControlAttrs(attrs);
        });
        if (yzmDivs.length > 0) yzmVisible = true;
      }

      var formAction = '';
      var forms = findTags(html, 'form');
      for (var f = 0; f < forms.length; f++) {
        var act = (forms[f].attrs.action || '').trim();
        if (act) {
          formAction = act;
          break;
        }
      }

      return {
        csrfToken: csrfToken,
        formAction: formAction,
        language: language,
        encryptPassword: mmsfjm !== '0',
        captchaRequired: dlsfbxyzm === '1' || yzmVisible
      };
    }

    function containsJwglxtLoginForm(html) {
      var inputs = findTags(html, 'input');
      var hasCsrf = false;
      var hasMm = false;
      for (var i = 0; i < inputs.length; i++) {
        var n = inputs[i].attrs.name || '';
        if (n === 'csrftoken') hasCsrf = true;
        if (n === 'mm') hasMm = true;
      }
      return hasCsrf && hasMm;
    }

    function extractJwglxtError(html) {
      var tips = getElementTextById(html, 'tips');
      if (tips) return tips;
      var err = getElementTextById(html, 'errormsg');
      if (err) return err;
      return '';
    }

    function isJwglxtLoginUrl(urlStr) {
      try {
        var p = trimTrailingSlash(new URL(urlStr).pathname);
        var idx = p.lastIndexOf('/');
        var seg = idx < 0 ? p : p.slice(idx + 1);
        return seg === 'login_slogin.html';
      } catch (_) {
        return false;
      }
    }

    function classifyJwglxtSubmit(finalUrl, html) {
      var reported = extractJwglxtError(html);
      if (reported) {
        var isCaptcha = reported.indexOf('验证码') >= 0;
        return { ok: false, captchaRequired: isCaptcha, message: reported };
      }
      if (/(?:top\.|window\.|parent\.)?location(?:\.href)?\s*=\s*['"][^'"]*login_slogin/i.test(String(html || ''))) {
        return { ok: false, captchaRequired: false, message: '教务系统未接受本次登录，重定向回了登录页' };
      }
      if (containsJwglxtLoginForm(html)) {
        var pageCheck = parseJwglxtLoginPage(html);
        return {
          ok: false,
          captchaRequired: Boolean(pageCheck && pageCheck.captchaRequired),
          message: '教务系统未接受本次登录，请核对学号与密码是否正确'
        };
      }
      if (html.indexOf('/xtgl/index_initMenu.html') >= 0 || html.indexOf('/auth/auth_loginSuccess.html') >= 0) {
        return { ok: true, captchaRequired: false, message: '' };
      }
      if (isJwglxtLoginUrl(finalUrl)) {
        return { ok: false, captchaRequired: false, message: '登录响应仍停留在登录页，未能建立有效教务会话' };
      }
      return { ok: true, captchaRequired: false, message: '' };
    }

    function normalizeStudentName(raw, dropRole) {
      var collapsed = String(raw || '').replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim();
      if (!dropRole) return collapsed;
      var roles = ['同学', '学生', '教师', '老师'];
      for (var i = 0; i < roles.length; i++) {
        if (collapsed.endsWith(roles[i])) {
          collapsed = collapsed.slice(0, collapsed.length - roles[i].length).trim();
          break;
        }
      }
      return collapsed;
    }

    function parsePortalIdentity(html) {
      if (isLoginPageHtml(html)) {
        return { studentId: '', name: '' };
      }
      var studentId = '';
      var name = '';

      var headings = findElementsText(html, function (_, attrs) {
        return hasClassToken(attrs, 'infoContentTitle') ||
          hasClassToken(attrs, 'userInfo') ||
          hasClassToken(attrs, 'user-info');
      });
      for (var h = 0; h < headings.length; h++) {
        var hm = /^(.+?)(?:-|\[)([A-Za-z0-9]{6,})\]?$/.exec(headings[h].text);
        if (hm) {
          name = hm[1].trim();
          studentId = hm[2].trim();
          break;
        }
      }

      var inputs = findTags(html, 'input');
      for (var i = 0; i < inputs.length; i++) {
        var a = inputs[i].attrs;
        var iname = a.name || '';
        var iid = a.id || '';
        var ival = (a.value || '').trim();
        if (!name && (iname === 'xm' || iname === 'studentName' || iid === 'studentName') && ival) {
          name = normalizeStudentName(ival, false);
        }
        if (!studentId && (iname === 'xh' || iname === 'xh_id' || iname === 'studentId' || iid === 'studentId' || iid === 'sessionUserKey' || iid === 'xh_id') && ival) {
          studentId = ival;
        }
      }

      if (!name) {
        var nameEls = findElementsText(html, function (_, attrs) {
          return hasClassToken(attrs, 'media-heading') ||
            attrs.id === 'xhxm' ||
            hasClassToken(attrs, 'user-name') ||
            attrs.id === 'studentName' ||
            attrs.id === 'Top1_divLoginName' ||
            hasClassToken(attrs, 'Nsb_top_menu_nc');
        });
        for (var n = 0; n < nameEls.length; n++) {
          if (nameEls[n].text) {
            name = normalizeStudentName(nameEls[n].text, true);
            if (name) break;
          }
        }
      }

      if (!studentId) {
        var idIds = ['xh_id', 'sessionUserKey', 'studentId'];
        for (var k = 0; k < idIds.length; k++) {
          var txt = getElementTextById(html, idIds[k]);
          if (txt) {
            studentId = txt;
            break;
          }
        }
      }

      if (!studentId) {
        var imgs = findTags(html, 'img');
        for (var m = 0; m < imgs.length; m++) {
          var src = imgs[m].attrs.src || '';
          var sm = /[?&]xh_id=([A-Za-z0-9_-]+)/.exec(src);
          if (sm) {
            studentId = sm[1];
            break;
          }
        }
      }

      return { studentId: studentId, name: name };
    }

    function mergeIdentity(base, extra) {
      return {
        studentId: base.studentId || extra.studentId || '',
        name: base.name || extra.name || ''
      };
    }

    function encodeFormBody(pairs) {
      return pairs
        .map(function (p) {
          return encodeURIComponent(p[0]) + '=' + encodeURIComponent(p[1]);
        })
        .join('&');
    }

    function appendQueryParam(urlStr, key, val) {
      var sep = urlStr.indexOf('?') >= 0 ? '&' : '?';
      return urlStr + sep + encodeURIComponent(key) + '=' + encodeURIComponent(String(val));
    }

    async function forwardViaRelay(jar, policy, opts) {
      var method = opts.method || 'GET';
      var url = opts.url;
      var headers = Object.assign({ 'User-Agent': DESKTOP_UA }, opts.headers || {});
      var cookieHeader = jar.cookieHeaderFor(url);
      if (cookieHeader) {
        headers['Cookie'] = cookieHeader;
      }
      var bodyBase64 = undefined;
      if (opts.formPairs) {
        headers['Content-Type'] = 'application/x-www-form-urlencoded';
        bodyBase64 = encodeUtf8Base64(encodeFormBody(opts.formPairs));
      }
      var relayRes = await fetch('/v1/forward', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          method: method,
          url: url,
          headers: headers,
          bodyBase64: bodyBase64,
          followRedirects: opts.followRedirects !== false,
          requireSecure: policy.requireSecure,
          allowedHosts: policy.allowedHosts
        })
      });
      var data;
      try {
        data = await relayRes.json();
      } catch (_) {
        throw new Error('中继网关返回了无法解析的响应 (HTTP ' + relayRes.status + ')');
      }
      if (!relayRes.ok) {
        throw new Error(data.error || ('中继请求被拒绝 (HTTP ' + relayRes.status + ')'));
      }
      var finalUrl = data.finalUrl || url;
      var respHeaders = data.headers || {};
      jar.absorbResponse(data.hopCookies, finalUrl, respHeaders);

      if (opts.followRedirects !== false) {
        var blocked = firstHeaderValue(respHeaders, BLOCKED_REDIRECT_HEADER);
        if (blocked) {
          throw new Error('拦截到跳出学校域名白名单的重定向：' + blocked + '（若需走统一认证，请在上方可选框填写学校 CAS 地址）');
        }
      }

      var rawBytes = base64ToBytes(data.bodyBase64 || '');
      var contentType = firstHeaderValue(respHeaders, 'content-type');
      var text = decodeResponseBody(rawBytes, contentType);
      return {
        status: Number(data.status || 0),
        finalUrl: finalUrl,
        headers: respHeaders,
        bytes: rawBytes,
        text: text
      };
    }

    async function loadCaptchaImage(jar, policy, captchaUrl, referer) {
      try {
        var res = await forwardViaRelay(jar, policy, {
          method: 'GET',
          url: captchaUrl,
          headers: referer ? { 'Referer': referer } : {}
        });
        if (res.status === 200 && res.bytes.length > 0 && captchaImgEl && captchaBoxEl) {
          var ct = firstHeaderValue(res.headers, 'content-type') || 'image/jpeg';
          var rawMime = ct.split(';')[0].trim().toLowerCase();
          var mime = /^image\/(?:jpeg|jpg|png|gif|webp|bmp)$/.test(rawMime) ? rawMime : 'image/jpeg';
          captchaImgEl.setAttribute('src', 'data:' + mime + ';base64,' + bytesToBase64(res.bytes));
          setHidden(captchaBoxEl, false);
          if (captchaCodeEl) {
            captchaCodeEl.disabled = false;
            captchaCodeEl.removeAttribute('disabled');
          }
        }
      } catch (_) {}
    }

    async function runZhengfangJwglxtFlow(ctx) {
      var effectiveRoot = ctx.portalUrl;
      var origin = new URL(effectiveRoot).origin;

      function adoptContextIfBare(html, finalUrl) {
        if (!hasNoContextPath(effectiveRoot)) return;
        var discovered = detectJwglxtContextPath(html, finalUrl);
        if (discovered) {
          effectiveRoot = origin + discovered;
        }
      }

      setStatus('working', '正在读取正方教务登录页与 CSRF 令牌…');
      var initialPage = null;
      var loginExchange = null;

      try {
        loginExchange = await forwardViaRelay(ctx.jar, ctx.policy, {
          method: 'GET',
          url: effectiveRoot + '/xtgl/login_slogin.html?time=' + nextStamp(),
          headers: { 'Accept': 'text/html,application/xhtml+xml,application/json,*/*;q=0.8' }
        });
        if (loginExchange.status === 200) {
          adoptContextIfBare(loginExchange.text, loginExchange.finalUrl);
          initialPage = parseJwglxtLoginPage(loginExchange.text);
        }
      } catch (err) {
        if (!hasNoContextPath(effectiveRoot)) throw err;
      }

      if (!initialPage) {
        if (!hasNoContextPath(effectiveRoot)) {
          throw new Error('未能从教务登录页提取 csrftoken，请检查教务地址或系统类型是否正确');
        }
        var discoveredCtx = '/jwglxt';
        try {
          var rootRes = await forwardViaRelay(ctx.jar, ctx.policy, {
            method: 'GET',
            url: origin + '/'
          });
          var ctxFromRoot = detectJwglxtContextPath(rootRes.text, rootRes.finalUrl);
          if (ctxFromRoot) discoveredCtx = ctxFromRoot;
        } catch (_) {}
        effectiveRoot = origin + discoveredCtx;
        loginExchange = await forwardViaRelay(ctx.jar, ctx.policy, {
          method: 'GET',
          url: effectiveRoot + '/xtgl/login_slogin.html?time=' + nextStamp(),
          headers: { 'Accept': 'text/html,application/xhtml+xml,application/json,*/*;q=0.8' }
        });
        adoptContextIfBare(loginExchange.text, loginExchange.finalUrl);
        initialPage = parseJwglxtLoginPage(loginExchange.text);
        if (!initialPage) {
          throw new Error('未能解析正方教务登录页 csrftoken（探测路径：' + effectiveRoot + '）');
        }
      }

      var loginPageUrl = effectiveRoot + '/xtgl/login_slogin.html';
      if (initialPage.captchaRequired && !ctx.captcha) {
        await loadCaptchaImage(
          ctx.jar,
          ctx.policy,
          effectiveRoot + '/kaptcha?time=' + nextStamp(),
          loginPageUrl
        );
        throw new Error('该教务账号需要图片验证码，请在上方验证码输入框填写后再次点击登录');
      }

      var submittedPassword = ctx.password;
      if (initialPage.encryptPassword) {
        setStatus('working', '正在获取教务 RSA 公钥并在浏览器内存中加密口令…');
        var pkExchange = await forwardViaRelay(ctx.jar, ctx.policy, {
          method: 'GET',
          url: effectiveRoot + '/xtgl/login_getPublicKey.html?time=' + nextStamp(),
          headers: {
            'Referer': loginPageUrl,
            'X-Requested-With': 'XMLHttpRequest',
            'Accept': 'application/json, text/javascript, */*; q=0.01'
          }
        });
        var pkJson;
        try {
          pkJson = JSON.parse(pkExchange.text);
        } catch (_) {
          throw new Error('教务 RSA 公钥接口返回格式异常');
        }
        var modB64 = String((pkJson && pkJson.modulus) || '').trim();
        var expB64 = String((pkJson && pkJson.exponent) || '').trim();
        if (!modB64 || !expB64) {
          throw new Error('教务公钥缺少 modulus 或 exponent');
        }
        submittedPassword = rsaEncryptPkcs1(ctx.password, modB64, expB64);
      }

      setStatus('working', '正在提交加密登录凭证并捕获 HttpOnly 会话…');
      var resolvedAction = new URL(initialPage.formAction || loginPageUrl, loginPageUrl).toString();
      var formPairs = [
        ['csrftoken', initialPage.csrfToken],
        ['language', initialPage.language],
        ['ydType', ''],
        ['yhm', ctx.username],
        ['mm', submittedPassword]
      ];
      if (ctx.captcha) {
        formPairs.push(['yzm', ctx.captcha]);
      }

      var submitRes = await forwardViaRelay(ctx.jar, ctx.policy, {
        method: 'POST',
        url: appendQueryParam(resolvedAction, 'time', nextStamp()),
        headers: {
          'Referer': loginPageUrl,
          'Origin': origin
        },
        formPairs: formPairs
      });
      adoptContextIfBare(submitRes.text, submitRes.finalUrl);

      var outcome = classifyJwglxtSubmit(submitRes.finalUrl, submitRes.text);
      if (!outcome.ok) {
        if (outcome.captchaRequired) {
          await loadCaptchaImage(
            ctx.jar,
            ctx.policy,
            effectiveRoot + '/kaptcha?time=' + nextStamp(),
            loginPageUrl
          );
        }
        throw new Error(outcome.message);
      }

      setStatus('working', '正在校验教务已登录会话与学生身份…');
      var identity = parsePortalIdentity(submitRes.text);
      var verifiedPage = submitRes.status === 200 && !isLoginPageHtml(submitRes.text);

      var initMenuUrl = effectiveRoot + '/xtgl/index_initMenu.html?jsdm=xs';
      try {
        var menuRes = await forwardViaRelay(ctx.jar, ctx.policy, {
          method: 'GET',
          url: initMenuUrl,
          headers: { 'Referer': submitRes.finalUrl }
        });
        if (menuRes.status === 200 && !isLoginPageHtml(menuRes.text)) {
          verifiedPage = true;
          identity = mergeIdentity(identity, parsePortalIdentity(menuRes.text));
        }
      } catch (_) {}

      if (!identity.name) {
        try {
          var cardRes = await forwardViaRelay(ctx.jar, ctx.policy, {
            method: 'GET',
            url: effectiveRoot + '/xtgl/index_cxYhxxIndex.html?xt=jw&localeKey=zh_CN&gnmkdm=index',
            headers: {
              'Referer': initMenuUrl,
              'X-Requested-With': 'XMLHttpRequest'
            }
          });
          if (cardRes.status === 200 && !isLoginPageHtml(cardRes.text)) {
            verifiedPage = true;
            identity = mergeIdentity(identity, parsePortalIdentity(cardRes.text));
          }
        } catch (_) {}
      }

      if (!identity.name) {
        try {
          var homeRes = await forwardViaRelay(ctx.jar, ctx.policy, {
            method: 'GET',
            url: effectiveRoot
          });
          if (homeRes.status === 200 && !isLoginPageHtml(homeRes.text)) {
            verifiedPage = true;
            identity = mergeIdentity(identity, parsePortalIdentity(homeRes.text));
          }
        } catch (_) {}
      }

      if (!verifiedPage && !identity.studentId && !identity.name) {
        throw new Error('登录响应未报错，但教务菜单页校验未识别到有效身份');
      }

      return {
        effectiveBaseUrl: effectiveRoot,
        system: 'ZF',
        studentName: identity.name,
        studentId: identity.studentId || ctx.username
      };
    }

    async function runCasFlow(ctx) {
      var casRoot = ctx.casUrl;
      if (casRoot.toLowerCase().endsWith('/cas/login')) {
        casRoot = casRoot.slice(0, -10);
      } else if (casRoot.toLowerCase().endsWith('/cas')) {
        casRoot = casRoot.slice(0, -4);
      }
      casRoot = trimTrailingSlash(casRoot);
      var effectivePortal = ctx.portalUrl;
      var serviceLoginUrl = casRoot + '/cas/login?service=' + encodeURIComponent(effectivePortal);

      setStatus('working', '正在读取统一身份认证 (CAS) 登录页…');
      var casPageRes = await forwardViaRelay(ctx.jar, ctx.policy, {
        method: 'GET',
        url: serviceLoginUrl
      });

      var inputs = findTags(casPageRes.text, 'input');
      var execution = '';
      var lt = '';
      var extraHidden = [];
      for (var i = 0; i < inputs.length; i++) {
        var a = inputs[i].attrs;
        var n = a.name || '';
        var v = a.value || '';
        if (n === 'execution' && !execution) {
          execution = v.trim();
        } else if (n === 'lt' && !lt) {
          lt = v.trim();
        } else if ((a.type || '').toLowerCase() === 'hidden' && n && n !== 'username' && n !== 'password' && n !== '_eventId') {
          extraHidden.push([n, v]);
        }
      }
      if (!execution && !lt) {
        throw new Error('统一身份认证登录页未包含 execution 或 lt 令牌');
      }

      var forms = findTags(casPageRes.text, 'form');
      var formAction = casRoot + '/cas/login';
      for (var f = 0; f < forms.length; f++) {
        var fa = forms[f].attrs;
        if (fa.id === 'fm1' || fa.action) {
          if (fa.action) {
            formAction = new URL(fa.action, casPageRes.finalUrl || serviceLoginUrl).toString();
          }
          if (fa.id === 'fm1') break;
        }
      }

      if (new URL(formAction).origin !== new URL(casRoot).origin) {
        throw new Error('CAS 表单目标与配置的登录来源不一致');
      }
      var submittedPassword = ctx.password;
      try {
        var pubRes = await forwardViaRelay(ctx.jar, ctx.policy, {
          method: 'GET',
          url: casRoot + '/cas/v2/getPubKey'
        });
        if (pubRes.status === 200) {
          var pubJson = JSON.parse(pubRes.text);
          if (pubJson && pubJson.modulus && pubJson.exponent) {
            try {
              var kapRes = await forwardViaRelay(ctx.jar, ctx.policy, {
                method: 'GET',
                url: casRoot + '/cas/v2/getKaptchaStatus'
              });
              if (kapRes.status === 200 && kapRes.text.trim().toLowerCase() === 'true' && !ctx.captcha) {
                await loadCaptchaImage(ctx.jar, ctx.policy, casRoot + '/cas/kaptcha?time=' + nextStamp(), serviceLoginUrl);
                throw new Error('统一身份认证需要图片验证码，请填写后重试');
              }
            } catch (innerErr) {
              if (innerErr && String(innerErr.message || '').indexOf('验证码') >= 0) throw innerErr;
            }
            submittedPassword = zhengfangRsaEncrypt(ctx.password, String(pubJson.modulus), String(pubJson.exponent));
          }
        }
      } catch (casPubErr) {
        if (casPubErr && String(casPubErr.message || '').indexOf('验证码') >= 0) throw casPubErr;
      }

      setStatus('working', '正在提交 CAS 统一认证并换取教务票据…');
      var pairs = [
        ['username', ctx.username],
        ['password', submittedPassword]
      ];
      if (execution) pairs.push(['execution', execution]);
      if (lt) pairs.push(['lt', lt]);
      pairs.push(['_eventId', 'submit']);
      for (var h = 0; h < extraHidden.length; h++) {
        pairs.push(extraHidden[h]);
      }
      if (ctx.captcha) {
        pairs.push(['authcode', ctx.captcha]);
      }

      var submitCas = await forwardViaRelay(ctx.jar, ctx.policy, {
        method: 'POST',
        url: formAction,
        headers: { 'Referer': serviceLoginUrl },
        formPairs: pairs,
        followRedirects: false
      });

      if (submitCas.status < 300 || submitCas.status > 399) {
        var casErr = getElementTextById(submitCas.text, 'errormsg') ||
          getElementTextById(submitCas.text, 'msg') ||
          '统一身份认证未通过，请检查账号或密码';
        throw new Error(casErr.slice(0, 200));
      }

      var loc = firstHeaderValue(submitCas.headers, 'location');
      if (loc) {
        var ticketUrl = new URL(loc, formAction).toString();
        await forwardViaRelay(ctx.jar, ctx.policy, {
          method: 'GET',
          url: ticketUrl
        });
      } else {
        await forwardViaRelay(ctx.jar, ctx.policy, {
          method: 'GET',
          url: serviceLoginUrl
        });
      }

      var homeRes = await forwardViaRelay(ctx.jar, ctx.policy, {
        method: 'GET',
        url: effectivePortal
      });
      if (hasNoContextPath(effectivePortal)) {
        var discovered = detectJwglxtContextPath(homeRes.text, homeRes.finalUrl);
        if (discovered) {
          effectivePortal = new URL(effectivePortal).origin + discovered;
          homeRes = await forwardViaRelay(ctx.jar, ctx.policy, {
            method: 'GET',
            url: effectivePortal
          });
        }
      }
      if (isLoginPageHtml(homeRes.text)) {
        throw new Error('CAS 票据交换后教务端仍返回登录页，未能建立有效教务会话');
      }
      var identity = parsePortalIdentity(homeRes.text);
      var detectedSys = ctx.system === 'auto'
        ? (effectivePortal.toLowerCase().indexOf('/jsxsd') >= 0 ? 'QZ' : 'ZF')
        : ctx.system;
      return {
        effectiveBaseUrl: effectivePortal,
        system: detectedSys,
        studentName: identity.name,
        studentId: identity.studentId || ctx.username
      };
    }

    async function runQingzhiFlow(ctx) {
      var effectiveRoot = ctx.portalUrl;
      var origin = new URL(effectiveRoot).origin;
      setStatus('working', '正在读取强智教务登录页与编码参数…');

      var candidates = [effectiveRoot + '/xk/LoginToXk', effectiveRoot + '/'];
      if (hasNoContextPath(effectiveRoot)) {
        candidates.push(origin + '/jsxsd/xk/LoginToXk');
        candidates.push(origin + '/jsxsd/');
      }

      var loginRes = null;
      for (var i = 0; i < candidates.length; i++) {
        try {
          var res = await forwardViaRelay(ctx.jar, ctx.policy, {
            method: 'GET',
            url: candidates[i]
          });
          if (res.status === 200 && (detectSystemFromHtml(res.text) === 'QZ' || isLoginPageHtml(res.text))) {
            loginRes = res;
            var finalPath = new URL(res.finalUrl).pathname;
            if (finalPath.indexOf('/jsxsd') === 0 && hasNoContextPath(effectiveRoot)) {
              effectiveRoot = origin + '/jsxsd';
            }
            break;
          }
        } catch (_) {}
      }

      if (!loginRes) {
        throw new Error('未能定位强智教务登录页（已探测 /xk/LoginToXk 与 /jsxsd）');
      }

      var scode = extractScriptVar(loginRes.text, 'scode');
      var sxh = extractScriptVar(loginRes.text, 'sxh');

      if ((!scode || !sxh) && loginRes.text.toLowerCase().indexOf('flag=sess') >= 0) {
        var sessRes = await forwardViaRelay(ctx.jar, ctx.policy, {
          method: 'POST',
          url: effectiveRoot + '/Logon.do?method=logon&flag=sess',
          headers: {
            'Referer': loginRes.finalUrl,
            'X-Requested-With': 'XMLHttpRequest'
          },
          formPairs: []
        });
        var parts = sessRes.text.trim().split('#');
        if (parts.length >= 2) {
          scode = parts[0];
          sxh = parts[1];
        }
      }

      var encoded;
      if (scode && sxh) {
        encoded = encodeQingzhiScode(ctx.username, ctx.password, scode, sxh);
      } else {
        encoded = encodeUtf8Base64(ctx.username) + '%%%' + encodeUtf8Base64(ctx.password);
      }

      var forms = findTags(loginRes.text, 'form');
      var actionUrl = effectiveRoot + '/xk/LoginToXk';
      for (var f = 0; f < forms.length; f++) {
        var act = (forms[f].attrs.action || '').trim();
        if (act) {
          actionUrl = new URL(act, loginRes.finalUrl).toString();
          break;
        }
      }

      setStatus('working', '正在提交强智教务登录凭证…');
      var pairs = [
        ['userAccount', ctx.username],
        ['userPassword', ''],
        ['encoded', encoded]
      ];
      if (ctx.captcha) {
        pairs.push(['RANDOMCODE', ctx.captcha]);
      }

      var submitRes = await forwardViaRelay(ctx.jar, ctx.policy, {
        method: 'POST',
        url: actionUrl,
        headers: {
          'Referer': loginRes.finalUrl,
          'Origin': origin
        },
        formPairs: pairs
      });

      var qzErr = getElementTextById(submitRes.text, 'showMsg');
      if (qzErr || isLoginPageHtml(submitRes.text)) {
        throw new Error(qzErr || '强智教务未接受本次登录，请核对学号与密码');
      }

      var identity = parsePortalIdentity(submitRes.text);
      return {
        effectiveBaseUrl: effectiveRoot,
        system: 'QZ',
        studentName: identity.name,
        studentId: identity.studentId || ctx.username
      };
    }

    function shellQuote(raw) {
      var s = String(raw == null ? '' : raw);
      var sq = String.fromCharCode(39);
      return sq + s.split(sq).join(sq + '\\' + sq + sq) + sq;
    }

    function buildImportCmdString(meta) {
      var sys = /^(ZF|ZF_OLD|QZ|QZ_OLD|auto)$/.test(meta.system) ? meta.system : 'auto';
      var cmd = 'courselens auth import-cookie' +
        ' --url ' + shellQuote(meta.effectiveBaseUrl) +
        ' --user ' + shellQuote(meta.username) +
        ' --system ' + sys +
        ' --cookie-stdin';
      if (includeRelayEl && includeRelayEl.checked) {
        var origin = '';
        if (window.location && window.location.origin && window.location.origin !== 'null') {
          origin = window.location.origin;
        } else if (window.location && window.location.href) {
          origin = new URL(window.location.href).origin;
        }
        if (origin) {
          cmd += ' --relay ' + shellQuote(origin);
        }
      }
      return cmd;
    }

    function renderSessionMeta(meta) {
      if (!sessionMetaEl) return;
      while (sessionMetaEl.firstChild) {
        sessionMetaEl.removeChild(sessionMetaEl.firstChild);
      }
      var grid = document.createElement ? document.createElement('div') : null;
      var lines = [
        '教务地址：' + meta.effectiveBaseUrl,
        '系统类型：' + meta.system,
        '登录账号：' + meta.username
      ];
      if (meta.studentName) {
        lines.push('学生姓名：' + meta.studentName);
      }
      lines.push('提取 Cookie 键：' + meta.cookieKeys.join(', '));

      if (grid && typeof grid.appendChild === 'function' && sessionMetaEl.appendChild) {
        grid.className = 'meta-grid';
        for (var i = 0; i < lines.length; i++) {
          var item = document.createElement('div');
          item.textContent = lines[i];
          grid.appendChild(item);
        }
        sessionMetaEl.appendChild(grid);
      } else {
        sessionMetaEl.textContent = lines.join(' | ');
      }
    }

    async function executeBridgeLogin(rawPortalUrl, rawSystem, rawCasUrl, rawUsername, plainPassword, rawCaptcha) {
      var portalUrl = normalizeInputUrl(rawPortalUrl, '教务系统地址');
      if (!portalUrl) {
        throw new Error('请先填写教务系统地址（Portal URL）');
      }
      var casUrl = rawCasUrl ? normalizeInputUrl(rawCasUrl, 'CAS 统一认证地址') : '';
      if (!trustedPortalUrl || portalUrl !== trustedPortalUrl || casUrl !== trustedCasUrl) {
        throw new Error('当前登录入口与中继配置不一致');
      }
      var username = String(rawUsername || '').trim();
      if (!username) {
        throw new Error('请输入学号或教务账号');
      }
      if (!plainPassword) {
        throw new Error('请输入登录密码');
      }

      var policy = buildAllowedPolicy(portalUrl, casUrl);
      var jar = createMemoryCookieJar();
      var systemChoice = String(rawSystem || 'auto').trim();
      if (systemChoice !== 'ZF' && systemChoice !== 'QZ') {
        systemChoice = 'auto';
      }

      var ctx = {
        portalUrl: portalUrl,
        casUrl: casUrl,
        system: systemChoice,
        username: username,
        password: plainPassword,
        captcha: String(rawCaptcha || '').trim(),
        policy: policy,
        jar: jar
      };

      var result;
      try {
        if (casUrl) {
          result = await runCasFlow(ctx);
        } else if (systemChoice === 'QZ' || (systemChoice === 'auto' && portalUrl.toLowerCase().indexOf('/jsxsd') >= 0)) {
          result = await runQingzhiFlow(ctx);
        } else if (systemChoice === 'ZF') {
          result = await runZhengfangJwglxtFlow(ctx);
        } else {
          var autoDetected = null;
          if (hasNoContextPath(portalUrl)) {
            try {
              var probeRes = await forwardViaRelay(jar, policy, {
                method: 'GET',
                url: portalUrl + '/'
              });
              autoDetected = detectSystemFromHtml(probeRes.text);
              var refreshUrl = extractMetaRefreshTarget(probeRes.text, probeRes.finalUrl);
              if (!autoDetected && refreshUrl) {
                var rPath = new URL(refreshUrl).pathname.toLowerCase();
                if (rPath.indexOf('/jsxsd') === 0) autoDetected = 'QZ';
                else if (rPath.indexOf('/jwglxt') === 0) autoDetected = 'ZF';
              }
            } catch (_) {}
          }
          if (autoDetected === 'QZ') {
            result = await runQingzhiFlow(ctx);
          } else {
            result = await runZhengfangJwglxtFlow(ctx);
          }
        }
      } finally {
        ctx.password = '';
      }

      var cookieMap = jar.exportForPortal(result.effectiveBaseUrl);
      var cookieKeys = Object.keys(cookieMap);
      if (cookieKeys.length === 0) {
        throw new Error('登录页面已通过，但中继未捕获到任何 Set-Cookie 会话令牌');
      }

      var cookieJson = JSON.stringify(cookieMap);
      return {
        effectiveBaseUrl: result.effectiveBaseUrl,
        system: result.system,
        username: username,
        studentName: result.studentName || '',
        cookieKeys: cookieKeys,
        cookieJson: cookieJson
      };
    }

    function applyInitialQueryParams() {
      var search = (window.location && window.location.search) || '';
      var params = new URLSearchParams(search);
      if ((params.get('relay') === '1' || params.get('relay') === 'true') && includeRelayEl) {
        includeRelayEl.checked = true;
      }

      try {
        var portal = normalizeInputUrl(bridgeConfig && bridgeConfig.portalUrl, '教务系统地址');
        var cas = normalizeInputUrl(bridgeConfig && bridgeConfig.casUrl, 'CAS 统一认证地址');
        if (!portal || new URL(portal).protocol !== 'https:' ||
            (cas && new URL(cas).protocol !== 'https:')) {
          throw new Error('请在中继端配置 HTTPS 教务入口');
        }
        trustedPortalUrl = portal;
        trustedCasUrl = cas;
        portalUrlEl.value = portal;
        if (casUrlEl) casUrlEl.value = cas;
        if (cas && casDetailsEl) casDetailsEl.open = true;
        setHidden(loginFormEl, false);
        if (loginSubmitEl) loginSubmitEl.disabled = false;
      } catch (_) {
        setStatus('error', '凭据桥接未配置可信 HTTPS 教务入口，请联系中继管理员。');
      }
    }

    if (includeRelayEl) {
      includeRelayEl.addEventListener('change', function () {
        if (lastVerifiedExport && importCmdEl) {
          importCmdEl.textContent = buildImportCmdString(lastVerifiedExport);
        }
      });
    }

    function bindCopyButton(btn, sourceEl, defaultLabel) {
      if (!btn || !sourceEl) return;
      btn.addEventListener('click', function () {
        var text = sourceEl.textContent || '';
        if (!text || !navigator.clipboard || typeof navigator.clipboard.writeText !== 'function') return;
        navigator.clipboard.writeText(text).then(function () {
          btn.textContent = '已复制 ✓';
          setTimeout(function () {
            btn.textContent = defaultLabel;
          }, 1600);
        }).catch(function () {});
      });
    }

    bindCopyButton(copyJsonBtn, cookieJsonEl, '复制 Cookie JSON');
    bindCopyButton(copyCmdBtn, importCmdEl, '复制导入命令');

    if (loginFormEl) {
      loginFormEl.addEventListener('submit', function (event) {
        if (event && typeof event.preventDefault === 'function') {
          event.preventDefault();
        }
        let password = passwordEl ? String(passwordEl.value || '') : '';
        if (passwordEl) {
          passwordEl.value = '';
          passwordEl.setAttribute('value', '');
        }

        var rawPortalUrl = portalUrlEl ? portalUrlEl.value : '';
        var rawSystem = portalSystemEl ? portalSystemEl.value : 'auto';
        var rawCasUrl = casUrlEl ? casUrlEl.value : '';
        var rawUsername = usernameEl ? usernameEl.value : '';
        var rawCaptcha = captchaCodeEl ? captchaCodeEl.value : '';

        lastVerifiedExport = null;
        setHidden(authResultEl, true);
        if (loginSubmitEl) loginSubmitEl.disabled = true;
        setStatus('working', '正在通过同源无状态中继认证教务会话…');

        var runPromise = (async function () {
          try {
            var verified = await executeBridgeLogin(
              rawPortalUrl,
              rawSystem,
              rawCasUrl,
              rawUsername,
              password,
              rawCaptcha
            );
            lastVerifiedExport = verified;
            if (captchaBoxEl) setHidden(captchaBoxEl, true);
            if (captchaCodeEl) {
              captchaCodeEl.value = '';
              captchaCodeEl.disabled = true;
              captchaCodeEl.setAttribute('disabled', '');
            }
            renderSessionMeta(verified);
            if (cookieJsonEl) cookieJsonEl.textContent = verified.cookieJson;
            if (importCmdEl) importCmdEl.textContent = buildImportCmdString(verified);
            setHidden(authResultEl, false);
            var who = verified.studentName
              ? (verified.studentName + ' (' + verified.username + ')')
              : verified.username;
            setStatus('authenticated', '认证成功：' + who + ' · 已提取 ' + verified.cookieKeys.length + ' 项会话 Cookie，可直接导入 CLI。');
          } catch (err) {
            var msg = (err && err.message) ? err.message : String(err);
            setStatus('error', '认证失败：' + msg);
          } finally {
            password = String.fromCharCode(0).repeat(64);
            password = '';
            if (loginSubmitEl) loginSubmitEl.disabled = false;
          }
        })();

        window.__courselensLastRun = runPromise;
      });
    }

    applyInitialQueryParams();
  })();
  </script>
</body>
</html>
`;
