#!/usr/bin/env bash
# Read the kernel Makefile as data; never evaluate code from a source branch.

set -euo pipefail

series=${1:?Missing kernel series}
commit=${2:?Missing source commit}
makefile=$(cat)

makefile_value() {
  awk -F '[[:space:]]*=[[:space:]]*' -v key="$1" '
    $1 == key {
      count++
      sub(/[[:space:]]+$/, "", $2)
      value = $2
      if (NF != 2) exit 1
    }
    END {
      if (count != 1) exit 1
      print value
    }
  ' <<< "$makefile"
}

if ! extra=$(makefile_value EXTRAVERSION) || [[ ! $extra =~ ^-josegalre\.([1-9][0-9]*)$ ]]; then
  echo "$series ($commit): expected EXTRAVERSION = -josegalre.N with N >= 1 in Makefile" >&2
  exit 1
fi

revision=${BASH_REMATCH[1]}

if ! major=$(makefile_value VERSION) ||
   ! minor=$(makefile_value PATCHLEVEL) ||
   ! sublevel=$(makefile_value SUBLEVEL) ||
   [[ $major.$minor != "$series" || ! $sublevel =~ ^[0-9]+$ ]]; then
  echo "Invalid kernel version for $series in Makefile for $commit" >&2
  exit 1
fi

printf '%s.%s %s\n' "$series" "$sublevel" "$revision"
