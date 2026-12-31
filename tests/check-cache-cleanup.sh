#!/usr/bin/env bash
# Use a local GitHub CLI fixture. Never touch the repository cache from tests.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cp scripts/cleanup-cache.sh "$tmp/"
cd "$tmp"

export GITHUB_REPOSITORY=owner/repo GITHUB_REF=refs/heads/main SERIES=6.1 KERNEL_COMPILER=clang
export PATH="$tmp:$PATH"

cat > gh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
endpoint=repos/owner/repo/actions/caches
if [[ $* == "api --paginate --slurp $endpoint?ref=refs%2Fheads%2Fmain&per_page=100" ]]; then
  cat pages
  exit "${LIST_EXIT:-0}"
fi

[[ $* == "api --method DELETE $endpoint/"*' --silent' ]]
echo "${4##*/}" >> deleted
exit "${DELETE_EXIT:-0}"
EOF
chmod +x gh

hash=$(printf '%064d' 1)
pin=$(printf '%040d' 1)
base=ccache-v2-ubuntu24-arm64
prefix=$base-6.1-clang-$hash-$hash
export CACHE_KEY=$prefix-$pin

# The exact key is on page two. Ignore unrelated entries, newer saves and ties.
cat > snapshot <<EOF
[
  {"actions_caches":[
    {"id":1,"key":"$prefix-${pin%1}2"},
    {"id":2,"key":"$base-6.12-clang-$hash-$hash-$pin"},
    {"id":3,"key":"$base-6.1-gcc-$hash-$hash-$pin","created_at":"2026-01-01T12:00:00.7Z"},
    {"id":4,"key":"ccache-v1-ubuntu24-arm64-6.1-$hash-$pin"},
    {"id":5,"key":"$prefix-${pin%1}5","ref":"refs/pull/5/merge"},
    {"id":6,"key":"$prefix-${pin%1}6","created_at":"2026-01-01T12:00:00.51Z"},
    {"id":7,"key":"$prefix-${pin%1}7","created_at":"2026-01-01T12:00:00.500Z"}
  ]},
  {"actions_caches":[
    {"id":8,"key":"$CACHE_KEY","created_at":"2026-01-01T12:00:00.5Z"},
    {"id":9,"key":"$prefix-invalid"},
    {"id":10,"key":"$prefix-${pin%1}2"},
    {"id":11,"key":"ccache-v1-ubuntu24-arm64-6.12-$hash-$pin"}
  ]}
]
EOF

jq '.[].actions_caches[] |=
  ({ref:"refs/heads/main",created_at:"2026-01-01T12:00:00Z",size_in_bytes:123} + .)' snapshot > pages
cp pages valid

bash cleanup-cache.sh > log
diff -u <(printf '1\n10\n') deleted

# A GCC v2 replacement also retires v1 entries from the same series.
: > deleted
KERNEL_COMPILER=gcc CACHE_KEY="$base-6.1-gcc-$hash-$hash-$pin" bash cleanup-cache.sh > log
test "$(<deleted)" = 4

# An exact hit with no older entries needs no deletes.
: > deleted
SERIES=6.12 CACHE_KEY="$base-6.12-clang-$hash-$hash-$pin" bash cleanup-cache.sh > log
test ! -s deleted

reject() {
  if bash cleanup-cache.sh > log 2>&1; then
    echo "Unexpected cleanup success: $1" >&2
    exit 1
  fi
  test ! -s deleted
}

# A failed listing, invalid scope or missing replacement must leave all caches intact.
LIST_EXIT=1 reject 'incomplete listing'
SERIES=6.12 reject 'wrong series'
GITHUB_REF=refs/heads/topic reject 'wrong ref'
CACHE_KEY="$prefix-${pin%1}9" reject 'missing replacement'
KERNEL_COMPILER=gcc CACHE_KEY="ccache-v1-ubuntu24-arm64-6.1-$hash-$pin" reject 'legacy replacement'

jq '.[1].actions_caches[0].size_in_bytes = 0' valid > pages
reject 'empty replacement'

jq '.[1].actions_caches += [(.[1].actions_caches[0] + {id:12})]' valid > pages
reject 'ambiguous replacement'

jq '.[1].actions_caches[2].id = "10\n8"' valid > pages
reject 'malformed deletion target'

# Report a failed deletion so the independent job exposes it in Actions.
cp valid pages
if DELETE_EXIT=1 bash cleanup-cache.sh > log 2>&1; then
  echo 'Ignored cache deletion failure.' >&2
  exit 1
fi
test "$(<deleted)" = 1

echo 'Compiler cache cleanup checks passed.'
