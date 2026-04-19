<!-- SPDX-License-Identifier: GPL-2.0 -->
# S6Edge-KSUNext

Kernel for the **Samsung Galaxy S6 Edge (SM-G925F, codename `zerolte`)** with
**KernelSU-Next (legacy branch)** integrated.

Flashable output: `BlissKSUNext-G925F-<YYYYMMDD>.zip` (AnyKernel3).

## Branches

| Branch | Base | Target ROM |
| --- | --- | --- |
| `main` | Cronos_7420 (ananjaser1211, 2019, Linux 3.10.61) | Samsung stock / older ROMs |
| `BlissRoms` | LineageOS 20 universal7420 (Linux 3.10.108) | BlissROM Android 13/14 |

The `main` branch reproduces the original Cronos + KSU-Next integration. It
panics early in driver probe on modern Android 13/14 userspace because Cronos
never received the Samsung-driver bugfixes that Samsung / LineageOS accumulated
post-2019. The `BlissRoms` branch swaps the kernel base to the LOS-20
universal7420 tree (which those fixes merged into) and re-applies the KSU
manual hooks there.

## Supported device

| Field | Value |
| --- | --- |
| Model | Samsung Galaxy S6 Edge |
| Variant | SM-G925F (international, non-US) |
| Codename | `zerolte` |
| SoC | Samsung Exynos 7420 (arm64) |
| Kernel base (this branch) | Linux 3.10.108 (LineageOS 20 samsungexynos7420) |

## What's in the tree

| Path | Purpose |
| --- | --- |
| `kernel/` | LineageOS 20 universal7420 source with KSU manual-hook patches |
| `kernel/KernelSU-Next/` | KernelSU-Next legacy branch with 3.10 compatibility shims |
| `anykernel/` | AnyKernel3 packaging template (osm0sis) |
| `build.sh` | Top-level orchestrator: defconfig → make → zip |
| `.gitignore` | Excludes build artifacts, toolchain, flashable zip |

The toolchain is **not** committed — fetch it separately (see below).

## Build prerequisites

- Linux host with `make`, `python3`, `zip`
- Google Android aarch64 GCC 4.9 prebuilt (`ndk-r13-release` branch)
- Host gcc/g++, `bc`, `bison`, `flex`, `libssl-dev`/`openssl`

### Installing the toolchain

The build script expects the compiler at `./toolchain/bin/aarch64-linux-android-gcc`:

```sh
git clone --depth 1 -b ndk-r13-release \
  https://android.googlesource.com/platform/prebuilts/gcc/linux-x86/aarch64/aarch64-linux-android-4.9 \
  toolchain
```

## Building

```sh
./build.sh
```

What it does:

1. `make mrproper`, clean `out/`.
2. `make exynos7420-zerolte_defconfig`.
3. `make -j$(nproc) Image dtbs` in-tree.
4. Pack `arch/arm64/boot/Image` (+ optional concat DTB) into `anykernel/`, zip
   the AnyKernel3 tree into `BlissKSUNext-G925F-<date>.zip`.

## Flashing

Reboot into TWRP (or compatible recovery) and flash the generated
`BlissKSUNext-G925F-<date>.zip`. AnyKernel3 repacks the device's current boot
image with the new `Image`. Then install the KernelSU-Next manager APK.

## KernelSU-Next integration notes

Linux 3.10 arm64 has no CONFIG_KPROBES hook surface that KSU can use and no LSM
hook framework `<linux/lsm_hooks.h>` (that landed in 4.2). KSU runs in
**manual-hook mode** — the build log confirms `-- KernelSU-Next: Hook mode: Manual`.

Manual hook call sites wired into the kernel:

| Syscall / path | Hook | File |
| --- | --- | --- |
| `execve` / `execveat` / compat variants | `ksu_handle_execveat` | `fs/exec.c` |
| `faccessat` | `ksu_handle_faccessat` | `fs/open.c` |
| `read` | `ksu_handle_sys_read`, `ksu_vfs_read_hook` | `fs/read_write.c` |
| `newfstatat` / `fstatat64` | `ksu_handle_stat` | `fs/stat.c` |
| `reboot` | `ksu_handle_sys_reboot` | `kernel/sys.c` |
| `setresuid` | `ksu_handle_setresuid` | KSU-side setuid_hook |

