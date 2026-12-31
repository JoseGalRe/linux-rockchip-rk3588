#!/usr/bin/env bash
# cspell:words depmod dpkg initramfs kmod panthor postinst postrm prerm
# Repackage built Arch ARM64 kernel and headers packages into Debian/Ubuntu arm64 .deb files.

set -euo pipefail
export LC_ALL=C

usage='Usage: package-deb.sh SERIES RELEASE TAG PKGBASE KERNEL_PKG HEADERS_PKG SYSTEM_MAP MAINTAINER COMPILER DEST'

if (( $# != 10 )); then
  echo "$usage" >&2
  exit 1
fi

series=$1
release=$2
tag=$3
pkgbase=$4
kernel_pkg=$5
headers_pkg=$6
system_map=$7
maintainer=$8
compiler=$9
dest=${10}

case $series in
  6.1|6.12) ;;
  *)
    echo "Invalid series: $series" >&2
    exit 1
    ;;
esac

case $compiler in
  clang)
    hdr_recommends='clang, llvm, lld'
    compiler_note='Clang/LLVM (pass LLVM=1 when building external modules)'
    ;;
  gcc)
    hdr_recommends='gcc'
    compiler_note='GCC'
    ;;
  *)
    echo "Invalid compiler: $compiler" >&2
    exit 1
    ;;
esac

for tool in bsdtar dpkg-deb; do
  if ! command -v "$tool" >/dev/null; then
    echo "Missing required tool: $tool" >&2
    exit 1
  fi
done

for file in "$kernel_pkg" "$headers_pkg" "$system_map"; do
  if [[ ! -s $file ]]; then
    echo "Missing input file: $file" >&2
    exit 1
  fi
done

if [[ ! -d $dest ]]; then
  echo "Missing destination directory: $dest" >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

arch_kernel="$work/arch-kernel"
arch_headers="$work/arch-headers"
img="$work/image"
hdr="$work/headers"

mkdir -p "$arch_kernel" "$arch_headers"
bsdtar -xf "$kernel_pkg" -C "$arch_kernel"
bsdtar -xf "$headers_pkg" -C "$arch_headers"

dtb_rel="boot/dtbs/$pkgbase/rockchip/rk3588-orangepi-5-plus-panthor.dtb"
mod_src="$arch_kernel/usr/lib/modules/$release"
hdr_src="$arch_headers/usr/lib/modules/$release/build"

for required in \
  "$mod_src/vmlinuz" \
  "$arch_kernel/usr/share/$pkgbase/config" \
  "$arch_kernel/$dtb_rel" \
  "$hdr_src/Module.symvers"; do
  if [[ ! -s $required ]]; then
    echo "Missing expected file inside Arch packages: $required" >&2
    exit 1
  fi
done

write_copyright() {
  local target=$1

  cat > "$target" <<EOF
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: Linux (Rockchip RK3588 BSP + Stable LTS)
Source: https://github.com/JoseGalRe/linux-rockchip-rk3588

Files: *
Copyright: Linux Kernel Contributors and Rockchip Electronics Co., Ltd.
License: GPL-2.0-only
 This package is distributed under the GNU General Public License, version 2.
 On Debian and Ubuntu systems, the complete text of the GNU General Public
 License version 2 can be found in /usr/share/common-licenses/GPL-2.
 Corresponding kernel sources and build recipes are published alongside this
 package in the matching GitHub Release.
EOF
}

verify_control() {
  local file=$1

  if [[ ! -s $file ]]; then
    echo "Empty control file: $file" >&2
    exit 1
  fi

  if grep -Eq '^[[:space:]]*$' "$file"; then
    echo "Unexpected blank line in control file: $file" >&2
    exit 1
  fi

  if [[ $(tail -c1 "$file" | wc -l) != 1 ]]; then
    echo "Control file missing trailing newline: $file" >&2
    exit 1
  fi

  if ! grep -Eq '^Installed-Size: [0-9]+$' "$file"; then
    echo "Invalid Installed-Size in control file: $file" >&2
    exit 1
  fi
}

# Stage linux-image
install -d \
  "$img/boot" \
  "$img/usr/lib/modules/$release" \
  "$img/usr/lib/linux-image-$release/rockchip" \
  "$img/usr/share/doc/linux-image-$release"

install -m 644 "$mod_src/vmlinuz" "$img/boot/vmlinuz-$release"
install -m 644 "$arch_kernel/usr/share/$pkgbase/config" "$img/boot/config-$release"
install -m 644 "$system_map" "$img/boot/System.map-$release"
cp -a "$mod_src/." "$img/usr/lib/modules/$release/"
rm -f "$img/usr/lib/modules/$release/vmlinuz" "$img/usr/lib/modules/$release/pkgbase"
install -m 644 "$arch_kernel/$dtb_rel" \
  "$img/usr/lib/linux-image-$release/rockchip/rk3588-orangepi-5-plus-panthor.dtb"
write_copyright "$img/usr/share/doc/linux-image-$release/copyright"

img_size=$(du -sk "$img" | awk '{print $1}')

install -d -m 755 "$img/DEBIAN"
cat > "$img/DEBIAN/control" <<EOF
Package: linux-image-$release
Version: $tag
Architecture: arm64
Maintainer: $maintainer
Installed-Size: $img_size
Section: kernel
Priority: optional
Homepage: https://github.com/JoseGalRe/linux-rockchip-rk3588
Depends: kmod, linux-base (>= 4.3~)
Recommends: initramfs-tools | linux-initramfs-tool
Description: Linux kernel $release for Orange Pi 5 Plus (RK3588)
 Rockchip RK3588 BSP kernel with reviewed Linux Stable LTS merges, RKNPU 0.9.8,
 Panthor Mali-G610 DTB overlay, Landlock, kernel BTF and Zstd modules.
