# Raspberry Pi 4 and Raspberry Pi 5

MicroDeck has a separate image route for Raspberry Pi. The existing H700 and RK3566 builds remain unchanged. The new route supports `RPI_BOARD=pi4` and `RPI_BOARD=pi5` and uses Raspberry Pi boot firmware with a board-specific kernel name, device tree and VC4/V3D overlay.

## Fetching assets

Use a pinned commit or tag from [`raspberrypi/firmware`](https://github.com/raspberrypi/firmware):

```sh
RPI_BOARD=pi4 RPI_FIRMWARE_REF=<firmware-commit-or-tag> tools/fetch-rpi.sh
RPI_BOARD=pi5 RPI_FIRMWARE_REF=<firmware-commit-or-tag> tools/fetch-rpi.sh
```

The fetcher writes to `cache/rpi/<board>/` and verifies the kernel image and DTB. Kernel modules must come from the matching Raspberry Pi downstream-kernel build and can be supplied with `RPI_MODULES=cache/rpi/<board>/modules`. Modules are optional during image assembly, but are required when the kernel configuration builds DRM or other hardware drivers as modules.

## Building an image

Build the MicroDeck root filesystem first, then assemble the image:

```sh
RPI_BOARD=pi4 tools/build-image-rpi.sh
RPI_BOARD=pi5 tools/build-image-rpi.sh
```

The builder checks the boot firmware, kernel, DTB and required image-building tools. The boot partition contains `kernel8.img` for Pi 4 and `kernel_2712.img` for Pi 5. The root partition uses the fixed DOS MBR signature `53544d52` and partition 2, which produces `PARTUUID=53544d52-02` and is also written to `cmdline.txt`. After writing the image, the builder checks the MBR signature, Linux root partition and cmdline convention again.

Pi 4 uses `vc4-kms-v3d`; Pi 5 uses `vc4-kms-v3d-pi5`. Both routes boot in 64-bit mode and enable the V3D DRM/Vulkan stack. At runtime, MicroDeck automatically selects a Vulkan ICD: Panfrost for the existing handhelds, followed by Broadcom/V3DV for Raspberry Pi. `MDECK_VULKAN_ICD=/absolute/path/to/icd.json` can override automatic selection.

## Runtime behavior

Gamescope only requires an available Vulkan ICD. The PanVK opt-in is enabled only for Panfrost. The existing DXVK-Sarek/GPU-D3D pack is also enabled only for Panfrost; Broadcom/V3DV currently falls back to WineD3D until a validated Broadcom-specific DXVK pack is available. This keeps the Raspberry Pi route independent from the PanVK patches intended for Mali.

Booting and gamescope/V3D operation must still be validated on physical Pi 4 and Pi 5 boards. The repository tests validate the asset contract, ICD selection and session selection, but cannot simulate physical HDMI/DRM/V3D hardware in the sandbox.
