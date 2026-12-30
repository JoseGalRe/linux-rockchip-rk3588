#!/usr/bin/env bash
# Emit Actions cache keys in decreasing order of specificity.

set -euo pipefail

pin=${1:?Missing kernel commit}
series=${SERIES:?}
compiler=${KERNEL_COMPILER:?}

toolchain=$(
  {
    ccache --version
    "$compiler" -dumpmachine
    "$compiler" --version
    case $compiler in
      clang) sha256sum "$(type -P clang)" ;;
      gcc) sha256sum "$(gcc -print-prog-name=cc1)" /usr/bin/as ;;
      *) exit 1 ;;
    esac
  } | sha256sum
)
config=$(sha256sum "configs/$series.config" packages/PKGBUILD.in | sha256sum)
prefix="ccache-v2-ubuntu24-arm64-$series-$compiler-${toolchain%% *}-"

echo "cache_key=$prefix${config%% *}-$pin"
echo 'restore_keys<<END'
echo "$prefix${config%% *}-"
# ccache checks compiler contents, arguments and included headers for each object.
echo "$prefix"
if [[ $compiler == gcc ]]; then
  # Only GCC builds populated v1. Keep existing caches available during migration.
  echo "ccache-v1-ubuntu24-arm64-$series-"
fi
echo 'END'
