# Changelog

## [6.12.124-2] - 2026-12-31

Arch Linux ARM and Debian / Ubuntu (`arm64`) test build of `linux-josegalre-rk3588` for the Orange Pi 5 Plus.
Kernel release: `6.12.124-josegalre.2`. Use `LLVM=1` with the matching headers.

### Kernel changes

- Map RKNPU MMIO windows directly with `devm_ioremap()` because `rknpu_mmu` register
  regions overlap them, eliminating the three `-EBUSY` resource request errors at boot.
  Release the IOMMU group if `platform_get_resource()` fails and fix the `NULL` check on
  `bw_priority_base`.
- Harden `rknpu_debugger.c` against zero-length writes (`buf[-1]` stack underflow) across
  `power`, `delayms`, `freq` and `reset`, guard optional regulator and clock reads in
  `volt`/`freq`, and check `IS_ERR_OR_NULL()` on `debugfs_create_file()`.
- Silence `-Wmissing-prototypes` inside the vendor `bcmdhd` Makefile, eliminating all 221
  remaining Clang C warnings on 6.12.

### Configuration and packaging

- Enable `LRU_GEN` / `LRU_GEN_ENABLED` (Multi-Gen LRU), `TRANSPARENT_HUGEPAGE` with
  `TRANSPARENT_HUGEPAGE_MADVISE` (`ARM64_CONTPTE` auto-enabled on 4K pages),
  `PREEMPT_DYNAMIC` defaulting to `PREEMPT_VOLUNTARY`, `RANDOMIZE_KSTACK_OFFSET_DEFAULT`,
  and `SCHED_CLASS_EXT` (`sched_ext`).
- Keep `CONFIG_ZSWAP=y` with `ZSWAP_DEFAULT_ON` disabled and `zsmalloc` as the default
  zpool (`zswap.enabled=1` opts in without conflicting with ZRAM).
- Build in-tree modules with `CFLAGS_MODULE=-g0` and `AFLAGS_MODULE=-g0` while keeping
  full DWARF 5 and BTF on `vmlinux`, and install modules compressed with Zstandard
  (`.ko.zst`; `MODULE_DECOMPRESS` stays off for userspace `kmod` decompression).
- Configure `ccache` with `CCACHE_COMPRESSLEVEL=6` and kernel-safe sloppiness settings.
- Publish matching Debian / Ubuntu `arm64` `.deb` packages (`linux-image-6.12.124-josegalre.2` and `linux-headers-6.12.124-josegalre.2`) repackaged from the same build alongside the Arch `.pkg.tar.zst` packages.

### Build and validation

The local Clang 23 / LLD 23 ARM64 build passed checks for kernel BTF (`file.f_inode` and
`bpf_lsm_file_open`), 2,277 `.ko.zst` modules (~35 MiB installed, `panthor.ko.zst` without
`.debug_info`), and the merged Panthor DTB. The build produced zero Clang C/assembly
warnings and 57 Device Tree warnings matching the updated baseline.

