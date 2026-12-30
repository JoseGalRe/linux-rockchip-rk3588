# Changelog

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
- [Kernel source](https://github.com/JoseGalRe/linux-rockchip-rk3588/commit/c71a0e005f5ce9c5a52d554c5cea65bb97ceb5cd).
  Hardware validation, including RKLLM inference, is pending. Keep a working boot entry and a recovery path.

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
