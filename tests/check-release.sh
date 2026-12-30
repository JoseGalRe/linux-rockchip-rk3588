#!/usr/bin/env bash
# Exercise the actual release script against a local, stateful gh substitute.

set -euo pipefail

cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

mkdir -p "$tmp"/{assets,remote,packages,scripts}
cp scripts/release.sh "$tmp/scripts/"
cp packages/targets "$tmp/packages/"
install -m 755 tests/fixtures/gh.sh "$tmp/gh"
cd "$tmp"

export GH_TOKEN=writer RELEASE_ADMIN_READ_TOKEN=reader
export TAG=v1.2.3 VERIFIED_TAG=object GITHUB_SHA=commit GITHUB_REPOSITORY=owner/repo
export GITHUB_OUTPUT="$tmp/output" PATH="$tmp:$PATH" FIXTURE="$tmp"

while read -r series _ name version commit _; do
  if [[ $series == \#* ]]; then
    continue
  fi

  archive="linux-rockchip-rk3588-$commit.tar.gz"
  files=("$name"{"",-headers}"-$version-1-aarch64.pkg.tar.zst" "$archive" "recipe-$series.tar.gz" "config-$series")

  (
    cd assets

    for file in "${files[@]}"; do
      echo "$file" > "$file"
    done

    sha256sum "${files[@]}" > "SHA256SUMS-$series"
    digest=$(sha256sum "$archive")
    sed -i "/$commit/s/[^ ]*$/${digest%% *}/" ../packages/targets
  )
done < packages/targets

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
TAG=invalid reject 'Invalid release tag'
test ! -s calls
reject 'Lookup failed'
echo missing > state
bash scripts/release.sh inspect
grep -Fxq published=false output
ENABLED=false reject 'did not confirm immutable releases'
RELEASE_ADMIN_READ_TOKEN='' reject 'Missing read-only'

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
touch remote/unexpected.sig
reject 'Unexpected draft assets'
rm remote/unexpected.sig
CORRUPT=1 reject 'mismatched assets'
publish
grep -Fqx 'release upload v1.2.3 --repo owner/repo --clobber ./config-6.1' calls
test "$(<state)" = published

mv assets reviewed
bash scripts/release.sh inspect
grep -Fxq published=true output
RELEASE_ADMIN_READ_TOKEN='' publish

if grep -Eq '^release (create|upload|edit)' calls; then
  echo 'A retry with empty notes changed the release.' >&2
  exit 1
fi

RELEASE_NOTES='Updated notes' publish
grep -Fqx 'release edit v1.2.3 --repo owner/repo --notes=Updated notes' calls
test "$(grep -Ec '^release (create|upload|edit)' calls)" = 1
rm remote/config-6.12
reject 'mismatched assets'

mv reviewed assets
echo missing > state
MOVED=1 reject 'tag changed'

if RESULT=mutable publish > log 2>&1; then
  echo 'Accepted a mutable publication.' >&2
  exit 1
fi

grep -Fq 'not immutable' log
reject 'not immutable'
echo missing > state
publish
test "$(<state)" = published
echo 'Release checks passed.'