Hardware validation is pending. Test on a separate medium and keep a working recovery path.
Packages are unsigned; verify `SHA256SUMS-6.12` before
[manual installation](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.12.124-2/docs/device.md#manual-installation)
with `series=6.12`, `pkg=linux-josegalre-rk3588` and `tag=6.12.124-2`.

## [6.1.197-2] - 2026-12-31

Arch Linux ARM and Debian / Ubuntu (`arm64`) test build of `linux-josegalre-rk3588-legacy` for the Orange Pi 5 Plus.
Kernel release: `6.1.197-josegalre.2`. Use `LLVM=1` with the matching headers.

### Kernel changes

- Map RKNPU MMIO windows directly with `devm_ioremap()`, release the IOMMU group on
  missing memory resources, fix the `NULL` check on `bw_priority_base`, and harden
  `rknpu_debugger.c` against zero-length writes, missing optional regulator/clock pointers
  and `debugfs_create_file()` error pointers.
- Initialize `supported_status` in `drm_show_memory_stats()`, zero-initialize AK8963 ioctl
  stack buffers (`acc_buf` and `akm_platform_data`) with `-EFAULT` on incomplete copies,
  and point `radxa_display_10hd_ad001_desc.init_cmds` to `radxa_display_10hd_ad001_init_cmds`,
  eliminating the last three Clang C warnings on 6.1.

### Configuration and packaging

- Enable `LRU_GEN` / `LRU_GEN_ENABLED`, `TRANSPARENT_HUGEPAGE` with
  `TRANSPARENT_HUGEPAGE_MADVISE`, `PREEMPT_DYNAMIC` defaulting to `PREEMPT_VOLUNTARY`,
  and `RANDOMIZE_KSTACK_OFFSET_DEFAULT`.
- Keep `CONFIG_ZSWAP=y` with `ZSWAP_DEFAULT_ON` disabled and `zsmalloc` as the default
  zpool (`zswap.enabled=1` opts in without conflicting with ZRAM).
- Build in-tree modules with `CFLAGS_MODULE=-g0` and `AFLAGS_MODULE=-g0` while keeping
  full DWARF 5 and BTF on `vmlinux`, and install modules compressed with Zstandard (`.ko.zst`).
- Publish matching Debian / Ubuntu `arm64` `.deb` packages (`linux-image-6.1.197-josegalre.2` and `linux-headers-6.1.197-josegalre.2`) repackaged from the same build alongside the Arch `.pkg.tar.zst` packages.

### Build and validation

The local Clang 23 / LLD 23 ARM64 build passed checks for kernel BTF (`file.f_inode` and
`bpf_lsm_file_open`), 2,283 `.ko.zst` modules (~34 MiB installed, `panthor.ko.zst` without
`.debug_info`), and the merged Panthor DTB. The three fixed 6.1.y objects compiled with
zero warnings and zero errors, leaving 57 Device Tree warnings matching the updated baseline.

Hardware validation is pending. Test on a separate medium and keep a working recovery path.
Packages are unsigned; verify `SHA256SUMS-6.1` before
[manual installation](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.1.197-2/docs/device.md#manual-installation)
with `series=6.1`, `pkg=linux-josegalre-rk3588-legacy` and `tag=6.1.197-2`.

## [6.1.197-1] - 2026-12-30

Arch Linux ARM test build of `linux-josegalre-rk3588-legacy` for the Orange Pi 5 Plus.
Kernel release: `6.1.197-josegalre.1`. Use `LLVM=1` with the matching headers.

### Kernel changes

- Merge Armbian's Rockchip `rk-6.1-rkr7.2` updates and Linux Stable 6.1.197. Adapt the
  BSP drivers to the updated GPIO, storage, graphics and wireless interfaces.
- Keep RKNPU domain references balanced on failed job submissions and handle register
  mapping failures. Successful domain switches now use dynamic debug. Errors and timeouts
  remain visible. See the [RKLLM continuity check](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.1.197-1/docs/device.md#rknpu-domain-continuity).
- Validate Broadcom keep-alive packets, Realtek Bluetooth configuration records and FUXI
  interrupt configuration. Fix AK09911 and AK09918 ioctl responses, Focaltech chip selection
  and IT6621 cleanup.
- Linux Stable removed the classic NTFS driver. The `ntfs3` module remains available.

### Build and validation

The CPU governor now defaults to `schedutil`; `ondemand` remains built in. The recipe selects
the Rockchip PCIe host driver and enables slab freelist hardening and randomization, hardened
usercopy, `FORTIFY_SOURCE` and kernel BTF. Module BTF stays disabled.

The local Clang 23 ARM64 build passed checks for kernel BTF, 2,283 modules and an external
module. The Panthor DTB matched `6.1.172-3` byte for byte. The build produced three compiler
warnings and 57 Device Tree warnings, all present in the previous baseline.

Hardware validation is pending. Check boot, eMMC, NVMe, Ethernet, GPU and NPU on a separate
test medium. Keep a working recovery path. Packages are unsigned; verify `SHA256SUMS-6.1`
before [manual installation](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.1.197-1/docs/device.md#manual-installation)
with `series=6.1`, `pkg=linux-josegalre-rk3588-legacy` and `tag=6.1.197-1`.

## [6.12.124-1] - 2026-12-30

Arch Linux ARM test build of `linux-josegalre-rk3588` for the Orange Pi 5 Plus.
Kernel release: `6.12.124-josegalre.1`. Use `LLVM=1` with the matching headers.

### Kernel changes

- Merge Linux Stable 6.12.124 into the Rockchip 6.12.81 tree. Adapt the Rockchip display,
  reset, power management and networking drivers to the updated kernel interfaces.
- Release the GIC ITS page if the interrupt translation table pool cannot grow. Disable the
  eMMC bus clock if the controller fails to allocate its private data during probe.
- Move successful RKNPU IOMMU switches to dynamic debug. Failures and timeouts remain visible.
  Use the [domain continuity check](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.12.124-1/docs/device.md#rknpu-domain-continuity)
  to trace a single RKLLM workload.

### Build and validation

The local Clang 23 ARM64 build passed checks for kernel BTF, 2,277 modules and an external
module. The Panthor DTB matched `6.12.81-3` byte for byte. The 221 Broadcom prototype warnings
and 57 Device Tree warnings matched the previous baseline. Hardware validation is pending.

Cached 6.12 builds now use a relative DWARF source root so unchanged C objects can be reused
across source commits. Use the matching source tree as the debugger's working directory.

Packages are unsigned. Verify `SHA256SUMS-6.12` before installation. An upgrade can replace
the previous kernel's boot files and modules. Test on a separate medium and keep a working
recovery path. See [manual installation](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.12.124-1/docs/device.md#manual-installation)
with `series=6.12`, `pkg=linux-josegalre-rk3588` and `tag=6.12.124-1`.

## [6.12.81-3] - 2026-12-30

Arch Linux ARM test build of `linux-josegalre-rk3588` for the Orange Pi 5 Plus.
Kernel release: `6.12.81-josegalre.3`. Use `LLVM=1` with the matching headers.

### Kernel fixes

- Initialize AK09911 and AK09918 ioctl responses so unused fields cannot expose stack data.
  Return `-EFAULT` when a copy to userspace is incomplete.
- Stop Motorcomm FUXI from writing PCI configuration at offset zero when MSI or MSI-X is absent,
  or using invalid flags after a failed read. Preserve interrupt acknowledgements.
- Use the matching Focaltech controller ID. The previous code required a second table entry
  and skipped identification with the single supported entry. Reject unknown IDs.
- Match the IT6621 cleanup callback to the device resource API to avoid an incompatible call.
- Reject truncated Realtek Bluetooth configuration entries and oversized merged configurations
  before copying them. Bound Broadcom Wi-Fi keep-alive packets and formatted replies to their
  buffers. Use flexible arrays so `FORTIFY_SOURCE` can check variable-length storage correctly.
- Remove unused state in Rockchip DRM, FUXI and host tools to make new diagnostics easier to spot.

### Build and validation

The local ARM64 build eliminated 44 Clang diagnostics, including both `FORTIFY_SOURCE` warnings.
It retained 221 Broadcom prototype warnings and 57 Device Tree warnings. The Panthor DTB matched
`6.12.81-2` byte for byte. Kernel BTF, 2,278 modules and an external module built against the
headers passed local checks. Hardware validation of this revision is pending.

Actions now publishes a separate warnings report and allows up to 3 GB of compiler cache for 6.12.

Packages are unsigned. Verify `SHA256SUMS-6.12` before installation and keep a working boot entry
and a recovery path. See [manual installation](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.12.81-3/docs/device.md#manual-installation)
with `series=6.12`, `pkg=linux-josegalre-rk3588` and `tag=6.12.81-3`.

## [6.12.81-2] - 2026-12-30

Arch Linux ARM test build of `linux-josegalre-rk3588` for the Orange Pi 5 Plus.
Kernel release: `6.12.81-josegalre.2`. Use `LLVM=1` with the matching headers.

### Kernel fixes

- Skip the RK3588 eMMC power-domain request when the controller has no attached or declared domain.
- Handle a failed fallback mapping of RKNPU registers and release the IOMMU group on error.
- Use the Rockchip PCIe host driver and check the optional PTM interrupt before starting the
  probe thread. Defer initialization when the interrupt provider is not ready.
- Avoid duplicate CPUFreq diagnostics while waiting for clocks and regulators.
- Register the Rockchip GT9XX driver as `Goodix-TS-GT9XX` so both Goodix drivers can coexist.
  The I²C device IDs and Device Tree bindings are unchanged.

### Configuration

- Use `schedutil` as the default CPU governor. `ondemand` remains available.
- Enable slab freelist hardening and randomization, hardened usercopy and `FORTIFY_SOURCE`.
- Include BTF in the kernel for eBPF programs such as systemd's `RestrictFileSystems=`.
  Modules omit BTF. Only the kernel build requires `pahole`.

### Validation and installation

The local ARM64 build passed module and header checks. Two `FORTIFY_SOURCE` warnings remain in
the Broadcom Wi-Fi and Realtek Bluetooth drivers. Hardware validation of this revision is pending,
including boot, PCIe, eMMC, RKLLM, Panthor and systemd filesystem restrictions.

Packages are unsigned. Verify `SHA256SUMS-6.12` before installation and keep a working boot entry
and a recovery path. See [manual installation](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.12.81-2/docs/device.md#manual-installation)
with `series=6.12`, `pkg=linux-josegalre-rk3588` and `tag=6.12.81-2`.

## [6.12.81-1] - 2026-12-30

First Arch Linux ARM test build of `linux-josegalre-rk3588` for the Orange Pi 5 Plus.
Kernel release: `6.12.81-josegalre.1`.

### Kernel fixes

- Allocate RKNPU DMA domains with the NPU device to avoid the null device pointer seen during
  RKLLM buffer allocation. Initialize the IOVA allocator before attaching a new domain.
- Return the original error when RKNPU cannot acquire a domain. Rejected jobs no longer drop
  another job's domain reference or wait for completion.
- Restore the pre-suspend devfreq frequency on resume (Arun Iyengar, upstream `b935dea2d6f5`).

### Build and validation

- Build the kernel and matching headers with LLVM 23. Use `LLVM=1` for external modules.
- Include the Panthor module and device tree, built-in RKNPU and strict IOMMU DMA by default.
- An Orange Pi 5 Plus booted the [test build](https://github.com/JoseGalRe/linux-rockchip-rk3588/actions/runs/52775766956)
  from the same [kernel source](https://github.com/JoseGalRe/linux-rockchip-rk3588/commit/c71a0e005f5ce9c5a52d554c5cea65bb97ceb5cd).
  RKLLM 2.0.0 completed Qwen3.5 2B W4A8 inference with RKNPU 0.9.8. The kernel logged 1,831 IOMMU
  domain switches without an Oops. Panthor returned to 1 GHz under load after runtime suspension
  with the GPU governor set to `performance`.

### Known eMMC warning

The eMMC controller can report `failed to set PD rpm always on` at boot. Five runtime resume
cycles with HS400 and CQE passed direct-read checksum checks without I/O errors. These checks
did not cover system suspend.

Packages are unsigned. Verify `SHA256SUMS-6.12` before installation and keep a working boot entry
and a recovery path. See [manual installation](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.12.81-1/docs/device.md#manual-installation)
with `series=6.12`, `pkg=linux-josegalre-rk3588` and `tag=6.12.81-1`.

## [6.1.172-3] - 2026-12-30

Arch Linux ARM test packages for the Orange Pi 5 Plus. Kernel release: `6.1.172-josegalre.3`.

### Compiler and modules

- The kernel and modules now use Clang and LLD 23.1.8. GCC 13 remains available for manual builds.
- To build external modules, install the matching `-headers` package and pass `LLVM=1` to `make`.
  The headers depend on `make`, `clang`, `llvm` and `lld`.
- The only kernel source change since `6.1.172-2` is the release suffix. The Clang build enables
  kernel BTI and the 32-bit compatibility vDSO. LTO remains disabled. See `config-6.1` for the full
  configuration.
- This build retains the devfreq resume and DRM exec fixes, built-in LZ4 and the Panthor module.

### Sources and installation

The SSH-signed tag points to packaging commit `77e97625ddfe`. Its `packages/targets` pins
[kernel commit 9a942858be93](https://github.com/JoseGalRe/linux-rockchip-rk3588/commit/9a942858be938edf63494ed1a6603244729b9c57).
Use the attached kernel archive for the corresponding source.

Packages are unsigned. Verify `SHA256SUMS-6.1` before installation. Hardware validation is pending.
Keep a working boot entry and a recovery path. See
[manual installation](https://github.com/JoseGalRe/linux-rockchip-rk3588/blob/6.1.172-3/docs/device.md#manual-installation)
with `tag=6.1.172-3`.

## [6.1.172-2] - 2026-12-30

### Kernel fixes

- Restore the pre-suspend devfreq frequency on resume (Arun Iyengar, upstream `b935dea2d6f5`).
- Use unique DRM exec retry labels so Panthor builds with Clang (Christian König, upstream `616bceae250d`).
- Build LZ4 support into the kernel with `CONFIG_CRYPTO_LZ4=y`.

### Packaging

- Set `PACKAGER` for both GCC-built packages.
- Sign the annotated release tag with SSH and pin the kernel source in the tagged packaging commit.

## [6.1.172-1] - 2026-12-30

First Arch Linux ARM test release of `linux-josegalre-rk3588-legacy` for the Orange Pi 5 Plus.

- Build `6.1.172-josegalre.1` with GCC 13.3 and include the Panthor module and device tree.
- Publish the kernel and matching headers alongside the kernel source, build recipe, effective
  configuration, SHA-256 manifest and source revision record.
