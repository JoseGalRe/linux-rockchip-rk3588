#!/usr/bin/env bash
# Fast checks: no network, credentials or kernel execution.

set -euo pipefail

cd "$(dirname "$0")/.."

# Offline fixtures supply their own pins, independent of the selected Actions build.
unset RELEASE_TARGETS LLVM

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

system_path=$PATH

for script in scripts/*.sh tests/*.sh tests/fixtures/*.sh; do
  bash -n "$script"
done

# Each run step must delegate to a checked-in Bash entry point.
invocation='^run: bash ((scripts|tests)/[a-z-]+\.sh)( "[a-zA-Z0-9_$/.-]+")*$'

for workflow in .github/workflows/*.yml; do
  while read -r line; do
    line=${line#- }

    if [[ $line != run:* ]]; then
      continue
    fi

    if [[ ! $line =~ $invocation || ! -f ${BASH_REMATCH[1]} ]]; then
      echo "Invalid script invocation in $workflow: $line" >&2
      exit 1
    fi
  done < "$workflow"
done

bash tests/check-release.sh
bash tests/check-cache-cleanup.sh
bash tests/check-warnings.sh

for compiler in gcc clang; do
  if ! KERNEL_COMPILER=$compiler bash tests/check-build.sh > "$tmp/build.log" 2>&1; then
    cat "$tmp/build.log" >&2
    exit 1
  fi

  tail -n 1 "$tmp/build.log"
done

if bash scripts/build-cross.sh 6.12 --unknown 2>"$tmp/error"; then
  echo 'Unexpected cross-build mode accepted' >&2
  exit 1
fi

grep -Fq 'Usage: build-cross.sh' "$tmp/error"

if JOBS=0 bash scripts/build-cross.sh 6.12 2>"$tmp/error"; then
  echo 'Invalid parallelism accepted' >&2
  exit 1
fi

grep -Fq 'JOBS must be a positive integer' "$tmp/error"

# Run a single synthetic series without contacting GitHub or changing any refs.
mkdir -p "$tmp/upstream"/{scripts,packages}
cp scripts/upstream.sh "$tmp/upstream/scripts/"

(
  cd "$tmp/upstream"
  export GITHUB_STEP_SUMMARY="$PWD/summary"

  printf '%s\n' '6.1 vendor linux-test 6.1.1 fork-sha digest' > packages/targets

  cat > git <<'EOF'
#!/usr/bin/env bash
case $4 in
  refs/heads/6.1.y) echo fork-sha ;;
  refs/heads/vendor) echo vendor-sha ;;
  *) exit 1 ;;
esac
EOF

  cat > curl <<'EOF'
#!/usr/bin/env bash
if [[ ${!#} != */compare/fork-sha...vendor-sha\?per_page=1 ]]; then
  exit 1
fi

echo "${comparison:?}"
EOF

  chmod +x git curl
  export PATH="$PWD:$system_path"

  comparison='{"ahead_by":0,"behind_by":2}' bash scripts/upstream.sh > output
  cmp output summary
  grep -Fq 'includes all commits' output

  if grep -Eq '::(warning|notice)::' output; then
    echo 'Unexpected drift for a pinned fork ahead of Armbian' >&2
    exit 1
  fi

  comparison='{"ahead_by":3,"behind_by":2}' bash scripts/upstream.sh > output
  grep -Fq '::warning::6.1.y is missing 3 commit' output

  if comparison='{}' bash scripts/upstream.sh >/dev/null 2>&1; then
    echo 'Unexpected success with incomplete upstream comparison' >&2
    exit 1
  fi
)

# Exercise the pinned Makefile lookup without downloading a kernel.
mkdir -p "$tmp/recipes/scripts"
cp scripts/{recipe,kernel-version,check-dtb}.sh "$tmp/recipes/scripts/"
cp -R packages configs "$tmp/recipes/"

cd "$tmp/recipes"
export PATH="$PWD:$system_path"

cat > curl <<'EOF'
#!/usr/bin/env bash
set -eu

