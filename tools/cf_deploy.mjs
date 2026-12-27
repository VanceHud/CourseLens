#!/usr/bin/env node
/**
 * Deploys CourseLens to Cloudflare Workers via Wrangler.
 *
 * - Default (no overrides): runs `wrangler deploy` directly with `wrangler.jsonc`.
 * - With Dashboard / CI / local overrides: merges `wrangler.local.jsonc` (if present)
 *   and environment variables (`CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_WORKER_NAME`,
 *   `CLOUDFLARE_DOMAINS`, `CLOUDFLARE_WORKERS_DEV`) into a temporary root config
 *   `.wrangler.deploy.json` (gitignored & removed after deploy) and invokes Wrangler.
 */

import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const projectRoot = path.resolve(__dirname, "..");

const extraArgs = process.argv.slice(2);
const baseConfigPath = path.join(projectRoot, "wrangler.jsonc");
const localOverridePath = path.join(projectRoot, "wrangler.local.jsonc");
const tempConfigPath = path.join(projectRoot, ".wrangler.deploy.json");
const webBuildDir = path.join(projectRoot, "build", "web");
const assetsIgnorePath = path.join(webBuildDir, ".assetsignore");

if (!fs.existsSync(path.join(webBuildDir, "index.html"))) {
  console.error(
    `Flutter Web build not found at ${webBuildDir}. Run "npm run build" or "flutter build web --wasm --release --no-web-resources-cdn" first.`,
  );
  process.exit(1);
}

// Ensure debug symbol maps and Flutter build metadata are excluded even after manual `flutter build web`.
ensureAssetsIgnore(assetsIgnorePath);

const accountId = process.env.CLOUDFLARE_ACCOUNT_ID?.trim() || "";
const workerName = process.env.CLOUDFLARE_WORKER_NAME?.trim() || "";
const rawDomains = process.env.CLOUDFLARE_DOMAINS?.trim() || "";
const domains = rawDomains
  .split(",")
  .map((item) => item.trim())
  .filter(Boolean);
const workersDevRaw = process.env.CLOUDFLARE_WORKERS_DEV?.trim().toLowerCase() || "";
const hasLocalOverride = fs.existsSync(localOverridePath);

if (
  workersDevRaw !== "" &&
  workersDevRaw !== "true" &&
  workersDevRaw !== "false"
) {
  console.error(
    `Invalid CLOUDFLARE_WORKERS_DEV value "${process.env.CLOUDFLARE_WORKERS_DEV}". Expected "true" or "false".`,
  );
  process.exit(1);
}

const needsDynamicConfig =
  hasLocalOverride ||
  accountId !== "" ||
  workerName !== "" ||
  domains.length > 0 ||
  workersDevRaw !== "";

if (!needsDynamicConfig) {
  process.exit(runWrangler(["deploy", ...extraArgs]));
}

const config = parseJsonc(fs.readFileSync(baseConfigPath, "utf8"));

if (hasLocalOverride) {
  const localConfig = parseJsonc(fs.readFileSync(localOverridePath, "utf8"));
  Object.assign(config, localConfig);
}

if (accountId !== "") {
  config.account_id = accountId;
}
if (workerName !== "") {
  config.name = workerName;
}
if (domains.length > 0) {
  config.routes = domains.map((pattern) => ({
    pattern,
    custom_domain: true,
  }));
  if (workersDevRaw === "") {
    config.workers_dev = false;
  }
}
if (workersDevRaw !== "") {
  config.workers_dev = workersDevRaw === "true";
}

let exitCode = 1;
try {
  fs.writeFileSync(tempConfigPath, JSON.stringify(config, null, 2) + "\n");
  exitCode = runWrangler([
    "deploy",
    "--config",
    path.basename(tempConfigPath),
    ...extraArgs,
  ]);
} finally {
  fs.rmSync(tempConfigPath, { force: true });
}
process.exit(exitCode);

function runWrangler(args) {
  const localWranglerEntry = path.join(
    projectRoot,
    "node_modules",
    "wrangler",
    "bin",
    "wrangler.js",
  );
  const res = fs.existsSync(localWranglerEntry)
    ? spawnSync(process.execPath, [localWranglerEntry, ...args], {
        cwd: projectRoot,
        stdio: "inherit",
      })
    : spawnSync("npx", ["wrangler", ...args], {
        cwd: projectRoot,
        stdio: "inherit",
        shell: process.platform === "win32",
      });
  if (res.error) {
    console.error(res.error.message);
    return 1;
  }
  return res.status ?? 1;
}

function ensureAssetsIgnore(filePath) {
  const requiredEntries = [".DS_Store", ".last_build_id", "*.symbols", "*.map"];
  const existing = fs.existsSync(filePath)
    ? fs.readFileSync(filePath, "utf8").split(/\r?\n/)
    : [];
  const merged = new Set(existing.map((line) => line.trim()).filter(Boolean));
  let changed = !fs.existsSync(filePath);
  for (const entry of requiredEntries) {
    if (!merged.has(entry)) {
      merged.add(entry);
      changed = true;
    }
  }
  if (changed) {
    fs.writeFileSync(filePath, Array.from(merged).join("\n") + "\n");
  }
}

function parseJsonc(text) {
  let out = "";
  let inString = false;
  let inLineComment = false;
  let inBlockComment = false;
  let escaped = false;

  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    const next = text[i + 1];

    if (inLineComment) {
      if (ch === "\n" || ch === "\r") {
        inLineComment = false;
        out += ch;
      }
      continue;
    }
    if (inBlockComment) {
      if (ch === "*" && next === "/") {
        inBlockComment = false;
        i++;
      } else if (ch === "\n" || ch === "\r") {
        out += ch;
      }
      continue;
    }
    if (inString) {
      out += ch;
      if (escaped) {
        escaped = false;
      } else if (ch === "\\") {
        escaped = true;
      } else if (ch === '"') {
        inString = false;
      }
      continue;
    }

    if (ch === '"') {
      inString = true;
      out += ch;
      continue;
    }
    if (ch === "/" && next === "/") {
      inLineComment = true;
      i++;
      continue;
    }
    if (ch === "/" && next === "*") {
      inBlockComment = true;
      i++;
      continue;
    }
    out += ch;
  }

  // Strip trailing commas before } or ] outside strings.
  let clean = "";
  inString = false;
  escaped = false;
  for (let i = 0; i < out.length; i++) {
    const ch = out[i];
    if (inString) {
      clean += ch;
      if (escaped) {
        escaped = false;
      } else if (ch === "\\") {
        escaped = true;
      } else if (ch === '"') {
        inString = false;
      }
      continue;
    }
    if (ch === '"') {
      inString = true;
      clean += ch;
      continue;
    }
    if (ch === ",") {
      let j = i + 1;
      while (j < out.length && /\s/.test(out[j])) {
        j++;
      }
      if (out[j] === "}" || out[j] === "]") {
        continue;
      }
    }
    clean += ch;
  }
  return JSON.parse(clean);
}
