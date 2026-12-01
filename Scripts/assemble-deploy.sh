#!/usr/bin/env bash
# Assembles the contents of the `deploy` branch, which the Deploy to
# Cloudflare button points at: the built worker (build/worker, from
# Scripts/build.sh), wrangler.jsonc, and the files in Deploy/. Workers
# Builds has no Swift toolchain, so the button deploys these prebuilt files
# rather than building from source.
#
#   Scripts/assemble-deploy.sh <output directory>
set -euo pipefail
cd "$(dirname "$0")/.."

out="${1:?usage: Scripts/assemble-deploy.sh <output directory>}"
for file in build/worker/worker.mjs build/worker/WorkerKit.wasm; do
    [ -f "$file" ] || { echo "missing $file; run Scripts/build.sh first" >&2; exit 1; }
done

rm -rf "$out"
mkdir -p "$out/build/worker"
cp build/worker/worker.mjs build/worker/WorkerKit.wasm "$out/build/worker/"
cp wrangler.jsonc "$out/wrangler.jsonc"
cp Deploy/package.json Deploy/.dev.vars.example Deploy/README.md "$out/"
(cd "$out" && npm install --package-lock-only --no-audit --no-fund >/dev/null)
ls -la "$out" "$out/build/worker"
