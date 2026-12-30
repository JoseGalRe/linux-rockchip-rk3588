#!/usr/bin/env bash
# Resolve one branch for both build-only and publication runs.

set -euo pipefail

cd "$(dirname "$0")/.."

series=${SERIES:?}
case $series in
  6.1|6.12) ;;
  *)
    echo 'Invalid kernel selection.' >&2
    exit 1
    ;;
esac

repo=JoseGalRe/linux-rockchip-rk3588
commit=${COMMIT_SHA:-}

if [[ -n $commit ]]; then
  if [[ ${SELECTED_SERIES:-$series} == both ]]; then
    echo 'commit_sha requires a single kernel series.' >&2
    exit 1
  fi

  if [[ ! $commit =~ ^[a-fA-F0-9]{40}$ ]]; then
    echo 'commit_sha must be a full 40-character hexadecimal commit SHA.' >&2
    exit 1
  fi

  commit=${commit,,}
fi

ref="refs/heads/$series.y"
tip=$(
  git ls-remote --exit-code "https://github.com/$repo.git" "$ref" |
    awk -v ref="$ref" '$2 == ref {print $1}'
)

if [[ ! $tip =~ ^[a-f0-9]{40}$ ]]; then
  echo "Missing or ambiguous source commit for $series.y." >&2
  exit 1
fi

# Compare immutable commits so a concurrent push cannot change the selection.
commit=${commit:-$tip}

if [[ $commit != "$tip" ]]; then
  if ! gh api "repos/$repo/compare/$commit...$tip?per_page=1" |
      jq -e --arg sha "$commit" '.status == "ahead" and .merge_base_commit.sha == $sha' >/dev/null; then
    echo "Cannot verify $commit as an ancestor of $series.y ($tip)." >&2
    exit 1
  fi
fi

metadata=$(
  curl -fsSL --retry 2 --max-time 45 "https://raw.githubusercontent.com/$repo/$commit/Makefile" |
    bash scripts/kernel-version.sh "$series" "$commit"
)

read -r version revision <<< "$metadata"

read -r _ upstream name pinned_version pin digest < <(awk -v s="$series" '$1 == s' packages/targets)

if [[ $commit != "$pin" ]]; then
  # Only the ARM64 runner downloads the archive and fills in this digest.
  digest=-
elif [[ $version != "$pinned_version" || ! $digest =~ ^[a-f0-9]{64}$ ]]; then
  echo "Invalid version or digest in the $series source pin." >&2
  exit 1
fi

printf 'targets=%s %s %s %s %s %s %s\n' "$series" "$upstream" "$name" "$version" "$commit" "$digest" "$revision" \
  >> "${GITHUB_OUTPUT:?}"

echo "$series.y: $commit ($version-$revision)"