EOF
chmod 644 "$img/DEBIAN/control"
verify_control "$img/DEBIAN/control"

cat > "$img/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e

if command -v depmod >/dev/null 2>&1; then
  depmod -a "$release"
fi

if [ -d /etc/kernel/postinst.d ]; then
  DEB_MAINT_PARAMS="\$*" run-parts --report --exit-on-error \
    --arg="$release" --arg="/boot/vmlinuz-$release" /etc/kernel/postinst.d
fi
EOF

cat > "$img/DEBIAN/prerm" <<EOF
#!/bin/sh
set -e

if [ -d /etc/kernel/prerm.d ]; then
  DEB_MAINT_PARAMS="\$*" run-parts --report --exit-on-error \
    --arg="$release" --arg="/boot/vmlinuz-$release" /etc/kernel/prerm.d
fi
EOF

cat > "$img/DEBIAN/postrm" <<EOF
#!/bin/sh
set -e

if [ -d /etc/kernel/postrm.d ]; then
  DEB_MAINT_PARAMS="\$*" run-parts --report --exit-on-error \
    --arg="$release" --arg="/boot/vmlinuz-$release" /etc/kernel/postrm.d
fi
EOF

chmod 755 "$img/DEBIAN/postinst" "$img/DEBIAN/prerm" "$img/DEBIAN/postrm"
for script in "$img/DEBIAN/postinst" "$img/DEBIAN/prerm" "$img/DEBIAN/postrm"; do
  sh -n "$script"
  if [[ $(stat -c '%a' "$script") != 755 ]]; then
    echo "Expected mode 0755 on $script" >&2
    exit 1
  fi
done

if [[ $(stat -c '%a' "$img/DEBIAN") != 755 ]]; then
  echo "Expected mode 0755 on $img/DEBIAN" >&2
  exit 1
fi

# Stage linux-headers
install -d \
  "$hdr/usr/src/linux-headers-$release" \
  "$hdr/usr/lib/modules/$release" \
  "$hdr/usr/share/doc/linux-headers-$release"

cp -a "$hdr_src/." "$hdr/usr/src/linux-headers-$release/"
ln -s "/usr/src/linux-headers-$release" "$hdr/usr/lib/modules/$release/build"
write_copyright "$hdr/usr/share/doc/linux-headers-$release/copyright"

hdr_size=$(du -sk "$hdr" | awk '{print $1}')

install -d -m 755 "$hdr/DEBIAN"
cat > "$hdr/DEBIAN/control" <<EOF
Package: linux-headers-$release
Version: $tag
Architecture: arm64
Maintainer: $maintainer
Installed-Size: $hdr_size
Section: kernel
Priority: optional
Homepage: https://github.com/JoseGalRe/linux-rockchip-rk3588
Depends: make
Recommends: $hdr_recommends
Description: Linux kernel headers for $release on Orange Pi 5 Plus (RK3588)
 External module build files for linux-image-$release.
 Built with $compiler_note.
EOF
chmod 644 "$hdr/DEBIAN/control"
verify_control "$hdr/DEBIAN/control"

if [[ $(stat -c '%a' "$hdr/DEBIAN") != 755 ]]; then
  echo "Expected mode 0755 on $hdr/DEBIAN" >&2
  exit 1
fi

img_deb="$dest/linux-image-${release}_${tag}_arm64.deb"
hdr_deb="$dest/linux-headers-${release}_${tag}_arm64.deb"

dpkg-deb --root-owner-group -Zxz --build "$img" "$img_deb"
dpkg-deb --root-owner-group -Zxz --build "$hdr" "$hdr_deb"

# Verify built .deb metadata and contents
dpkg-deb --info "$img_deb" > "$work/img.info"
dpkg-deb --contents "$img_deb" > "$work/img.contents"
grep -Eq "^[[:space:]]*Package: linux-image-$release$" "$work/img.info"
grep -Eq "^[[:space:]]*Version: $tag$" "$work/img.info"
grep -Eq '^[[:space:]]*Architecture: arm64$' "$work/img.info"
grep -Fq "./boot/vmlinuz-$release" "$work/img.contents"
grep -Fq "./boot/config-$release" "$work/img.contents"
grep -Fq "./boot/System.map-$release" "$work/img.contents"
grep -Fq "./usr/lib/linux-image-$release/rockchip/rk3588-orangepi-5-plus-panthor.dtb" "$work/img.contents"
grep -Eq '/panthor\.ko\.zst$' "$work/img.contents"

if grep -Eq "\./usr/lib/modules/$release/(vmlinuz|pkgbase)$" "$work/img.contents"; then
  echo "Unexpected Arch-only files in $img_deb" >&2
  exit 1
fi

dpkg-deb --info "$hdr_deb" > "$work/hdr.info"
dpkg-deb --contents "$hdr_deb" > "$work/hdr.contents"
grep -Eq "^[[:space:]]*Package: linux-headers-$release$" "$work/hdr.info"
grep -Eq "^[[:space:]]*Version: $tag$" "$work/hdr.info"
grep -Eq '^[[:space:]]*Architecture: arm64$' "$work/hdr.info"
grep -Fq "./usr/src/linux-headers-$release/Module.symvers" "$work/hdr.contents"
grep -Fq "./usr/lib/modules/$release/build -> /usr/src/linux-headers-$release" "$work/hdr.contents"
