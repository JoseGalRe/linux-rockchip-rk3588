#!/usr/bin/env bash
# Materialize a standalone makepkg directory, including all local sources.

set -euo pipefail

cd "$(dirname "$0")/.."

series=${1:?Usage: recipe.sh SERIES EMPTY_DIRECTORY [SOURCE_ARCHIVE]}
dest=${2:?Missing output directory}

if ! row=$(awk -v s="$series" '
  $1 == s && $1 !~ /^#/ { print; count++ }
  END { exit count != 1 }
' packages/targets); then
  echo "Expected exactly one target for series $series" >&2
  exit 1
fi

read -r line upstream name version commit digest <<< "$row"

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

makefile_value() {
  awk -F '[[:space:]]*=[[:space:]]*' -v key="$1" '
    $1 == key {
      count++
      sub(/[[:space:]]+$/, "", $2)
      value = $2
      if (NF != 2) exit 1
    }
    END {
      if (count != 1) exit 1
      print value
    }
  ' <<< "$makefile"
}

if ! extra=$(makefile_value EXTRAVERSION) || [[ ! $extra =~ ^-josegalre\.([1-9][0-9]*)$ ]]; then
  echo "$series ($commit): expected EXTRAVERSION = -josegalre.N with N >= 1 in Makefile" >&2
  exit 1
fi

revision=${BASH_REMATCH[1]}

if ! major=$(makefile_value VERSION) ||
   ! minor=$(makefile_value PATCHLEVEL) ||
   ! sublevel=$(makefile_value SUBLEVEL); then
  echo "Invalid kernel version in Makefile for $commit" >&2
  exit 1
fi

base="$major.$minor.$sublevel"

if [[ $base != "$version" ]]; then
  echo "Makefile version $base does not match $version in packages/targets" >&2
  exit 1
fi

mkdir -p "$dest"
cp "configs/$series.config" "$dest/kernel.config"
cp configs/panthor.dts scripts/check-dtb.sh "$dest/"

{
  printf 'pkgbase=%s\npkgver=%s\npkgrel=%s\n' "$name" "$version" "$revision"
  printf '_commit=%s\n_release=%s%s\n\n' "$commit" "$version" "$extra"

  printf 'sha256sums=(\n  %s\n' "$digest"
  (
    cd "$dest"
    sha256sum kernel.config panthor.dts check-dtb.sh | awk '{print "  " $1}'
  )
  printf ')\n\n'

  sed "s/@PKGBASE@/$name/g" packages/PKGBUILD.in
} > "$dest/PKGBUILD"
