#!/usr/bin/env bash
# cspell:words carch chost compresszst

set -euo pipefail

cd "$(dirname "$0")/.."

root=$PWD
series=${1:?Usage: build.sh SERIES}

if [[ $(uname -m) != aarch64 || $EUID == 0 ]]; then
  echo 'Use an unprivileged ARM64 builder.' >&2
  exit 1
fi

work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/rk-build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

bash scripts/recipe.sh "$series" "$work/recipe"

dest="$root/out/$series"
mkdir -p "$root/out"
mkdir "$dest"

cd "$work/recipe"

# Ubuntu's makepkg uses the Debian architecture name and has no ALPM package database.
# The workflow installs build tools with apt; Arch builders use normal dependency checks.
args=(--nosign --noconfirm)

if grep -q '^ID=ubuntu$' /etc/os-release; then
  args+=(--nodeps)
fi

cp /etc/makepkg.conf "$work/makepkg.conf"
cat >> "$work/makepkg.conf" <<'EOF'
CARCH=aarch64
CHOST=aarch64-linux-gnu
PKGEXT='.pkg.tar.zst'
COMPRESSZST=(zstd -c -T2 -6 -)
EOF

export PKGDEST="$dest" SRCDEST="$PWD" BUILDDIR="$PWD"
makepkg --config "$work/makepkg.conf" "${args[@]}"

# Keep the exact archive alongside all build inputs for GPLv2 source distribution.
cp linux-rockchip-rk3588-*.tar.gz "$dest/"
cp src/linux-rockchip-rk3588-*/.config "$dest/config-$series"
cp "$root/scripts/build.sh" build.sh

tar -czf "$dest/recipe-$series.tar.gz" PKGBUILD kernel.config panthor.dts check-dtb.sh build.sh

cd "$dest"

packages=(*.pkg.tar.zst)

if (( ${#packages[@]} != 2 )); then
  echo 'Expected one kernel and one headers package.' >&2
  exit 1
fi

for package in "${packages[@]}"; do
  pacman -Qp "$package"
  bsdtar -tf "$package" > "$work/files"

  if [[ $package == *-headers-*.pkg.tar.zst ]]; then
    grep -Eq '^usr/lib/modules/[^/]+/build/Module.symvers$' "$work/files"
  else
    grep -Eq '^usr/lib/modules/[^/]+/vmlinuz$' "$work/files"
    grep -Eq '^usr/lib/modules/[^/]+/pkgbase$' "$work/files"
    grep -Eq '/panthor\.ko(\.(zst|xz|gz))?$' "$work/files"
    grep -Eq '^boot/dtbs/[^/]+/rockchip/rk3588-orangepi-5-plus-panthor.dtb$' "$work/files"
  fi
done

sha256sum -- *.pkg.tar.zst *.tar.gz "config-$series" > "SHA256SUMS-$series"
