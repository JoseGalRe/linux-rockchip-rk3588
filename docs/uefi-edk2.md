# Optional UEFI boot with EDK2 (`edk2-rk3588`)

`edk2-rk3588` is optional UEFI firmware flashed to the Orange Pi 5 Plus SPI NOR flash (`/dev/mtd0`). It is completely separate from the kernel packages published by this repository.

Both the `6.12` and `6.1` kernels built here already enable `CONFIG_EFI=y`, `CONFIG_EFI_STUB=y` and `CONFIG_EFIVAR_FS=y`, so they can boot either through the board's existing U-Boot (`extlinux.conf`) or directly through UEFI (`systemd-boot` or GRUB) without recompiling.

> [!IMPORTANT]
> Always keep a verified rescue microSD or serial console ready before modifying SPI NOR flash. Never overwrite your working U-Boot or `extlinux.conf` until UEFI boot has been verified across a cold boot and reboot.

## RK3588 BootROM boot order

On RK3588, the on-chip BootROM probes boot media in fixed order:

```text
SPI NOR (/dev/mtd0)  →  eMMC (/dev/mmcblk0)  →  microSD
```

Because SPI NOR has higher priority than eMMC, flashing EDK2 to `/dev/mtd0` lets the board boot UEFI while leaving U-Boot on eMMC untouched as a fallback if SPI flash is erased later.

## Step 1: Inspect where U-Boot currently lives (read-only)

Before flashing anything, check whether SPI NOR (`/dev/mtd0ro`) is empty (`0xFF`) or already holds a bootloader, and verify where the Rockchip IDB header (`RKNS`) resides at offset 32 KiB (sector 64):

```bash
# Inspect SPI NOR header at offset 32 KiB (read-only)
sudo dd if=/dev/mtd0ro bs=512 skip=64 count=1 status=none | hexdump -C | head -n 4

# Inspect eMMC header at offset 32 KiB (sector 64, read-only)
sudo dd if=/dev/mmcblk0 bs=512 skip=64 count=1 status=none | hexdump -C | head -n 4
```

- All `ff` bytes on `/dev/mtd0ro` indicate erased SPI NOR (the board is booting from eMMC or microSD).
- `52 4b 4e 53` (`RKNS`) at offset `0x00` confirms a Rockchip SPL/U-Boot image on that device.

## Step 2: Mandatory backups (before writing SPI NOR)

Back up the first 16 MiB of both eMMC and SPI NOR to external storage (off the eMMC) and record their SHA-256 digests:

```bash
mkdir -p ~/rk3588-firmware-backup && cd ~/rk3588-firmware-backup
sudo dd if=/dev/mmcblk0 of=emmc-16M.img bs=1M count=16 status=progress
sudo dd if=/dev/mtd0ro of=spi-mtd0-16M.img bs=1M count=16 status=progress
sha256sum emmc-16M.img spi-mtd0-16M.img | tee SHA256SUMS
```

Copy the backup directory to another machine or USB/microSD medium. Also place a copy of `spi-mtd0-16M.img` on `/boot` so it is immediately reachable from the UEFI Shell as a recovery lifeline:

```bash
sudo cp spi-mtd0-16M.img /boot/spi-restore.img
```

## Step 3: Prepare the EFI boot loader (coexisting with `extlinux.conf`)

Keep `/boot/extlinux/extlinux.conf` intact so U-Boot continues to work if you erase SPI NOR later. Ensure `/boot` is FAT32 (or has a FAT32 EFI System Partition readable by UEFI).

### Arch Linux ARM (`systemd-boot`)

Install the removable-path `systemd-boot` EFI binary and create loader entries pointing at the package's kernel, initramfs and merged Panthor DTB:

```bash
sudo install -Dm644 /usr/lib/systemd/boot/efi/systemd-bootaa64.efi \
  /boot/EFI/BOOT/BOOTAA64.EFI
sudo install -d /boot/loader/entries
```

Create `/boot/loader/loader.conf`:

```ini
default rk3588-6.12.conf
timeout 5
console-mode max
editor no
```

Create `/boot/loader/entries/rk3588-6.12.conf` (adjust `root=` to match your working `extlinux.conf`; for `6.1`, use `linux-josegalre-rk3588-legacy`):

```ini
title      Arch Linux ARM (6.12 · Panthor + RKNPU)
linux      /vmlinuz-linux-josegalre-rk3588
initrd     /initramfs-linux-josegalre-rk3588.img
devicetree /dtbs/linux-josegalre-rk3588/rockchip/rk3588-orangepi-5-plus-panthor.dtb
options    root=UUID=<YOUR-ROOT-UUID> rw console=ttyS2,1500000n8 console=tty1
```

Because Arch kernel packages update `/boot/vmlinuz-<pkgbase>`, `/boot/initramfs-<pkgbase>.img` and `/boot/dtbs/<pkgbase>/rockchip/rk3588-orangepi-5-plus-panthor.dtb` in place, future `pacman -U` upgrades require **no edits to loader entries and no changes to EDK2**.

### Debian / Ubuntu (`grub-efi-arm64` or `systemd-boot`)

