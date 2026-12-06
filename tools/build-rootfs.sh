#!/bin/bash
# Builds the Arch Linux ARM aarch64 userspace and exports it to out/rootfs.tar.
# Two stages: the slow base (rootfs/Dockerfile: packages from the pinned snapshot and MicroDeck's own packages, kernel modules) and a
# fast image layer (rootfs/Dockerfile.image: overlay, helpers, secrets). The base is tagged by a hash of its inputs. CI publishes every
# base it builds to ghcr.io, so a checkout whose inputs match one pulls it instead of installing everything under emulation.
# The snapshot (rootfs/alarm/snapshot.env) comes from ghcr.io, or SNAPSHOT_IMAGE names a local one. MicroDeck's packages are read from
# cache/alarm-pkgs (CI's alarm-pkg-* artifacts: tools/fetch-alarm-pkgs.sh).
#   tools/build-rootfs.sh            reuse a local or published base when its hash matches
#   BASE_PULL=0 tools/build-rootfs.sh   always build the base locally
#   PUSH_BASE=1 tools/build-rootfs.sh   after building the base, push it (CI on main; needs a ghcr login)
#   DEV_MODE=1 tools/build-rootfs.sh    development image: poweroff = reboot (to muOS), power key ignored (releases: off)
set -euo pipefail
cd "$(dirname "$0")/.."
owner=${REGISTRY_OWNER:-ghcr.io/xxjsonderuloxx}
owner=${owner,,}
REGISTRY=${BASE_REGISTRY:-$owner/microdeck-alarm-base}
REGISTRY=${REGISTRY,,}
. rootfs/alarm/snapshot.env
snapshot=${SNAPSHOT_IMAGE:-$owner/microdeck-alarm-snapshot:$SNAPSHOT}
[ -d cache/overlay ] || tools/fetch-rocknix.sh
# A CRLF script or config in the image breaks at boot (`/bin/sh^M`); Windows editors and Python's text mode write them.
crlf=$(find overlay rootfs debug -type f -exec grep -lU "$(printf '\r')" {} + 2>/dev/null || true)
[ -z "$crlf" ] || { echo "CRLF line endings in: $crlf"; exit 1; }
mkdir -p out cache/alarm-pkgs
for p in gamescope inputplumber mesa vulkan-panfrost vulkan-broadcom mangohud adbd gtk2; do
  ls cache/alarm-pkgs/$p-[0-9]*.pkg.tar.* >/dev/null 2>&1 || { echo "cache/alarm-pkgs has no $p package: tools/fetch-alarm-pkgs.sh"; exit 1; }
done

# Everything the base layers read: the Dockerfile, the snapshot and package list, our packages, LSE-Emu's source and the ROCKNIX
# download that supplies modules.
hash=$( { cat rootfs/Dockerfile rootfs/src/lse_emu.c tools/fetch-rocknix.sh rootfs/alarm/snapshot.env rootfs/alarm/packages.txt \
          rootfs/alarm/pacman-snapshot.conf | tr -d '\r'; (cd cache/alarm-pkgs && sha256sum ./*.pkg.tar.*); } | sha256sum | cut -c1-12)
local_base=microdeck-alarm-base:$hash
if docker image inspect "$local_base" >/dev/null 2>&1; then
  echo "== base $hash: local image"
elif [ "${BASE_PULL:-1}" = 1 ] && docker pull --platform linux/arm64 "$REGISTRY:$hash" >/dev/null 2>&1; then
  docker tag "$REGISTRY:$hash" "$local_base"
  echo "== base $hash: pulled from $REGISTRY"
else
  echo "== base $hash: building from $snapshot (slow under emulation; cached by Docker afterwards)"
  docker image inspect "$snapshot" >/dev/null 2>&1 || docker pull --platform linux/arm64 "$snapshot"
  docker build --platform linux/arm64 --build-arg SNAPSHOT="$snapshot" -t "$local_base" -f rootfs/Dockerfile .
  if [ "${PUSH_BASE:-0}" = 1 ]; then
    docker tag "$local_base" "$REGISTRY:$hash"
    docker push "$REGISTRY:$hash"
  fi
fi

docker build --platform linux/arm64 --build-arg BASE="$local_base" --build-arg DEV_MODE="${DEV_MODE:-0}" -t microdeck-rg40xx-rootfs -f rootfs/Dockerfile.image .
id=$(docker create --platform linux/arm64 microdeck-rg40xx-rootfs)
trap 'docker rm -f "$id" >/dev/null' EXIT
docker export "$id" -o out/rootfs.tar
ls -la out/rootfs.tar
