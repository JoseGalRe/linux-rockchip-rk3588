#!/usr/bin/env bash
# Keep compiler diagnostics outside the immutable release assets.
set -euo pipefail
cd "$(dirname "$0")/.."

series=${1:?Usage: compile.sh SERIES}
log="${RUNNER_TEMP:?}/compile-$series.log"

bash scripts/build.sh "$series" compile 2>&1 | tee "$log"
bash scripts/warnings.sh "$series" "$log" "$RUNNER_TEMP/warnings-$series.txt"
