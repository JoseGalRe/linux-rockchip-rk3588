#!/usr/bin/env bash
# Resolve branch tips once, before dispatching the ARM64 matrix.

set -euo pipefail

cd "$(dirname "$0")/.."

case ${SERIES:?} in
  6.1|6.12) selected=("$SERIES") ;;
  both) selected=(6.12 6.1) ;;
  *) echo 'Invalid kernel selection.' >&2; exit 1 ;;
esac

repo=JoseGalRe/linux-rockchip-rk3588
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

refs=()

for series in "${selected[@]}"; do
  refs+=("refs/heads/$series.y")
done

git ls-remote --exit-code "https://github.com/$repo.git" "${refs[@]}" > "$work/heads"

for series in "${selected[@]}"; do
  commit=$(awk -v ref="refs/heads/$series.y" '$2 == ref {print $1}' "$work/heads")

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

  printf '%s %s %s %s %s %s %s\n' "$series" "$upstream" "$name" "$version" "$commit" "${digest%% *}" "$revision" \
    >> "$work/targets"
  echo "$series.y: $commit ($version-$revision)"
done

{
  echo 'targets<<END_TARGETS'
  cat "$work/targets"
  echo 'END_TARGETS'
} >> "${GITHUB_OUTPUT:?}"
