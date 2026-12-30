#!/usr/bin/env bash

set -euo pipefail

if [[ ! ${TAG:-} =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo 'Invalid release tag.' >&2
  exit 1
fi

: "${ALLOWED_SIGNERS:?Missing trusted SSH signers}" "${GITHUB_SHA:?}" "${GITHUB_OUTPUT:?}"

signers=$(mktemp "${RUNNER_TEMP:?}/allowed_signers.XXXXXXXX")
trap 'rm -f -- "$signers"' EXIT

printf '%s\n' "$ALLOWED_SIGNERS" > "$signers"
git fetch --depth=1 origin "refs/tags/$TAG:refs/tags/$TAG"

if [[ $(git rev-parse "refs/tags/$TAG^{commit}") != "$GITHUB_SHA" ]]; then
  echo 'Release tag does not point to the selected commit.' >&2
  exit 1
fi

git -c "gpg.ssh.allowedSignersFile=$signers" verify-commit "$GITHUB_SHA"
git -c "gpg.ssh.allowedSignersFile=$signers" verify-tag "refs/tags/$TAG"

object=$(git rev-parse "refs/tags/$TAG")
printf 'tag_object=%s\n' "$object" >> "$GITHUB_OUTPUT"
