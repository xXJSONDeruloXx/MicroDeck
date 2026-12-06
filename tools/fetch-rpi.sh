#!/bin/bash
# Fetch pinned Raspberry Pi firmware assets used by tools/build-image-rpi.sh.
# The firmware repository supplies boot firmware, kernel images and DTBs. Kernel modules
# must come from the matching Raspberry Pi kernel build and can be supplied separately.
set -euo pipefail
cd "$(dirname "$0")/.."

board=${RPI_BOARD:-}
ref=${RPI_FIRMWARE_REF:-}
case "$board" in
  pi4) kernel_name=kernel8.img; dtb_name=bcm2711-rpi-4-b.dtb ;;
  pi5) kernel_name=kernel_2712.img; dtb_name=bcm2712-rpi-5-b.dtb ;;
  *) echo "RPI_BOARD must be pi4 or pi5" >&2; exit 2 ;;
esac
[ -n "$ref" ] || { echo "RPI_FIRMWARE_REF must be a commit or tag (pin it for reproducible builds)" >&2; exit 2; }
command -v curl >/dev/null 2>&1 || { echo "missing required command: curl" >&2; exit 1; }
command -v tar >/dev/null 2>&1 || { echo "missing required command: tar" >&2; exit 1; }

cache="cache/rpi/$board"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
archive="$tmp/firmware.tar.gz"
curl --fail --location --retry 4 --output "$archive" \
  "https://github.com/raspberrypi/firmware/archive/$ref.tar.gz"
tar -xzf "$archive" -C "$tmp"
firmware_root=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d -name 'firmware-*' -print -quit)
[ -n "$firmware_root" ] || { echo "firmware archive has no top-level directory" >&2; exit 1; }
boot="$firmware_root/boot"
[ -d "$boot" ] || { echo "firmware archive has no boot directory" >&2; exit 1; }
[ -f "$boot/$kernel_name" ] || { echo "firmware has no $kernel_name" >&2; exit 1; }
[ -f "$boot/$dtb_name" ] || { echo "firmware has no $dtb_name" >&2; exit 1; }

rm -rf "$cache"
mkdir -p "$cache/boot"
cp -a "$boot"/. "$cache/boot/"
cp "$boot/$kernel_name" "$cache/kernel.img"
cp "$boot/$dtb_name" "$cache/$dtb_name"
printf '%s\n' "$ref" > "$cache/firmware-ref"
printf 'Fetched Raspberry Pi %s firmware at %s\n' "$board" "$ref"
printf 'Provide matching modules with RPI_MODULES=%s/modules before image assembly.\n' "$cache"
