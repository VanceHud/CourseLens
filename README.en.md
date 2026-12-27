<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/brand_mark_dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/brand/brand_mark.png" />
    <img src="assets/brand/brand_mark.png" alt="CourseLens Logo" width="84" />
  </picture>
  <h1>CourseLens</h1>
  <p>A cross-platform academic portal client for university students across <strong>Web · Android · Windows · macOS · iOS</strong>, powered by a 100% pure-Dart protocol core.</p>

  <p>
    <a href="https://github.com/VanceHud/CourseLens/actions/workflows/build-all-platforms.yml"><img src="https://github.com/VanceHud/CourseLens/actions/workflows/build-all-platforms.yml/badge.svg" alt="Build All 5 Platforms" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT" /></a>
    <img src="https://img.shields.io/badge/Version-1.2.6-1f6feb" alt="Version 1.2.6" />
    <img src="https://img.shields.io/badge/Flutter-%3E%3D3.41.0-02569B?logo=flutter" alt="Flutter >= 3.41.0" />
    <img src="https://img.shields.io/badge/Dart-%5E3.11.0-0175C2?logo=dart" alt="Dart ^3.11.0" />
    <img src="https://img.shields.io/badge/Platforms-Web%20%7C%20Android%20%7C%20Windows%20%7C%20macOS%20%7C%20iOS-success" alt="Platforms" />
  </p>

  <p>
    <a href="https://deploy.workers.cloudflare.com/?url=https://github.com/VanceHud/CourseLens"><img src="https://deploy.workers.cloudflare.com/button" alt="Deploy to Cloudflare" /></a>
  </p>

  <p>
    <a href="README.md">简体中文</a> · <strong>English</strong>
  </p>
</div>

---

**CourseLens** is an open-source, five-platform university academic client built around a **zero-dependency pure-Dart protocol & state-machine core** (`lib/core/`). With zero centralized backend storing user credentials, all RSA encryption, session cookies, timetable planning, and course-selection logic run locally on your device (or in browser tab memory on Web). It ships with an out-of-the-box **offline Demo mode** as well as real academic portal connectivity.

> Note: The application UI and university-specific documentation are currently primarily in Simplified Chinese (`zh_CN`), tailored for Chinese university academic portals.

## Key Capabilities

### 1. 100% Pure-Dart Protocol Core (`lib/core/`)
Zero imports of `package:flutter/`, `dart:io`, `dart:html`, or `dart:js_interop`—executing identical deterministic code on both Dart VM and WebAssembly (`dart2wasm`):

