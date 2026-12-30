#!/usr/bin/env bash
# Each release job resolves one kernel branch before inspecting its tag.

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
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

ref="refs/heads/$series.y"
commit=$(
  git ls-remote --exit-code "https://github.com/$repo.git" "$ref" |
    awk -v ref="$ref" '$2 == ref {print $1}'
)

if [[ ! $commit =~ ^[a-f0-9]{40}$ ]]; then
  echo "Missing or ambiguous source commit for $series.y." >&2
  exit 1
fi

read -r _ upstream name _ < <(awk -v s="$series" '$1 == s' packages/targets)
tree="linux-rockchip-rk3588-$commit"
curl -fsSL --retry 2 --max-time 300 --output "$work/source.tar.gz" \
  "https://codeload.github.com/$repo/tar.gz/$commit"

digest=$(sha256sum "$work/source.tar.gz")
metadata=$(
  tar -xzOf "$work/source.tar.gz" "$tree/Makefile" |
    bash scripts/kernel-version.sh "$series" "$commit"
)
read -r version revision <<< "$metadata"

printf 'targets=%s %s %s %s %s %s %s\n' "$series" "$upstream" "$name" "$version" "$commit" "${digest%% *}" "$revision" \
  >> "${GITHUB_OUTPUT:?}"
echo "$series.y: $commit ($version-$revision)"
