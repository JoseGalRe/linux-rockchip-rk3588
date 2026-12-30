#!/usr/bin/env bash
# cspell:words nostdinc iinclude iarch fdtoverlay fdtput
# Verify the pinned tarballs and compile the two board descriptions without building Linux.

set -euo pipefail

archives=$(realpath "${1:?Usage: check-sources.sh DIRECTORY_WITH_SERIES.tar.gz}")
cd "$(dirname "$0")/.."

root=$PWD
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

failed=0

while read -r series upstream name version pin _; do
  if [[ -z $series || $series == \#* ]]; then
    continue
  fi

  echo "Testing $name $version ($upstream)"

  archive="$archives/$series.tar.gz"
  dest="$work/$series"

  if ! bash scripts/recipe.sh "$series" "$dest" "$archive"; then
    failed=1
    continue
  fi

  (
    cd "$dest"

    tree=linux-rockchip-rk3588-$pin
    ln -s "$archive" "$tree.tar.gz"

    # Source verification also runs on x86-64; the packages remain aarch64-only.
    makepkg --verifysource --nodeps --ignorearch

    bsdtar -xf "$archive" --strip-components 1 \
      "$tree/arch/arm64/boot/dts/rockchip" \
      "$tree/include/dt-bindings" "$tree/include/uapi/linux/input-event-codes.h"

    gcc -E -nostdinc -Iinclude -Iarch/arm64/boot/dts -undef -D__DTS__ -x assembler-with-cpp \
      arch/arm64/boot/dts/rockchip/rk3588-orangepi-5-plus.dts -o board.pp

    dtc -q -@ -I dts -O dtb -o stock.dtb board.pp
    dtc -@ -I dts -O dtb -o panthor.dtbo panthor.dts
    fdtoverlay -i stock.dtb -o board.dtb panthor.dtbo
    bash "$root/scripts/check-dtb.sh" board.dtb

    cp board.dtb dual-gpu.dtb
    fdtput -t s dual-gpu.dtb /gpu@fb000000 status okay

    cp board.dtb wrong-supply.dtb
    fdtput -t x wrong-supply.dtb /gpu-panthor@fb000000 mali-supply 0

    for invalid in stock.dtb dual-gpu.dtb wrong-supply.dtb; do
      if bash "$root/scripts/check-dtb.sh" "$invalid" 2>/dev/null; then
        echo "$invalid unexpectedly passed the Panthor check." >&2
        exit 1
      fi
    done
  )
done < packages/targets

exit "$failed"
