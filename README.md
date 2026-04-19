<!-- SPDX-License-Identifier: GPL-2.0 -->
# S6Edge-KSUNext

Cronos_7420 kernel for the **Samsung Galaxy S6 Edge (SM-G925F, codename `zerolte`)** with
**KernelSU-Next (legacy branch)** integrated and built against Linux 3.10 on Exynos 7420.

Flashable output: `CronosKSUNext-G925F-<YYYYMMDD>.zip` (AnyKernel3).

## Supported device

| Field | Value |
| --- | --- |
| Model | Samsung Galaxy S6 Edge |
| Variant | SM-G925F (international, non-US) |
| Codename | `zerolte` |
| SoC | Samsung Exynos 7420 (arm64) |
| Kernel base | Linux 3.10 (Cronos_7420 by ananjaser1211) |

Other `zero*` variants (`zeroflte`, `noblelte`, `zenlte`) share the same source tree but
are **not** produced by this build script; the `build.sh` defconfig merge is hardcoded
to `zerolte_defconfig + helios`. Adjust if targeting a different variant.

## What's in the tree

| Path | Purpose |
| --- | --- |
| `kernel/` | Full Cronos_7420 3.10 source with integration patches applied |
| `kernel/KernelSU-Next/` | KernelSU-Next legacy branch with 3.10 compatibility shims |
| `anykernel/` | AnyKernel3 packaging template (osm0sis) |
| `build.sh` | Top-level orchestrator: defconfig merge → make → dtbTool → zip |
| `.gitignore` | Excludes build artifacts, toolchain, flashable zip |

The toolchain is **not** committed — fetch it separately (see below).

## Build prerequisites

- Linux host (CachyOS / Arch / any modern distro with `make`, `python3`, `zip`)
- Google Android aarch64 GCC 4.9 prebuilt (`ndk-r13-release` branch)
- Host gcc/g++, `bc`, `bison`, `flex`, `libssl-dev`/`openssl`, `dtc` (kernel scripts build their own, but headers help)

### Installing the toolchain

The build script expects the compiler at `./toolchain/bin/aarch64-linux-android-gcc`:

```sh
git clone --depth 1 -b ndk-r13-release \
  https://android.googlesource.com/platform/prebuilts/gcc/linux-x86/aarch64/aarch64-linux-android-4.9 \
  toolchain
```

Any aarch64 GCC that accepts Linux 3.10 arm64 source works, but the Android 4.9 prebuilt
is what's tested here. Clang is **not** a drop-in — the kernel's own `scripts/dtc/` and a
few inline asm blocks assume GCC.

## Building

```sh
./build.sh
```

What it does, in order:

1. Copies the stock `drivers/video/exynos/decon_zero/` content into the active
   `drivers/video/exynos/decon/` slot (the tree keeps several decon variants and
   the one for `zerolte` has to be activated).
2. Cleans previous build state.
3. Merges `arch/arm64/configs/zerolte_defconfig` with the `helios` overlay and
   the KSU defines into a scratch `tmp_defconfig`, then runs `make tmp_defconfig`.
4. Runs `make -j$(nproc) Image dtbs` in-tree.
5. Runs `dtbTool` against `arch/arm64/boot/dts/` to produce a concatenated `dtb.img`.
6. Copies `arch/arm64/boot/Image` (and the `dtb.img` where applicable) into
   `anykernel/`, then zips the AnyKernel3 tree into
   `CronosKSUNext-G925F-<date>.zip` at the repo root.

`make` runs **in-tree** (no `O=out`). The tree has `.incbin` paths and a couple of
shell `ls` calls that expect the source layout; out-of-tree builds break those.

## Flashing

Reboot the device into recovery (TWRP or compatible) and flash the generated
`CronosKSUNext-G925F-<date>.zip`. AnyKernel3 does the unpack/repack of the existing
boot image and patches in the new `Image` + `dtb.img`.

Then install the KernelSU-Next manager APK on-device.

## KernelSU-Next integration notes (why the patches exist)

Linux 3.10 on arm64 has no CONFIG_KPROBES that KSU can use and no LSM hook framework
`<linux/lsm_hooks.h>` (that showed up in 4.2). This port runs KSU in **manual-hook
mode** — the build output confirms `-- KernelSU-Next: Hook mode: Manual`.

Manual hook call sites wired into the kernel:

| Syscall / path | Hook | File |
| --- | --- | --- |
| `execve` / `compat_sys_execve` | `ksu_handle_execveat` | `fs/exec.c` |
| `faccessat` | `ksu_handle_faccessat` | `fs/open.c` |
| `read` | `ksu_handle_sys_read`, `ksu_vfs_read_hook` | `fs/read_write.c` |
| `newfstatat` | `ksu_handle_stat` | `fs/stat.c` |
| `reboot` | `ksu_handle_sys_reboot` | `kernel/sys.c` |
| `setresuid` | `ksu_handle_setresuid` | KSU-side setuid_hook |