### 3.10 compatibility shims inside `KernelSU-Next/`

KSU-Next targets 3.18+. The shims in this repo backport it to 3.10:

- **`lsm_hooks.c`** — stubbed (the LSM hook framework header doesn't exist pre-4.2).
- **`setuid_hook.c`** — `<linux/bpf.h>` guarded to `>= 3.18`.
- **`throne_tracker.c`** — `struct dir_context` + `iterate_dir` shim (3.11+);
  on 3.10 we bridge to the old `vfs_readdir(file, filldir_t, void *)` API.
- **`infra/file_wrapper.c`** — `file_operations.iterate` member guard (>= 3.11).
- **`runtime/ksud_integration.c`** — `file_operations.read_iter` + `read_iter_proxy`
  guarded (>= 3.16).
- **`uapi/selinux.h`, `uapi/supercall.h`** — rewrote `static const __u32 FOO = ...;`
  as `#define FOO ...` so the values are integer constant expressions.
- **`compat/kernel_compat.h`** — inline compat helpers for `untagged_addr`,
  `replace_fops`, `strscpy`, `bin2hex`, `d_inode`, `d_is_reg`, `groups_sort`.
- **`infra/su_mount_ns.c`** — `ns_get_path` stubbed (3.19+); per-session mount-ns
  isolation degrades to a no-op.
- **`runtime/boot_event.c`** — `ext4_unregister_sysfs` guarded (3.15+); the
  `nuke_ext4_sysfs` ioctl returns `-ENOSYS` on this kernel.
- **UID type fixes** — `current_uid().val` → `__kuid_val(current_uid())`, etc.
- **Header ordering** — `<linux/sched.h>` added before `<linux/cred.h>` in several
  KSU files so `current->cred` has a complete `struct task_struct`.
- **Kbuild hook-detection grep** — scans both `kernel/sys.c` and `kernel/reboot.c`
  since 3.10 has no `reboot.c`.

### Defconfig changes (`arch/arm64/configs/exynos7420-zerolte_defconfig`)

```
CONFIG_KSU=y
CONFIG_KSU_MANUAL_HOOK=y
# CONFIG_KSU_KPROBES_HOOK is not set
CONFIG_OVERLAY_FS=y
```

## Known limitations

- `su_mount_ns` (per-session mount-namespace unshare) is a no-op on 3.10.
- `nuke_ext4_sysfs` ioctl is a no-op on 3.10.
- Kprobes-based hook mode is not available; only manual hooks.
- Only `exynos7420-zerolte_defconfig` is built; other S6 variants (`zeroflte`,
  `noblelte`, `zenlte`) need a parallel defconfig pass.

## Credits

- **LineageOS `samsungexynos7420` team** — the universal7420 `lineage-20`
  kernel tree used as base on this branch (GPL-2.0)
- **[ananjaser1211/Cronos_7420](https://github.com/ananjaser1211)** — the original
  Cronos_7420 port used as base on the `main` branch (GPL-2.0)
- **[rifsxd/KernelSU-Next](https://github.com/rifsxd/KernelSU-Next)** — KSU-Next,
  `v3.2.0-legacy` branch (GPL-3.0)
- **[osm0sis/AnyKernel3](https://github.com/osm0sis/AnyKernel3)** — flashable ZIP
  template (MIT)
- Google Android `ndk-r13-release` prebuilt `aarch64-linux-android-4.9` GCC

## License

This repository is a composite work. See [`LICENSE`](LICENSE) at the repo
root for the full breakdown. Short version:

- Linux kernel + vendor contributions: **GPL-2.0** (`kernel/COPYING`)
- KernelSU-Next: **GPL-3.0** (`kernel/KernelSU-Next/LICENSE`)
- AnyKernel3: **MIT** (`anykernel/LICENSE`)
- Top-level integration files (`build.sh`, this README, `.gitignore`): **GPL-2.0**

Build artifacts combine GPL-2.0 and GPL-3.0 code and are distributed under the
terms of both. For a strictly GPL-2.0-only build, disable `CONFIG_KSU` in the
defconfig before `./build.sh`.
