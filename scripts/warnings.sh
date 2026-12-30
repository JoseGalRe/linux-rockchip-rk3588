#!/usr/bin/env bash
# Compare diagnostic identities, preserving repeated warnings and ignoring line shifts.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C

series=${1:?Usage: warnings.sh SERIES BUILD_LOG REPORT}
log=${2:?Missing build log}
report=${3:?Missing report path}
compiler=${KERNEL_COMPILER:?}
case "$series:$compiler" in
  6.1:clang|6.12:clang|6.1:gcc|6.12:gcc) ;;
  *) echo 'Unsupported kernel series or compiler.' >&2; exit 1 ;;
esac

version=$("$compiler" -dumpversion)
baseline="warnings/$series-$compiler-${version%%.*}.txt"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

sed -E 's/\x1b\[[0-9;]*[mK]//g' "$log" |
  awk '/: warning: |: Warning \([^)]+\): /' > "$tmp/diagnostics"
sed -E 's/:[0-9]+([.:][0-9]+)*(-[0-9.]+)?: /: /' "$tmp/diagnostics" |
  sort > "$tmp/current"

total=$(wc -l < "$tmp/current")
if [[ -f $baseline ]]; then
  comm --check-order -13 "$baseline" "$tmp/current" > "$tmp/new"
  added=$(wc -l < "$tmp/new")
  summary="$total warnings, $added new against $baseline"
  if (( added > 0 )); then
    echo "::warning::$summary"
  fi
else
  summary="$total warnings, no baseline for $series $compiler $version"
fi

echo "$summary"
{
  echo "Linux $series | $compiler $version | $summary"
  echo
  echo 'Count by category and file'
  awk -F ': ' '{
    category = "other"
    if (match($0, /\[-W[^]]+\]$/)) category = substr($0, RSTART + 1, RLENGTH - 2)
    else if ($2 ~ /^Warning \(/) category = $2
    print category, $1
  }' "$tmp/current" | sort | uniq -c | sort -rn

  if [[ -s $tmp/new ]]; then
    echo
    echo 'New warnings'
    cat "$tmp/new"
  fi

  echo
  echo 'Diagnostics with source locations'
  cat "$tmp/diagnostics"
  echo
  echo 'Normalized diagnostics'
  cat "$tmp/current"
} > "$report"
