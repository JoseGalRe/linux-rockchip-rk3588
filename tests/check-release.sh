#!/usr/bin/env bash
# Exercise the actual release script against a local, stateful gh substitute.

set -euo pipefail

cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

mkdir -p "$tmp"/{assets,remote,scripts}
cp scripts/{release,release-sources,recipe,kernel-version,check-dtb}.sh "$tmp/scripts/"
cp -R packages configs "$tmp/"
install -m 755 tests/fixtures/gh.sh "$tmp/gh"
cd "$tmp"

export GH_TOKEN=writer SERIES=both
export TAG=v1.2.3 GITHUB_SHA=commit GITHUB_REPOSITORY=owner/repo
export GITHUB_OUTPUT="$tmp/output" PATH="$tmp:$PATH" FIXTURE="$tmp"

# Simulate branch tips that differ from the checked-in versions and pins.
git() {
  [[ $1 == ls-remote && $2 == --exit-code && $3 == https://github.com/JoseGalRe/linux-rockchip-rk3588.git ]]
  shift 3

  for ref in "$@"; do
    awk -v ref="$ref" '$2 == ref' "$FIXTURE/heads"
  done
}

curl() {
  local url=${!#}

  [[ $url == https://codeload.github.com/JoseGalRe/linux-rockchip-rk3588/tar.gz/* ]]
  [[ ${*: -3:1} == --output ]]
  cp "$FIXTURE/assets/linux-rockchip-rk3588-${url##*/}.tar.gz" "${*: -2:1}"
}

export -f git curl

while read -r series _ name _; do
  if [[ $series == \#* ]]; then
    continue
  fi

  commit=$(printf '%040d' "${series#*.}")
  echo "$commit refs/heads/$series.y" >> heads
  tree="linux-rockchip-rk3588-$commit"
  mkdir "$tree"
  printf 'VERSION = 6\nPATCHLEVEL = %s\nSUBLEVEL = 987\nEXTRAVERSION = -josegalre.3\n' "${series#*.}" > "$tree/Makefile"
  tar -czf "assets/$tree.tar.gz" "$tree/Makefile"
  files=("$name"{"",-headers}"-$series.987-3-aarch64.pkg.tar.zst" "recipe-$series.tar.gz" "config-$series")

  (
    cd assets

    for file in "${files[@]}"; do
      echo "$file" > "$file"
    done

    sha256sum "${files[@]}" "$tree.tar.gz" > "SHA256SUMS-$series"
  )
done < packages/targets

resolve_sources() {
  : > output
  bash scripts/release-sources.sh > sources.log
  RELEASE_TARGETS=$(sed '1d;$d' output)
  export RELEASE_TARGETS
}

resolve_sources
test "$(wc -l < sources.log)" = 2

publish() {
  : > calls
  bash scripts/release.sh publish "$tmp/assets"
}

reject() {
  if publish > log 2>&1; then
    echo "Expected rejection: $1" >&2
    exit 1
  fi

  if ! grep -Fq "$1" log; then
    cat log >&2
    echo "Missing diagnostic: $1" >&2
    exit 1
  fi

  if grep -q '^release edit' calls; then
    echo 'Unexpected release edit.' >&2
    exit 1
  fi
}

echo error > state
SERIES=invalid reject 'Invalid kernel selection'
TAG=invalid reject 'Invalid release tag'
test ! -s calls
reject 'Lookup failed'
echo missing > state
echo other > tag
reject 'Release tag conflicts'

if bash scripts/release.sh inspect > log 2>&1; then
  echo 'Inspection accepted a conflicting tag.' >&2
  exit 1
fi

grep -Fq 'Release tag conflicts' log
test "$(<tag)" = other
rm tag
bash scripts/release.sh inspect
grep -Fxq published=false output
test ! -e tag

cp assets/SHA256SUMS-6.1 original
sed -i '2d' assets/SHA256SUMS-6.1
reject 'Unexpected assets'
sed "s/^[a-f0-9]*  linux-rockchip-/$(printf '%064d' 0)  linux-rockchip-/" original > assets/SHA256SUMS-6.1
reject 'Unexpected source digest'
cp original assets/SHA256SUMS-6.1
echo changed > assets/config-6.1
reject 'checksum'
echo config-6.1 > assets/config-6.1

INTERRUPT=1 reject 'Interrupted upload'
test "$(<state)" = draft
test ! -e tag
DRAFT_TARGET=other reject 'Draft targets a different commit'
touch remote/unexpected.sig
reject 'Unexpected draft assets'
rm remote/unexpected.sig
CORRUPT=1 reject 'mismatched assets'
test ! -e tag
publish
grep -Fqx 'release upload v1.2.3 --repo owner/repo --clobber ./config-6.1' calls
test "$(<tag)" = "$GITHUB_SHA"
test "$(<state)" = published
test "$(find remote -type f | wc -l)" = 13
cmp remote/release-targets.txt <(echo "$RELEASE_TARGETS")

mv assets reviewed
bash scripts/release.sh inspect
grep -Fxq published=true output
publish

if grep -Eq '^release (create|upload|edit)' calls; then
  echo 'A retry with empty notes changed the release.' >&2
  exit 1
fi

RELEASE_NOTES='Updated notes' publish
grep -Fqx 'release edit v1.2.3 --repo owner/repo --notes=Updated notes' calls
test "$(grep -Ec '^release (create|upload|edit)' calls)" = 1
rm tag
reject 'Expected a tag'
echo "$GITHUB_SHA" > tag
rm remote/config-6.12
reject 'mismatched assets'

mv reviewed assets
rm tag
echo missing > state
MOVED=1 reject 'Release tag conflicts'
echo changed > remote/release-targets.txt
reject 'Draft contains different kernel revisions'
echo "$RELEASE_TARGETS" > remote/release-targets.txt
TAG_CONFLICT=1 reject 'Reference already exists'
test ! -e tag

if PUBLISH_ERROR=1 publish > log 2>&1; then
  echo 'Unexpected success after publication failed.' >&2
  exit 1
fi

grep -Fq 'Publication failed' log
test "$(<tag)" = "$GITHUB_SHA"
test "$(<state)" = draft
publish
test "$(<state)" = published

if grep -q '^api --method' calls; then
  echo 'Retry tried to recreate the tag.' >&2
  exit 1
fi

echo draft > state
if RESULT=mutable publish > log 2>&1; then
  echo 'Accepted a mutable publication.' >&2
  exit 1
fi

grep -Fq 'not immutable' log
test "$(<state)" = mutable
reject 'not immutable'
echo missing > state
rm tag
publish
test "$(<tag)" = "$GITHUB_SHA"
test "$(<state)" = published

mv assets all
mkdir assets

for SERIES in 6.1 6.12; do
  rm -f tag remote/* assets/*
  echo missing > state
  cp "all/SHA256SUMS-$SERIES" assets/

  while read -r _ file; do
    cp "all/$file" assets/
  done < "assets/SHA256SUMS-$SERIES"

  resolve_sources
  test "$(wc -l < sources.log)" = 1
  read -r selected _ _ version pin _ revision <<< "$RELEASE_TARGETS"
  test "$selected" = "$SERIES"
  test "$version-$revision" = "$SERIES.987-3"
  bash scripts/recipe.sh "$SERIES" "recipe-$SERIES" "$tmp/assets/linux-rockchip-rk3588-$pin.tar.gz"
  grep -Fxq "_commit=$pin" "recipe-$SERIES/PKGBUILD"
  grep -Fxq "_release=$SERIES.987-josegalre.3" "recipe-$SERIES/PKGBUILD"

  publish
  test "$(find remote -type f | wc -l)" = 7
  test "$(<state)" = published
  RELEASE_TARGETS='' publish
  SERIES=both reject 'Release targets do not match'
done

echo 'Release checks passed.'
