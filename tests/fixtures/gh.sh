#!/usr/bin/env bash
# Simulate the GitHub CLI using the state and assets in the release test directory.

set -euo pipefail

remote=${FIXTURE:?}/remote
state=$(<"$FIXTURE/state")

check_policy() {
  [[ $GH_TOKEN == reader ]]
  jq -n --argjson enabled "${ENABLED:-true}" '{enabled: $enabled}'
}

read_tag() {
  if [[ ${MOVED:-} && $state == draft ]]; then
    echo '{"object":{"sha":"changed"}}'
  else
    echo '{"object":{"sha":"object"}}'
  fi
}

list_releases() {
  local file

  [[ $3 == --slurp && $4 == 'repos/owner/repo/releases?per_page=100' ]]

  if [[ $state == error ]]; then
    echo 'Lookup failed' >&2
    exit 1
  fi

  cd "$remote"
  shopt -s nullglob

  for file in *; do
    sha256sum "$file"
  done | jq -Rn --arg state "$state" '
    [inputs | split("  ") | {name: .[1], state: "uploaded", digest: ("sha256:" + .[0])}] as $assets |
    [[{tag_name: "v0.1.0"}], [
      select($state != "missing") |
      {tag_name: "v1.2.3", immutable: ($state == "published"), draft: ($state == "draft"), assets: $assets}
    ]]
  '
}

upload_assets() {
  local arg

  if [[ $2 == create ]]; then
    [[ $state == missing && $* == *'--verify-tag --draft --prerelease'* ]]
    echo draft > "$FIXTURE/state"
  else
    [[ $state == draft && $* == *--clobber* ]]
  fi

  for arg in "$@"; do
    if [[ $arg != ./* ]]; then
      continue
    fi

    cp -- "$arg" "$remote/"

    if [[ ${INTERRUPT:-} ]]; then
      echo 'Interrupted upload' >&2
      exit 1
    fi
  done

  if [[ ${CORRUPT:-} ]]; then
    echo bad > "$remote/config-6.1"
  fi
}

edit_release() {
  if [[ $* == *--draft=false* ]]; then
    [[ $state == draft && $* == *--prerelease* ]]
    echo "${RESULT:-published}" > "$FIXTURE/state"
  else
    [[ $state == published && $* == *--notes=* ]]
  fi
}

download_manifests() {
  [[ $state == published ]]
  cp "$remote"/SHA256SUMS-* .
}

echo "$*" >> "$FIXTURE/calls"

if [[ $1 == api && $2 == repos/owner/repo/immutable-releases ]]; then
  check_policy
  exit 0
fi

[[ $GH_TOKEN == writer && ! -v RELEASE_ADMIN_READ_TOKEN ]]

case "$1 $2" in
  'api repos/owner/repo/git/ref/tags/v1.2.3') read_tag ;;
  'api --paginate') list_releases "$@" ;;
  'release create'|'release upload') upload_assets "$@" ;;
  'release edit') edit_release "$@" ;;
  'release download') download_manifests ;;
  *) exit 1 ;;
esac
