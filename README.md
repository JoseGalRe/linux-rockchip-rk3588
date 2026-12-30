# Orange Pi 5 Plus · Arch Linux ARM packages

This independent `main` branch holds build recipes for the RK3588. The fork's `6.12.y` and `6.1.y` branches hold Linux sources. No kernel checkout is needed to work on packaging.

| Series | Package | Purpose |
| --- | --- | --- |
| `6.12.y` | `linux-josegalre-rk3588` | First candidate for hardware testing |
| `6.1.y` | `linux-josegalre-rk3588-legacy` | Older Rockchip BSP line |

Both native builds produce a matching `-headers` package. Local builds and **Build Orange Pi 5 Plus packages** use the versions, commits and archive hashes in [packages/targets](packages/targets). **New release** resolves the selected kernel branches when the workflow starts. These are vendor kernels; their version numbers do not imply current upstream LTS patch coverage.

Kernel fixes belong in `6.1.y` and `6.12.y`. The recipes build the pinned source trees unchanged apart from Kconfig and generate the Panthor DTB with the local overlay. [patches/](patches/) is a historical record only. Builds, source checks and release archives do not consume those files.

**Transition:** the original Armbian pins have empty `EXTRAVERSION` values and cannot generate recipes until replaced with versioned fork commits. Both also lack the devfreq resume fix. The 6.1 pin lacks the DRM exec fix needed to compile Panthor with Clang 23. The previous locally built packages included those fixes. Keep them separate from builds of the current recipes.

## Kernel and package versions

Set `EXTRAVERSION = -josegalre.N` in the kernel's top-level `Makefile` and commit the change manually on the corresponding kernel branch. Use a positive decimal integer without leading zeros. For example, `-josegalre.1` on Linux 6.12.81 gives:

- Kernel release and module directory: `6.12.81-josegalre.1`
- Arch package version and release tag: `6.12.81-1` (`pkgver=6.12.81`, `pkgrel=1`)
- Package file: `linux-josegalre-rk3588-6.12.81-1-aarch64.pkg.tar.zst`

`recipe.sh` reads the Makefile from a SHA-256-verified archive in `.work/sources/` or an explicit third argument. With no local archive it fetches only the Makefile from the pinned fork commit on `raw.githubusercontent.com`. The base version must match the selected target. Empty or malformed revisions stop recipe generation. During a build, `makepkg` verifies the full archive and `prepare()` checks `make kernelversion`. `CONFIG_LOCALVERSION` stays empty and automatic suffixes are disabled.

## Working locally

Use Bash on Linux or WSL2. Keep shell logic in `scripts/` or `tests/` and call the scripts from workflow `run` steps. The checks work on x86-64 and require `jq` for GitHub comparison and release data. `makepkg` enables ALPM metadata checks. Run from the repository root:

