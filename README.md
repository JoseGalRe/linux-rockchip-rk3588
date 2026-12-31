# Orange Pi 5 Plus · Arch Linux ARM & Debian / Ubuntu packages

This independent `main` branch holds build recipes for the RK3588. The fork's `6.12.y` and `6.1.y` branches start from the Rockchip/Armbian BSP and integrate reviewed **Linux Stable LTS** merges on top (core subsystems receive upstream LTS updates while Rockchip BSP drivers such as RKNPU, media, vendor Wi-Fi and SoC glue remain vendor code). No kernel checkout is needed to work on packaging.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/architecture-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/architecture-light.svg" />
    <img src="docs/assets/architecture-dark.svg" width="100%" alt="linux-rockchip-rk3588 architecture: Linux Stable LTS and Rockchip BSP sources flow through LLVM 23 builds with ccache, vmlinux BTF, -g0 Zstd modules, and automated verification gates into immutable GitHub Releases for Arch Linux ARM on the Orange Pi 5 Plus" />
  </picture>
</p>

| Series | Version | Package | Purpose |
| --- | --- | --- | --- |
| `6.12.y` | `6.12.124` | `linux-josegalre-rk3588` | First candidate for hardware testing |
| `6.1.y` | `6.1.197` | `linux-josegalre-rk3588-legacy` | Older Rockchip BSP line |

Kernel fixes belong in `6.1.y` and `6.12.y`. The recipes build the pinned source trees unchanged apart from Kconfig and generate the Panthor DTB with the local overlay. [patches/](patches/) is a historical record only; builds, source checks and release archives do not consume those files. GitHub Actions releases publish both Arch Linux ARM (`.pkg.tar.zst`) and Debian / Ubuntu (`arm64` `.deb`) kernel and headers packages from the same compilation.

## Installation

