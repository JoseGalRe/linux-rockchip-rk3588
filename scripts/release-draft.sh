#!/usr/bin/env bash

set -euo pipefail

cd "${1:?Usage: release-draft.sh ASSETS_DIRECTORY}"

if [[ ! ${TAG:-} =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo 'Invalid release tag.' >&2
  exit 1
fi

: "${VERIFIED_TAG:?}" "${GITHUB_REPOSITORY:?}" "${GITHUB_SHA:?}" "${GH_TOKEN:?}"

sha256sum --strict --check SHA256SUMS-6.1 SHA256SUMS-6.12

shopt -s nullglob
packages=(*.pkg.tar.zst)

if (( ${#packages[@]} != 4 )); then
  echo 'Expected four packages.' >&2
  exit 1
fi

remote=$(gh api "repos/$GITHUB_REPOSITORY/git/ref/tags/$TAG" --jq .object.sha)

if [[ $remote != "$VERIFIED_TAG" ]]; then
  echo 'Release tag changed after verification.' >&2
  exit 1
fi

gh release create "$TAG" --repo "$GITHUB_REPOSITORY" --verify-tag --draft --prerelease \
  --title "Orange Pi 5 Plus · $TAG" \
  --notes "ARM64 test build from $GITHUB_SHA. Review device tests and package signatures before use." \
  ./*
