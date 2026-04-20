#include <linux/err.h>
#include <linux/fs.h>
#include <linux/namei.h>
#include <linux/printk.h>

#include "policy/allowlist.h"
#include "klog.h" // IWYU pragma: keep
#include "runtime/ksud_boot.h"
#include "runtime/ksud.h"
#include "manager/manager_observer.h"
#include "manager/throne_tracker.h"

bool ksu_module_mounted __read_mostly = false;
bool ksu_boot_completed __read_mostly = false;
extern void stop_input_hook();

extern void ksu_avc_spoof_late_init();

void on_post_fs_data(void)
{
	static bool done = false;
	if (done) {
		pr_info("on_post_fs_data already done\n");
		return;
	}
	done = true;
	pr_info("on_post_fs_data!\n");

	ksu_load_allow_list();
	ksu_observer_init();
	// sanity check, this may influence the performance
	stop_input_hook();

	// Without ksud userspace, on_boot_completed never fires and
	// packages.list was already written before our observer was armed,
	// so FS_CREATE/FS_MOVE won't trigger either. Scan once here so the
	// manager APK that's already on disk actually gets crowned.
	track_throne(false);
}

#include <linux/version.h>
#if LINUX_VERSION_CODE >= KERNEL_VERSION(3, 15, 0)
extern void ext4_unregister_sysfs(struct super_block *sb);
#endif

int nuke_ext4_sysfs(const char *mnt)
{
#if LINUX_VERSION_CODE < KERNEL_VERSION(3, 15, 0)
	/* ext4_unregister_sysfs didn't exist on pre-3.15 ext4 */
	pr_info("nuke_ext4_sysfs: not supported on legacy kernel\n");
	return -ENOSYS;
#else
	struct path path;
	int err = kern_path(mnt, 0, &path);
	if (err) {
		pr_err("nuke path err: %d\n", err);
		return err;
	}

	struct super_block *sb = path.dentry->d_inode->i_sb;
	const char *name = sb->s_type->name;
	if (strcmp(name, "ext4") != 0) {
		pr_info("nuke but module aren't mounted\n");
		path_put(&path);
		return -EINVAL;
	}

	ext4_unregister_sysfs(sb);
	path_put(&path);
	return 0;
#endif
}

void on_module_mounted(void)
{
	pr_info("on_module_mounted!\n");
	ksu_module_mounted = true;
}

void on_boot_completed(void)
{
    ksu_boot_completed = true;
    pr_info("on_boot_completed!\n");
    track_throne(true);
    ksu_avc_spoof_late_init();
}
