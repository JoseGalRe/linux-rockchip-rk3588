#!/usr/bin/env bash
# cspell:words cpio kmod
# Prepare GitHub-hosted ARM64 runner for building Linux kernel and packages

set -euo pipefail

if [[ ${GITHUB_ACTIONS:-} != true || ${RUNNER_ENVIRONMENT:-} != github-hosted || $(uname -m) != aarch64 ]]; then
  echo 'Only run this installer on a GitHub-hosted ARM64 runner.' >&2
  exit 1
fi

sudo apt-get update

sudo apt-get install -y --no-install-recommends \
  bc bison build-essential cpio curl device-tree-compiler fakeroot file flex git \
  kmod libarchive-tools libelf-dev libssl-dev makepkg openssl pacman-package-manager \
  perl python3 rsync xz-utils zstd

sudo install -d /var/lib/pacman/local /var/lib/pacman/sync

df -h .
