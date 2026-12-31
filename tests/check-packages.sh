#!/usr/bin/env bash
# cspell:words kmod
# Inspect both local cross-packages without running pacman transactions or hooks.

set -euo pipefail

cd "$(dirname "$0")/.."
export LC_ALL=C

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

for series in 6.1 6.12; do
  bash scripts/recipe.sh "$series" "$work/recipe-$series"

  # shellcheck source=/dev/null
  source "$work/recipe-$series/PKGBUILD"

  : "${pkgbase:?}" "${pkgver:?}" "${pkgrel:?}" "${_release:?}" "${_board:?}"

  input="out/cross/$series"
  dir="out/cross/packages/$series"
  package="$dir/$pkgbase-$pkgver-$pkgrel-aarch64.pkg.tar.zst"
  dtb="$_board-panthor.dtb"

  if [[ ! -f $package ]]; then
    echo "Missing package for the current recipe: $package" >&2
    exit 1
  fi

  (
    cd "$dir"
    sha256sum --strict -c SHA256SUMS
  )

  if [[ $(pacman -Qp "$package") != "$pkgbase $pkgver-$pkgrel" ]]; then
    echo "Unexpected version in $package" >&2
    exit 1
  fi

  pacman -Qlp "$package" | cmp - "$dir/files.txt"

  root="$work/$series"
  mkdir "$root"
  bsdtar -xf "$package" -C "$root"
  grep -Fxq 'arch = aarch64' "$root/.PKGINFO"

  for dep in coreutils kmod initramfs; do
    grep -Fxq "depend = $dep" "$root/.PKGINFO"
  done

  modules="$root/usr/lib/modules/$_release"

  if [[ $(<"$modules/pkgbase") != "$pkgbase" || -e $root/.INSTALL ]]; then
    echo "Unexpected kernel package layout for $_release" >&2
    exit 1
  fi

  cmp "$input/Image" "$modules/vmlinuz"
  cmp "$input/config-$series" "$root/usr/share/$pkgbase/config"
  cmp "$input/$dtb" "$root/boot/dtbs/$pkgbase/rockchip/$dtb"
  bash scripts/check-dtb.sh "$root/boot/dtbs/$pkgbase/rockchip/$dtb"

  # Check the resolved board settings shipped in each package.
  config="$root/usr/share/$pkgbase/config"
  grep -Fxq 'CONFIG_DEBUG_INFO_DWARF5=y' "$config"
  grep -Fxq 'CONFIG_DEBUG_INFO_BTF=y' "$config"
  grep -Fxq '# CONFIG_DEBUG_INFO_BTF_MODULES is not set' "$config"
  grep -Fxq 'CONFIG_BPF_LSM=y' "$config"
  grep -Eq '^CONFIG_LSM="([^"]*,)?bpf(,|")' "$config"

  grep -Fxq 'CONFIG_PCIE_DW_ROCKCHIP=y' "$config"
  grep -Fxq 'CONFIG_PCIE_DW_HOST=y' "$config"
  grep -Fxq '# CONFIG_PCIE_DW_PLAT_HOST is not set' "$config"

  grep -Fxq 'CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y' "$config"
  grep -Fxq 'CONFIG_CPU_FREQ_GOV_ONDEMAND=y' "$config"

  for setting in SLAB_FREELIST_HARDENED SLAB_FREELIST_RANDOM HARDENED_USERCOPY FORTIFY_SOURCE \
    RANDOMIZE_KSTACK_OFFSET_DEFAULT \
    LRU_GEN LRU_GEN_ENABLED TRANSPARENT_HUGEPAGE TRANSPARENT_HUGEPAGE_MADVISE \
    ZSWAP ZSWAP_ZPOOL_DEFAULT_ZSMALLOC PREEMPT_DYNAMIC PREEMPT_VOLUNTARY \
    MODULE_COMPRESS_ZSTD; do
    grep -Fxq "CONFIG_$setting=y" "$config"
  done

  grep -Fxq 'CONFIG_ZSWAP_ZPOOL_DEFAULT="zsmalloc"' "$config"

  for setting in TRANSPARENT_HUGEPAGE_ALWAYS ZSWAP_DEFAULT_ON ZSWAP_ZPOOL_DEFAULT_ZBUD; do
    grep -Fxq "# CONFIG_$setting is not set" "$config"
  done

  if [[ $series == 6.12 ]]; then
    for setting in SCHED_CLASS_EXT MODULE_COMPRESS MODULE_COMPRESS_ALL; do
      grep -Fxq "CONFIG_$setting=y" "$config"
    done
    for setting in SLAB_BUCKETS MODULE_DECOMPRESS; do
      grep -Fxq "# CONFIG_$setting is not set" "$config"
    done
  else
    grep -Fxq '# CONFIG_MODULE_COMPRESS_NONE is not set' "$config"
  fi

  test -s "$modules/kernel/drivers/gpu/drm/panthor/panthor.ko.zst"

  for file in COPYING GPL-2.0 Linux-syscall-note; do
    test -s "$root/usr/share/licenses/$pkgbase/$file"
  done

  diff -qr "$input/lib/modules/$_release/kernel" "$modules/kernel"

  for file in modules.order modules.builtin modules.builtin.modinfo; do
    cmp "$input/lib/modules/$_release/$file" "$modules/$file"
  done

  if ! depmod -n -b "$root/usr" -e -E "$input/Module.symvers" "$_release" \
       2>"$work/depmod.log" >/dev/null || [[ -s $work/depmod.log ]]; then
    cat "$work/depmod.log" >&2
    exit 1
  fi

  (
    cd "$root"
    find boot usr ! -type d -print | sort
  ) > "$work/$series.files"

  printf '%s: %s modules verified\n' "$_release" "$(wc -l < "$modules/modules.order")"
done

comm -12 "$work/6.1.files" "$work/6.12.files" > "$work/conflicts"

if [[ -s $work/conflicts ]]; then
  echo 'Overlapping package paths:' >&2
  cat "$work/conflicts" >&2
  exit 1
fi

echo 'Both packages passed. No overlapping files.'
