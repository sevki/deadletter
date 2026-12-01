#!/usr/bin/env bash
# Builds the worker into build/worker with WorkerKit's worker-build:
# worker.mjs (the entry module) and WorkerKit.wasm.
#
#   Scripts/build.sh            release build
#   Scripts/build.sh -c debug   debug build
# Extra arguments go to `swift package worker-build`.
#
# Unless NO_STRIP=1, the module is then stripped of its DWARF debug info and
# its `name` section (about 7 MB of 16): 2.7 MB gzipped instead of 4.5 MB,
# under the Workers Free plan's 3 MB limit. Stack traces then show function
# indices rather than Swift names, so the unstripped module is kept at
# build/worker-symbols/WorkerKit.wasm to look them up.
set -euo pipefail
cd "$(dirname "$0")/.."

swift package --allow-writing-to-package-directory worker-build --product DeadletterWasm "$@" -- --build-system native

if [ "${NO_STRIP:-0}" != 1 ]; then
    objcopy="$(dirname "$(command -v swift)")/llvm-objcopy"
    if [ ! -x "$objcopy" ]; then
        objcopy="$(command -v llvm-objcopy || true)"
    fi
    if [ -z "$objcopy" ]; then
        echo "error: llvm-objcopy not found next to swift or on PATH; set NO_STRIP=1 to keep symbols" >&2
        exit 1
    fi
    mkdir -p build/worker-symbols
    cp build/worker/WorkerKit.wasm build/worker-symbols/WorkerKit.wasm
    "$objcopy" --strip-all build/worker-symbols/WorkerKit.wasm build/worker/WorkerKit.wasm
fi
ls -l build/worker
echo "gzipped: $(gzip -9 -c build/worker/WorkerKit.wasm | wc -c) bytes"
