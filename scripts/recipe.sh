#!/usr/bin/env bash
# Materialize a standalone makepkg directory, including all local sources.

set -euo pipefail

cd "$(dirname "$0")/.."

series=${1:?Usage: recipe.sh SERIES EMPTY_DIRECTORY [SOURCE_ARCHIVE]}
dest=${2:?Missing output directory}

if ! row=$(awk -v s="$series" '
  $1 == s && $1 !~ /^#/ { print; count++ }
  END { exit count != 1 }
' <<< "${RELEASE_TARGETS:-$(<packages/targets)}"); then
  echo "Expected exactly one target for series $series" >&2
  exit 1
fi

read -r line upstream name version commit digest expected_revision <<< "$row"

if [[ $line != "$series" || ! $line =~ ^[0-9]+\.[0-9]+$ || -z $upstream ||
      ! $name =~ ^linux-josegalre-rk3588(-legacy)?$ ||
      ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || $version != "$line".* ||
      ! $commit =~ ^[a-f0-9]{40}$ || ! $digest =~ ^[a-f0-9]{64}$ ]]; then
  echo "Invalid target for series $series" >&2
  exit 1
fi

if [[ -e $dest && ( ! -d $dest || -n $(ls -A -- "$dest") ) ]]; then
  echo "Directory must be empty: $dest" >&2
  exit 1
fi

# makepkg needs pkgrel before it fetches sources. Read data, never execute the Makefile here.
tree="linux-rockchip-rk3588-$commit"
archive=${3:-.work/sources/$tree.tar.gz}

if [[ -n ${3:-} || -f $archive ]]; then
  printf '%s  %s\n' "$digest" "$archive" | sha256sum --quiet -c -
  makefile=$(bsdtar -xOf "$archive" "$tree/Makefile")
else
  makefile=$(curl -fsSL --max-time 45 \
    "https://raw.githubusercontent.com/JoseGalRe/linux-rockchip-rk3588/$commit/Makefile")
fi

metadata=$(bash scripts/kernel-version.sh "$series" "$commit" <<< "$makefile")
read -r base revision <<< "$metadata"

if [[ $base != "$version" ]]; then
  echo "Makefile version $base does not match $version in the selected target" >&2
  exit 1
fi

if [[ -n $expected_revision && $revision != "$expected_revision" ]]; then
  echo "Makefile revision does not match the release target for $series." >&2
  exit 1
fi

mkdir -p "$dest"
cp "configs/$series.config" "$dest/kernel.config"
cp configs/panthor.dts scripts/check-dtb.sh "$dest/"

{
  printf 'pkgbase=%s\npkgver=%s\npkgrel=%s\n' "$name" "$version" "$revision"
  printf '_commit=%s\n_release=%s-josegalre.%s\n\n' "$commit" "$version" "$revision"
  if [[ ${LLVM:-} == 1 ]]; then
    # Preserve the toolchain choice when rebuilding an archived Actions recipe.
    printf 'export LLVM=1\n\n'
  fi

  printf 'sha256sums=(\n  %s\n' "$digest"
  (
    cd "$dest"
    sha256sum kernel.config panthor.dts check-dtb.sh | awk '{print "  " $1}'
  )
  printf ')\n\n'

  sed "s/@PKGBASE@/$name/g" packages/PKGBUILD.in
} > "$dest/PKGBUILD"