Always verify `SHA256SUMS-<series>` before installing and keep a working fallback kernel, boot entry and recovery medium. Follow [docs/device.md](docs/device.md#manual-installation) for full pre-install, bootloader and post-boot hardware checks.

### Arch Linux ARM

Download the kernel, matching `-headers` package and `SHA256SUMS-<series>` from [GitHub Releases](https://github.com/JoseGalRe/linux-rockchip-rk3588/releases), verify the hashes and install in one transaction:

```bash
series=6.12
tag=6.12.124-2
pkg=linux-josegalre-rk3588
base="https://github.com/JoseGalRe/linux-rockchip-rk3588/releases/download/$tag"

curl -fLO "$base/SHA256SUMS-$series"
curl -fLO "$base/$pkg-$tag-aarch64.pkg.tar.zst"
curl -fLO "$base/$pkg-headers-$tag-aarch64.pkg.tar.zst"
sha256sum --check --strict --ignore-missing "SHA256SUMS-$series"

sudo pacman -U "./$pkg-$tag-aarch64.pkg.tar.zst" "./$pkg-headers-$tag-aarch64.pkg.tar.zst"
```

Use `series=6.1`, `tag=6.1.197-2` and `pkg=linux-josegalre-rk3588-legacy` for the `6.1.y` series. See [Manual installation with `pacman -U`](docs/device.md#manual-installation) for boot verification and external module notes (`LLVM=1` for Clang-built headers).

### Debian / Ubuntu

Download the matching `arm64` `.deb` packages (`linux-image-*` and `linux-headers-*`) and `SHA256SUMS-<series>` from the same release, verify checksums and install with `apt`:

```bash
series=6.12
tag=6.12.124-2
release=6.12.124-josegalre.2
base="https://github.com/JoseGalRe/linux-rockchip-rk3588/releases/download/$tag"

curl -fLO "$base/SHA256SUMS-$series"
curl -fLO "$base/linux-image-${release}_${tag}_arm64.deb"
curl -fLO "$base/linux-headers-${release}_${tag}_arm64.deb"
sha256sum --check --strict --ignore-missing "SHA256SUMS-$series"

sudo apt install "./linux-image-${release}_${tag}_arm64.deb" "./linux-headers-${release}_${tag}_arm64.deb"
```

The merged Panthor DTB is installed at `/usr/lib/linux-image-<release>/rockchip/rk3588-orangepi-5-plus-panthor.dtb`. See [Manual installation on Debian / Ubuntu](docs/device.md#manual-installation-on-debian--ubuntu) for full steps.

## Optional UEFI boot (EDK2)

Both `6.12` and `6.1` kernels include `CONFIG_EFI=y`, `CONFIG_EFI_STUB=y` and `CONFIG_EFIVAR_FS=y`, so they can boot either via the board's existing U-Boot (`extlinux.conf`) or via optional [edk2-rk3588](https://github.com/edk2-porting/edk2-rk3588) UEFI firmware flashed to SPI NOR (`/dev/mtd0`) with `systemd-boot` or GRUB.
When using EDK2 on the Orange Pi 5 Plus, set **Config Table Mode** to `Device Tree` and **Compatibility Mode** to `Vendor` in the UEFI menu, and keep eMMC/SPI backups before flashing.
Read [docs/uefi-edk2.md](docs/uefi-edk2.md) for the complete SPI inspection, backup, flashing, boot loader setup, verified hardware behavior and 3-level recovery guide.

## Kernel configuration and defaults

`configs/<series>.config` is the Armbian baseline. The generated `PKGBUILD` copies it into the kernel tree as `.config`, applies project settings in `prepare()` and runs `make olddefconfig` with the selected compiler. Kconfig resolves dependencies and toolchain capabilities; inspect the resulting `config-<series>` artifact to see what was built.

- **CPU scaling and scheduling**: Both series default to `schedutil` and keep `ondemand` built in (userspace can override the governor after boot). Dynamic preemption (`PREEMPT_DYNAMIC`) is enabled with `PREEMPT_VOLUNTARY` as the default. On `6.12`, `SCHED_CLASS_EXT` (`sched_ext`) is enabled.
- **Memory and swap**: Multi-Gen LRU (`LRU_GEN_ENABLED`) and on-demand Transparent Huge Pages (`TRANSPARENT_HUGEPAGE_MADVISE`) are enabled on both series. `CONFIG_ZSWAP` stays built in with `ZSWAP_DEFAULT_ON` disabled and `zsmalloc` as its default zpool (pass `zswap.enabled=1` to opt in without conflicting with ZRAM).
- **Hardening**: Landlock, seccomp, slab freelist hardening and randomization, hardened usercopy, `FORTIFY_SOURCE` and default kernel stack offset randomization (`RANDOMIZE_KSTACK_OFFSET_DEFAULT`) are enabled on both series. Separate kmalloc buckets (`SLAB_BUCKETS`) remain disabled on `6.12`.
- **Hardware and vendor fixes**: The Rockchip PCIe driver handles the Orange Pi 5 Plus ports on both series; the generic DesignWare platform host driver (`PCIE_DW_PLAT_HOST`) expects a `dbi` resource where the board exposes `pcie-dbi`, so the recipe disables it while keeping the shared DesignWare host code. Both pins include RKNPU 0.9.8, Panthor, and the devfreq resume and DRM exec fixes; `6.12` also updates RKNPU IOMMU domain switching and failed job handling. See the [changelog](CHANGELOG.md) for RKLLM test results and the known eMMC warning.
- **DWARF 5, BTF and module compression**: Both series require `pahole` 1.21 or newer, including for DTB-only configuration. Kbuild converts DWARF 5 into kernel BTF for BPF programs such as systemd's `RestrictFileSystems=`. After boot, check that `/sys/kernel/btf/vmlinux` is nonempty and review the journal for `bpf-restrict-fs` errors. In-tree modules are built with `CFLAGS_MODULE=-g0` and `AFLAGS_MODULE=-g0` so `vmlinux` retains full DWARF 5 and BTF while modules omit `.debug_*` sections, and installed modules are compressed with Zstandard (`.ko.zst`; `MODULE_DECOMPRESS` stays off on `6.12` so `kmod` handles decompression in userspace). Module BTF stays disabled, so building external modules with `-headers` does not require `pahole` and is unaffected by the module debug-info override.

Use LLVM 23 to match the default build toolchain.

## Kernel and package versions

Set `EXTRAVERSION = -josegalre.N` in the kernel's top-level `Makefile` and commit the change manually on the corresponding kernel branch. Use a positive decimal integer without leading zeros. For example, `-josegalre.1` on Linux 6.12.81 gives:

- Kernel release and module directory: `6.12.81-josegalre.1`
- Arch package version and release tag: `6.12.81-1` (`pkgver=6.12.81`, `pkgrel=1`)
- Package files: `linux-josegalre-rk3588-6.12.81-1-aarch64.pkg.tar.zst` and `linux-image-6.12.81-josegalre.1_6.12.81-1_arm64.deb`

`recipe.sh` reads the Makefile from a SHA-256-verified archive in `.work/sources/` or an explicit third argument. With no local archive it fetches only the Makefile from the pinned fork commit on `raw.githubusercontent.com`. The base version must match the selected target, and empty or malformed revisions stop recipe generation. During a build, `makepkg` verifies the full archive and `prepare()` checks `make kernelversion`. `CONFIG_LOCALVERSION` stays empty and automatic suffixes are disabled.

After that check, the recipe passes an empty `EXTRAVERSION` and the same suffix as `LOCALVERSION` on the Kbuild command line. This keeps the version comment in `include/generated/autoconf.h` stable across package revisions so `ccache` can reuse unchanged objects directly. The kernel release, module directory and `vermagic` retain the full suffix. Objects that embed the release still need rebuilding, and the source Makefile remains unchanged (including in the headers package).

## Local builds

Always run builds as an **unprivileged user**. Keep shell logic in `scripts/` or `tests/` and call the scripts from workflow `run` steps.

### Offline recipe and source checks

The fast checks work on x86-64 and require GNU Make and `jq` (`makepkg` enables ALPM metadata checks):

```bash
bash tests/check.sh
bash scripts/upstream.sh
bash scripts/recipe.sh 6.1 .work/recipe-6.1
```

`recipe.sh` requires an empty destination. `tests/check.sh` exercises valid and invalid revisions, module debug-info stripping (`-g0`), `.deb` packaging, release verification and `ccache` behavior offline. To verify actual pinned tarballs (`6.1.tar.gz` and `6.12.tar.gz` in one directory) without compiling Linux, run:

```bash
bash tests/check-sources.sh /path/to/archives
```

It requires `makepkg`, `bsdtar`, `gcc` and the device tree tools (`dtc`, `fdtoverlay`, `fdtget`, `fdtput`), and verifies hashes, package inputs, kernel versions and both merged Panthor DTBs.

### Prerequisites on Arch Linux / Omarchy

Install the kernel build tools, ALPM packaging utilities and LLVM toolchain:

```bash
sudo pacman -S --needed \
  base-devel bc bison cpio dtc flex git kmod libelf openssl \
  pahole perl python zstd ccache clang llvm lld
```

- On **x86-64** (Arch Linux / Omarchy): use `scripts/build-cross.sh` and `scripts/package-cross.sh` below (`LLVM=1` uses `clang`, `llvm` utilities and `ld.lld` to cross-compile and link ARM64 without needing GNU cross-binutils).
- On **native ARM64 (Arch Linux ARM)**: the same packages support `scripts/build.sh` with normal ALPM dependency resolution.

### Prerequisites on Debian / Ubuntu

Install the base packaging and kernel build tools (Debian / Ubuntu 24.04 Noble example, matching [scripts/prepare-runner.sh](scripts/prepare-runner.sh)):

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  bc bison build-essential ccache cpio curl device-tree-compiler fakeroot file flex git \
  kmod libarchive-tools libelf-dev libssl-dev makepkg openssl pacman-package-manager \
  pahole perl python3 rsync xz-utils zstd
```

Choose a compiler toolchain:

- **LLVM 23 (recommended, matches default CI builds)**: add the [apt.llvm.org](https://apt.llvm.org/) Noble LLVM 23 repository (see [scripts/prepare-runner.sh](scripts/prepare-runner.sh) for the pinned signing key SHA-256), install `clang-23 llvm-23 lld-23` and prepend `/usr/lib/llvm-23/bin` to `PATH`. Alternatively, install the distro `clang llvm lld` packages when testing with the system LLVM version.
- **System GCC (native ARM64 builds only)**: already provided by `build-essential`; leave `LLVM` unset when running `scripts/build.sh`.

On Debian / Ubuntu, `scripts/build.sh` passes `--nodeps` to `makepkg` because apt provides the build dependencies outside ALPM. Initialize the empty ALPM database directories once if `makepkg` has never run on the host:

```bash
sudo install -d /var/lib/pacman/local /var/lib/pacman/sync
sudo pacman -Dkq
```

### ARM64 cross-builds from x86-64

Kbuild uses `LLVM=1` and `ARCH=arm64`. The DTB-only mode also runs `prepare()` and checks the effective config and kernel release (it does not require `bc` or `zstd`). `JOBS` defaults to 4:

```bash
bash scripts/build-cross.sh 6.12 --dtb-only
JOBS=$(nproc) bash scripts/build-cross.sh 6.12
```

Use `6.1` for legacy. `makepkg` verifies the pinned source archive in `.work/sources/` on each run, and temporary build trees under `.work/` are removed on exit.

- `out/cross/6.12-dtb/` contains the effective config and merged Panthor DTB.
- `out/cross/6.12/` also contains `Image`, `Module.symvers` and `lib/modules/<kernel-release>/` (with `.ko.zst` modules). Move the previous output aside before repeating the same build.

#### Local pacman packages from cross-builds

After a full cross-build, keep the verified source archive in `.work/sources/` for the license files. Package each series independently, then verify both packages against their build outputs:

```bash
bash scripts/package-cross.sh 6.12
bash scripts/package-cross.sh 6.1
bash tests/check-packages.sh
```

Each `out/cross/packages/<series>/` contains one unsigned `aarch64` kernel package, `SHA256SUMS`, `info.txt` (`pacman -Qip`) and `files.txt` (`pacman -Qlp`). Move an existing output directory aside before repackaging. These local test packages share names and versions with native packages; keep them separate from release assets. They include host build metadata and omit headers because the cross-build tools run on the build host.

These commands never install packages or change the bootloader. Follow [device validation](docs/device.md) before testing on the board.

### Native ARM64 builds

On a prepared `aarch64` host, run from a clean `out/<series>` directory (`JOBS` defaults to 4). When `dpkg-deb` is available on the host, `scripts/build.sh` also emits matching Debian / Ubuntu `arm64` `.deb` packages alongside the Arch `.pkg.tar.zst` packages:

```bash
# Clang / LLVM (default CI toolchain)
LLVM=1 JOBS=$(nproc) bash scripts/build.sh 6.12

# GCC
JOBS=$(nproc) bash scripts/build.sh 6.12
```

Use `6.1` for legacy. Local native builds use a single `makepkg` invocation and your host's `makepkg.conf`.

## Native ARM64 packages

Select **Actions → Build kernel → Run workflow** on `main`. Choose `6.1`, `6.12` or `both`. Leave `commit_sha` blank to build the latest commit of each selected branch, or supply a full 40-character kernel commit SHA from one series' history (the workflow rejects short, missing or unrelated commits and rejects `commit_sha` with `both`). Each selected commit must have a valid `EXTRAVERSION`. The two series run independently on `ubuntu-24.04-arm`.

Select `clang` (default) for LLVM 23 or `gcc` for Ubuntu's GCC. Clang jobs install `clang-23`, `llvm-23` and `lld-23` from [apt.llvm.org](https://apt.llvm.org/) on the temporary runner. The setup script pins the signing key file's SHA-256 and restricts it to the Noble LLVM 23 repository. Patch versions can change; check the job log and `CONFIG_CC_VERSION_TEXT` in the final config for the exact version. The Clang recipe exports `LLVM=1` for configuration, compilation, packaging and the external module check.

- Leave **Publish release** unchecked (default) to build without publishing. Download `rk3588-<series>` under **Artifacts** on the run page within seven days. This mode also rebuilds versions already published.
- Check **Publish release** to [publish immutable prereleases](docs/releases.md). For an SSH-signed release, also check **Require a pre-signed SSH tag** after pushing the annotated tag and updating the pin. Otherwise Actions creates a lightweight tag. Only the publish jobs have `contents: write`.
- Each new release uses its own [changelog entry](CHANGELOG.md). Optional workflow notes override the entry for every selected series.

Manual builds and [release builds](docs/releases.md) limit `ccache` to 4.5 GB per build runner, with
`CCACHE_COMPRESSLEVEL=6` and `CCACHE_SLOPPINESS=include_file_mtime,include_file_ctime,time_macros,locale`.
Each series and compiler has separate cache keys. GitHub counts all saved archives against the
[repository cache limit](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching#usage-limits-and-eviction-policy)
and can evict older entries when they no longer fit.

After a successful build, a separate job with `actions: write` checks that GitHub lists exactly
one nonempty cache for the build key on `main`. It deletes older entries by ID for that series
and compiler only. A GCC build can also retire that series' legacy `v1` caches. Entries created
at the same time or later are preserved. Cleanup also runs on exact hits. A missing or ambiguous
replacement stops cleanup. Publication runs independently, even if cleanup fails.

When `CCACHE_BASEDIR` is set, the recipe maps the source directory to `.` in DWARF
so a different archive commit in the path does not invalidate unchanged C objects. Use the matching
kernel source root as the debugger's source directory.
Actions first requests the exact series, toolchain, recipe, config and source commit. It then tries the
same inputs across commits, followed by the same series and toolchain across recipe or config changes.
`ccache` checks each object before reuse. Only GCC can restore old `ccache-v1-` entries. To force a cold
build, delete matching `ccache-v2-` entries under **Actions → Caches**, plus old entries for that series
if using GCC. Compare cache size, cleanups and hit rates in `ccache --show-stats` across runs.

Resolve reads the selected commit's Makefile. The ARM64 build downloads the source archive once, computes its SHA-256 and checks it against `packages/targets` when the commit matches the pin. The recipe checks the archive's Makefile against the resolved version and revision. `makepkg --nobuild` reuses the same archive from `SRCDEST`, verifies it and prepares the sources.

The job runs the recipe's `build()` and saves the compiler cache under the selected source commit before `makepkg --repackage` creates the kernel and headers packages from that same tree. A failed compilation saves nothing, and an exact cache hit skips the save. A later packaging or upload failure leaves the saved cache available for retries.

Each result includes the Arch kernel and headers packages (`.pkg.tar.zst`), Debian / Ubuntu `arm64` kernel and headers packages (`linux-image-*.deb` and `linux-headers-*.deb`), effective config, pinned kernel sources, recipe with the DT overlay, and a SHA-256 manifest. `makepkg` checks the archive before extraction. The build checks Landlock, seccomp, RKNPU 0.9.8, Panthor, frequency governors, eMMC, built-in LZ4 (`CONFIG_CRYPTO_LZ4=y`), initramfs support, Zstandard module compression and hardening/memory settings, validates the merged DTB and builds an external test module with the staged headers. Actions sets and verifies `PACKAGER` for both Arch packages and validates both `.deb` packages with `dpkg-deb`.

The package supplies `vmlinuz` and `pkgbase` under `/usr/lib/modules/<kernel-release>/` for the Arch mkinitcpio hooks. It installs a merged `rk3588-orangepi-5-plus-panthor.dtb` under `/boot/dtbs/<pkgbase>/rockchip/`. It does not edit the bootloader or governors. Read [device validation](docs/device.md) before installation and [release steps](docs/releases.md) before distribution.

### Compiler and Device Tree warnings

After compilation, Actions uploads `warnings-<series>-<compiler>` for seven days. Its text report
groups diagnostics by category and file, lists new warnings and retains source locations. It stays
separate from release assets. A new warning produces an Actions annotation and does not block publication.

The [baselines](warnings/) are sorted by file and diagnostic text, without source coordinates.
Repeated occurrences count separately. Clang 23 references cover the 57 remaining Device Tree
diagnostics on `6.12.124-2` and `6.1.197-2` (zero Clang C/assembly warnings on both series). A
different compiler or major version gets a report without a comparison until a matching baseline is
reviewed.

To check a plain build log, run
`KERNEL_COMPILER=clang bash scripts/warnings.sh 6.12 build.log report.txt` from the repository root
with the build compiler on `PATH`. Review the `Normalized diagnostics` section before updating the
corresponding baseline. Keep the list sorted with `LC_ALL=C` and preserve duplicates.

## Updating local build pins

**Check upstream** runs weekly or on demand. It uses `git ls-remote` and, when the tips differ, GitHub's compare API via `curl`. It warns about Armbian commits missing from the fork. Fork-only commits are expected. A separate notice reports when the local package pin differs from the fork tip.

Review upstream changes manually, especially device trees, kernel configuration, RKNPU ABI and `devfreq`. Merge reviewed updates into the corresponding kernel branch and verify that local fixes still work. For a new build of the same base version, advance `N` past all previously distributed package revisions. After publishing the reviewed fork commit, download its archive, verify its origin and content, then update the commit, SHA-256 and any changed base version in `packages/targets`. If a GitHub-generated archive changes hash, investigate before accepting it. Keep old release assets available for reproducibility.

## Sources and licensing

- Linux: [JoseGalRe/linux-rockchip-rk3588](https://github.com/JoseGalRe/linux-rockchip-rk3588), forked from [armbian/linux-rockchip](https://github.com/armbian/linux-rockchip) with reviewed Linux Stable LTS merges on `6.12.y` and `6.1.y`. The two source tarballs carry their own `COPYING`, file licenses and syscall exception.
- Unmodified [Armbian build configs](https://github.com/armbian/build/tree/3ebc37412eb151534723b1fbf76c863e6c7d0e2b/config/kernel): `linux-rk35xx-vendor.config` → `configs/6.1.config`, `linux-rk35xx-vendor-next.config` → `configs/6.12.config`. Local Kconfig changes are in `prepare()`.
- [Panthor overlay reference](https://github.com/armbian/linux-rockchip/blob/6e485b9e802740573c04ebeece9c7a37bc8af940/arch/arm64/boot/dts/rockchip/overlay/rockchip-rk3588-panthor-gpu.dts). Compile the local overlay against each kernel's own DTB.
- Historical [devfreq fix b935dea2](https://github.com/torvalds/linux/commit/b935dea2d6f51be9a95a2da9d5680dc83382ff9d): keep the pre-suspend frequency.
- Historical [DRM exec fix 616bceae](https://github.com/torvalds/linux/commit/616bceae250d0bab7ab2cbcb0791d820434ffb71): move the retry label outside the loop condition so Clang can compile Panthor. The 6.12 tree already includes this fix.
- Packaging: [GPL-2.0-only](LICENSE). Include the complete corresponding sources and build inputs with redistributed binaries. Firmware, user-space runtimes, models and U-Boot are outside these packages.
