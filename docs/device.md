# Orange Pi 5 Plus hardware gate

Use a spare boot medium for the first trial. Validate each series separately. Record the package hash, kernel release, DTB path, boot medium and test results. Never replace a known-good boot path to make room for an untested build.

## Before installing

1. Verify the board model, bootloader, actual mounts, existing package hooks and free space. Budget for the kernel, initramfs, any fallback image, DTB and update overhead. Check the bootloader can read that filesystem.
2. Back up the boot partition and `/boot/extlinux/extlinux.conf` to another device. Verify you can reach the installation from rescue media or a serial console. An additional menu entry alone is insufficient recovery.
3. Inspect the packages with `pacman -Qip` and `pacman -Qlp`. Verify hashes and signatures. Test on a disposable system first. Keep the running kernel installed. Confirm the hooks generated `/boot/vmlinuz-<pkgbase>` and `/boot/initramfs-<pkgbase>.img` and that the expected storage drivers are built in or present in the initramfs.
4. Prepare a separate boot entry preserving the working kernel command line and root device. Point `FDT` to `/dtbs/<pkgbase>/rockchip/rk3588-orangepi-5-plus-panthor.dtb` relative to a separate boot partition. The overlay is already applied. Confirm the paths on the target before selecting the entry.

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
