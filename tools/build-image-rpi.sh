#!/bin/bash
# Assemble a MicroDeck Raspberry Pi image from the official Raspberry Pi boot assets and a MicroDeck rootfs.
#
# Required inputs:
#   RPI_BOARD=pi4 or pi5
#   RPI_BOOT_DIR=cache/rpi/$RPI_BOARD/boot   firmware files from raspberrypi/firmware
#   RPI_KERNEL=cache/rpi/$RPI_BOARD/kernel.img
#   RPI_DTB=cache/rpi/$RPI_BOARD/*.dtb
#   RPI_MODULES=cache/rpi/$RPI_BOARD/modules (optional, copied into the rootfs)
#   out/rootfs.tar
#
# The kernel and DTB must come from a Raspberry Pi kernel build for the selected board.
# The boot directory must contain the matching start*.elf/fixup*.dat firmware files.
set -euo pipefail
cd "$(dirname "$0")/.."

board=${RPI_BOARD:-}
case "$board" in
  pi4) kernel_name=kernel8.img; dtb_default=bcm2711-rpi-4-b.dtb; hostname=microdeck-pi4; dtoverlay=vc4-kms-v3d ;;
  pi5) kernel_name=kernel_2712.img; dtb_default=bcm2712-rpi-5-b.dtb; hostname=microdeck-pi5; dtoverlay=vc4-kms-v3d-pi5 ;;
  *) echo "RPI_BOARD must be pi4 or pi5" >&2; exit 2 ;;
esac
boot_dir=${RPI_BOOT_DIR:-cache/rpi/$board/boot}
kernel=${RPI_KERNEL:-cache/rpi/$board/kernel.img}
dtb=${RPI_DTB:-cache/rpi/$board/$dtb_default}
modules=${RPI_MODULES:-cache/rpi/$board/modules}
rootfs=${RPI_ROOTFS:-out/rootfs.tar}
out=${RPI_OUTPUT:-out/microdeck-$board.img}

for command in sfdisk mkfs.vfat mcopy mke2fs tar; do
  command -v "$command" >/dev/null 2>&1 || { echo "missing required command: $command" >&2; exit 1; }
done
[ -f "$rootfs" ] || { echo "missing rootfs: $rootfs; run tools/build-rootfs.sh" >&2; exit 1; }
[ -d "$boot_dir" ] || { echo "missing Raspberry Pi firmware directory: $boot_dir" >&2; exit 1; }
[ -f "$kernel" ] || { echo "missing kernel: $kernel" >&2; exit 1; }
[ -f "$dtb" ] || { echo "missing device tree: $dtb" >&2; exit 1; }
compgen -G "$boot_dir/start*.elf" >/dev/null || { echo "missing Raspberry Pi start*.elf in $boot_dir" >&2; exit 1; }
compgen -G "$boot_dir/fixup*.dat" >/dev/null || { echo "missing Raspberry Pi fixup*.dat in $boot_dir" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/root" "$work/boot"
tar -C "$work/root" -xpf "$rootfs" --numeric-owner
rm -f "$work/root/.dockerenv"
printf '%s\n' "$hostname" > "$work/root/etc/hostname"
if [ -f overlay/etc/hosts ]; then cp overlay/etc/hosts "$work/root/etc/hosts"; fi
sed -i "s/^127\.0\.1\.1 .*/127.0.1.1 $hostname/" "$work/root/etc/hosts"

# Raspberry Pi firmware loads the kernel and DTB from the FAT boot partition.
cp -a "$boot_dir"/. "$work/boot/"
cp "$kernel" "$work/boot/$kernel_name"
cp "$dtb" "$work/boot/$(basename "$dtb")"
cat > "$work/boot/config.txt" <<EOF
# MicroDeck Raspberry Pi $board boot configuration.
arm_64bit=1
enable_uart=1
kernel=$kernel_name
dtoverlay=$dtoverlay
disable_overscan=1
EOF
cat > "$work/boot/cmdline.txt" <<EOF
root=PARTUUID=53544d52-02 rootwait rw init=/lib/systemd/systemd console=serial0,115200 console=tty1 panic=10 oops=panic quiet loglevel=3 systemd.show_status=auto vt.global_cursor_default=0 fsck.repair=yes systemd.hostname=$hostname
EOF

if [ -d "$modules" ]; then
  mkdir -p "$work/root/lib"
  cp -a "$modules" "$work/root/lib/modules"
fi

boot_mb=${RPI_BOOT_MB:-256}
root_mb=${RPI_ROOT_MB:-4096}
mkdir -p "$(dirname "$out")"
truncate -s $((1 + boot_mb + root_mb))M "$out"
sfdisk -q "$out" <<EOF
label: dos
label-id: 0x53544d52
start=1MiB, size=${boot_mb}MiB, type=c, bootable
start=$((1 + boot_mb))MiB, size=${root_mb}MiB, type=83
EOF
truncate -s ${boot_mb}M "$work/boot.img"
mkfs.vfat -F 32 -n MICRODECK -i 53544d52 "$work/boot.img" >/dev/null
mcopy -s -i "$work/boot.img" "$work/boot"/* ::/
mke2fs -q -t ext4 -L microdeck-root -m 1 -E root_owner=0:0 -d "$work/root" "$work/root.img" ${root_mb}M
dd if="$work/boot.img" of="$out" bs=1M seek=1 conv=notrunc status=none
dd if="$work/root.img" of="$out" bs=1M seek=$((1 + boot_mb)) conv=notrunc status=none
partition_dump=$(sfdisk -d "$out")
grep -q '^label-id: 0x53544d52$' <<<"$partition_dump" || { echo "unexpected MBR disk signature" >&2; exit 1; }
grep -q 'type=83' <<<"$partition_dump" || { echo "missing Linux root partition" >&2; exit 1; }
grep -q 'root=PARTUUID=53544d52-02' "$work/boot/cmdline.txt" || { echo "root PARTUUID does not match partition 2" >&2; exit 1; }
sfdisk -l "$out"
ls -lh "$out"
