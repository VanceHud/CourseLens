#!/usr/bin/env bash
set -euo pipefail

# Build CourseLens Flutter Web (Wasm + JS) for Cloudflare Workers Static Assets.
# Runs seamlessly both locally (using installed `flutter`) and inside Cloudflare
# Workers Builds (Ubuntu 24.04 x86_64), downloading Flutter SDK on demand.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_ROOT}"

# Flutter >= 3.50.1 fixes upstream multi-threaded Skwasm FreeType race/freeze
# under COOP/COEP cross-origin isolation (flutter/flutter#193695, #190039).
FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.2}"
FLUTTER_CHANNEL="${FLUTTER_CHANNEL:-stable}"
FLUTTER_INSTALL_DIR="${FLUTTER_INSTALL_DIR:-$HOME/.local/flutter-${FLUTTER_VERSION}}"

ensure_flutter() {
  if [[ "${FORCE_BOOTSTRAP_FLUTTER:-0}" != "1" ]] && command -v flutter >/dev/null 2>&1; then
    echo "Using existing Flutter: $(command -v flutter)"
    return 0
  fi

  if [[ ! -x "${FLUTTER_INSTALL_DIR}/bin/flutter" ]]; then
    local uname_s uname_m
    uname_s="$(uname -s)"
    uname_m="$(uname -m)"
    if [[ "${uname_s}" != "Linux" ]] || [[ "${uname_m}" != "x86_64" && "${uname_m}" != "amd64" ]]; then
      echo "Flutter CLI not found on PATH and automatic SDK bootstrap only supports Linux x86_64 (detected ${uname_s}/${uname_m}). Please install Flutter >= 3.41.0." >&2
      exit 1
    fi

    echo "Flutter not preinstalled; bootstrapping Flutter ${FLUTTER_VERSION} (${FLUTTER_CHANNEL}) for Linux x86_64..."
    local tar_url
    tar_url="$(
      FLUTTER_VERSION="${FLUTTER_VERSION}" FLUTTER_CHANNEL="${FLUTTER_CHANNEL}" node -e '
        const ver = process.env.FLUTTER_VERSION;
        const ch = process.env.FLUTTER_CHANNEL;
        const fallback = `https://storage.googleapis.com/flutter_infra_release/releases/${ch}/linux/flutter_linux_${ver}-${ch}.tar.xz`;
        fetch("https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json")
          .then((r) => (r.ok ? r.json() : Promise.reject(new Error(`HTTP ${r.status}`))))
          .then((data) => {
            const rel = (data.releases || []).find((x) => x.version === ver && x.channel === ch);
            console.log(rel ? `${data.base_url}/${rel.archive}` : fallback);
          })
          .catch(() => console.log(fallback));
      '
    )"

    local install_parent tmp_dir
    install_parent="$(dirname "${FLUTTER_INSTALL_DIR}")"
    mkdir -p "${install_parent}"
    tmp_dir="$(mktemp -d "${install_parent}/.flutter-tmp.XXXXXX")"
    trap 'rm -rf "${tmp_dir}"' RETURN

    echo "Downloading ${tar_url} ..."
    curl -fsSL --retry 3 --retry-delay 2 "${tar_url}" | tar -xJ -C "${tmp_dir}"
    rm -rf "${FLUTTER_INSTALL_DIR}"
    mv "${tmp_dir}/flutter" "${FLUTTER_INSTALL_DIR}"
    trap - RETURN
    rm -rf "${tmp_dir}"
  fi

  export PATH="${FLUTTER_INSTALL_DIR}/bin:${PATH}"
  git config --global --add safe.directory "${FLUTTER_INSTALL_DIR}" >/dev/null 2>&1 || true
}

ensure_flutter
git config --global --add safe.directory "${PROJECT_ROOT}" >/dev/null 2>&1 || true

flutter config --no-analytics >/dev/null 2>&1 || true
flutter --version
flutter pub get
flutter build web --wasm --release --no-web-resources-cdn

# Strip unused variable-weight Lucide icon fonts (~2.88 MB) and configure
# Wrangler Static Assets (.assetsignore + _headers for COOP/COEP Skwasm).
node "${PROJECT_ROOT}/tools/optimize_web_build.mjs"

echo "Flutter Web build ready at build/web (optimized with _headers & .assetsignore)."
