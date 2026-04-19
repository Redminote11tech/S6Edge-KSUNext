#include <linux/version.h>
#include <linux/init.h>

#include "klog.h" // IWYU pragma: keep

/*
 * Legacy stub for kernels < 4.2 that lack <linux/lsm_hooks.h>.
 * Manual hooks in fs/*.c + kernel/sys.c carry the core KSU behaviour on 3.10.
 */
void __init ksu_lsm_hook_init(void)
{
	pr_info("LSM hooks skipped (legacy kernel < 4.2).\n");
}
