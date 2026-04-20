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
