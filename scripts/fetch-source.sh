#!/usr/bin/env bash
# Fetch once on the build runner, before executing any kernel code.

set -euo pipefail

read -r series upstream name version commit expected revision <<< "${RELEASE_TARGETS:?Missing resolved kernel source}"

if [[ $series != "${SERIES:?}" || $RELEASE_TARGETS == *$'\n'* ||
      ! $commit =~ ^[a-f0-9]{40}$ || ! $revision =~ ^[1-9][0-9]*$ ]]; then
  echo 'Invalid resolved kernel source.' >&2
  exit 1
fi

archive="${RUNNER_TEMP:?}/linux-rockchip-rk3588-$commit.tar.gz"

curl -fsSL --retry 2 --max-time 300 --output "$archive" \
  "https://codeload.github.com/JoseGalRe/linux-rockchip-rk3588/tar.gz/$commit"

digest=$(sha256sum "$archive")
digest=${digest%% *}

if [[ $expected != - && $expected != "$digest" ]]; then
  echo "Archive SHA-256 differs from the $series pin for $commit." >&2
  exit 1
fi

{
  echo "digest=$digest"
  echo "targets=$series $upstream $name $version $commit $digest $revision"
} >> "${GITHUB_OUTPUT:?}"
