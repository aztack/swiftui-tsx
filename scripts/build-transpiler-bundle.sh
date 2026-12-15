#!/usr/bin/env bash
set -euo pipefail

# Reproducibly bundles MIT-licensed pure-JS Sucrase into a standalone JavaScriptCore-compatible IIFE
# stored at Sources/SwiftUITSXRuntime/Resources/transpiler.js (zero runtime Node/Bun/esbuild dependency).

SUCRASE_VERSION="3.35.0"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_FILE="${REPO_ROOT}/Sources/SwiftUITSXRuntime/Resources/transpiler.js"
TMPDIR="$(mktemp -d /tmp/swiftui-tsx-sucrase-XXXXXX)"
trap 'rm -rf "${TMPDIR}"' EXIT

mkdir -p "$(dirname "${OUT_FILE}")"

cat > "${TMPDIR}/entry.js" <<'JS'
import { transform } from "sucrase";
globalThis.__tsxTranspile = function(source, filename, isTSX, jsxPragma, jsxFragmentPragma) {
  const transforms = isTSX ? ["typescript", "jsx", "imports"] : ["typescript", "imports"];
  const res = transform(String(source || ""), {
    transforms,
    jsxRuntime: "classic",
    jsxPragma: String(jsxPragma || "__tsxJSX"),
    jsxFragmentPragma: String(jsxFragmentPragma || "__tsxFragment"),
    filePath: String(filename || "inline.tsx"),
    disableESTransforms: true,
    production: true
  });
  return res.code;
};
globalThis.__bttTranspileTSX = function(source, filename, isTSX) {
  return globalThis.__tsxTranspile(source, filename, isTSX, "__bttJSX", "__bttFragment");
};
JS

(
  cd "${TMPDIR}"
  if command -v bun >/dev/null 2>&1; then
    bun init -y >/dev/null 2>&1 || true
    bun add "sucrase@${SUCRASE_VERSION}" >/dev/null
    bun build ./entry.js --target=browser --format=iife --minify --outfile="${OUT_FILE}"
  else
    npm init -y >/dev/null 2>&1
    npm install --no-save "sucrase@${SUCRASE_VERSION}" esbuild >/dev/null
    npx esbuild ./entry.js --bundle --platform=browser --format=iife --minify --outfile="${OUT_FILE}"
  fi
)

ls -lh "${OUT_FILE}"
echo "✓ Built ${OUT_FILE} (sucrase@${SUCRASE_VERSION})"
