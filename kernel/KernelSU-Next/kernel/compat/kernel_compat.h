#ifndef __KSU_H_KERNEL_COMPAT
#define __KSU_H_KERNEL_COMPAT

#include <linux/fs.h>
#include <linux/version.h>
#include <linux/task_work.h>
#include "ss/policydb.h"
#include "linux/key.h"

/*
 * Adapt to Huawei HISI kernel without affecting other kernels ,
 * Huawei Hisi Kernel EBITMAP Enable or Disable Flag ,
 * From ss/ebitmap.h
 */
#if (LINUX_VERSION_CODE >= KERNEL_VERSION(4, 9, 0)) &&                         \
		(LINUX_VERSION_CODE < KERNEL_VERSION(4, 10, 0)) ||             \
	(LINUX_VERSION_CODE >= KERNEL_VERSION(4, 14, 0)) &&                    \
		(LINUX_VERSION_CODE < KERNEL_VERSION(4, 15, 0))
#ifdef HISI_SELINUX_EBITMAP_RO
#define CONFIG_IS_HW_HISI
#endif
#endif

// Checks for UH, KDP and RKP
#ifdef SAMSUNG_UH_DRIVER_EXIST
#if defined(CONFIG_UH) || defined(CONFIG_KDP) || defined(CONFIG_RKP)
#error "CONFIG_UH, CONFIG_KDP and CONFIG_RKP is enabled! Please disable or remove it before compile a kernel with KernelSU!"
#endif
#endif

extern struct file *ksu_filp_open_compat(const char *filename, int flags,
					 umode_t mode);
extern ssize_t ksu_kernel_read_compat(struct file *p, void *buf, size_t count,
				      loff_t *pos);
extern ssize_t ksu_kernel_write_compat(struct file *p, const void *buf,
				       size_t count, loff_t *pos);

#if LINUX_VERSION_CODE < KERNEL_VERSION(4, 10, 0) ||                           \
	defined(CONFIG_IS_HW_HISI) || defined(CONFIG_KSU_ALLOWLIST_WORKAROUND)
extern struct key *init_session_keyring;
#endif

extern long ksu_copy_from_user_nofault(void *dst, const void __user *src, size_t size);
/*
 * ksu_copy_from_user_retry
 * try nofault copy first, if it fails, try with plain
 * paramters are the same as copy_from_user
 * 0 = success
 */
static inline long ksu_copy_from_user_retry(void *to, 
		const void __user *from, unsigned long count)
{
	long ret = ksu_copy_from_user_nofault(to, from, count);
	if (likely(!ret))
		return ret;

	// we faulted! fallback to slow path
	return copy_from_user(to, from, count);
}

#if LINUX_VERSION_CODE < KERNEL_VERSION(6, 12, 0)
extern void *ksu_compat_kvrealloc(const void *p, size_t oldsize, size_t newsize,
				  gfp_t flags);
#endif


#if LINUX_VERSION_CODE < KERNEL_VERSION(4, 12, 0)
static inline void *ksu_kvmalloc(size_t size, gfp_t flags)
{
	void *buf = kmalloc(size, flags);
	if (!buf)
		buf = vmalloc(size);
	
	return buf;
}

static inline void ksu_kvfree(void *buf)
{
	if (is_vmalloc_addr(buf))
		vfree(buf);
	else
		kfree(buf);
}
#define kvmalloc ksu_kvmalloc
#define kvfree ksu_kvfree
#endif

// https://elixir.bootlin.com/linux/v4.14.222/source/lib/string.c#L282
static inline ssize_t __strscpy_pad(char *dest, const char *src, size_t count)
{
#if LINUX_VERSION_CODE >= KERNEL_VERSION(4, 14, 222)
    return strscpy_pad(dest, src, count);
#elif LINUX_VERSION_CODE >= KERNEL_VERSION(4, 3, 0)
    ssize_t res = strscpy(dest, src, count);
    if (res >= 0 && (size_t)res < count) {
        memset(dest + res, 0, count - res);
    }
    return res;
#else
    if (count == 0)
        return -E2BIG;

    strncpy(dest, src, count);
    dest[count - 1] = '\0';
    return strlen(dest);
#endif
}

#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 0, 0)
#define ksu_access_ok(addr, size) access_ok(addr, size)
#else
#define ksu_access_ok(addr, size) access_ok(VERIFY_READ, addr, size)
#endif

#ifndef KSU_OPTIONAL_STRNCPY
extern long strncpy_from_user_nofault(char *dst, const void __user *unsafe_addr,
				   long count);
#endif // #ifndef KSU_OPTIONAL_STRNCPY

// Linux >= 5.7
// task_work_add (struct, struct, enum)
// Linux pre-5.7
// task_work_add (struct, struct, bool)
#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 7, 0)
#ifndef TWA_RESUME
#define TWA_RESUME true
#endif
#endif

/* legacy kernel (< 3.14 / 3.18 / 4.x) helpers missing from 3.10 */
#if LINUX_VERSION_CODE < KERNEL_VERSION(3, 14, 0)
#include <linux/dcache.h>
static inline bool ksu_d_is_reg(const struct dentry *dentry)
{
	return dentry->d_inode && S_ISREG(dentry->d_inode->i_mode);
}
#define d_is_reg(d) ksu_d_is_reg(d)
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(3, 19, 0)
static inline struct inode *ksu_d_inode(const struct dentry *dentry)
{
	return dentry->d_inode;
}
#define d_inode(d) ksu_d_inode(d)
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(4, 3, 0)
#include <linux/string.h>
static inline ssize_t ksu_strscpy(char *dest, const char *src, size_t count)
{
	size_t len;
	if (!count)
		return -E2BIG;
	len = strnlen(src, count - 1);
	memcpy(dest, src, len);
	dest[len] = '\0';
	return src[len] ? -E2BIG : (ssize_t)len;
}
#define strscpy(d, s, c) ksu_strscpy((d), (s), (c))
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(3, 18, 0)
static inline char *ksu_bin2hex(char *dst, const void *src, size_t count)
{
	const unsigned char *_src = src;
	static const char hex[] = "0123456789abcdef";
	while (count--) {
		*dst++ = hex[(*_src & 0xf0) >> 4];
		*dst++ = hex[*_src++ & 0xf];
	}
	return dst;
}
#define bin2hex(d, s, c) ksu_bin2hex((d), (s), (c))
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(4, 6, 0)
#define replace_fops(f, fops) \
	do { (f)->f_op = (fops); } while (0)
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 4, 0)
#ifndef untagged_addr
#define untagged_addr(addr) (addr)
#endif
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(4, 14, 0)
static inline void ksu_groups_sort(struct group_info *gi) { (void)gi; }
#define groups_sort(g) ksu_groups_sort(g)
#endif

#endif // #ifndef __KSU_H_KERNEL_COMPAT