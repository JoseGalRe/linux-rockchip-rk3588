#!/usr/bin/env bash
# Exercise the Actions step boundary with real makepkg and ccache, without building Linux.

set -euo pipefail

cd "$(dirname "$0")/.."

export KERNEL_COMPILER=${KERNEL_COMPILER:-gcc}

for tool in bsdtar ccache fakeroot "$KERNEL_COMPILER" makepkg pacman zstd; do
  if ! command -v "$tool" >/dev/null; then
    echo "Skipping split build check: $tool unavailable."
    exit 0
  fi
done

if (( EUID == 0 )); then
  echo 'Skipping split build check: makepkg requires an unprivileged user.'
  exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

mkdir "$tmp"/{bin,scripts}
cp scripts/{build,compile,package-deb,warnings,prepare-runner,cache-key}.sh "$tmp/scripts/"
cd "$tmp"

# Only the build script needs to see an ARM64 host for this synthetic package.
uname() {
  if [[ ${1:-} == -m ]]; then
    echo aarch64
  else
    command uname "$@"
  fi
}

export -f uname

export PATH="$tmp/bin:$PATH" GITHUB_ACTIONS=true
export CCACHE_DIR="$tmp/cache" CCACHE_CONFIGPATH=/dev/null CCACHE_COMPILERCHECK=content

# Provide a lightweight dpkg-deb substitute on non-Debian hosts (e.g. Arch).
if ! command -v dpkg-deb >/dev/null; then
  cat > bin/dpkg-deb <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case ${1:-} in
  --root-owner-group)
    [[ ${2:-} == -Zxz && ${3:-} == --build && $# == 5 ]]
    dir=$4
    out=$5
    test -s "$dir/DEBIAN/control"
    [[ $(stat -c '%a' "$dir/DEBIAN") == 755 ]]
    for s in postinst prerm postrm; do
      if [[ -e $dir/DEBIAN/$s ]]; then
        [[ $(stat -c '%a' "$dir/DEBIAN/$s") == 755 ]]
      fi
    done
    bsdtar -cf "$out" -C "$dir" .
    ;;
  --info)
    bsdtar -xOf "$2" ./DEBIAN/control
    ;;
  --contents)
    bsdtar -tvf "$2" | grep -v ' \./DEBIAN'
    ;;
  *)
    echo "Unexpected dpkg-deb arguments: $*" >&2
    exit 1
    ;;
esac
EOF
  chmod +x bin/dpkg-deb
fi

# A missing or crossed job output must stop CI before provisioning the runner.
printf '#!/usr/bin/env bash\nexit 99\n' > bin/sudo
chmod +x bin/sudo

mkdir packages
printf '6.1 vendor pkg 6.1.1 %040d digest\n' 1 > packages/targets
export RUNNER_ENVIRONMENT=github-hosted SERIES=6.1

if RELEASE_TARGETS='' bash scripts/prepare-runner.sh > log 2>&1; then
  echo 'Runner accepted a local pin instead of the resolved branch tip.' >&2
  exit 1
fi

grep -Fq 'Missing resolved kernel source' log

if RELEASE_TARGETS="6.12 vendor pkg 6.12.1 $(printf '%040d' 2) digest 1" \
  bash scripts/prepare-runner.sh > log 2>&1; then
  echo 'Runner accepted the other kernel series.' >&2
  exit 1
fi

grep -Fq 'Invalid source pin for 6.1' log

# A new pin reuses the config prefix. A changed recipe still restores the
# same compiler's objects, but starts a new cache for future exact hits.
mkdir configs
touch configs/6.1.config packages/PKGBUILD.in
pin=$(printf '%040d' 1)

bash scripts/cache-key.sh "$pin" > keys
mapfile -t keys < keys

[[ ${keys[0]} == "cache_key=${keys[2]}$pin" ]]
[[ ${keys[2]} == "${keys[3]}"* && ${keys[3]} == *"-6.1-$KERNEL_COMPILER-"* ]]

if [[ $KERNEL_COMPILER == gcc ]]; then
  [[ ${keys[4]} == ccache-v1-ubuntu24-arm64-6.1- ]]
else
  [[ ${keys[4]} == END ]]
fi

echo changed > packages/PKGBUILD.in

bash scripts/cache-key.sh "$pin" > updated
mapfile -t updated < updated

[[ ${updated[0]} != "${keys[0]}" && ${updated[2]} != "${keys[2]}" && ${updated[3]} == "${keys[3]}" ]]

# Build a small split package with the same paths as the kernel and headers.
cat > scripts/recipe.sh <<'EOF'
set -eu

mkdir "$2"
cd "$2"
touch kernel.config panthor.dts check-dtb.sh
test -s "$3"

printf 'source=("%s::file:///missing/kernel.tar.gz")\n' "${3##*/}" > PKGBUILD
printf 'sha256sums=(%s)\n' "$(sha256sum "$3" | cut -d' ' -f1)" >> PKGBUILD
cat >> PKGBUILD <<'RECIPE'
pkgbase=linux-test
pkgname=(linux-test linux-test-headers)
pkgver=1
pkgrel=1
_release=1-josegalre.1
arch=(aarch64)
options=(!debug !strip)

