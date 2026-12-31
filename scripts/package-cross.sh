#!/usr/bin/env bash
# cspell:words vermagic carch chost compresszst
# Turn an existing cross-build into a local kernel package, without host headers.

set -euo pipefail

cd "$(dirname "$0")/.."

if (( $# != 1 || EUID == 0 )); then
  echo 'Usage (unprivileged): package-cross.sh SERIES' >&2
  exit 1
fi

series=$1
root=$PWD

mkdir -p .work
work=$(mktemp -d "$root/.work/package.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

bash scripts/recipe.sh "$series" "$work/recipe"
cd "$work/recipe"

# shellcheck source=/dev/null
source ./PKGBUILD

: "${_tree:?}" "${_board:?}" "${_release:?}" "${pkgbase:?}" "${pkgver:?}" "${pkgrel:?}"

input="$root/out/cross/$series"
dest="$root/out/cross/packages/$series"
archive="$root/.work/sources/$_tree.tar.gz"
modules="$input/lib/modules/$_release"
dtb="$_board-panthor.dtb"

if [[ -e $dest || -L $dest ]]; then
  echo "Output already exists: $dest" >&2
  exit 1
fi

required=(
  "$input/Image"
  "$input/config-$series"
  "$input/$dtb"
  "$modules/modules.order"
  "$modules/modules.builtin"
  "$modules/modules.builtin.modinfo"
  "$archive"
)

for file in "${required[@]}"; do
  if [[ ! -s $file ]]; then
    echo "Missing cross-build input: $file" >&2
    exit 1
  fi
done

# Refuse stale or mixed build directories before assigning a package version.
magic=$(od -An -tx1 -j56 -N4 "$input/Image" | tr -d ' ')
vermagic=$(modinfo -F vermagic "$modules/kernel/drivers/gpu/drm/panthor/panthor.ko.zst")

if [[ $magic != 41524d64 || $vermagic != "$_release "* ]] ||
   ! grep -aFq "Linux version $_release " "$input/Image" ||
   ! grep -Fxq 'CONFIG_LOCALVERSION=""' "$input/config-$series"; then
  echo "Expected ARM64 kernel, config and Panthor for $_release" >&2
  exit 1
fi

bash check-dtb.sh "$input/$dtb"

if [[ -n $(find "$modules" ! -type f ! -type d -print -quit) ]]; then
  echo 'Unexpected link or special file in module tree.' >&2
  exit 1
fi

(
  cd "$modules"

  find kernel -type f -printf '%p\n' | LC_ALL=C sort > "$work/modules"
  LC_ALL=C sort modules.order | sed 's/$/.zst/' | diff -u - "$work/modules"
)

# Recreate just the source paths read by the native kernel package function.
mkdir -p src "$work/result"

bsdtar -xf "$archive" -C src "$_tree/COPYING" "$_tree/LICENSES/preferred/GPL-2.0" \
  "$_tree/LICENSES/exceptions/Linux-syscall-note"

install -Dm644 "$input/Image" "src/$_tree/arch/arm64/boot/Image"
cp "$input/config-$series" "src/$_tree/.config"
cp "$input/$dtb" src/
cp -a "$modules" src/modules

cat >> PKGBUILD <<'EOF'

# Cross-build: modules_install already ran. Only emit the runtime package.
pkgname=("$pkgbase")

_install_modules() {
  local target="$1/lib/modules/$_release"

  install -d "$target"
  cp -a "$srcdir/modules/"{kernel,modules.order,modules.builtin,modules.builtin.modinfo} "$target/"
}
EOF

cp /etc/makepkg.conf "$work/makepkg.conf"
cat >> "$work/makepkg.conf" <<'EOF'
CARCH=aarch64
CHOST=aarch64-linux-gnu
PKGEXT='.pkg.tar.zst'
COMPRESSZST=(zstd -c -T2 -6 -)
EOF

export PKGDEST="$work/result" SRCDEST="$PWD" BUILDDIR="$PWD"
makepkg --config "$work/makepkg.conf" --repackage --nodeps --nosign --noconfirm

cd "$work/result"

package="$pkgbase-$pkgver-$pkgrel-aarch64.pkg.tar.zst"

if [[ $(pacman -Qp "$package") != "$pkgbase $pkgver-$pkgrel" ]]; then
  echo "Unexpected package metadata: $package" >&2
  exit 1
fi

pacman -Qip "$package" > info.txt
pacman -Qlp "$package" > files.txt

bsdtar -xOf "$package" "usr/lib/modules/$_release/vmlinuz" | cmp - "$input/Image"
bsdtar -xOf "$package" "boot/dtbs/$pkgbase/rockchip/$dtb" | cmp - "$input/$dtb"

sha256sum "$package" > SHA256SUMS

mkdir -p "$root/out/cross/packages"
mv -T "$work/result" "$dest"

printf 'Unsigned test package: %s/%s\n' "$dest" "$package"
