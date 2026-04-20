#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
#
# Build kernel for Galaxy S6 Edge (SM-G925F, zerolte) with KernelSU-Next.
#
# Base: LineageOS 20 (Android 13) universal7420 kernel (Linux 3.10.108).
#
# Upstream foundations (attribution):
#   - Linux kernel                  GPL-2.0 (see kernel/COPYING)
#   - LineageOS 20 universal7420    GPL-2.0 (samsungexynos7420 / LOS-20 base)
#   - KernelSU-Next legacy branch   GPL-3.0 (see kernel/KernelSU-Next/LICENSE)
#   - AnyKernel3 by osm0sis         MIT     (see anykernel/LICENSE)
set -e
set -o pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
KERN="$ROOT/kernel"
TC="$ROOT/toolchain/bin/aarch64-linux-android-"

if [ ! -x "${TC}gcc" ]; then
	echo "ERROR: toolchain not found at ${TC}gcc"
	echo "       clone the aarch64-linux-android-4.9 ndk-r13-release prebuilt"
	echo "       into ./toolchain — see README.md (Installing the toolchain)."
	exit 1
fi

export ARCH=arm64
export SUBARCH=arm64
export CROSS_COMPILE="$TC"
export ANDROID_MAJOR_VERSION=t
export PLATFORM_VERSION=13.0.0
export KCFLAGS="-Wno-error"
export HOSTCFLAGS="-fcommon -Wno-error"
export HOSTCXXFLAGS="-fcommon -Wno-error"

# KernelSU-Next vendors as plain files in this tree (not a submodule), so
# upstream's Kbuild can't git-rev-count a version and falls back to 1, which
# the manager rejects as "NON-GKI not supported". Report a sane version.
# Scheme (from KSU-Next Kbuild): 30000 + commit_count + 150. Must clear
# the v3.2.0 manager's MINIMAL_SUPPORTED_KERNEL=33110 gate (Natives.kt).
# All ioctls the gate implies (SET_SEPOLICY, SET_INIT_PGRP, app-profile v2)
# are present in our vendored KSU-Next tree already.
export KSU_VERSION_OVERRIDE=33110
export KSU_TAG_OVERRIDE=v3.2.0-legacy-los20

DEFCONFIG="exynos7420-zerolte_defconfig"

cd "$KERN"

echo "==> Cleaning"
# mrproper can fail silently on a half-clean tree, and changes to build.sh
# itself (e.g. KSU_VERSION_OVERRIDE bumps) don't invalidate any kernel
# make targets — so nuke the artifacts we care about explicitly to force
# a real rebuild every time.
make mrproper 2>&1 | tail -5 || true
rm -f arch/arm64/boot/Image arch/arm64/boot/Image.gz vmlinux System.map
find . -name '*.o' -delete 2>/dev/null || true

echo "==> make $DEFCONFIG"
make "$DEFCONFIG"

echo "==> make Image + DTBs"
make -j"$(nproc)" Image dtbs 2>&1 | tee "$ROOT/build.log"

IMAGE="$KERN/arch/arm64/boot/Image"
if [ ! -f "$IMAGE" ]; then
	echo "ERROR: kernel Image not produced"
	exit 1
fi

echo "==> Packaging AnyKernel3 zip"
# LOS-20 doesn't ship scripts/dtbTool; rely on AnyKernel3 preserving the
# device's existing DTB from the current boot image rather than replacing it.
AK="$ROOT/anykernel"
cp "$IMAGE" "$AK/Image"

cat > "$AK/anykernel.sh" <<'AKSH'
### AnyKernel3 Ramdisk Mod Script
properties() { '
kernel.string=LOS20+KSUNext G925F
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=zerolte
device.name2=zeroltexx
device.name3=SM-G925F
device.name4=zerolteks
device.name5=zeroltektt
supported.versions=
supported.patchlevels=
'; }
block=/dev/block/platform/15570000.ufs/by-name/BOOT;
is_slot_device=0;
ramdisk_compression=auto;
. tools/ak3-core.sh;
split_boot;
flash_boot;
AKSH

cd "$AK"
ZIPNAME="$ROOT/LOS20-KSUNext-G925F-$(date +%Y%m%d).zip"
rm -f "$ZIPNAME"
python3 - "$AK" "$ZIPNAME" <<'PYEOF'
import os, sys, zipfile
src, out = sys.argv[1], sys.argv[2]
skip_dirs = {".git"}
skip_exts = {".zip"}
skip_files = {"README.md", ".gitignore", ".gitattributes"}
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for root, dirs, files in os.walk(src):
        dirs[:] = [d for d in dirs if d not in skip_dirs]
        for f in files:
            if f in skip_files: continue
            if os.path.splitext(f)[1].lower() in skip_exts: continue
            full = os.path.join(root, f)
            arc = os.path.relpath(full, src)
            z.write(full, arc)
print("ZIP:", out)
PYEOF
echo ""
echo "==> Done."
echo "    Image : $IMAGE"
echo "    ZIP   : $ZIPNAME"