- **Multi-Protocol Auth & SSO**: Native Zhengfang `jwglxt` login (CSRF token + dependency-free `BigInt` RSA PKCS#1 v1.5 encryption, automatic bare-domain `/jwglxt` context upgrade), CAS Single Sign-On, and native embedded browser (`InAppWebView`) SSO / QR session capture.
- **4 Academic System Families**: Automatic fingerprinting via `SystemDetector` for **Modern Zhengfang (`ZF`)**, **Legacy Zhengfang (`ZF_OLD`)**, **Modern Qingzhi (`QZ`)**, and **Legacy Qingzhi (`QZ_OLD`)**, with automatic GBK / GB18030 / UTF-8 encoding detection.
- **Timetable, Calendar Ecosystem & Everyday Reach (M1–M3)**:
  - 7-day week grid, smart per-term semester start calculation & isolated persistence, today highlight, current/non-current week filtering, custom courses, practical courses (`sjkList`), and **holiday / makeup day overrides** ([`ScheduleDateOverride`](lib/core/schedule/schedule_overrides.dart));
  - Interval-graph greedy lane layout (`WeekGridPlanner`), conflict detection (`ScheduleConflicts`), bell-schedule builder (`PeriodScheduleBuilder`, including campus bell schedule fetching & QUST 11-period presets), **zero-PII multi-person free-slot matching** ([`FreeSlotParticipant`](lib/core/schedule/free_slot_matcher.dart)), and **course selection sandbox** ([`SandboxCandidate`](lib/core/schedule/schedule_sandbox.dart));
  - **14-day sanitized `GlanceSnapshot` v1 & enhanced calendar ecosystem**: RFC 5545 `.ics` export (merged exams & `VALARM` reminders, FNV-1a 64-bit deterministic UIDs, 75-octet UTF-8-safe line folding, pre-export verification dialog), read-only stateful Worker **WebCAL subscriptions** (`/v1/calendar/:token.ics` with auto-merged exam monitor updates & `ETag`/`304`), and rolling local pre-class reminders in `Asia/Shanghai` (capped at 60 pending slots for iOS's 64-notification limit);
  - **Menu bar / tray, mobile widgets & iOS Live Activities**: native macOS Liquid Glass menu bar popover & Windows dynamic tray; 4 Android Material You widgets & iOS `CourseLensWidgets` (Home/Lock Screen, `courselens://open?tab=...` deep links, dynamic App Group with Keychain fallback); dual iOS Live Activities (today's schedule + optional grab progress, offline `timerInterval` countdown, iOS 17+ interactive "Next ▸" control) and zero-APNs `AppIntents` Shortcuts.
- **Academic Hub**:
  - **Grades & GPA Simulator**: Search/filter/sort, weighted average & compulsory GPA, category credit breakdown, retake/makeup deduplication, makeup GPA capping (`1.00`), sub-item breakdown, plus **5 GPA conversion scales** (Portal Native / Standard 4.0 / PKU 4.0 / WES 4.0 / 5.0) and target-GPA simulator ([`gpa_scales.dart`](lib/core/schedule/gpa_scales.dart));
  - **Exams & Progress**: All-term exam countdowns and seat/venue views, plus curriculum credit tree & module course breakdown (`N105515`);
  - **Enrolled Courses & Empty Classrooms**: Year-round enrolled course lookup (`N255010`) and multi-criteria empty classroom search using `BigInt` week/period bitmasks (`N2155`).
- **AI Academic Assistant (BYOK, [`lib/core/ai/`](lib/core/ai/))**:
  - Direct client-side OpenAI-compatible presets for DeepSeek, OpenAI, Google Gemini, SiliconFlow, OpenRouter, Ollama, and custom endpoints with streaming SSE + Markdown rendering and multimodal image parsing;
  - Ships **10 read-only tools** (briefing, schedule, grades, deterministic GPA simulation, exams, degree progress, enrolled/selectable/conflict-free course recommendations, empty classrooms) and **6 confirmation-gated proposal tools** (15 exposed when grab is disabled), requiring explicit user confirmation cards before any write action.
- **Liquid Glass Cross-Platform Design, Onboarding & Offline Cache**:
  - Unified [`AppleGlassShell`](lib/ui/apple/apple_glass_shell.dart) with [`shaders/liquid_glass.frag`](shaders/liquid_glass.frag): native iOS 26+ UIKit controls (`UITabBar`, `UISegmentedControl`, `UISwitch`, `UISlider`, pull-down `UIMenu`, `UIButton.Configuration.glass()`) and macOS 26+ `NSGlassEffectView` / `NSMenu`, with optical/GPU fast-path fallbacks and classic style across all targets;
  - 3-step onboarding wizard ([`OnboardingScreen`](lib/ui/onboarding/onboarding_screen.dart)), decoupled school preset registry ([`SchoolPresetRegistry`](lib/data/presets/school_presets.dart)), and TTL-based non-sensitive offline cache ([`AcademicCacheStore`](lib/data/storage/academic_cache_store.dart)).
- **Deterministic Course-Grabbing State Machine (`GrabEngine`, Default OFF)**: Supports `IMMEDIATE`, `SCHEDULED`, and `SCAVENGE` modes with prioritized candidate targets, live execution logs, and a built-in **28-step offline self-test suite** ([`SelfTestRunner`](lib/ui/state/self_test_runner.dart)). Gated off by default via [`CourseLensFeatures.grabCourseEnabled`](lib/core/feature_flags.dart) (`--dart-define=ENABLE_GRAB_COURSE=true` to enable) and Worker `GRAB_ENABLED="false"`; single-shot manual select/drop remains unaffected.

### 2. Platform Matrix

| Platform | HTTP Engine | Credential & Session Storage | Embedded SSO Bridge | Background Residency & `.ics` Export |
| --- | --- | --- | --- | --- |
| **macOS / Windows** | `IoHttpEngine` (manual hop-by-hop 302) | macOS Keychain / Windows DPAPI | Supported (`InAppWebView` + navigation guard) | macOS native Liquid Glass menu bar popover / Windows dynamic tray, close-to-tray, launch-at-startup, wakelock; native Save dialog (`.ics` with exams + `VALARM`) |
| **Android** | `IoHttpEngine` (manual hop-by-hop 302) | Android Keystore | Supported (`InAppWebView` + navigation guard) | 4 Material You home screen widgets + `courselens://` deep links; foreground notification service + wakelock; system share sheet |
| **iOS (iPhone)** | `IoHttpEngine` (manual hop-by-hop 302) | iOS Keychain | Supported (`InAppWebView` + navigation guard) | `CourseLensWidgets` Home/Lock Screen widgets (dynamic App Group + Keychain fallback), dual Live Activities & zero-APNs `AppIntents` Shortcuts, foreground screen-on wakelock; system share sheet |
| **Web (Wasm / JS)** | `RelayHttpEngine` (stateless HTTP relay) | In-memory only (never persisted to `localStorage`) | Not supported due to CORS/HttpOnly (use direct auth or native app) | Active-tab Wake Lock API polling, stateful Worker read-only WebCAL subscriptions; browser file download |

## 7 Security & Correctness Hard Rules

1. **Fail-Closed Secure Storage**: Never falls back to plaintext persistence; throws `STORAGE_UNAVAILABLE` if platform secure storage fails. On Web, sessions stay strictly in tab memory.
2. **Explicit Confirmation for All Writes**: Course selection/drop requests execute zero network packets unless `confirmed == true`, enforced by confirmation dialogs in live mode.
3. **No Blind Retries on `RESULT_UNKNOWN`**: Timed-out selection `POST` requests transition into `NEEDS_CONFIRMATION`, issuing only read-only enrolled-list verification (`GrabConfirmResult`) instead of re-sending write requests.
4. **Hop-by-Hop Host Whitelisting**: Every hop and 3xx redirect is validated against [`HostPolicy`](lib/core/net/host_policy.dart); embedded WebViews are guarded by [`WebSessionNavigationGuard`](lib/data/webview/web_session_bridge_io.dart) (recognizing `.edu.cn` two-label public suffixes); same-host reverse-proxy `https -> 302 http` redirects are safely upgraded to `https`.
5. **Retired Session Sealing**: Switching or signing out calls `AccountSession.retire()` to permanently seal the old `CookieJar` against late in-flight responses.
6. **Pure-Dart Core Enforcement**: Automated test guard in [`test/widget_test.dart`](test/widget_test.dart) ensures `lib/core/` stays free of Flutter and platform-specific libraries.
7. **Transport Defaults & Relay SSRF Defense**: Apple platforms use default ATS with HTTPS WebViews; Android sets `usesCleartextTraffic="false"` and disables cleartext/mixed WebView content; local relays disable env proxies and dial validated public IPs, while the Cloudflare relay requires `ALLOWED_HOSTS`, blocks loopback/RFC1918/link-local/CGNAT/IPv6 ULA targets, strips forwarded Cookie/Authorization on cross-origin redirects, and rejects POST-body-preserving redirects.

See [`docs/security.md`](docs/security.md) for detailed explanations and test references.

## Quick Start

### Prerequisites

- **Flutter SDK**: `>= 3.41.0` (CI pins `3.41.9` for analysis/tests & native builds; `3.50.2` for Web Wasm Skwasm builds with `flutter/flutter#193695`)
- **Dart SDK**: `^3.11.0`
- **Node.js** *(optional, for Cloudflare Worker tests & Web build optimization)*: `>= 22.19.0` (minimum enforced by Wrangler 4.173+)

### Setup, Analysis & Tests

```bash
# Install dependencies
flutter pub get

# Strict static analysis (zero warnings / infos)
dart analyze --fatal-infos

# Run full Flutter test suite (Core + Relay + CLI + UI flows + 28-step self-test)
flutter test

# Run Cloudflare Worker & /cli-auth checks (Node >= 22.19.0)
npm run cli-auth:check && npm run session-worker:test

# Launch the app (starts in offline Demo mode; add --dart-define=ENABLE_GRAB_COURSE=true to show the Grab tab)
flutter run
```

### Running Web with the Stateless HTTP Relay

Browser CORS prevents direct cross-origin access to university `Set-Cookie` and `302 Location` headers. Demo mode works offline with zero setup; to connect to a real portal from Web, run the local relay or self-host the Cloudflare Worker:

```bash
# Start local stateless relay (listens on http://127.0.0.1:8787)
dart run tools/relay_server.dart --port=8787

# Optional: compile standalone relay binary
dart compile exe tools/relay_server.dart -o build/courselens_relay

# Run or build Web Wasm target
flutter run -d chrome
flutter build web --wasm --release
```

For self-hosting unified static Web assets + stateless relay on Cloudflare Workers—including [`web/_headers`](web/_headers) COOP/COEP `credentialless` for multithreaded Skwasm, [`tools/optimize_web_build.mjs`](tools/optimize_web_build.mjs), and the zero-storage `GET /cli-auth` Web Credential Bridge (configure `ALLOWED_HOSTS` and optional `CLI_AUTH_PORTAL_URL`)—see [`docs/web-relay-and-deployment.md`](docs/web-relay-and-deployment.md).

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/VanceHud/CourseLens)

### Standalone Stateful Cloudflare Worker Session Gateway (API Key Mode)

In addition to the stateless relay, CourseLens includes an optional, self-hosted **Stateful Cloudflare Worker + SQLite Durable Object Session Gateway** ([`workers/session_gateway/`](workers/session_gateway/)). It maintains your university login session in a Durable Object (`PortalSessionVault`) with AES-256-GCM encrypted cookies at rest, **lazy on-demand keep-alive** (zero background wakeups while idle, generation-aware single-flight re-login on HTTP `901` / login redirects), dual-layer encrypted read-only proxy caching, read-only WebCAL subscriptions, default-OFF grade/exam/schedule monitors, and default-OFF cloud grabbing (`GRAB_ENABLED="false"`). Both the 5-platform Flutter App (`Settings -> Worker API Key`) and the native CLI (`courselens auth worker` or `COURSELENS_WORKER_URL` + `COURSELENS_API_KEY`) connect using only your `API Key`, storing **zero portal passwords and zero raw cookies** on client devices. See [`docs/stateful-worker-api-key.md`](docs/stateful-worker-api-key.md).

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/VanceHud/CourseLens/tree/main/workers/session_gateway)

## Native CLI & AI Agent Skill

Alongside the five GUI targets, CourseLens ships a Flutter-free **native CLI** ([`tools/courselens_cli.dart`](tools/courselens_cli.dart)) sharing 100% of `lib/core/`, paired with a progressive-disclosure **AI Agent Skill** ([`.agents/skills/courselens-cli/SKILL.md`](.agents/skills/courselens-cli/SKILL.md)):

```bash
# Compile a self-contained native executable and symlink to ~/.local/bin
dart compile exe tools/courselens_cli.dart -o build/courselens
mkdir -p ~/.local/bin && ln -sf "$(pwd)/build/courselens" ~/.local/bin/courselens

# Run standalone offline Demo mode (from any CWD) or live portal sessions
~/.local/bin/courselens --demo today
~/.local/bin/courselens --demo grades --stats
~/.local/bin/courselens --demo schedule --week 1 --ics /tmp/demo.ics
~/.local/bin/courselens --demo courses
~/.local/bin/courselens --demo select --course-id <id>      # Dry-run preview (zero write packets, exit code 2)
```

- **Fail-Closed Credential Backends, Stateful Worker API Key Mode & Stateless `/cli-auth` Bridge**: Supports macOS Keychain (`dev.courselens.cli`), strict `0600` POSIX session files (`~/.config/courselens/session.json`), and read-only `COURSELENS_*` environment variables; connects to self-hosted stateful Worker gateways via `courselens auth worker --url <url>` or `COURSELENS_WORKER_URL` + `COURSELENS_API_KEY` (`--api-key` on `argv` is intentionally rejected); and supports the stateless `/cli-auth` Web Credential Bridge (`GET /cli-auth`, enabling **Password-Vault AI Agents** to auto-fill `#username` & `#password` and pipe `#cli-cookie-json` into `--cookie-stdin` without ever exposing plaintext passwords to the LLM), `.har` / Cookie session import, and hidden-echo TTY login (`--password` on `argv` is intentionally rejected).
- **Agent-Ready, Cache-Controllable & Confirmation-Gated**: Emits compact Markdown by default (or clean JSON via `--json` on `stdout`, plus `--no-cache` to bypass session/proxy/Worker caches), provides a 1-shot `today` daily briefing and `worker calendar` WebCAL management, and enforces a mandatory dry-run gate before `select` / `drop --confirm` (and `worker grab` when built with `ENABLE_GRAB_COURSE=true`) plus read-only verification on `RESULT_UNKNOWN`.
- See [`docs/cli-and-agent-skill.md`](docs/cli-and-agent-skill.md) for architecture details, command flags, and global Skill installation.

### Quick-Install Prompt for AI Agents

Copy and paste the prompt below into **Antigravity, Claude Code, Codex, Gemini CLI, Cursor, or OpenClaw** to let your AI Agent build `courselens`, wire up the global Skill, and safely onboard your university account without ever handling plaintext passwords in chat:

```text
Please install and configure the CourseLens university portal CLI and AI Agent Skill on my machine by following these exact steps:

1. Clone & compile the native binary:
   - If not already inside a `CourseLens` checkout, run `git clone https://github.com/VanceHud/CourseLens.git ~/CourseLens && cd ~/CourseLens` (or reuse the current checkout).
   - Fetch dependencies and compile the standalone native binary: `flutter pub get && dart compile exe tools/courselens_cli.dart -o build/courselens`.
2. Symlink `courselens` & verify offline mode:
   - Run `mkdir -p ~/.local/bin && ln -sf "$(pwd)/build/courselens" ~/.local/bin/courselens` (and note if `~/.local/bin` should be added to `PATH`).
   - Verify out-of-the-box offline execution with `~/.local/bin/courselens --demo today`.
3. Install the global Agent Skill:
   - Auto-detect my active AI Agent skill directories (`~/.gemini/config/skills/courselens-cli/SKILL.md`, `~/.claude/skills/courselens-cli/SKILL.md`, `~/.codex/skills/courselens-cli/SKILL.md`, or workspace `.agents/skills/courselens-cli/SKILL.md`), `mkdir -p` the `courselens-cli` folder for each detected agent config root, and symlink `"$(pwd)/.agents/skills/courselens-cli/SKILL.md"` via `ln -sf`.
4. Safely connect my university portal (ZERO plaintext passwords in chat):
   - Check `~/.local/bin/courselens auth status --offline`.
   - **NEVER** ask me to type or paste my plaintext portal password in chat, and never pass `--password` on CLI `argv`. Ask only for my university portal URL (and student ID if needed), then offer three safe onboarding options:
     (A) Password-Vault AI Agent / stateless `/cli-auth` Web Credential Bridge: open `<your-relay-origin>/cli-auth` (or set `CLI_AUTH_PORTAL_URL`, start the local relay, and open `http://127.0.0.1:8787/cli-auth`), auto-fill `#username` and `#password`, submit `#login-submit`, wait for `#auth-status[data-state="authenticated"]`, and pipe `#cli-cookie-json` into `~/.local/bin/courselens auth import-cookie --url <portal_url> --cookie-stdin`;
     (B) SSO / CAS / QR-code portals: import a `.har` capture or Cookie via `~/.local/bin/courselens auth import-cookie --url <portal_url> --har <capture.har>` (or `--cookie-stdin`);
     (C) Direct login: give me the interactive command `~/.local/bin/courselens auth login --url <portal_url> --user <student_id>` to run in my own terminal (hidden TTY password prompt backed by macOS Keychain or `0600` `~/.config/courselens/session.json`), then run `~/.local/bin/courselens today` once I confirm login is complete.
```

## Five-Platform Release Builds

```bash
flutter build web --wasm --release --no-web-resources-cdn && node tools/optimize_web_build.mjs
flutter build apk --release
flutter build windows --release
flutter build macos --release
flutter build ios --release --no-codesign
```

Automated builds and tests across all 5 targets run on CI via [`.github/workflows/build-all-platforms.yml`](.github/workflows/build-all-platforms.yml).

## Documentation

- [Architecture & Protocol Design (中文)](docs/architecture.md)
- [Security Model & 7 Hard Rules (中文)](docs/security.md)
- [Native CLI & AI Agent Skill Guide (中文)](docs/cli-and-agent-skill.md)
- [Stateful Cloudflare Worker Session Gateway & API Key Guide (中文)](docs/stateful-worker-api-key.md)
- [Web Stateless Relay & Cloudflare Deployment (中文)](docs/web-relay-and-deployment.md)
- [University Adaptation & Sanitized Fixture Guide (中文)](docs/school-adaptation.md)
- [Contributing Guide (中文)](CONTRIBUTING.md) · [Security Policy (中文)](SECURITY.md)

## Disclaimer & Responsible Use

CourseLens is an open-source client intended to help university students manage their schedules, grades, exams, and course selection in compliance with their institution's policies. It runs no centralized credential server, is not affiliated with any university or academic software vendor, and users are responsible for setting respectful polling intervals when using automated selection features.

## License

Licensed under the [MIT License](LICENSE).
