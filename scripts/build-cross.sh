#!/usr/bin/env bash
# cspell:words fdtoverlay fdtget
# Build ARM64 test artifacts with LLVM. Host binaries never enter a headers package.

set -euo pipefail

cd "$(dirname "$0")/.."

if (( $# < 1 || $# > 2 )) || [[ $# == 2 && $2 != --dtb-only ]]; then
  echo 'Usage: build-cross.sh SERIES [--dtb-only]' >&2
  exit 1
fi

series=$1

if [[ ! ${JOBS:-4} =~ ^[1-9][0-9]*$ ]]; then
  echo 'JOBS must be a positive integer.' >&2
  exit 1
fi

if (( EUID == 0 )); then
  echo 'Run as an unprivileged user.' >&2
  exit 1
fi

mkdir -p .work
work=$(mktemp -d "$PWD/.work/cross.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

bash scripts/recipe.sh "$series" "$work/recipe"

dest="$PWD/out/cross/$series"
tools=(
  makepkg make clang clang++ ld.lld
  llvm-ar llvm-nm llvm-objcopy llvm-objdump llvm-readelf llvm-strip
  bison flex dtc fdtoverlay fdtget
)

if [[ $series == 6.12 ]]; then
  tools+=(pahole)
fi

if [[ ${2:-} == --dtb-only ]]; then
  dest+=-dtb
else
  tools+=(bc perl openssl)
fi

if [[ -e $dest || -L $dest ]]; then
  echo "Output already exists: $dest" >&2
  exit 1
fi

missing=()

for tool in "${tools[@]}"; do
  if ! command -v "$tool" >/dev/null; then
    missing+=("$tool")
  fi
done

if (( ${#missing[@]} )); then
  echo "Missing build tools: ${missing[*]}" >&2
  exit 1
fi

mkdir -p out/cross .work/sources

export SRCDEST="$PWD/.work/sources" BUILDDIR="$work/recipe"
export LLVM=1 ARCH=arm64 LOCALVERSION=

cd "$work/recipe"

# makepkg verifies the archive, extracts it and runs the same prepare() as CI.
makepkg --nobuild --nodeps --noconfirm --ignorearch

srcdir="$PWD/src"

# shellcheck source=/dev/null
source ./PKGBUILD

: "${_tree:?Missing kernel tree}" "${_board:?Missing target board}"

result="$work/result"
mkdir "$result"
cd "$srcdir/$_tree"

if [[ ${2:-} == --dtb-only ]]; then
  _build_dtb
else
  build
  _install_modules "$result"
  cp arch/arm64/boot/Image Module.symvers "$result/"
fi

cp .config "$result/config-$series"
cp "$srcdir/$_board-panthor.dtb" "$result/"

mv -T "$result" "$dest"
printf 'ARM64 test artifacts: %s\n' "$dest"