if [[ ${!#} != "https://raw.githubusercontent.com/JoseGalRe/linux-rockchip-rk3588/$pin/Makefile" ]]; then
  exit 1
fi

cat Makefile
EOF

chmod +x curl

for series in 6.1 6.12; do
  row=$(awk -v series="$series" '$1 == series {print}' packages/targets)
  read -r _ _ _ version pin _ <<< "$row"
  export pin

  revision=12
  name=linux-josegalre-rk3588

  if [[ $series == 6.1 ]]; then
    revision=1
    name+=-legacy
  fi

  cat > Makefile <<EOF
VERSION = ${series%.*}
PATCHLEVEL = ${series#*.}
SUBLEVEL = ${version##*.}
EXTRAVERSION = -josegalre.$revision
EOF

  dest=$tmp/$series
  bash scripts/recipe.sh "$series" "$dest"
  bash -n "$dest/PKGBUILD"

  if compgen -G "$dest/*.patch" >/dev/null || grep -Eq '(^|[[:space:]])patch[[:space:]]|\.patch' "$dest/PKGBUILD"; then
    echo "Unexpected source patch in the $series recipe" >&2
    exit 1
  fi

  grep -Fq "package_$name()" "$dest/PKGBUILD"
  grep -Fq "package_$name-headers()" "$dest/PKGBUILD"
  grep -Fxq "pkgrel=$revision" "$dest/PKGBUILD"
  grep -Fxq "_release=$version-josegalre.$revision" "$dest/PKGBUILD"

  # Kconfig sees the base version. Module paths include the revision exactly once.
  (
    # shellcheck source=/dev/null
    source "$dest/PKGBUILD"
    : "${_tree:?}" "${_release:?}"

    srcdir="$dest/src"
    mkdir -p "$srcdir/$_tree"
    cp Makefile "$srcdir/$_tree/"
    cd "$srcdir/$_tree"

    cat >> Makefile <<'EOF'
KERNELVERSION = $(VERSION).$(PATCHLEVEL).$(SUBLEVEL)$(EXTRAVERSION)
KERNELRELEASE = $(KERNELVERSION)$(LOCALVERSION)

kernelversion:
	@echo "$(KERNELVERSION)"

modules_install:
	@mkdir -p "$(INSTALL_MOD_PATH)/lib/modules/$(KERNELRELEASE)"
	@echo "$(KERNELVERSION)" > "$(INSTALL_MOD_PATH)/lib/modules/$(KERNELRELEASE)/version"
EOF

    test "$(make -s kernelversion)" = "$version-josegalre.$revision"
    _install_modules "$dest/staged"
    grep -Fxq "$version" "$dest/staged/lib/modules/$version-josegalre.$revision/version"

    # Built-in objects keep DWARF5 while modules omit it via CFLAGS_MODULE/AFLAGS_MODULE=-g0.
    cat >> Makefile <<'EOF'
probe:
	@$(CC) $(KCFLAGS) -g -gdwarf-5 -c probe.c -o probe.o

probe-mod:
	@$(CC) $(KCFLAGS) -g -gdwarf-5 $(CFLAGS_MODULE) -c probe.c -o probe-mod.o

probe-asm-mod:
	@$(CC) -g -gdwarf-5 $(AFLAGS_MODULE) -c probe.S -o probe-asm-mod.o
EOF
    echo '#include "value.h"' > probe.c
    echo 'int probe = VALUE;' >> probe.c
    echo '#define VALUE 1' > value.h
    printf '.text\n.globl probe_asm\nprobe_asm:\n\tnop\n' > probe.S

    for compiler in gcc clang; do
      command -v "$compiler" >/dev/null || continue
      rm -f probe.o probe-mod.o probe-asm-mod.o
      _kbuild CC="$compiler" probe probe-mod probe-asm-mod
      if command -v readelf >/dev/null; then
        if ! readelf -SW probe.o | grep -q '\.debug_info'; then
          echo "Expected .debug_info in built-in object ($compiler)" >&2
          exit 1
        fi
        if readelf -SW probe-mod.o | grep -q '\.debug_info'; then
          echo "Unexpected .debug_info in module object ($compiler)" >&2
          exit 1
        fi
        if readelf -SW probe-asm-mod.o | grep -q '\.debug_info'; then
          echo "Unexpected .debug_info in module assembly object ($compiler)" >&2
          exit 1
        fi
      else
        echo "Skipping DWARF section checks ($compiler): readelf unavailable." >&2
      fi
    done

    # Reuse DWARF objects across source pins, but invalidate changed headers.
    if command -v ccache >/dev/null; then
      other="$srcdir/linux-rockchip-rk3588-$(printf '%040d' 2)"
      mkdir "$other"

      for compiler in gcc clang; do
        command -v "$compiler" >/dev/null || continue
        cp Makefile probe.c value.h "$other/"
        (
          export CCACHE_DIR="$tmp/dwarf-$series-$compiler" CCACHE_BASEDIR="$dest"
          export CCACHE_CONFIGPATH=/dev/null CCACHE_COMPILERCHECK=content
          export CCACHE_COMPRESSLEVEL=6
          export CCACHE_SLOPPINESS=include_file_mtime,include_file_ctime,time_macros,locale
          _kbuild CC="ccache $compiler" probe
          cd "$other"
          _kbuild CC="ccache $compiler" probe
          cmp "$srcdir/$_tree/probe.o" probe.o
          ccache --print-stats | awk '$1 ~ /^(direct|preprocessed)_cache_hit$/ {hits += $2} END {exit hits != 1}'

          echo '#define VALUE 42' > value.h
          _kbuild CC="ccache $compiler" probe
          ccache --print-stats | awk '$1 == "cache_miss" {misses = $2} END {exit misses != 2}'
        )
      done
    fi

    # A different source revision must fail before the build overrides apply.
    sed -i 's/^EXTRAVERSION.*/EXTRAVERSION = -josegalre.99/' Makefile

    if prepare > "$dest/log" 2>&1; then
      echo 'Accepted an unexpected source revision' >&2
      exit 1
    fi

    grep -Fq "Expected $_release in the source archive, got $version-josegalre.99" "$dest/log"
  )

  if command -v makepkg >/dev/null; then
    (
      cd "$dest"
      makepkg --printsrcinfo
    ) > "$dest/metadata"

    grep -Fxq "pkgbase = $name" "$dest/metadata"
    grep -Fxq "pkgname = $name" "$dest/metadata"
    grep -Fxq "pkgname = $name-headers" "$dest/metadata"
    grep -Eq "^[[:space:]]+pkgrel = $revision$" "$dest/metadata"
    grep -Eq '^[[:space:]]+depends = gcc$' "$dest/metadata"

    LLVM=1 bash scripts/recipe.sh "$series" "$dest-clang"

    (
      cd "$dest-clang"
      makepkg --printsrcinfo
    ) > "$dest-clang/metadata"

    for tool in clang llvm lld; do
      grep -Eq "^[[:space:]]+depends = $tool$" "$dest-clang/metadata"
    done

    if grep -Eq '^[[:space:]]+depends = gcc$' "$dest-clang/metadata"; then
      echo 'Clang headers unexpectedly depend on GCC.' >&2
      exit 1
    fi

    # Both series need pahole at build time only.
    for metadata in "$dest/metadata" "$dest-clang/metadata"; do
      grep -Eq '^[[:space:]]+makedepends = pahole$' "$metadata"

      if grep -Eq '^[[:space:]]+depends = pahole$' "$metadata"; then
        echo "Unexpected runtime dependency on pahole for $series" >&2
        exit 1
      fi
    done

    if [[ $(grep -c 'source = ' "$dest/metadata") != 4 ||
          $(grep -c 'sha256sums = ' "$dest/metadata") != 4 ]]; then
      echo "Unexpected source or checksum count for $series" >&2
      exit 1
    fi
  else
    echo 'Skipping ALPM metadata checks: makepkg unavailable.' >&2
  fi
done

tree="linux-rockchip-rk3588-$pin"
archive="$tmp/fixture.tar.gz"

mkdir "$tree"
cp Makefile "$tree/"
tar -czf "$archive" "$tree/Makefile"

if bash scripts/recipe.sh 6.12 "$tmp/unverified" "$archive" >"$tmp/error" 2>&1; then
  echo 'Accepted a source archive with the wrong SHA-256' >&2
  exit 1
fi

checksum=$(sha256sum "$archive" | cut -d' ' -f1)
sed -i "/^6\\.12 /s/[^ ]*$/$checksum/" packages/targets

bash scripts/recipe.sh 6.12 "$tmp/verified" "$archive"
bash scripts/recipe.sh 6.12 "$tmp/remote"
cmp "$tmp/verified/PKGBUILD" "$tmp/remote/PKGBUILD"

for extra in '' '-josegalre.0' '-josegalre.01' '-josegalre.2-rc1' '-other.3'; do
  sed -i "s/^EXTRAVERSION.*/EXTRAVERSION = $extra/" Makefile

  if bash scripts/recipe.sh 6.12 "$tmp/invalid" 2>"$tmp/error"; then
    echo "Unexpected recipe for EXTRAVERSION = $extra" >&2
    exit 1
  fi

  grep -Fq 'expected EXTRAVERSION' "$tmp/error"
done

sed -i 's/^EXTRAVERSION.*/EXTRAVERSION = -josegalre.2/; s/^SUBLEVEL.*/SUBLEVEL = 999/' Makefile

if bash scripts/recipe.sh 6.12 "$tmp/invalid" 2>"$tmp/error"; then
  echo 'Unexpected recipe for a mismatched kernel version' >&2
  exit 1
fi

grep -Fq 'does not match' "$tmp/error"

if bash scripts/recipe.sh 6.99 "$tmp/unknown" 2>/dev/null ||
   bash scripts/recipe.sh 6.1 "$tmp/6.12" 2>/dev/null; then
  echo 'Unexpected recipe for unknown series or occupied directory' >&2
  exit 1
fi

echo 'Both recipes passed.'
