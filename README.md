# Orange Pi 5 Plus · Arch Linux ARM packages

This independent `main` branch holds build recipes for the RK3588. The fork's `6.12.y` and `6.1.y` branches hold Linux sources. No kernel checkout is needed to work on packaging.

| Series | Package | Purpose |
| --- | --- | --- |
| `6.12.y` | `linux-josegalre-rk3588` | First candidate for hardware testing |
| `6.1.y` | `linux-josegalre-rk3588-legacy` | Older Rockchip BSP line |

**Installing a release?** Follow [Manual installation with `pacman -U`](docs/device.md#manual-installation) for the download, checksum, package and boot checks. The guide uses the published [6.1.172-1 prerelease](https://github.com/JoseGalRe/linux-rockchip-rk3588/releases/tag/6.1.172-1).

Both native builds produce a matching `-headers` package. **Build kernel** resolves the selected kernel branches when the workflow starts. Local builds use the versions, commits and archive hashes in [packages/targets](packages/targets). These are vendor kernels; their version numbers do not imply current upstream LTS patch coverage.

Kernel fixes belong in `6.1.y` and `6.12.y`. The recipes build the pinned source trees unchanged apart from Kconfig and generate the Panthor DTB with the local overlay. [patches/](patches/) is a historical record only. Builds, source checks and release archives do not consume those files.

`configs/<series>.config` is the Armbian baseline. The generated `PKGBUILD` copies it into the kernel tree as `.config`, applies project settings and runs `make olddefconfig` with the selected compiler. Kconfig resolves dependencies and toolchain capabilities. Inspect the resulting `config-<series>` artifact to see what was built.

Both series default to `schedutil` for CPU frequency scaling and keep `ondemand` built in. Userspace can override the governor after boot. The recipe also enables slab freelist hardening and randomization, hardened usercopy and `FORTIFY_SOURCE`. Separate kmalloc buckets remain disabled on 6.12.

The Rockchip PCIe driver handles the Orange Pi 5 Plus ports on both series. The generic DesignWare platform host driver expects a `dbi` resource where the board exposes `pcie-dbi`, so the recipe disables that driver and retains the shared DesignWare host code.

Both series require `pahole` 1.21 or newer, including for DTB-only configuration. Kbuild converts DWARF 5 into kernel BTF for BPF programs such as systemd's `RestrictFileSystems=`. After boot, check that `/sys/kernel/btf/vmlinux` is nonempty and review the journal for `bpf-restrict-fs` errors. Module BTF stays disabled, so building external modules with the headers does not require `pahole`.

Both pins include the devfreq resume and DRM exec fixes. The 6.12 pin also changes how RKNPU switches IOMMU domains and handles failed job submissions. See the [changelog](CHANGELOG.md) for RKLLM test results and the known eMMC warning. Use LLVM 23 to match the default build toolchain.

## Kernel and package versions

Set `EXTRAVERSION = -josegalre.N` in the kernel's top-level `Makefile` and commit the change manually on the corresponding kernel branch. Use a positive decimal integer without leading zeros. For example, `-josegalre.1` on Linux 6.12.81 gives:

- Kernel release and module directory: `6.12.81-josegalre.1`
- Arch package version and release tag: `6.12.81-1` (`pkgver=6.12.81`, `pkgrel=1`)
- Package file: `linux-josegalre-rk3588-6.12.81-1-aarch64.pkg.tar.zst`

`recipe.sh` reads the Makefile from a SHA-256-verified archive in `.work/sources/` or an explicit third argument. With no local archive it fetches only the Makefile from the pinned fork commit on `raw.githubusercontent.com`. The base version must match the selected target. Empty or malformed revisions stop recipe generation. During a build, `makepkg` verifies the full archive and `prepare()` checks `make kernelversion`. `CONFIG_LOCALVERSION` stays empty and automatic suffixes are disabled.

After that check, the recipe passes an empty `EXTRAVERSION` and the same suffix as `LOCALVERSION`
on the Kbuild command line. This keeps the version comment in `include/generated/autoconf.h` stable
across package revisions so `ccache` can reuse unchanged objects directly. The kernel release, module
directory and `vermagic` retain the full suffix. Objects that embed the release still need rebuilding.
The source Makefile remains unchanged, including in the headers package.

## Working locally

Use Bash on Linux or WSL2. Keep shell logic in `scripts/` or `tests/` and call the scripts from workflow `run` steps. The checks work on x86-64 and require GNU Make for version checks and `jq` for GitHub comparison and release data. `makepkg` enables ALPM metadata checks. Run from the repository root:

```bash
bash tests/check.sh
bash scripts/upstream.sh
bash scripts/recipe.sh 6.1 .work/recipe-6.1
```

`recipe.sh` requires an empty destination. `tests/check.sh` uses temporary Makefiles to exercise valid and invalid revisions offline. To check the actual pins without executing the kernel build, save the two pinned source archives as `6.1.tar.gz` and `6.12.tar.gz` in one directory. Run `bash tests/check-sources.sh /path/to/archives` with `makepkg`, `bsdtar`, `gcc` and the device tree tools (`dtc`, `fdtoverlay`, `fdtget`, `fdtput`). It checks the hashes, package inputs, kernel versions and both device trees. The merged DTB must enable Panthor alone for the GPU and connect it to `vdd_gpu_s0`.

## Local ARM64 builds from x86-64

Run as an unprivileged user on Linux with `makepkg`, the kernel build requirements in [the recipe](packages/PKGBUILD.in), the device tree tools above, Clang, LLD and LLVM utilities on `PATH`. Kbuild uses `LLVM=1` and `ARCH=arm64`. The DTB-only mode also runs `prepare()` and checks the effective config and kernel release. It does not require `bc`.

```bash
bash scripts/build-cross.sh 6.12 --dtb-only
JOBS=8 bash scripts/build-cross.sh 6.12
```

Use `6.1` for legacy. `JOBS` defaults to 4. `makepkg` verifies the pinned source archive in `.work/sources/` on each run. Temporary build trees live under `.work/` and are removed on exit.

- `out/cross/6.12-dtb/` contains the effective config and merged Panthor DTB.
- `out/cross/6.12/` also contains `Image`, `Module.symvers` and `lib/modules/<kernel-release>/`. Move the previous output aside before repeating the same build.

### Local pacman packages

After a full cross-build, keep the verified source archive in `.work/sources/` for the license files. Use `makepkg`, `fakeroot`, `pacman`, `bsdtar`, `zstd` and `kmod` on the build host. Package each series independently, then compare both packages with their build outputs:

```bash
bash scripts/package-cross.sh 6.12
bash scripts/package-cross.sh 6.1
bash tests/check-packages.sh
```

Each `out/cross/packages/<series>/` contains one unsigned `aarch64` kernel package, `SHA256SUMS`, `info.txt` (`pacman -Qip`) and `files.txt` (`pacman -Qlp`). Move an existing output directory aside before repackaging. These local test packages share names and versions with native packages. Keep them separate from release assets. They include host build metadata and omit headers because the cross-build tools run on the build host.

These commands never install packages or change the bootloader. Follow [device validation](docs/device.md) before testing on the board.

## Native ARM64 packages

Select **Actions → Build kernel → Run workflow** on `main`. Choose `6.1`, `6.12` or `both`. Leave `commit_sha` blank to build the latest commit of each selected branch. For one series, you can supply a full 40-character kernel commit SHA from that branch's history. The workflow rejects short, missing or unrelated commits and rejects `commit_sha` with `both`. Each selected commit must have a valid `EXTRAVERSION`. The two series run independently on `ubuntu-24.04-arm`.

Select `clang` (default) for LLVM 23 or `gcc` for Ubuntu's GCC. Clang jobs install `clang-23`, `llvm-23` and `lld-23` from [apt.llvm.org](https://apt.llvm.org/) on the temporary runner. The setup script pins the signing key file's SHA-256 and restricts it to the Noble LLVM 23 repository. Patch versions can change. Check the job log and `CONFIG_CC_VERSION_TEXT` in the final config for the exact version. The Clang recipe exports `LLVM=1` for configuration, compilation, packaging and the external module check.

- Leave **Publish release** unchecked (default) to build without publishing. Download `rk3588-<series>` under **Artifacts** on the run page within seven days. This mode also rebuilds versions already published.
- Check **Publish release** to [publish immutable prereleases](docs/releases.md). For an SSH-signed release, also check **Require a pre-signed SSH tag** after pushing the annotated tag and updating the pin. Otherwise Actions creates a lightweight tag. Only the publish jobs have `contents: write`.
- Each new release uses its own [changelog entry](CHANGELOG.md). Optional workflow notes override the entry for every selected series.

Manual builds and [release builds](docs/releases.md) limit `ccache` to 4.5 GB per build runner.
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

The job runs the recipe's `build()` and saves the compiler cache under the selected source commit before `makepkg --repackage` creates the kernel and headers packages from that same tree. A failed compilation saves nothing, and an exact cache hit skips the save. A later packaging or upload failure leaves the saved cache available for retries. Local builds still use a single `makepkg` invocation.

On a prepared native aarch64 host, run `LLVM=1 bash scripts/build.sh 6.1` for Clang or `bash scripts/build.sh 6.1` with `LLVM` unset for GCC, as an unprivileged user. Use `6.12` for the newer series. The host needs the ALPM build tools and kernel build requirements in [the recipe](packages/PKGBUILD.in). The [runner setup script](scripts/prepare-runner.sh) lists Ubuntu tools and only runs on GitHub-hosted ARM64 runners. On Ubuntu the build uses apt-provided tools and skips ALPM dependency resolution. Set `JOBS` to control parallelism (default 4). Use a fresh `out/<series>` for each build.

Each result includes the kernel, headers, effective config, pinned kernel sources, recipe with the DT overlay, and a SHA-256 manifest. `makepkg` checks the archive before extraction. The build checks Landlock, seccomp, RKNPU 0.9.8, Panthor, frequency governors, eMMC, built-in LZ4 (`CONFIG_CRYPTO_LZ4=y`) and initramfs support, validates the merged DTB and builds an external test module with the staged headers. Actions sets and verifies `PACKAGER` for both packages. Local builds use your own `makepkg.conf`.

The package supplies `vmlinuz` and `pkgbase` under `/usr/lib/modules/<kernel-release>/` for the Arch mkinitcpio hooks. It installs a merged `rk3588-orangepi-5-plus-panthor.dtb` under `/boot/dtbs/<pkgbase>/rockchip/`. It does not edit the bootloader or governors. Read [device validation](docs/device.md) before installation and [release steps](docs/releases.md) before distribution.

### Compiler and Device Tree warnings

After compilation, Actions uploads `warnings-<series>-<compiler>` for seven days. Its text report
groups diagnostics by category and file, lists new warnings and retains source locations. It stays
separate from release assets. A new warning produces an Actions annotation and does not block publication.

The [baselines](warnings/) are sorted by file and diagnostic text, without source coordinates.
Repeated occurrences count separately. Clang 23 references cover `6.1.172-3` and the remaining
Broadcom prototypes and Device Tree diagnostics on 6.12. A different compiler or major version gets a
report without a comparison until a matching baseline is reviewed.

To check a plain build log, run
`KERNEL_COMPILER=clang bash scripts/warnings.sh 6.12 build.log report.txt` from the repository root
with the build compiler on `PATH`. Review the `Normalized diagnostics` section before updating the
corresponding baseline. Keep the list sorted with `LC_ALL=C` and preserve duplicates.

## Updating local build pins

**Check upstream** runs weekly or on demand. It uses `git ls-remote` and, when the tips differ, GitHub's compare API via `curl`. It warns about Armbian commits missing from the fork. Fork-only commits are expected. A separate notice reports when the local package pin differs from the fork tip.

Review upstream changes manually, especially device trees, kernel configuration, RKNPU ABI and `devfreq`. Merge reviewed updates into the corresponding kernel branch and verify that local fixes still work. For a new build of the same base version, advance `N` past all previously distributed package revisions. After publishing the reviewed fork commit, download its archive, verify its origin and content, then update the commit, SHA-256 and any changed base version in `packages/targets`. If a GitHub-generated archive changes hash, investigate before accepting it. Keep old release assets available for reproducibility.

## Sources and licensing

- Linux: [JoseGalRe/linux-rockchip-rk3588](https://github.com/JoseGalRe/linux-rockchip-rk3588), forked from [armbian/linux-rockchip](https://github.com/armbian/linux-rockchip). The two source tarballs carry their own `COPYING`, file licenses and syscall exception.
- Unmodified [Armbian build configs](https://github.com/armbian/build/tree/3ebc37412eb151534723b1fbf76c863e6c7d0e2b/config/kernel): `linux-rk35xx-vendor.config` → `configs/6.1.config`, `linux-rk35xx-vendor-next.config` → `configs/6.12.config`. Local Kconfig changes are in `prepare()`.
- [Panthor overlay reference](https://github.com/armbian/linux-rockchip/blob/6e485b9e802740573c04ebeece9c7a37bc8af940/arch/arm64/boot/dts/rockchip/overlay/rockchip-rk3588-panthor-gpu.dts). Compile the local overlay against each kernel's own DTB.
- Historical [devfreq fix b935dea2](https://github.com/torvalds/linux/commit/b935dea2d6f51be9a95a2da9d5680dc83382ff9d): keep the pre-suspend frequency.
- Historical [DRM exec fix 616bceae](https://github.com/torvalds/linux/commit/616bceae250d0bab7ab2cbcb0791d820434ffb71): move the retry label outside the loop condition so Clang can compile Panthor. The 6.12 tree already includes this fix.
- Packaging: [GPL-2.0-only](LICENSE). Include the complete corresponding sources and build inputs with redistributed binaries. Firmware, user-space runtimes, models and U-Boot are outside these packages.
