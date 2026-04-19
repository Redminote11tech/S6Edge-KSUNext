#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
#
# Build kernel for Galaxy S6 Edge (SM-G925F, zerolte) with KernelSU-Next.
#
# BlissRoms branch: base is LineageOS 20 (Android 13) universal7420 kernel.
#
# Upstream foundations (attribution):
#   - Linux kernel                  GPL-2.0 (see kernel/COPYING)
#   - LineageOS 20 universal7420    GPL-2.0 (samsungexynos7420 / LOS-20 base)
#   - KernelSU-Next legacy branch   GPL-3.0 (see kernel/KernelSU-Next/LICENSE)
#   - AnyKernel3 by osm0sis         MIT     (see anykernel/LICENSE)
set -e

ROOT="$(cd "$(dirname "$0")" && pwd)"
KERN="$ROOT/kernel"
TC="$ROOT/toolchain/bin/aarch64-linux-android-"
OUT="$ROOT/out"

export ARCH=arm64
export SUBARCH=arm64
export CROSS_COMPILE="$TC"
export ANDROID_MAJOR_VERSION=t
export PLATFORM_VERSION=13.0.0
export KCFLAGS="-Wno-error"
export HOSTCFLAGS="-fcommon -Wno-error"
export HOSTCXXFLAGS="-fcommon -Wno-error"

DEFCONFIG="exynos7420-zerolte_defconfig"
CONFIGS_DIR="$KERN/arch/arm64/configs"

cd "$KERN"

echo "==> Cleaning"
make mrproper >/dev/null 2>&1 || true
rm -rf "$OUT"
mkdir -p "$OUT"

echo "==> make $DEFCONFIG"
make "$DEFCONFIG"

echo "==> make Image + DTBs"
make -j"$(nproc)" Image dtbs 2>&1 | tee "$ROOT/build.log"

IMAGE="$KERN/arch/arm64/boot/Image"
if [ ! -f "$IMAGE" ]; then
	echo "ERROR: kernel Image not produced"
	exit 1
fi

echo "==> Building concatenated DTB for S6 Edge"
DTBDIR="$KERN/arch/arm64/boot/dts"
DTBTOOL="$KERN/scripts/dtbTool/dtbTool"
if [ ! -x "$DTBTOOL" ]; then
	make -C "$KERN/scripts/dtbTool" >/dev/null 2>&1 || true
fi
"$DTBTOOL" -o "$KERN/dtb.img" -d "$DTBDIR/" -s 2048 || true

echo "==> Packaging AnyKernel3 zip"
AK="$ROOT/anykernel"
cp "$IMAGE" "$AK/Image"
[ -f "$KERN/dtb.img" ] && cp "$KERN/dtb.img" "$AK/dtb"

cat > "$AK/anykernel.sh" <<'AKSH'
### AnyKernel3 Ramdisk Mod Script
properties() { '
kernel.string=LOS20+KSUNext G925F (BlissRoms)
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
ZIPNAME="$ROOT/BlissKSUNext-G925F-$(date +%Y%m%d).zip"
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
echo "    DTB   : $KERN/dtb.img"
echo "    ZIP   : $ZIPNAME"
