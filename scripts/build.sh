#!/usr/bin/env bash
# cspell:words carch chost compresszst hostcc

set -euo pipefail

cd "$(dirname "$0")/.."

root=$PWD
series=${1:?Usage: build.sh SERIES [compile|package]}
phase=${2:-full}

if [[ $(uname -m) != aarch64 || $EUID == 0 ]]; then
  echo 'Use an unprivileged ARM64 builder.' >&2
  exit 1
fi

if [[ $phase == full ]]; then
  work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/rk-build.XXXXXXXX")
  trap 'rm -rf -- "$work"' EXIT
elif [[ ${GITHUB_ACTIONS:-} == true && ( $phase == compile || $phase == package ) &&
        ( $series == 6.1 || $series == 6.12 ) ]]; then
  # Actions keeps runner.temp between steps and cleans it at the end of the job.
  work="${RUNNER_TEMP:?}/rk-build-$series"

  if [[ $phase == compile ]]; then
    mkdir "$work"
  fi
else
  echo 'Expected a local build or a compile/package step in GitHub Actions.' >&2
  exit 1
fi

dest="$root/out/$series"

if [[ $phase != full ]]; then
  export PACKAGER='Jose Adolfo Galdamez <jose@galre.dev>'
  case ${KERNEL_COMPILER:?} in
    clang) export LLVM=1 ;;
    gcc) unset LLVM ;;
    *)
      echo 'Expected clang or gcc.' >&2
      exit 1
      ;;
  esac
fi

if [[ $phase != package ]]; then
  if [[ $phase == compile ]]; then
    read -r _ _ _ _ commit _ <<< "${RELEASE_TARGETS:?Missing verified kernel source}"
    archive="$RUNNER_TEMP/linux-rockchip-rk3588-$commit.tar.gz"
    bash scripts/recipe.sh "$series" "$work/recipe" "$archive"
    # makepkg looks for the exact source filename in SRCDEST before fetching.
    mv "$archive" "$work/recipe/"
  else
    bash scripts/recipe.sh "$series" "$work/recipe"
  fi
  mkdir -p "$root/out"
  mkdir "$dest"
fi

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

if [[ $phase == compile ]]; then
  # Wrap Kbuild's compiler without changing which LLVM binutils it finds.
  mkdir "$work/bin"
  ln -s "$(command -v ccache)" "$work/bin/$KERNEL_COMPILER"
  export PATH="$work/bin:$PATH"
  export CCACHE_BASEDIR="$work"

  mkdir -p "${CCACHE_DIR:?}"
  ccache --zero-stats

  # As in build-cross.sh, makepkg verifies and prepares the sources first.
  makepkg --config "$work/makepkg.conf" "${args[@]}" --nobuild
  (
    srcdir="$PWD/src"
    # shellcheck source=/dev/null
    source ./PKGBUILD
    cd "$srcdir"
    build
  )

  ccache --show-stats

  if ! ccache --print-stats | awk '
    $1 ~ /^(direct_cache_hit|preprocessed_cache_hit|cache_miss)$/ { calls += $2 }
    END { exit calls == 0 }
  '; then
    echo 'No cacheable compiler calls during the kernel build.' >&2
    exit 1
  fi

  exit 0
fi

if [[ $phase == package ]]; then
  args+=(--repackage)
fi

makepkg --config "$work/makepkg.conf" "${args[@]}"

# Keep the exact archive alongside all build inputs for GPLv2 source distribution.
cp linux-rockchip-rk3588-*.tar.gz "$dest/"
cp src/linux-rockchip-rk3588-*/.config "$dest/config-$series"
cp "$root/scripts/build.sh" build.sh
cp "$root/scripts/package-deb.sh" package-deb.sh

tar -czf "$dest/recipe-$series.tar.gz" PKGBUILD kernel.config panthor.dts check-dtb.sh build.sh package-deb.sh

# Read recipe metadata and locate System.map for optional/CI Debian packaging.
read -r pkgbase pkgver pkgrel _release < <(
  # shellcheck source=/dev/null
  source ./PKGBUILD
  printf '%s %s %s %s\n' "$pkgbase" "$pkgver" "$pkgrel" "${_release:-$pkgver-josegalre.$pkgrel}"
)

system_maps=(src/linux-rockchip-rk3588-*/System.map)
system_map="${system_maps[0]:-}"
deb_tag="$pkgver-$pkgrel"
deb_compiler=${KERNEL_COMPILER:-$([[ -n ${LLVM:-} ]] && echo clang || echo gcc)}
deb_maintainer=${PACKAGER:-}

if [[ -z $deb_maintainer && -f /etc/makepkg.conf ]]; then
  deb_maintainer=$(sed -n 's/^PACKAGER="\([^"]*\)"/\1/p' /etc/makepkg.conf | tail -n1)
fi

deb_maintainer=${deb_maintainer:-'Unknown Packager <packager@localhost>'}

cd "$dest"

packages=(*.pkg.tar.zst)

if (( ${#packages[@]} != 2 )); then
  echo 'Expected one kernel and one headers package.' >&2
  exit 1
fi

kernel_pkg=''
headers_pkg=''

for package in "${packages[@]}"; do
  pacman -Qp "$package"
  if [[ $phase == package ]]; then
    bsdtar -xOf "$package" .PKGINFO | grep -Fx "packager = $PACKAGER"
  fi

  bsdtar -tf "$package" > "$work/files"

  if [[ $package == *-headers-*.pkg.tar.zst ]]; then
    headers_pkg="$dest/$package"
    grep -Eq '^usr/lib/modules/[^/]+/build/Module.symvers$' "$work/files"
  else
    kernel_pkg="$dest/$package"
    grep -Eq '^usr/lib/modules/[^/]+/vmlinuz$' "$work/files"
    grep -Eq '^usr/lib/modules/[^/]+/pkgbase$' "$work/files"
    grep -Eq '/panthor\.ko\.zst$' "$work/files"
    grep -Eq '^boot/dtbs/[^/]+/rockchip/rk3588-orangepi-5-plus-panthor.dtb$' "$work/files"
  fi
done

if [[ -z $kernel_pkg || -z $headers_pkg ]]; then
  echo 'Expected both kernel and headers Arch packages.' >&2
  exit 1
fi

if [[ $phase == package ]] || command -v dpkg-deb >/dev/null; then
  bash "$root/scripts/package-deb.sh" \
    "$series" "$_release" "$deb_tag" "$pkgbase" \
    "$kernel_pkg" "$headers_pkg" "$work/recipe/$system_map" \
    "$deb_maintainer" "$deb_compiler" "$dest"

  shopt -s nullglob
  debs=(*.deb)
  shopt -u nullglob

  if (( ${#debs[@]} != 2 )); then
    echo 'Expected one Debian kernel image and one headers package.' >&2
    exit 1
  fi
else
  echo 'Skipping Debian packages: dpkg-deb unavailable.' >&2
  debs=()
fi

sha256sum -- *.pkg.tar.zst "${debs[@]}" *.tar.gz "config-$series" > "SHA256SUMS-$series"
