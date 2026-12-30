#!/usr/bin/env bash
# Simulate the GitHub CLI using the state and assets in the release test directory.

set -euo pipefail

remote=${FIXTURE:?}/remote
state=$(<"$FIXTURE/state")

read_tag() {
  local sha=''

  if [[ -f $FIXTURE/tag ]]; then
    sha=$(<"$FIXTURE/tag")
  elif [[ ${MOVED:-} && $state == draft ]]; then
    sha=changed
  fi

  jq -n --arg sha "$sha" --arg ref "refs/tags/$EXPECTED_TAG" '[
    {ref: ($ref + "0"), object: {type: "commit", sha: "other"}},
    (select($sha != "") | {ref: $ref, object: {type: (env.TAG_TYPE // "commit"), sha: $sha}})
  ]'
}

create_tag() {
  [[ $state == draft && ! -e $FIXTURE/tag ]]
  [[ $* == "api --method POST repos/owner/repo/git/refs -f ref=refs/tags/$EXPECTED_TAG -f sha=$GITHUB_SHA --silent" ]]

  if [[ ${TAG_CONFLICT:-} ]]; then
    echo 'Reference already exists' >&2
    exit 1
  fi

  echo "$GITHUB_SHA" > "$FIXTURE/tag"
}

list_releases() {
  local file target

  [[ $3 == --slurp && $4 == 'repos/owner/repo/releases?per_page=100' ]]

  if [[ $state == error ]]; then
    echo 'Lookup failed' >&2
    exit 1
  fi

  cd "$remote"
  shopt -s nullglob

  if [[ ${TAG_TYPE:-} == tag ]]; then
    target=${DRAFT_TARGET:-main}
  else
    target=${DRAFT_TARGET:-$GITHUB_SHA}
  fi

  for file in *; do
    sha256sum "$file"
  done | jq -Rn --arg state "$state" --arg target "$target" '
    [inputs | split("  ") | {name: .[1], state: "uploaded", digest: ("sha256:" + .[0])}] as $assets |
    [[{tag_name: "v0.1.0"}], [
      select($state != "missing") |
      {tag_name: env.EXPECTED_TAG, target_commitish: $target, immutable: ($state == "published"),
       draft: ($state == "draft"), assets: $assets}
    ]]
  '
}

upload_assets() {
  local arg

  if [[ $2 == create ]]; then
    [[ $state == missing && $* == *"--draft --prerelease"* ]]

    if [[ ${TAG_TYPE:-} == tag ]]; then
      [[ $* == *" --verify-tag "* ]]

      if [[ $* == *" --target "* ]]; then
        echo 'HTTP 403: Resource not accessible by integration (POST /releases with explicit target)' >&2
        exit 1
      fi
    else
      [[ $* == *"--target $GITHUB_SHA "* ]]
    fi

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
    [[ $state == draft && $* == *"--prerelease"* ]]

    if [[ ${TAG_TYPE:-} == tag ]]; then
      [[ $* != *" --target "* ]]
    else
      [[ $* == *"--target $GITHUB_SHA "* ]]
    fi

    [[ $(<"$FIXTURE/tag") == "${EXPECTED_TAG_SHA:-$GITHUB_SHA}" ]]

    if [[ ${PUBLISH_ERROR:-} ]]; then
      echo 'Publication failed' >&2
      exit 1
    fi

    echo "${RESULT:-published}" > "$FIXTURE/state"
  else
    [[ $state == published && $* == *--notes=* ]]
  fi
}

download_manifests() {
  [[ $state == published ]]
  cp "$remote"/SHA256SUMS-* "$remote/release-targets.txt" .
}

echo "$*" >> "$FIXTURE/calls"

[[ $GH_TOKEN == writer ]]

if [[ $1 == release && $3 != "$EXPECTED_TAG" ]]; then
  echo "Unexpected release tag: $3" >&2
  exit 1
fi

if [[ $1 == release && ( $2 == create || $2 == edit ) ]]; then
  for arg in "$@"; do
    if [[ $arg == --notes=* ]]; then
      printf '%s\n' "${arg#--notes=}" > "$FIXTURE/notes"
    fi
  done
fi

case "$1 $2" in
  "api repos/owner/repo/git/matching-refs/tags/$EXPECTED_TAG") read_tag ;;
  'api --method') create_tag "$@" ;;
  'api --paginate') list_releases "$@" ;;
  'release create'|'release upload') upload_assets "$@" ;;
  'release edit') edit_release "$@" ;;
  'release download') download_manifests ;;
  *) exit 1 ;;
esac