```bash
bash tests/check.sh
bash scripts/upstream.sh
bash scripts/recipe.sh 6.12 .work/recipe-6.12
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

Select **Actions → Build Orange Pi 5 Plus packages → Run workflow** on `main`. Start with `6.12`. The job runs on `ubuntu-24.04-arm`, installs its toolchain on the temporary runner and uploads an artifact. A manual build has read-only repository permissions. Check the job log for disk use before expanding the configuration.

Manual builds and [release builds](docs/releases.md) use `ccache` for native compilation. Each ARM64 job restores up to 1500 MB of compiler cache for its series, toolchain, kernel config and recipe. A new source pin can reuse matching objects from the previous build. The job still runs `makepkg` and the package checks. Compare `ccache --show-stats` in the build logs across runs. To force a cold build, delete the relevant `ccache-v1-` entries under **Actions → Caches**. Local builds keep their existing toolchain settings.

On a prepared native aarch64 host, run `bash scripts/build.sh 6.12` as an unprivileged user. Use `6.1` for legacy. The host needs the ALPM build tools and kernel build requirements in [the recipe](packages/PKGBUILD.in). The [runner setup script](scripts/prepare-runner.sh) lists Ubuntu tools and only runs on GitHub-hosted ARM64 runners. On Ubuntu the build uses apt-provided tools and skips ALPM dependency resolution. Set `JOBS` to control parallelism (default 4). Use a fresh `out/<series>` for each build.

Each result includes the kernel, headers, effective config, pinned kernel sources, recipe with the DT overlay, and a SHA-256 manifest. `makepkg` checks the archive before extraction. The build checks Landlock, seccomp, RKNPU 0.9.8, Panthor, frequency governors, eMMC and initramfs support, validates the merged DTB and builds an external test module with the staged headers.

The package supplies `vmlinuz` and `pkgbase` under `/usr/lib/modules/<kernel-release>/` for the Arch mkinitcpio hooks. It installs a merged `rk3588-orangepi-5-plus-panthor.dtb` under `/boot/dtbs/<pkgbase>/rockchip/`. It does not edit the bootloader or governors. Read [device validation](docs/device.md) before installation and [release steps](docs/releases.md) before distribution.

## Publishing a kernel

Push the reviewed kernel changes, including `EXTRAVERSION`, to `6.12.y`, `6.1.y` or both. In **Actions → New release → Run workflow**, select `main`, choose `6.12`, `6.1` or `both`, and optionally add notes. Each series gets its own automatic `pkgver-pkgrel` tag and immutable prerelease with downloadable packages. No pin update on `main` is needed. See [release setup and recovery](docs/releases.md).

## Updating local and manual build pins

The weekly check uses `git ls-remote` and, when the tips differ, GitHub's compare API via `curl`. It warns about Armbian commits missing from the fork. Fork-only commits are expected. A separate notice reports when the package pin differs from the fork tip.

Review upstream changes manually, especially device trees, kernel configuration, RKNPU ABI and `devfreq`. Merge reviewed updates into the corresponding kernel branch and verify that local fixes still work. For a new build of the same base version, advance `N` past all previously distributed package revisions. After publishing the reviewed fork commit, download its archive, verify its origin and content, then update the commit, SHA-256 and any changed base version in `packages/targets`. If a GitHub-generated archive changes hash, investigate before accepting it. Keep old release assets available for reproducibility.

## Sources and licensing

- Linux: [JoseGalRe/linux-rockchip-rk3588](https://github.com/JoseGalRe/linux-rockchip-rk3588), forked from [armbian/linux-rockchip](https://github.com/armbian/linux-rockchip). The two source tarballs carry their own `COPYING`, file licenses and syscall exception.
- Unmodified [Armbian build configs](https://github.com/armbian/build/tree/3ebc37412eb151534723b1fbf76c863e6c7d0e2b/config/kernel): `linux-rk35xx-vendor.config` → `configs/6.1.config`, `linux-rk35xx-vendor-next.config` → `configs/6.12.config`. Local Kconfig changes are in `prepare()`.
- [Panthor overlay reference](https://github.com/armbian/linux-rockchip/blob/6e485b9e802740573c04ebeece9c7a37bc8af940/arch/arm64/boot/dts/rockchip/overlay/rockchip-rk3588-panthor-gpu.dts). Compile the local overlay against each kernel's own DTB.
- Historical [devfreq fix b935dea2](https://github.com/torvalds/linux/commit/b935dea2d6f51be9a95a2da9d5680dc83382ff9d): keep the pre-suspend frequency.
- Historical [DRM exec fix 616bceae](https://github.com/torvalds/linux/commit/616bceae250d0bab7ab2cbcb0791d820434ffb71): move the retry label outside the loop condition so Clang can compile Panthor. The 6.12 tree already includes this fix.
- Packaging: [GPL-2.0-only](LICENSE). Include the complete corresponding sources and build inputs with redistributed binaries. Firmware, user-space runtimes, models and U-Boot are outside these packages.
