# Orange Pi 5 Plus hardware gate

Use a spare boot medium for the first trial. Validate each series separately. Record the package hash, kernel release, DTB path, boot medium and test results. Never replace a known-good boot path to make room for an untested build.

## Before installing

1. Verify the board model, bootloader, actual mounts, existing package hooks and free space. Budget for the kernel, initramfs, any fallback image, DTB and update overhead. Check the bootloader can read that filesystem.
2. Back up the boot partition and `/boot/extlinux/extlinux.conf` to another device. Verify you can reach the installation from rescue media or a serial console. An additional menu entry alone is insufficient recovery.
3. Keep the running kernel installed. If the working kernel already uses the same package name, `pacman -U` can replace its modules, DTB and boot images. Test on a separate copy of the system in that case.

```bash
tr -d '\0' </proc/device-tree/model
uname -m
uname -r
findmnt -T /boot
df -h / /boot
```

## Manual installation

Use Bash on **Arch Linux ARM (`aarch64`) on an Orange Pi 5 Plus**. The example uses the immutable [6.1.172-1 prerelease](https://github.com/JoseGalRe/linux-rockchip-rk3588/releases/tag/6.1.172-1). It has passed the package build; hardware validation is a separate step. Complete the checks above before using `sudo`.

### Download and verify

Use an empty directory and keep the same shell for all steps. The `6.1` kernel package ends in `-legacy`. For `6.12`, set `series=6.12`, `pkg=linux-josegalre-rk3588` and `tag` to a published 6.12 version. Get both packages and the checksum file from the same release.

```bash
series=6.1
tag=6.1.172-1
pkg=linux-josegalre-rk3588-legacy
kernel="$pkg-$tag-aarch64.pkg.tar.zst"
headers="$pkg-headers-$tag-aarch64.pkg.tar.zst"
base="https://github.com/JoseGalRe/linux-rockchip-rk3588/releases/download/$tag"

mkdir "rk3588-$tag" && cd "rk3588-$tag"
curl -fL --retry 2 -o "SHA256SUMS-$series" "$base/SHA256SUMS-$series"
curl -fL --retry 2 -o "$kernel" "$base/$kernel"
curl -fL --retry 2 -o "$headers" "$base/$headers"
sha256sum --check --strict --ignore-missing "SHA256SUMS-$series"
```

**Stop unless both package names show `OK`.** The manifest also lists the source, recipe and config, which `--ignore-missing` lets you omit. Check the **Immutable** badge and the SHA-256 digests on the release page. These packages are unsigned; the checksums verify integrity. If your local policy requires signed packages, stop and keep the policy intact.

```bash
pacman -Qip "./$kernel" "./$headers"
pacman -Qlp "./$kernel" "./$headers" | less
pacman -Q "$pkg" "$pkg-headers"
```

Confirm the architecture, version, dependencies and destination paths. The last command reports “package not found” for packages you have never installed. The example needs about 133 MiB for the kernel and 60 MiB for the headers, plus dependencies and boot files. Ensure the intended boot partition is mounted and the `mkinitcpio` hooks are available.

### Install with `pacman -U`

Choose **one** transaction. For the kernel alone:

```bash
sudo pacman -U "./$kernel"
```

For the kernel with matching headers (for example, for DKMS or external modules):

```bash
sudo pacman -U "./$kernel" "./$headers"
```

Review the transaction before confirming. Cancel if it would remove or overwrite the working boot path. Check the hook output for errors. There is no pacman repository for these packages; repeat the download and verification for future updates.

For external modules, check `CONFIG_CC_VERSION_TEXT` in the release config. Clang-built headers depend on `make`, `clang`, `llvm` and `lld`. Pass `LLVM=1` to Kbuild for those modules, including builds started by DKMS. GCC-built headers depend on `make` and `gcc`; leave `LLVM` unset. Keep the kernel and headers from the same build even when two builds share a package version.

### Before rebooting

```bash
pacman -Q "$pkg"
pacman -Qk "$pkg"
ls -lh "/boot/vmlinuz-$pkg" "/boot/initramfs-$pkg.img" \
  "/boot/dtbs/$pkg/rockchip/rk3588-orangepi-5-plus-panthor.dtb"
lsinitcpio "/boot/initramfs-$pkg.img" | less
```

Stop if any image is missing or the root storage drivers are neither built in nor present in the initramfs. The package supplies `/usr/lib/modules/<kernel-release>/vmlinuz` and `pkgbase`; the Arch hooks create the boot images. `uname -r` still reports the running kernel.

The package leaves the bootloader configuration unchanged. Prepare a separate test entry preserving the working default, kernel command line and root device. For a separate boot partition, point `FDT` to `/dtbs/<pkgbase>/rockchip/rk3588-orangepi-5-plus-panthor.dtb` relative to that partition. The overlay is already applied. Confirm all paths on the target before selecting the entry. After booting the example, expect `uname -r` to print `6.1.172-josegalre.1`. For optional UEFI boot with `edk2-rk3588` and `systemd-boot` or GRUB, see [UEFI boot with EDK2](uefi-edk2.md).

### Manual installation on Debian / Ubuntu

Starting with `6.12.124-2` and `6.1.197-2`, GitHub Releases also ship matching `arm64` `.deb` packages (`linux-image-<release>_<tag>_arm64.deb` and `linux-headers-<release>_<tag>_arm64.deb`) built from the same compilation. Download them alongside `SHA256SUMS-<series>`, verify checksums before installing and keep your working fallback kernel and boot entry untouched:

```bash
series=6.12
tag=6.12.124-2
release=6.12.124-josegalre.2
base="https://github.com/JoseGalRe/linux-rockchip-rk3588/releases/download/$tag"
image="linux-image-${release}_${tag}_arm64.deb"
headers="linux-headers-${release}_${tag}_arm64.deb"

mkdir "rk3588-$tag" && cd "rk3588-$tag"
curl -fL --retry 2 -o "SHA256SUMS-$series" "$base/SHA256SUMS-$series"
curl -fL --retry 2 -o "$image" "$base/$image"
curl -fL --retry 2 -o "$headers" "$base/$headers"
sha256sum --check --strict --ignore-missing "SHA256SUMS-$series"

sudo apt install "./$image" "./$headers"
```

The image package installs `/boot/vmlinuz-<release>`, `/boot/config-<release>`, `/boot/System.map-<release>`, Zstd modules under `/usr/lib/modules/<release>/` and the merged Panthor DTB at `/usr/lib/linux-image-<release>/rockchip/rk3588-orangepi-5-plus-panthor.dtb`. Verify your bootloader points to the new kernel, initramfs and Panthor DTB while preserving a working fallback entry. When building external modules against Clang-built headers, pass `LLVM=1`.

## After an intentional trial boot

```bash
uname -r
findmnt /
findmnt /boot
cat /sys/module/rknpu/version
readlink -f /sys/class/drm/renderD*/device/driver
zgrep -E 'CONFIG_(SECURITY_LANDLOCK|SECCOMP_FILTER|DRM_PANTHOR|ROCKCHIP_RKNPU)=' /proc/config.gz
cat /sys/kernel/security/lsm
grep . /sys/devices/system/cpu/cpufreq/policy*/scaling_governor
grep . /sys/class/devfreq/*/{governor,cur_freq}
journalctl -k -b -g 'panthor|rknpu|mmc.*timeout|I/O error|dvfs failed|Get wrong frequency'
```

- Confirm the selected kernel, root/eMMC, NVMe, networking, fan and thermal protection. Inspect any new I/O timeout or filesystem error before stressing the board.
- Confirm `landlock` is in the active LSM list, and test a normal sandboxed pacman operation. Check RKNPU 0.9.8 with a real RKLLM 2.0 request. Verify Mesa PanVK enumerates the Mali-G610 using `vulkaninfo --summary`.
- Measure GPU clock during a short Vulkan workload twice, with a suspend/resume interval. Compare throughput alongside reported frequency. Check whether the pinned kernel includes the devfreq resume fix. Keep DDR policy unchanged during this test and verify DDR scaling independently.
- Test an external module build with the installed `-headers`. Verify rollback on the test medium. Only promote after both cold boot and reboot work and the device checks pass.

If the test fails, boot the rescue medium, identify the original volume by filesystem ID, restore its saved boot configuration and confirm the original kernel and DTB are present. Keep diagnostic logs and the failed package version.

### RKNPU domain continuity

On builds of either series with the dynamic debug site, first confirm a normal RKLLM request produces no `RKNPU: switch iommu domain from` messages with tracing off. Then run `sudo bash tests/check-rknpu-iommu.sh` from the `main` checkout on the board. Repeat the request as your usual user in a second terminal and press Enter in the first when it finishes.

The check enables only the successful switch trace for up to 120 seconds and restores its previous state on exit. It requires at least two switches, checks that each source matches the preceding destination, and reports switch failures and timeouts. Use one workload at a time. Check the kernel log separately for IOMMU faults and Oops.
