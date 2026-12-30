#!/usr/bin/env bash
# Extract one release body from the packaging checkout, preserving Markdown.

set -euo pipefail

tag=${1:?Missing release tag}
root=$(realpath "$(dirname "$0")/..")

awk -v tag="$tag" '
  /^##[[:space:]]/ {
    selected = ($2 == "[" tag "]")
    if (selected) count++
    next
  }

  selected {
    if (!length(body) && /^[[:space:]]*$/) next
    body = body $0 "\n"
  }

  END {
    if (count > 1 || (count && !length(body))) {
      print "Duplicate or empty changelog entry for " tag > "/dev/stderr"
      exit 1
    }
    if (!count) {
      print "Warning: No changelog entry for " tag > "/dev/stderr"
      exit
    }

    sub(/(\n[[:blank:]]*)+$/, "", body)
    print body
  }
' "$root/CHANGELOG.md"