prepare() {
  if [[ $KERNEL_COMPILER == clang ]]; then
    test "${LLVM:-}" = 1
  else
    test -z "${LLVM:-}"
  fi

  test -f linux-rockchip-rk3588-test/Makefile
  echo config > linux-rockchip-rk3588-test/.config
  echo '0000000000000000 T bpf_lsm_file_open' > linux-rockchip-rk3588-test/System.map
  echo 'int probe;' > probe.c
}

build() {
  mkdir "$srcdir/built"
  "$KERNEL_COMPILER" -c probe.c -o built/probe.o
}

package_linux-test() {
  if [[ -e $srcdir/fail-package ]]; then
    echo 'Simulated packaging failure' >&2
    return 1
  fi

  test -s "$srcdir/built/probe.o"

  local modules="$pkgdir/usr/lib/modules/$_release"
  mkdir -p "$modules/kernel/drivers/gpu/drm/panthor" \
    "$pkgdir/boot/dtbs/$pkgbase/rockchip" \
    "$pkgdir/usr/share/$pkgbase"
  echo image > "$modules/vmlinuz"
  echo "$pkgbase" > "$modules/pkgbase"
  echo mod > "$modules/kernel/drivers/gpu/drm/panthor/panthor.ko.zst"
  echo dtb > "$pkgdir/boot/dtbs/$pkgbase/rockchip/rk3588-orangepi-5-plus-panthor.dtb"
  echo config > "$pkgdir/usr/share/$pkgbase/config"
}

package_linux-test-headers() {
  if [[ $KERNEL_COMPILER == clang ]]; then
    test "${LLVM:-}" = 1
  else
    test -z "${LLVM:-}"
  fi

  install -Dm644 "$srcdir/probe.c" "$pkgdir/usr/lib/modules/$_release/build/Module.symvers"
}
RECIPE
EOF

# Only the runner's pre-fetched archive is available to makepkg.
archive="linux-rockchip-rk3588-$pin.tar.gz"

mkdir linux-rockchip-rk3588-test
touch linux-rockchip-rk3588-test/Makefile
tar -czf "$archive" linux-rockchip-rk3588-test

digest=$(sha256sum "$archive")

export RELEASE_TARGETS="6.1 vendor pkg 6.1.1 $pin ${digest%% *} 1"

# The first compile fills the cache and leaves packaging for a later step.
export RUNNER_TEMP="$tmp/first"
mkdir "$RUNNER_TEMP"
cp "$archive" "$RUNNER_TEMP/"

bash scripts/compile.sh 6.1

test -z "$(ls -A out/6.1)"
grep -Fq "0 warnings, no baseline for 6.1 $KERNEL_COMPILER" "$RUNNER_TEMP/warnings-6.1.txt"
ccache --print-stats | awk '$1 == "cache_miss" && $2 > 0 {found=1} END {exit !found}'

# Simulate cache/save followed by a packaging error, then restore in a fresh job.
mv "$CCACHE_DIR" saved
touch "$RUNNER_TEMP/rk-build-6.1/recipe/src/fail-package"

if bash scripts/build.sh 6.1 package > package.log 2>&1; then
  echo 'Unexpected success packaging the broken fixture.' >&2
  exit 1
fi

if ! grep -Fq 'Simulated packaging failure' package.log; then
  cat package.log >&2
  exit 1
fi

mv out failed
mv saved "$CCACHE_DIR"

export RUNNER_TEMP="$tmp/retry"
mkdir "$RUNNER_TEMP"
cp "$archive" "$RUNNER_TEMP/"

bash scripts/compile.sh 6.1

ccache --print-stats | awk '$1 ~ /^(direct|preprocessed)_cache_hit$/ && $2 > 0 {found=1} END {exit !found}'

# A failed build must not be hidden by tee or a successful report.
if bash scripts/compile.sh 6.1 > duplicate.log 2>&1; then
  echo 'Unexpected success reusing a populated build directory.' >&2
  exit 1
fi
grep -Fq 'rk-build-6.1' duplicate.log

# Verify the manifest and both packages after the retry.
bash scripts/build.sh 6.1 package

cd out/6.1
cmp "$archive" "$tmp/$archive"
test -s linux-image-1-josegalre.1_1-1_arm64.deb
test -s linux-headers-1-josegalre.1_1-1_arm64.deb
grep -Fq '  linux-image-1-josegalre.1_1-1_arm64.deb' SHA256SUMS-6.1
grep -Fq '  linux-headers-1-josegalre.1_1-1_arm64.deb' SHA256SUMS-6.1
sha256sum --check --strict --quiet SHA256SUMS-6.1

for package in *.pkg.tar.zst; do
  for metadata in .PKGINFO .BUILDINFO; do
    bsdtar -xOf "$package" "$metadata" | grep -Fx 'packager = Jose Adolfo Galdamez <jose@galre.dev>'
  done
done

echo "Split build and cache checks passed ($KERNEL_COMPILER)."
