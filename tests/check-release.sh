#!/usr/bin/env bash
# Exercise the actual release script against a local, stateful gh substitute.

set -euo pipefail

cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

mkdir -p "$tmp"/{assets,remote,scripts}
cp scripts/{release,release-notes,release-sources,fetch-source,recipe,kernel-version,check-dtb}.sh "$tmp/scripts/"
cp -R packages configs "$tmp/"
install -m 755 tests/fixtures/gh.sh "$tmp/gh"

cd "$tmp"

export GH_TOKEN=writer
export GITHUB_SHA=commit GITHUB_REPOSITORY=owner/repo
export GITHUB_OUTPUT="$tmp/output" PATH="$tmp:$PATH" FIXTURE="$tmp"
unset TAG REQUIRE_SIGNED_TAG TAG_TYPE EXPECTED_TAG_SHA RELEASE_NOTES COMMIT_SHA SELECTED_SERIES BUILT_DIGEST
export RUNNER_TEMP="$tmp"

# Simulate branch tips that differ from the checked-in versions and pins.
git() {
  if [[ $1 != ls-remote ]]; then
    command git "$@"
    return
  fi

  [[ $1 == ls-remote && $2 == --exit-code && $3 == https://github.com/JoseGalRe/linux-rockchip-rk3588.git ]]
  shift 3

  for ref in "$@"; do
    awk -v ref="$ref" '$2 == ref' "$FIXTURE/heads"
  done
}

curl() {
  local url=${!#} sha
  echo "$url" >> "$FIXTURE/downloads"

  if [[ $url == https://raw.githubusercontent.com/JoseGalRe/linux-rockchip-rk3588/*/Makefile ]]; then
    sha=${url%/Makefile}
    cat "$FIXTURE/linux-rockchip-rk3588-${sha##*/}/Makefile"
    return
  fi

  [[ $url == https://codeload.github.com/JoseGalRe/linux-rockchip-rk3588/tar.gz/* ]]
  [[ ${*: -3:1} == --output ]]
  cp "$FIXTURE/assets/linux-rockchip-rk3588-${url##*/}.tar.gz" "${*: -2:1}"
}

export -f git curl

prepare_series() {
  local sublevel=$2 revision=$3 name commit tree
  local -a files

  export SERIES=$1 EXPECTED_TAG=$4

  name=$(awk -v s="$SERIES" '$1 == s {print $3}' packages/targets)
  commit=$(printf '%040d' "${SERIES#*.}")
  echo "$commit refs/heads/$SERIES.y" >> heads

  tree="linux-rockchip-rk3588-$commit"
  mkdir "$tree"

  printf 'VERSION = 6\nPATCHLEVEL = %s\nSUBLEVEL = %s\nEXTRAVERSION = -josegalre.%s\n' \
    "${SERIES#*.}" "$sublevel" "$revision" > "$tree/Makefile"
  tar -czf "assets/$tree.tar.gz" "$tree/Makefile"

  files=(
    "$name"{"",-headers}"-$EXPECTED_TAG-aarch64.pkg.tar.zst"
    "linux-image-$SERIES.$sublevel-josegalre.${revision}_${EXPECTED_TAG}_arm64.deb"
    "linux-headers-$SERIES.$sublevel-josegalre.${revision}_${EXPECTED_TAG}_arm64.deb"
    "recipe-$SERIES.tar.gz"
    "config-$SERIES"
  )

  (
    cd assets

    for file in "${files[@]}"; do
      echo "$file" > "$file"
    done

    sha256sum "${files[@]}" "$tree.tar.gz" > "SHA256SUMS-$SERIES"
  )

  : > output
  : > downloads
  bash scripts/release-sources.sh > sources.log

  # Resolve only reads the raw Makefile. Build supplies the missing SHA-256.
  test "$(<downloads)" = "https://raw.githubusercontent.com/JoseGalRe/linux-rockchip-rk3588/$commit/Makefile"
  resolved=$(sed -n 's/^targets=//p' output)
  [[ $resolved == *" $commit - $revision" ]]

  RELEASE_TARGETS="$resolved" GITHUB_OUTPUT="$tmp/fetched" bash scripts/fetch-source.sh
  test "$(wc -l < downloads)" = 2
  cmp "$tree.tar.gz" "assets/$tree.tar.gz"
  digest=$(sha256sum "$tree.tar.gz")
  digest=${digest%% *}
  grep -Fxq "digest=$digest" fetched
  RELEASE_TARGETS=${resolved/ - / $digest }
  export RELEASE_TARGETS
  grep -Fxq "targets=$RELEASE_TARGETS" fetched
  rm fetched

  bash scripts/recipe.sh "$SERIES" "recipe-$SERIES" "$tmp/$tree.tar.gz"

  grep -Fxq "_commit=$commit" "recipe-$SERIES/PKGBUILD"
  grep -Fxq "_release=$SERIES.$sublevel-josegalre.$revision" "recipe-$SERIES/PKGBUILD"
}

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

prepare_series 6.1 172 1 6.1.172-1

# Resolve a historical commit against the observed tip, including uppercase input.
(
  tip=$(printf '%040d' 1)
  old=$(printf '%040x' 10)
  cp -R "linux-rockchip-rk3588-$tip" "linux-rockchip-rk3588-$old"
  export COMMIT_SHA=${old^^} old tip
  mkdir compare
  export PATH="$tmp/compare:$PATH"
  cat > compare/gh <<'EOF'
#!/usr/bin/env bash
set -eu
[[ $* == "api repos/JoseGalRe/linux-rockchip-rk3588/compare/$old...$tip?per_page=1" ]]
printf '{"status":"%s","merge_base_commit":{"sha":"%s"}}\n' "${STATUS:-ahead}" "$old"
EOF
  chmod +x compare/gh

  GITHUB_OUTPUT="$tmp/history" bash scripts/release-sources.sh
  grep -Fxq "targets=${resolved/$tip/$old}" history

  # Reject invalid inputs and unrelated commits before reading a Makefile.
  : > downloads
  if SELECTED_SERIES=both bash scripts/release-sources.sh > log 2>&1; then exit 1; fi
  grep -Fq 'requires a single kernel series' log

  if COMMIT_SHA=deadbeef bash scripts/release-sources.sh > log 2>&1; then exit 1; fi
  grep -Fq '40-character' log

  if COMMIT_SHA=$(printf '%040d' 3) bash scripts/release-sources.sh > log 2>&1; then exit 1; fi
  grep -Fq 'Cannot verify' log

  if STATUS=diverged bash scripts/release-sources.sh > log 2>&1; then exit 1; fi
  grep -Fq 'Cannot verify' log
  test ! -s downloads
)

# A matching pin supplies an expected digest before the build starts.
cp packages/targets original-targets
echo "${RELEASE_TARGETS% *}" > packages/targets
GITHUB_OUTPUT="$tmp/pinned" bash scripts/release-sources.sh
grep -Fxq "targets=$RELEASE_TARGETS" pinned
mv original-targets packages/targets

if RELEASE_TARGETS="${RELEASE_TARGETS/$digest/$(printf '%064d' 0)}" bash scripts/fetch-source.sh > log 2>&1; then
  echo 'Accepted an archive that differs from its pin.' >&2
  exit 1
fi

grep -Fq 'Archive SHA-256 differs' log

# Invalid inputs must fail before the first GitHub release request.
echo error > state

SERIES=invalid reject 'Invalid kernel selection'
SERIES=both reject 'Invalid kernel selection'

SERIES=6.12 reject 'Invalid release target'
RELEASE_TARGETS="${RELEASE_TARGETS% *} 0" reject 'Invalid release target'
RELEASE_TARGETS="$RELEASE_TARGETS"$'\n'"$RELEASE_TARGETS" reject 'Invalid release target'

test ! -s calls
reject 'Lookup failed'

# Inspection and publication must both reject a conflicting tag.
echo missing > state
echo other > tag

reject 'Release tag conflicts'

if bash scripts/release.sh inspect > log 2>&1; then
  echo 'Inspection accepted a conflicting tag.' >&2
  exit 1
fi

grep -Fq 'Release tag conflicts' log
test "$(<tag)" = other

# Inspecting an unused version must leave the tag absent.
rm tag
: > calls

bash scripts/release.sh inspect

grep -Fxq 'api repos/owner/repo/git/matching-refs/tags/6.1.172-1' calls
grep -Fxq published=false output
test ! -e tag

# An automatic release can inspect a pending digest, but cannot publish without one.
RELEASE_TARGETS="$resolved" bash scripts/release.sh inspect
RELEASE_TARGETS="$resolved" reject 'Missing or invalid archive SHA-256'
RELEASE_TARGETS="$resolved" BUILT_DIGEST=$(printf '%064d' 0) reject 'Unexpected source digest'

# Validate the asset list, pinned source digest and file contents separately.
cp assets/SHA256SUMS-6.1 original

sed -i '2d' assets/SHA256SUMS-6.1
reject 'Unexpected assets'

sed "s/^[a-f0-9]*  linux-rockchip-/$(printf '%064d' 0)  linux-rockchip-/" original > assets/SHA256SUMS-6.1
reject 'Unexpected source digest'

cp original assets/SHA256SUMS-6.1
echo changed > assets/config-6.1
reject 'checksum'

echo config-6.1 > assets/config-6.1

# Reject ambiguous or empty notes before creating a draft.
echo '## [6.1.172-1] - 2026-12-30' > CHANGELOG.md
reject 'Duplicate or empty changelog entry for 6.1.172-1'

cat > CHANGELOG.md <<'EOF'
# Changelog

## [6.1.172-10] - 2026-12-31

Different revision.

## [6.1.172-1] - 2026-12-30

### Kernel

- Build with `LLVM=1`.
- Preserve $HOME literally.

## [6.12.987-12] - 2026-12-29

Second series.
EOF

cp CHANGELOG.md original-notes
cat original-notes >> CHANGELOG.md
reject 'Duplicate or empty changelog entry for 6.1.172-1'
test "$(<state)" = missing

mv original-notes CHANGELOG.md

# An interrupted upload leaves a draft without a lightweight tag.
RELEASE_TARGETS="$resolved" BUILT_DIGEST="$digest" INTERRUPT=1 reject 'Interrupted upload'

test "$(<notes)" = $'### Kernel\n\n- Build with `LLVM=1`.\n- Preserve $HOME literally.'
test "$(<state)" = draft
test ! -e tag

DRAFT_TARGET=other reject 'Draft targets a different commit'

touch remote/unexpected.sig
reject 'Unexpected draft assets'
rm remote/unexpected.sig

CORRUPT=1 reject 'mismatched assets'
test ! -e tag

# Resume the draft and replace only the corrupt file.
echo 'Reviewed draft' > notes
RELEASE_TARGETS="$resolved" BUILT_DIGEST="$digest" publish

grep -Fxq 'Reviewed draft' notes
grep -Fqx 'release upload 6.1.172-1 --repo owner/repo --clobber ./config-6.1' calls
grep -Fqx "api --method POST repos/owner/repo/git/refs -f ref=refs/tags/6.1.172-1 -f sha=$GITHUB_SHA --silent" calls

test "$(<tag)" = "$GITHUB_SHA"
test "$(<state)" = published
test "$(find remote -type f | wc -l)" = 9
cmp remote/release-targets.txt <(echo "$RELEASE_TARGETS")

# A published release can be verified without local build artifacts.
mv assets reviewed

bash scripts/release.sh inspect
grep -Fxq published=true output

RELEASE_TARGETS="$resolved" publish

if grep -Eq '^release (create|upload|edit)' calls; then
  echo 'A retry with empty notes changed the release.' >&2
  exit 1
fi

RELEASE_TARGETS="${RELEASE_TARGETS/00000001 /00000002 }" RELEASE_NOTES='Changed' reject 'different kernel revisions'

RELEASE_NOTES='Updated notes' publish

grep -Fqx 'release edit 6.1.172-1 --repo owner/repo --notes=Updated notes' calls
test "$(grep -Ec '^release (create|upload|edit)' calls)" = 1

# Missing tags and missing remote assets block retries.
rm tag
reject 'Expected a tag'
echo "$GITHUB_SHA" > tag

rm remote/config-6.1
reject 'mismatched assets'

# A concurrent tag or a different source revision must stop publication.
mv reviewed assets
rm tag
echo missing > state

MOVED=1 reject 'Release tag conflicts'

echo changed > remote/release-targets.txt
reject 'Draft contains different kernel revisions'
echo "$RELEASE_TARGETS" > remote/release-targets.txt

TAG_CONFLICT=1 reject 'Reference already exists'
test ! -e tag

# Retry after tag creation without creating the tag a second time.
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

# Require immutability both on publication and on later inspection.
echo draft > state

if RESULT=mutable publish > log 2>&1; then
  echo 'Accepted a mutable publication.' >&2
  exit 1
fi

grep -Fq 'not immutable' log
test "$(<state)" = mutable
reject 'not immutable'

# Keep the generic notice for an unlisted version.
echo missing > state
rm tag
mv CHANGELOG.md listed
echo '# Changelog' > CHANGELOG.md

publish 2> log

grep -Fq 'No changelog entry for 6.1.172-1' log
grep -Fq 'Packages are unsigned.' notes
mv listed CHANGELOG.md

test "$(<tag)" = "$GITHUB_SHA"
test "$(<state)" = published

# Derive the second series' tag from its Makefile, ignoring an inherited TAG.
rm -f tag remote/* assets/*
echo missing > state
prepare_series 6.12 987 12 6.12.987-12

TAG=v9.9.9 publish

grep -Fq 'release create 6.12.987-12 ' calls
test "$(<notes)" = 'Second series.'
test "$(find remote -type f | wc -l)" = 9
test "$(<state)" = published

publish

# Signed releases require the selected commit and digest to match the packaging pin.
rm -f tag remote/*
echo missing > state
export REQUIRE_SIGNED_TAG=true TAG_TYPE=tag

reject 'differs from the signed packages/targets pin'
echo "${RELEASE_TARGETS% *}" > packages/targets
RELEASE_TARGETS="$resolved" BUILT_DIGEST="$digest" reject 'differs from the signed packages/targets pin'

# Create an isolated Git origin and a disposable SSH signing key.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

git init -q
git init -q origin
git remote add origin "$tmp/origin"

git -C origin config user.name Tester
git -C origin config user.email test@example.org
git -C origin config gpg.format ssh
git -C origin config user.signingkey "$tmp/test-key"

ssh-keygen -q -t ed25519 -N '' -f "$tmp/test-key"

cp -R packages origin/
git -C origin add packages/targets
git -C origin commit -qm 'Test packaging commit'

GITHUB_SHA=$(git -C origin rev-parse HEAD)
public_key=$(<test-key.pub)
export ALLOWED_SIGNERS="test@example.org namespaces=\"file\" $public_key"

git -C origin tag -s -m 'Test release' "$EXPECTED_TAG"

EXPECTED_TAG_SHA=$(git -C origin rev-parse "refs/tags/$EXPECTED_TAG")
export EXPECTED_TAG_SHA
echo "$EXPECTED_TAG_SHA" > tag

# Check signer trust, the tagged commit and the remote tag object.
reject 'Expected a trusted SSH signature'
ALLOWED_SIGNERS="test@example.org namespaces=\"git\" $public_key"

GITHUB_SHA=other reject 'point directly to'
TAG_TYPE=commit reject 'Release tag conflicts'

rm tag
reject 'Expected a tag'
echo "$EXPECTED_TAG_SHA" > tag

# Resume a signed draft after main has advanced.
bash scripts/release.sh inspect
RELEASE_NOTES='Manual override' INTERRUPT=1 reject 'Interrupted upload'

grep -Fq ' --verify-tag ' calls
test "$(<notes)" = 'Manual override'
test "$(<state)" = draft

DRAFT_TARGET=other reject 'Draft targets a different commit'

echo changed > tag
reject 'Release tag conflicts'
echo "$EXPECTED_TAG_SHA" > tag

publish
test "$(<state)" = published

if grep -q '^api --method' calls; then
  echo 'Signed publication tried to create a lightweight tag.' >&2
  exit 1
fi

publish

echo 'Release checks passed.'