You can boot with either GRUB (`grub-efi-arm64`) or `systemd-boot`:

- Point your boot entry's `devicetree` line to (or copy onto the ESP from) `/usr/lib/linux-image-<release>/rockchip/rk3588-orangepi-5-plus-panthor.dtb`, using `/boot/vmlinuz-<release>` and `/boot/initrd.img-<release>` with `console=ttyS2,1500000n8 console=tty1`.
- Because Debian / Ubuntu package names include the kernel release (for example `linux-image-6.12.124-josegalre.2`), installing a newer release coexists side by side without overwriting the previous kernel, initrd or DTB. Add or select the new entry and keep the working previous entry as fallback.

## Step 4: Flash EDK2 to SPI NOR (`/dev/mtd0`)

Install `mtd-utils` (`sudo pacman -S mtd-utils` on Arch Linux ARM, or `sudo apt install mtd-utils` on Debian / Ubuntu).

Download the Orange Pi 5 Plus UEFI image from [edk2-porting/edk2-rk3588](https://github.com/edk2-porting/edk2-rk3588/releases) (verified with `orangepi-5plus_UEFI_Release_v1.1.img`), verify the release version and file size before flashing, and write it with `flashcp`:

```bash
# Verify file size and hash before flashing; NEVER use raw dd on /dev/mtd0
ls -lh orangepi-5plus_UEFI_Release_v1.1.img
sudo flashcp -v orangepi-5plus_UEFI_Release_v1.1.img /dev/mtd0
```

> [!WARNING]
> Always use `flashcp` (which handles MTD erase blocks and read-back verification). Never write raw `dd` directly to `/dev/mtd0`.

## Step 5: Required UEFI setup and verified hardware behavior

Connect a display to **HDMI0** (the HDMI port next to the USB-C power connector), reboot, and press `Esc` during startup to open the UEFI setup menu.

### Required Device Tree settings

Navigate to **Device Manager → Rockchip Platform Configuration → ACPI / Device Tree** and set:

- **Config Table Mode:** `Device Tree`
- **Compatibility Mode:** `Vendor` *(critical on Orange Pi 5 Plus: EDK2 defaults to `Mainline`, whereas these kernels are Rockchip BSP kernels and require `Vendor` mode)*

Save (`F10`) and reset.

### Additional firmware notes

- **EFI Memory Attribute Protocol:** If the kernel hits a `Synchronous Exception` early during EFI boot, uncheck/disable **EFI Memory Attribute Protocol** in the UEFI menu, save and reboot.
- **UEFI variable persistence with dual firmware (eMMC U-Boot + SPI EDK2):** Verified on an Orange Pi 5 Plus across two full reboots — booting and validating both `6.1.197-josegalre.2` and `6.12.124-josegalre.2` with `tainted=0`, zero kernel errors, ~21.7 GB/s Vulkan throughput and working RKLLM/NPU — `ConfigTableMode=2` (`Device Tree`) and `FdtCompatMode=1` (`Vendor`) persisted reliably in SPI NOR even with the original U-Boot kept intact on eMMC (`/dev/mmcblk0`). You can inspect the exposed variables under `efivarfs` after booting Linux:

  ```bash
  ls -la /sys/firmware/efi/efivars/ConfigTableMode-* /sys/firmware/efi/efivars/FdtCompatMode-*
  ```

### Observed behavior on Orange Pi 5 Plus + Linux `6.12`

The following hardware behavior was verified on an Orange Pi 5 Plus running this repository's `6.12` kernel under `edk2-rk3588` v1.1:

- **Status LED:** rapid blinking (<5 s) transitions to a steady pulse every 2 s once UEFI is initialized and ready on HDMI0.
- **`rockchip-dmc` log message:** `rockchip-dmc` reports `trusted firmware unsupported, please update.` under EDK2's TF-A. This is expected; DDR retains full memory bandwidth (~21.5 GB/s in Vulkan) and RKLLM runs without regressions.
- **Transient VOP2 IOMMU fault at handoff:** a single one-time `rk_iommu` page fault (`count: 1`) on VOP2 occurs during the UEFI GOP → `rockchip-drm` handoff and prints one register dump before disappearing permanently. 4K HDMI output, Mali-G610 Panthor and RKNPU 0.9.8 operate normally with `tainted=0`.

## Step 6: Three guaranteed recovery levels

If anything prevents Linux from booting after flashing EDK2, three independent recovery paths remain available:

1. **From the UEFI Shell (`F1` at boot):** restore the backup SPI image directly from `/boot`:
   ```text
   map
   fs0:
   sf updatefile spi-restore.img 0x0
   reset
   ```
   *(Adjust `fs0:` if `map` lists your `/boot` FAT partition under another alias.)*
2. **From Linux or a rescue microSD:** erase SPI NOR so the BootROM falls back to eMMC U-Boot:
   ```bash
   sudo flash_erase /dev/mtd0 0 0 && sudo reboot
   ```
3. **From MaskROM:** press `F4` in UEFI (or hold the physical **MaskROM** button while powering on), connect the board over USB-C OTG to a host PC, and recover SPI/eMMC with `rkdeveloptool`.
