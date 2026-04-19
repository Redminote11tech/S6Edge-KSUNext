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
