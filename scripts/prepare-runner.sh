#!/usr/bin/env bash
# cspell:words cpio kmod libalpm
# Prepare GitHub-hosted ARM64 runner for building Linux kernel and packages

set -euo pipefail

if [[ ${GITHUB_ACTIONS:-} != true || ${RUNNER_ENVIRONMENT:-} != github-hosted || $(uname -m) != aarch64 ]]; then
  echo 'Only run this installer on a GitHub-hosted ARM64 runner.' >&2
  exit 1
fi

case ${SERIES:?} in
  6.1|6.12) ;;
  *) exit 1 ;;
esac

pin=$(awk -v series="$SERIES" '$1 == series {print $5}' <<< "${RELEASE_TARGETS:?Missing resolved kernel source}")

if [[ ! $pin =~ ^[a-f0-9]{40}$ ]]; then
  echo "Invalid source pin for $SERIES." >&2
  exit 1
fi

sudo apt-get update

sudo apt-get install -y --no-install-recommends \
  bc bison build-essential ccache cpio curl device-tree-compiler fakeroot file flex git \
  kmod libarchive-tools libelf-dev libssl-dev makepkg openssl pacman-package-manager \
  perl python3 rsync xz-utils zstd

# Let libalpm create ALPM_DB_VERSION while the empty database is writable.
sudo install -d /var/lib/pacman/local /var/lib/pacman/sync
sudo pacman -Dkq

# Check access as the build user before makepkg needs ALPM for .BUILDINFO.
pacman -Dk

# Restore across source updates only within the same compiler and configuration.
fingerprint=$(
  {
    gcc -dumpmachine
    gcc -dumpfullversion
    ccache --version
    sha256sum "$(gcc -print-prog-name=cc1)" /usr/bin/as "configs/$SERIES.config" packages/PKGBUILD.in
  } | sha256sum
)

{
  echo "cache_prefix=ccache-v1-ubuntu24-arm64-$SERIES-${fingerprint%% *}-"
  echo "pin=$pin"
} >> "${GITHUB_OUTPUT:?}"

df -h .
