#!/usr/bin/env node
/**
 * Post-processes `build/web` after `flutter build web` to trim unused startup
 * assets and keep Cloudflare Workers Static Assets uploads lean:
 *
 * 1. Strips unused variable-weight `Lucide100`..`Lucide600` font entries
 *    (`LucideVariable-w100..w600.ttf`, ~2.88 MB total across 6 eager startup
 *    font fetches) from `assets/FontManifest.json` and removes the font files.
 *    CourseLens only uses the tree-shaken base `Lucide` font (`lucide.ttf`).
 * 2. Removes unused desktop/mobile-only WebView plugin assets
 *    (`flutter_inappwebview/assets/t_rex_runner`).
 * 3. Ensures `build/web/_headers` is present (copied from `web/_headers`).
 * 4. Ensures `build/web/.assetsignore` excludes build metadata & source maps.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const projectRoot = path.resolve(__dirname, "..");
const webBuildDir = path.join(projectRoot, "build", "web");
const webSourceDir = path.join(projectRoot, "web");

if (!fs.existsSync(path.join(webBuildDir, "index.html"))) {
  console.error(`optimize_web_build: ${webBuildDir}/index.html not found.`);
  process.exit(1);
}

let removedBytes = 0;

function removePathAndCount(targetPath) {
  if (!fs.existsSync(targetPath)) return;
  const stat = fs.statSync(targetPath);
  if (stat.isDirectory()) {
    for (const entry of fs.readdirSync(targetPath)) {
      removePathAndCount(path.join(targetPath, entry));
    }
    fs.rmSync(targetPath, { recursive: true, force: true });
    return;
  }
  removedBytes += stat.size;
  fs.rmSync(targetPath, { force: true });
}

// 1. Prune unused Lucide100..Lucide600 variable-weight fonts from FontManifest.json.
const unusedLucideFamilies = new Set([
  "packages/lucide_icons_flutter/Lucide100",
  "packages/lucide_icons_flutter/Lucide200",
  "packages/lucide_icons_flutter/Lucide300",
  "packages/lucide_icons_flutter/Lucide400",
  "packages/lucide_icons_flutter/Lucide500",
  "packages/lucide_icons_flutter/Lucide600",
]);

const fontManifestPath = path.join(webBuildDir, "assets", "FontManifest.json");
let prunedFontCount = 0;
if (fs.existsSync(fontManifestPath)) {
  const manifest = JSON.parse(fs.readFileSync(fontManifestPath, "utf8"));
  if (Array.isArray(manifest)) {
    const filtered = manifest.filter((entry) => {
      if (entry && unusedLucideFamilies.has(entry.family)) {
        prunedFontCount++;
        return false;
      }
      return true;
    });
    if (prunedFontCount > 0) {
      fs.writeFileSync(fontManifestPath, JSON.stringify(filtered));
    }
  }
}

removePathAndCount(
  path.join(
    webBuildDir,
    "assets",
    "packages",
    "lucide_icons_flutter",
    "assets",
    "build_font",
  ),
);

// 2. Remove unused mobile/desktop WebView runner assets on Web.
removePathAndCount(
  path.join(
    webBuildDir,
    "assets",
    "packages",
    "flutter_inappwebview",
    "assets",
    "t_rex_runner",
  ),
);

// 3. Ensure `_headers` is present in `build/web`.
const srcHeaders = path.join(webSourceDir, "_headers");
const dstHeaders = path.join(webBuildDir, "_headers");
if (fs.existsSync(srcHeaders)) {
  fs.copyFileSync(srcHeaders, dstHeaders);
}

// 4. Maintain `.assetsignore` for Wrangler Static Assets (never ignoring `_headers`).
const assetsIgnorePath = path.join(webBuildDir, ".assetsignore");
const requiredIgnoreEntries = [
  ".DS_Store",
  ".last_build_id",
  "*.symbols",
  "*.map",
];
const existingIgnore = fs.existsSync(assetsIgnorePath)
  ? fs.readFileSync(assetsIgnorePath, "utf8").split(/\r?\n/)
  : [];
const mergedIgnore = new Set(
  existingIgnore.map((line) => line.trim()).filter(Boolean),
);
for (const entry of requiredIgnoreEntries) {
  mergedIgnore.add(entry);
}
fs.writeFileSync(assetsIgnorePath, Array.from(mergedIgnore).join("\n") + "\n");

const savedKb = (removedBytes / 1024).toFixed(1);
console.log(
  `optimize_web_build: pruned ${prunedFontCount} unused Lucide font families, removed ${savedKb} KB of dead assets, verified _headers & .assetsignore.`,
);