### 3.10 compatibility shims inside `KernelSU-Next/`

KSU-Next targets 3.18+. The patches in this repo backport it to 3.10:

- **`lsm_hooks.c`** — stubbed (the LSM hook framework header doesn't exist pre-4.2).
- **`setuid_hook.c`** — `<linux/bpf.h>` guarded to `>= 3.18`.
- **`throne_tracker.c`** — `struct dir_context` + `iterate_dir` shim (added in 3.11);
  on 3.10 we bridge to the old `vfs_readdir(file, filldir_t, void *)` API.
- **`infra/file_wrapper.c`** — `file_operations.iterate` member guard (>= 3.11).
- **`runtime/ksud_integration.c`** — `file_operations.read_iter` + `read_iter_proxy`
  guarded (>= 3.16).
- **`uapi/selinux.h`, `uapi/supercall.h`** — rewrote `static const __u32 FOO = ...;`
  as `#define FOO ...` so the values are integer constant expressions (C, unlike
  C++, doesn't treat `static const` as constexpr, so `switch` labels and ioctl
  initializers broke).
- **`compat/kernel_compat.h`** — inline compat helpers for `untagged_addr`,
  `replace_fops`, `strscpy`, `bin2hex`, `d_inode`, `d_is_reg`, `groups_sort`.
- **`infra/su_mount_ns.c`** — `ns_get_path` stubbed (added in 3.19); the per-session
  mount-namespace isolation feature degrades to a no-op on this kernel.
- **`runtime/boot_event.c`** — `ext4_unregister_sysfs` guarded (>= 3.15); the
  `nuke_ext4_sysfs` ioctl returns `-ENOSYS` on this kernel.
- **UID type fixes** — `current_uid().val` → `__kuid_val(current_uid())`,
  `cred->uid.val = x` → `cred->uid = KUIDT_INIT(x)` in `app_profile.c`, etc.
  (`CONFIG_UIDGID_STRICT_TYPE_CHECKS` is off to keep Samsung vendor code happy.)
- **Header ordering** — `<linux/sched.h>` added before `<linux/cred.h>` in several
  KSU files so `current->cred` has a complete `struct task_struct`.
- **Kbuild hook-detection grep** — patched to scan both `kernel/sys.c` and
  `kernel/reboot.c` since 3.10 has no `reboot.c`.

### Other tree fixes

- `Makefile` — `CCACHE :=` (empty) and `HOSTCFLAGS += -fcommon -Wno-error` so
  modern host GCC doesn't choke on the tree's host tools (`dtc`, `fixdep`, etc.).
- `net/wireguard/compat/siphash/siphash.c` — `#define fallthrough do {} while (0)`
  for pre-5.4 compilers.
- `arch/arm64/configs/zerolte_defconfig` — appended `CONFIG_KSU=y`,
  `CONFIG_KSU_MANUAL_HOOK=y`, `CONFIG_OVERLAY_FS=y`.

## Known limitations

- `su_mount_ns` (per-session mount-namespace unshare) is a no-op on 3.10.
- `nuke_ext4_sysfs` ioctl is a no-op on 3.10.
- Kprobes-based hook mode is not available; only manual hooks.
- Only `zerolte_defconfig + helios` is built; other S6 variants need their own
  defconfig pass.

## Credits

The entire kernel foundation — the Linux 3.10 Exynos 7420 port, the Samsung
vendor tree adjustments, the `zero*` defconfigs, the decon_zero video stack,
and the build conventions this repo follows — comes from **AnanJaser1211's
Cronos_7420** (2019). KernelSU was never part of Cronos; this repository is
the first-time integration of KernelSU-Next **v3.2.0-legacy** on top of that
foundation.

- [ananjaser1211/Cronos_7420](https://github.com/ananjaser1211) — Cronos kernel base (GPL-2.0)
- [rifsxd/KernelSU-Next](https://github.com/rifsxd/KernelSU-Next) — KSU-Next, `v3.2.0-legacy` branch (GPL-3.0)
- [osm0sis/AnyKernel3](https://github.com/osm0sis/AnyKernel3) — flashable ZIP template (MIT)
- Google Android `ndk-r13-release` prebuilt `aarch64-linux-android-4.9` GCC

## License

This repository is a composite work. See [`LICENSE`](LICENSE) at the repo
root for the full breakdown. Short version:

- Linux kernel + Cronos_7420 contributions: **GPL-2.0** (`kernel/COPYING`)
- KernelSU-Next: **GPL-3.0** (`kernel/KernelSU-Next/LICENSE`)
- AnyKernel3: **MIT** (`anykernel/LICENSE`)
- Top-level integration files (`build.sh`, this README, `.gitignore`): **GPL-2.0**

Build artifacts (`CronosKSUNext-G925F-*.zip`, `vmlinux`, `Image`) combine
GPL-2.0 and GPL-3.0 code and are distributed under the terms of both. If you
need a strictly GPL-2.0-only build, disable `CONFIG_KSU` in the defconfig
before running `build.sh`.
