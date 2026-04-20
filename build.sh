#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
#
# Build kernel for Samsung universal7420 family (Galaxy S6, S6 Edge,
# S6 Edge+, Note 5) with KernelSU-Next. Produces one flashable AnyKernel3
# zip containing per-variant Images; the recovery script detects the
# device at flash time and selects the matching Image.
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
AK="$ROOT/anykernel"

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

# All four universal7420 variants share the same kernel source — only the
# defconfig differs (panel/sensors/modem). Build each in turn and stash
# the resulting Image under anykernel/ as Image.<codename>.
VARIANTS=(zerolte zeroflte zenlte noblelte)

cd "$KERN"

# Clean slate for all variants up front. Changes to build.sh (e.g.
# KSU_VERSION_OVERRIDE bumps) don't invalidate any kernel make targets,
# so we nuke the artifacts explicitly to force a real rebuild.
echo "==> Initial clean"
make mrproper 2>&1 | tail -5 || true
rm -f arch/arm64/boot/Image arch/arm64/boot/Image.gz vmlinux System.map
find . -name '*.o' -delete 2>/dev/null || true

# Drop any stale per-variant Images from a previous run.
rm -f "$AK"/Image "$AK"/Image.*

BUILD_LOG="$ROOT/build.log"
: > "$BUILD_LOG"

for VARIANT in "${VARIANTS[@]}"; do
	DEFCONFIG="exynos7420-${VARIANT}_defconfig"
	echo ""
	echo "================================================================"
	echo "==> Building $VARIANT ($DEFCONFIG)"
	echo "================================================================"

	# Between variants: `make clean` wipes all built objects but keeps
	# host-side tools under scripts/ (which are slow to rebuild and
	# variant-independent). Then nuke .config so defconfig regenerates
	# fresh — kbuild reuses .cmd tracking to rebuild only the files
	# whose config footprint actually changed, but `make clean` here
	# guarantees we never ship a stale .o from a previous variant.
	make clean 2>&1 | tail -3 || true
	rm -f .config arch/arm64/boot/Image arch/arm64/boot/Image.gz

	make "$DEFCONFIG"
	make -j"$(nproc)" Image 2>&1 | tee -a "$BUILD_LOG"

	IMAGE="$KERN/arch/arm64/boot/Image"
	if [ ! -f "$IMAGE" ]; then
		echo "ERROR: $VARIANT Image not produced"
		exit 1
	fi

	cp "$IMAGE" "$AK/Image.$VARIANT"
	echo "==> $VARIANT Image staged: $AK/Image.$VARIANT ($(stat -c%s "$AK/Image.$VARIANT") bytes)"
done

echo ""
echo "==> All variants built. Packaging universal AnyKernel3 zip."
# LOS-20 doesn't ship scripts/dtbTool; rely on AnyKernel3 preserving the
# device's existing DTB from the current boot image rather than replacing it.

cat > "$AK/anykernel.sh" <<'AKSH'
### AnyKernel3 Ramdisk Mod Script
properties() { '
kernel.string=LOS20+KSUNext universal7420 (S6 / S6 Edge / S6 Edge+ / Note 5)
do.devicecheck=0
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
supported.versions=
supported.patchlevels=
'; }
block=/dev/block/platform/15570000.ufs/by-name/BOOT;
is_slot_device=0;
ramdisk_compression=auto;

. tools/ak3-core.sh;

# Device detection: map ro.product.device / ro.product.vendor.device to
# one of our four built variants, then swap in the matching Image.
DEVICE=$(file_getprop /system/build.prop ro.product.device 2>/dev/null);
[ -z "$DEVICE" ] && DEVICE=$(file_getprop /system/build.prop ro.product.vendor.device 2>/dev/null);
[ -z "$DEVICE" ] && DEVICE=$(getprop ro.product.device 2>/dev/null);
[ -z "$DEVICE" ] && DEVICE=$(getprop ro.product.vendor.device 2>/dev/null);

ui_print " ";
ui_print "Detected device: $DEVICE";

case "$DEVICE" in
	zerolte*|zeroltexx|zerolteks|zeroltektt)   VARIANT=zerolte ;;
	zeroflte*|zerofltexx|zerofltelgt|zerofltektt|zerofltelra) VARIANT=zeroflte ;;
	zenlte*|zenltexx|zenltekx|zenltektt|zenltelgt) VARIANT=zenlte ;;
	noblelte*|noblelteks|noblelteskt|nobleltektt|nobleltelgt) VARIANT=noblelte ;;
	*)
		ui_print " ";
		ui_print "ERROR: unsupported device ($DEVICE).";
		ui_print "Supported codenames: zerolte, zeroflte, zenlte, noblelte.";
		abort;
		;;
esac

ui_print "Selected kernel variant: $VARIANT";
ui_print " ";

cp -f "$home/Image.$VARIANT" "$home/Image";

split_boot;
flash_boot;
AKSH

cd "$AK"
ZIPNAME="$ROOT/LOS20-KSUNext-universal7420-$(date +%Y%m%d).zip"
rm -f "$ZIPNAME"
python3 - "$AK" "$ZIPNAME" <<'PYEOF'
import os, sys, zipfile
src, out = sys.argv[1], sys.argv[2]
skip_dirs = {".git"}
skip_exts = {".zip"}
skip_files = {"README.md", ".gitignore", ".gitattributes"}
# The generic "Image" slot stays empty in the zip — the anykernel.sh
# copies the per-variant Image.<codename> into place at flash time.
skip_files.add("Image")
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
for v in "${VARIANTS[@]}"; do
	echo "    Image.$v : $AK/Image.$v"
done
echo "    ZIP       : $ZIPNAME"
