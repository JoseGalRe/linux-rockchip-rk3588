#!/usr/bin/env bash
# cspell:words cpio kmod libalpm
# Prepare GitHub-hosted ARM64 runner for building Linux kernel and packages

set -euo pipefail

if [[ ${GITHUB_ACTIONS:-} != true || ${RUNNER_ENVIRONMENT:-} != github-hosted || $(uname -m) != aarch64 ]]; then
  echo 'Only run this installer on a GitHub-hosted ARM64 runner.' >&2
  exit 1
fi

case ${SERIES:?} in
  6.1|6.12) ;;
  *) exit 1 ;;
esac

pin=$(awk -v series="$SERIES" '$1 == series {print $5}' <<< "${RELEASE_TARGETS:?Missing resolved kernel source}")

if [[ ! $pin =~ ^[a-f0-9]{40}$ ]]; then
  echo "Invalid source pin for $SERIES." >&2
  exit 1
fi

build_packages=()
case ${KERNEL_COMPILER:?} in
  clang)
    # Pin the public key file and scope its trust to LLVM's Noble repository.
    key="${RUNNER_TEMP:?}/llvm.asc"
    curl -fsSL --retry 2 --max-time 45 https://apt.llvm.org/llvm-snapshot.gpg.key -o "$key"
    printf '%s  %s\n' 8b2a587ffd672c4687e7581dad4b2f6c1bb2ad6b480cd9771ba2ff48e0b8c75d "$key" |
      sha256sum --check --strict -
    sudo install -Dm644 "$key" /etc/apt/keyrings/llvm.asc
    echo 'deb [arch=arm64 signed-by=/etc/apt/keyrings/llvm.asc] https://apt.llvm.org/noble/ llvm-toolchain-noble-23 main' |
      sudo tee /etc/apt/sources.list.d/llvm-23.list >/dev/null
    build_packages=(clang-23 llvm-23 lld-23)
    ;;
  gcc) ;;
  *)
    echo 'Expected clang or gcc.' >&2
    exit 1
    ;;
esac

if [[ $SERIES == 6.12 ]]; then
  build_packages+=(pahole)
fi

sudo apt-get update

sudo apt-get install -y --no-install-recommends \
  bc bison build-essential ccache cpio curl device-tree-compiler fakeroot file flex git \
  kmod libarchive-tools libelf-dev libssl-dev makepkg openssl pacman-package-manager \
  perl python3 rsync xz-utils zstd "${build_packages[@]}"

if [[ $KERNEL_COMPILER == clang ]]; then
  llvm_bin=/usr/lib/llvm-23/bin
  for tool in clang clang++ ld.lld llvm-ar llvm-nm llvm-objcopy llvm-objdump llvm-readelf llvm-strip; do
    if [[ ! -x $llvm_bin/$tool ]]; then
      echo "Runner is missing $llvm_bin/$tool" >&2
      exit 1
    fi
  done
  export PATH="$llvm_bin:$PATH"
  echo "$llvm_bin" >> "${GITHUB_PATH:?}"
  ld.lld --version
fi

# Let libalpm create ALPM_DB_VERSION while the empty database is writable.
sudo install -d /var/lib/pacman/local /var/lib/pacman/sync
sudo pacman -Dkq

# Check access as the build user before makepkg needs ALPM for .BUILDINFO.
pacman -Dk

"$KERNEL_COMPILER" --version
bash scripts/cache-key.sh "$pin" >> "${GITHUB_OUTPUT:?}"

df -h .
