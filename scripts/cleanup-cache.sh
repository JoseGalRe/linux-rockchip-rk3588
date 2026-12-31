#!/usr/bin/env bash
# Only remove older snapshots once GitHub lists the exact build cache.
set -euo pipefail

if [[ ${GITHUB_REF:?} != refs/heads/main ||
      ! ${SERIES:?} =~ ^6\.(1|12)$ || ! ${KERNEL_COMPILER:?} =~ ^(clang|gcc)$ ]]; then
  echo 'Invalid compiler cache scope.' >&2
  exit 1
fi

endpoint="repos/${GITHUB_REPOSITORY:?}/actions/caches"
prefix="ccache-v2-ubuntu24-arm64-$SERIES-$KERNEL_COMPILER-"
legacy="ccache-v1-ubuntu24-arm64-$SERIES-"

# Snapshot every page before deleting by ID. A concurrent save can reuse a key.
ids=$(
  gh api --paginate --slurp "$endpoint?ref=refs%2Fheads%2Fmain&per_page=100" |
    jq -r --arg key "${CACHE_KEY:?}" --arg prefix "$prefix" --arg legacy "$legacy" \
      --arg compiler "$KERNEL_COMPILER" --arg ref "$GITHUB_REF" '
      def managed:
        if startswith($prefix) then
          ltrimstr($prefix) | test("\\A[a-f0-9]{64}-[a-f0-9]{64}-[a-f0-9]{40}\\z")
        elif $compiler == "gcc" and startswith($legacy) then
          ltrimstr($legacy) | test("\\A[a-f0-9]{64}-[a-f0-9]{40}\\z")
        else false end;

      # GitHub emits UTC timestamps with variable fractional precision.
      def timestamp:
        .created_at |
        (capture("^(?<second>[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2})(?<fraction>\\.[0-9]+)?Z$")
          // error("Invalid cache timestamp")) |
        [.second, (("0" + (.fraction // "")) | tonumber)];

      [.[] | .actions_caches[] | select(.ref == $ref and (.key | managed))] | unique_by(.id) |
      map(select(.key == $key)) as $matches |
      if ($key | startswith($prefix) | not) or ($matches | length) != 1 or
         ($matches[0].size_in_bytes | type != "number" or . <= 0) then
        error("Expected one nonempty v2 cache for this build")
      else
        ($matches[0] | timestamp) as $saved |
        .[] | select(timestamp < $saved) | .id |
        if type == "number" and . > 0 and . == floor then . else error("Invalid cache ID") end
      end
    '
)

if [[ -z $ids ]]; then
  echo "No older caches for $SERIES $KERNEL_COMPILER."
  exit 0
fi

while read -r id; do
  gh api --method DELETE "$endpoint/$id" --silent
  echo "Deleted cache $id for $SERIES $KERNEL_COMPILER."
done <<< "$ids"
