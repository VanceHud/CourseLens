#!/usr/bin/env node
// Generates the /cli-auth page constants served by both relays from the single
// source asset relay/cli_auth.html:
//   - relay/cli_auth_html.js    (Cloudflare Worker, `CLI_AUTH_HTML`)
//   - tools/cli_auth_html.g.dart (Dart relay, `cliAuthHtml`)
//
// Usage:
//   node tools/gen_cli_auth_html.mjs          # (re)write generated files
//   node tools/gen_cli_auth_html.mjs --check  # fail if generated files are stale

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const SOURCE = "relay/cli_auth.html";
const HEADER = [
  `GENERATED FILE - DO NOT EDIT. Source: ${SOURCE}`,
  "Regenerate with: npm run cli-auth:gen",
];

function validate(html) {
  const problems = [];
  if (html.includes("\r")) problems.push("must use LF line endings (found \\r)");
  if (html.startsWith("\n")) problems.push("must not start with a newline");
  if (html.includes("`")) problems.push("must not contain backticks (JS String.raw)");
  if (html.includes("${")) problems.push("must not contain '${' (JS template)");
  if (html.endsWith("\\")) problems.push("must not end with a backslash (JS String.raw)");
  if (html.includes("'''")) problems.push("must not contain ''' (Dart raw string)");
  if (html.endsWith("'")) problems.push("must not end with a single quote (Dart raw string)");
  if (problems.length > 0) {
    throw new Error(`${SOURCE} ${problems.join("; ")}`);
  }
}

function render(html) {
  const js = [
    ...HEADER.map((line) => `// ${line}`),
    "",
    `export const CLI_AUTH_HTML = String.raw\`${html}\`;`,
    "",
  ].join("\n");
  const dart = [
    ...HEADER.map((line) => `// ${line}`),
    "",
    `const String cliAuthHtml = r'''${html}''';`,
    "",
  ].join("\n");
  return {
    "relay/cli_auth_html.js": js,
    "tools/cli_auth_html.g.dart": dart,
  };
}

const check = process.argv.includes("--check");
const html = fs.readFileSync(path.join(ROOT, SOURCE), "utf8");
validate(html);

let stale = false;
for (const [rel, content] of Object.entries(render(html))) {
  const abs = path.join(ROOT, rel);
  const current = fs.existsSync(abs) ? fs.readFileSync(abs, "utf8") : null;
  if (current === content) continue;
  if (check) {
    console.error(`${rel} is out of date with ${SOURCE}; run: npm run cli-auth:gen`);
    stale = true;
  } else {
    fs.writeFileSync(abs, content);
    console.log(`wrote ${rel}`);
  }
}
if (stale) process.exit(1);
