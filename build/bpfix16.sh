#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# bpfix16.sh : adapt backports 6.16 to Qualcomm's msm-5.15 kernel. Part 1 as bpfix.sh: use the kernel's own
# built-in MHI, QRTR and QMI helpers. Further source fixes are appended below as the build finds them.
B=~/fx4200/bp/backports-6.16; cd $B || exit 1
k() { [ -f "$1.orig" ] || cp "$1" "$1.orig"; cp "$1.orig" "$1"; }
f=drivers/net/wireless/ath/ath12k/Kconfig; k $f; sed -i '/select QCOM_QMI_HELPERS/d;/select MHI_BUS/d;/select QRTR$/d;/select QRTR_MHI/d;/select PCI_PWRCTRL_PWRSEQ/d' $f
k Makefile.kernel; sed -i '/drivers\/bus\/mhi/d;/net\/qrtr/d;/drivers\/soc\/qcom/d' Makefile.kernel
k local-symbols; sed -i '/^QRTR/d;/^MHI_BUS/d;/^QCOM_QMI_HELPERS=/d' local-symbols
k Kconfig.sources; sed -i '/bus\/mhi/d;/net\/qrtr/d;/soc\/qcom/d' Kconfig.sources
for h in include/linux/mhi.h include/linux/mhi_ep.h include/linux/soc/qcom/qmi.h include/linux/qrtr.h include/uapi/linux/qrtr.h include/trace/events/qrtr.h; do [ -f $h ] && { mv $h $h.unused; echo "set aside $h"; }; done
grep -n -E "mhi|qrtr|soc" Makefile.kernel Kconfig.sources

# ---- Part 2: what kernels 5.15..6.5 lack. OpenWrt builds this tarball on 6.6+ only, so these shims are not in it.
# w <file> : write a new shim file from stdin (always rewritten, so the script can be run again)
w() { mkdir -p "$(dirname "$1")"; cat > "$1"; }

# <linux/args.h> is new in 6.6; COUNT_ARGS and CONCATENATE lived in <linux/kernel.h> before
w backport-include/linux/args.h <<'EOS'
#ifndef __BACKPORT_LINUX_ARGS_H
#define __BACKPORT_LINUX_ARGS_H
#include <linux/version.h>
#if LINUX_VERSION_IS_GEQ(6,6,0)
#include_next <linux/args.h>
#else
#include <linux/kernel.h>
#endif
#endif /* __BACKPORT_LINUX_ARGS_H */
EOS

# the kernel went to gnu11 without -Wdeclaration-after-statement in 5.18/6.5; 5.15 still warns (as an error here)
sed -i 's/^subdir-ccflags-y += -std=gnu11$/subdir-ccflags-y += -std=gnu11 -Wno-declaration-after-statement/' Makefile.kernel

# <linux/cleanup.h> (6.5): guard(), scoped_guard(), __free(), no_free_ptr(); the 6.5 text, plus __maybe_unused
# on the guard variable (clang 14 counts a cleanup-only variable as unused)
w backport-include/linux/cleanup.h <<'EOS'
#ifndef __BACKPORT_LINUX_CLEANUP_H
#define __BACKPORT_LINUX_CLEANUP_H
#include <linux/version.h>
#if LINUX_VERSION_IS_GEQ(6,5,0)
#include_next <linux/cleanup.h>
#else
#include <linux/compiler.h>

#ifndef __cleanup
#define __cleanup(func)			__attribute__((__cleanup__(func)))
#endif

#define DEFINE_FREE(_name, _type, _free) \
	static inline void __free_##_name(void *p) { _type _T = *(_type *)p; _free; }

#define __free(_name)	__cleanup(__free_##_name)

#define __get_and_null_ptr(p) \
	({ __auto_type __ptr = &(p); \
	   __auto_type __val = *__ptr; \
	   *__ptr = NULL;  __val; })

static inline __must_check
const volatile void * __must_check_fn(const volatile void *val)
{ return val; }

#define no_free_ptr(p) \
	((typeof(p)) __must_check_fn(__get_and_null_ptr(p)))

#define return_ptr(p)	return no_free_ptr(p)

#define DEFINE_CLASS(_name, _type, _exit, _init, _init_args...)		\
typedef _type class_##_name##_t;					\
static inline void class_##_name##_destructor(_type *p)			\
{ _type _T = *p; _exit; }						\
static inline _type class_##_name##_constructor(_init_args)		\
{ _type t = _init; return t; }

#define EXTEND_CLASS(_name, ext, _init, _init_args...)			\
typedef class_##_name##_t class_##_name##ext##_t;			\
static inline void class_##_name##ext##_destructor(class_##_name##_t *p)\
{ class_##_name##_destructor(p); }					\
static inline class_##_name##_t class_##_name##ext##_constructor(_init_args) \
{ class_##_name##_t t = _init; return t; }

#define CLASS(_name, var)						\
	class_##_name##_t var __maybe_unused				\
		__cleanup(class_##_name##_destructor) =			\
		class_##_name##_constructor

#define DEFINE_GUARD(_name, _type, _lock, _unlock) \
	DEFINE_CLASS(_name, _type, _unlock, ({ _lock; _T; }), _type _T)

#define guard(_name) \
	CLASS(_name, __UNIQUE_ID(guard))

#define scoped_guard(_name, args...)					\
	for (CLASS(_name, scope)(args),					\
	     *done = NULL; !done; done = (void *)1)

#endif /* < 6.5 */
#endif /* __BACKPORT_LINUX_CLEANUP_H */
EOS
# ... with the two users the newer <linux/mutex.h> and <linux/slab.h> declare
w backport-include/linux/mutex.h <<'EOS'
#ifndef __BACKPORT_LINUX_MUTEX_H
#define __BACKPORT_LINUX_MUTEX_H
#include_next <linux/mutex.h>
#include <linux/version.h>
#include <linux/cleanup.h>

#if LINUX_VERSION_IS_LESS(6,5,0)
DEFINE_GUARD(mutex, struct mutex *, mutex_lock(_T), mutex_unlock(_T))
#endif

#endif /* __BACKPORT_LINUX_MUTEX_H */
EOS
f=backport-include/linux/slab.h; k $f
perl -0pi -e 's|\n#endif /\* __BACKPORT_SLAB_H \*/|\n#if LINUX_VERSION_IS_LESS(6,5,0)\n#include <linux/err.h>\n#include <linux/cleanup.h>\nDEFINE_FREE(kfree, void *, if (!IS_ERR_OR_NULL(_T)) kfree(_T))\n#endif\n\n#endif /* __BACKPORT_SLAB_H */|' $f

# small helpers of later kernels
w backport-include/linux/jiffies.h <<'EOS'
#ifndef __BACKPORT_LINUX_JIFFIES_H
#define __BACKPORT_LINUX_JIFFIES_H
#include_next <linux/jiffies.h>
#include <linux/version.h>

#if LINUX_VERSION_IS_LESS(6,13,0) && !defined(secs_to_jiffies)
#define secs_to_jiffies(_secs) (unsigned long)((_secs) * HZ)
#endif

#endif /* __BACKPORT_LINUX_JIFFIES_H */
EOS
w backport-include/kunit/static_stub.h <<'EOS'
#ifndef _BACKPORT_KUNIT_STATIC_STUB_H
#define _BACKPORT_KUNIT_STATIC_STUB_H
#include <linux/version.h>
#if LINUX_VERSION_IS_GEQ(6,3,0)
#include_next <kunit/static_stub.h>
#else
#define KUNIT_STATIC_STUB_REDIRECT(real_fn_name, args...) do {} while (0)
#endif
#endif /* _BACKPORT_KUNIT_STATIC_STUB_H */
EOS
f=backport-include/linux/timer.h; k $f
perl -0pi -e 's|(#if LINUX_VERSION_IS_LESS\(6,2,0\)\n)(static inline int timer_shutdown_sync)|$1static inline int timer_delete(struct timer_list *timer)\n{\n\treturn del_timer(timer);\n}\n\n$2|' $f
# 5.15's irq_set_affinity_hint() also applies the mask, which is what irq_set_affinity_and_hint() (5.17) does
f=backport-include/linux/interrupt.h; k $f
perl -0pi -e 's|\n#endif /\* _BP_LINUX_INTERRUPT_H \*/|\n#if LINUX_VERSION_IS_LESS(5,17,0)\nstatic inline int\nirq_set_affinity_and_hint(unsigned int irq, const struct cpumask *m)\n{\n\treturn irq_set_affinity_hint(irq, m);\n}\n#endif\n\n#endif /* _BP_LINUX_INTERRUPT_H */|' $f
# MHI of the kernel: mhi_power_down_keep_dev() is 6.10; before it mhi_power_down() was the only power-down
w backport-include/linux/mhi.h <<'EOS'
#ifndef __BACKPORT_LINUX_MHI_H
#define __BACKPORT_LINUX_MHI_H
#include_next <linux/mhi.h>
#include <linux/version.h>

#if LINUX_VERSION_IS_LESS(6,10,0)
static inline void mhi_power_down_keep_dev(struct mhi_controller *mhi_cntrl,
					   bool graceful)
{
	mhi_power_down(mhi_cntrl, graceful);
}
#endif

#endif /* __BACKPORT_LINUX_MHI_H */
EOS

# ---- source spots written for kernels newer than 5.15
# cfg80211: struct device namespace callback not const yet; generic netlink has no split ops; no netns_immutable
f=net/wireless/sysfs.c; k $f; sed -i 's/^static const void \*wiphy_namespace(const struct device \*d)/static const void *wiphy_namespace(struct device *d)/' $f
f=net/wireless/nl80211.c; k $f
sed -i 's/^static int nl80211_pre_doit(const struct genl_split_ops \*ops,/static int nl80211_pre_doit(const struct genl_ops *ops,/; s/^static void nl80211_post_doit(const struct genl_split_ops \*ops,/static void nl80211_post_doit(const struct genl_ops *ops,/; /\.resv_start_op = NL80211_CMD_REMOVE_LINK_STA + 1,/d' $f
f=net/wireless/core.c; k $f
sed -i 's/netdev->netns_immutable = false;/netdev->features \&= ~NETIF_F_NETNS_LOCAL;/; s/netdev->netns_immutable = true;/netdev->features |= NETIF_F_NETNS_LOCAL;/; s/\tdev->netns_immutable = true;/\tdev->features |= NETIF_F_NETNS_LOCAL;/' $f
# trace events: __assign_str() takes the source again (one argument since 6.10)
for f in net/wireless/trace.h net/mac80211/trace.h net/mac80211/trace_msg.h drivers/net/wireless/ath/trace.h drivers/net/wireless/ath/ath12k/trace.h; do k $f
perl -0pi -e 'my %m; s{(__string\(\s*(\w+)\s*,\s*((?:[^()]++|\((?:[^()]++|\([^()]*\))*\))*)\))|__assign_str\(\s*(\w+)\s*\)}{ if (defined $1) { $m{$2} = $3; $1 } else { "__assign_str($4, $m{$4})" } }ge' $f; done
# mac80211: per-CPU netdev stats are the driver's to allocate and free before 6.7; ethtool ring ops before 5.17
f=net/mac80211/iface.c; k $f
perl -0pi -e 's|\t\tndev->pcpu_stat_type = NETDEV_PCPU_STAT_TSTATS;\n|#if LINUX_VERSION_IS_LESS(6,7,0)\n\t\tndev->tstats = netdev_alloc_pcpu_stats(struct pcpu_sw_netstats);\n\t\tif (!ndev->tstats) {\n\t\t\tfree_netdev(ndev);\n\t\t\treturn -ENOMEM;\n\t\t}\n#else\n\t\tndev->pcpu_stat_type = NETDEV_PCPU_STAT_TSTATS;\n#endif\n|; s|(\t\tret = dev_alloc_name\(ndev, ndev->name\);\n\t\tif \(ret < 0\) \{\n)|$1#if LINUX_VERSION_IS_LESS(6,7,0)\n\t\t\tfree_percpu(ndev->tstats);\n#endif\n|; s|(static void ieee80211_if_setup\(struct net_device \*dev\)\n\{\n(?:.*\n)*?\tdev->needs_free_netdev = true;\n)|#if LINUX_VERSION_IS_LESS(6,7,0)\nstatic void ieee80211_if_free(struct net_device *dev)\n{\n\tfree_percpu(dev->tstats);\n}\n#endif\n\n$1#if LINUX_VERSION_IS_LESS(6,7,0)\n\tdev->priv_destructor = ieee80211_if_free;\n#endif\n|' $f
# ... and before 6.7 nothing reads those per-CPU counters unless the netdev ops say so (interface counters would stay 0)
perl -0pi -e 's|(static const struct net_device_ops ieee80211_(?:dataif\|monitorif\|dataif_8023)_ops = \{\n)|$1#if LINUX_VERSION_IS_LESS(6,7,0)\n\t.ndo_get_stats64\t= dev_get_tstats64,\n#endif\n|g' net/mac80211/iface.c
f=net/mac80211/ethtool.c; k $f
perl -0pi -e 's|(struct ethtool_ringparam \*rp),\n\s*(struct kernel_ethtool_ringparam \*kernel_rp),\n\s*(struct netlink_ext_ack \*extack)\)|$1\n#if LINUX_VERSION_IS_GEQ(5,17,0)\n\t\t\t\t   , $2, $3\n#endif\n\t\t\t\t   )|g' $f

# ---- ath12k
A=drivers/net/wireless/ath/ath12k
# the kernel's QMI helpers (5.15) take the message tables without const
f=$A/qmi.c; k $f; sed -i 's/^static const struct qmi_elem_info /static struct qmi_elem_info /; s/^const struct qmi_elem_info /struct qmi_elem_info /' $f
# MSI descriptor layout before 5.17
f=$A/pci.c; k $f; sed -i 's/msi_desc->pci\.msi_attrib\.is_64/msi_desc->msi_attrib.is_64/' $f
# copy engine interrupts: BH workqueues (system_bh_wq) are 6.9; back to the tasklet the driver used until 6.15
# (same softirq context, same handler body)
sed -i 's/^static void ath12k_pci_ce_workqueue(struct work_struct \*work)/static void ath12k_pci_ce_workqueue(struct tasklet_struct *t)/; s/from_work(ce_pipe, work, intr_wq)/from_tasklet(ce_pipe, t, intr_wq)/; s/queue_work(system_bh_wq, &ce_pipe->intr_wq)/tasklet_schedule(\&ce_pipe->intr_wq)/; s/INIT_WORK(&ce_pipe->intr_wq, ath12k_pci_ce_workqueue)/tasklet_setup(\&ce_pipe->intr_wq, ath12k_pci_ce_workqueue)/; s/cancel_work_sync(&ce_pipe->intr_wq)/tasklet_kill(\&ce_pipe->intr_wq)/' $f
f=$A/ahb.c; k $f
sed -i 's/^static void ath12k_ahb_ce_workqueue(struct work_struct \*work)/static void ath12k_ahb_ce_workqueue(struct tasklet_struct *t)/; s/from_work(ce_pipe, work, intr_wq)/from_tasklet(ce_pipe, t, intr_wq)/; s/queue_work(system_bh_wq, &ce_pipe->intr_wq)/tasklet_schedule(\&ce_pipe->intr_wq)/; s/INIT_WORK(&ce_pipe->intr_wq, ath12k_ahb_ce_workqueue)/tasklet_setup(\&ce_pipe->intr_wq, ath12k_ahb_ce_workqueue)/; s/cancel_work_sync(&ce_pipe->intr_wq)/tasklet_kill(\&ce_pipe->intr_wq)/' $f
f=$A/ce.h; k $f; sed -i 's/^\tstruct work_struct intr_wq;/\tstruct tasklet_struct intr_wq;/' $f
# MHI firmware: the kernel's MHI (5.15) loads the image by file name only (fw_data/fw_sz are 6.8). When
# firmware-2.bin carries the image, ask for it as a file beside it: amss.bin, or amss_dualmac.bin for dual-MAC
# boards (unpack them from firmware-2.bin with fw2split.py). m3 and the feature bits still come from firmware-2.bin.
f=$A/mhi.c; k $f
perl -0pi -e 's|\t\t\tmhi_ctrl->fw_data = ab->fw\.amss_dualmac_data;\n\t\t\tmhi_ctrl->fw_sz = ab->fw\.amss_dualmac_len;\n|#if LINUX_VERSION_IS_LESS(6,8,0)\n\t\t\tath12k_core_create_firmware_path(ab, "amss_dualmac.bin",\n\t\t\t\t\t\t\t ab_pci->amss_path,\n\t\t\t\t\t\t\t sizeof(ab_pci->amss_path));\n\t\t\tmhi_ctrl->fw_image = ab_pci->amss_path;\n#else\n$&#endif\n|; s|\t\t\tmhi_ctrl->fw_data = ab->fw\.amss_data;\n\t\t\tmhi_ctrl->fw_sz = ab->fw\.amss_len;\n|#if LINUX_VERSION_IS_LESS(6,8,0)\n\t\t\tath12k_core_create_firmware_path(ab, ATH12K_AMSS_FILE,\n\t\t\t\t\t\t\t ab_pci->amss_path,\n\t\t\t\t\t\t\t sizeof(ab_pci->amss_path));\n\t\t\tmhi_ctrl->fw_image = ab_pci->amss_path;\n#else\n$&#endif\n|' $f

# min()/max() of an unsigned value and a positive int constant: allowed by the newer <linux/minmax.h> (6.6+),
# refused by 5.15's. Name the type (the same result).
f=net/mac80211/scan.c; k $f
perl -0pi -e 's|\*next_delay = max\(msecs_to_jiffies\(scan_req->duration\),|*next_delay = max_t(unsigned long, msecs_to_jiffies(scan_req->duration),|' $f
f=$A/debugfs_htt_stats.c; k $f
perl -0pi -e 's|subband_limit = min\(le32_to_cpu\(stats_buf->subband_cnt\),|subband_limit = min_t(u32, le32_to_cpu(stats_buf->subband_cnt),|' $f

# ---- driver changes for this kernel (not compile fixes)
# This kernel has no dynamic debug. The debug_mask-gated messages go out at KERN_DEBUG and the hex dumps through
# dev_dbg (compiled out): print both at info level, so they show wherever info does.
f=$A/debug.c; k $f
sed -i 's/dev_printk(KERN_DEBUG, ab->dev,/dev_printk(KERN_INFO, ab->dev,/; s/printk(KERN_DEBUG "ath12k: %pV"/printk(KERN_INFO "ath12k: %pV"/; s/dev_dbg(ab->dev,/dev_info(ab->dev,/' $f

# --- run-time fixes found on the FX4200 (QCN9274 two-radio board, OTP board id not programmed) ---
# 1. the firmware lists direct-buffer users this driver does not know (module id 2, 3): skip them, keep the rest
f=drivers/net/wireless/ath/ath12k/wmi.c; [ -f $f.orig ] || cp $f $f.orig
grep -q "fx: skip" $f || perl -0pi -e 's/(ath12k_warn\(ab, "Invalid module id %d\\n",\s*le32_to_cpu\(dma_caps\[i\]\.module_id\)\);)\s*ret = -EINVAL;\s*goto free_dir_buff;/$1\n\t\t\t\/* fx: skip, an entry no lookup can match *\/\n\t\t\tdir_buff_caps[i].id = WMI_DIRECT_BUF_MAX;\n\t\t\tcontinue;/; s/\n\treturn 0;\n\nfree_dir_buff:\n\tath12k_wmi_free_dbring_caps\(ab\);\n\treturn ret;\n\}/\n\treturn 0;\n}/' $f
grep -c "fx: skip" $f
# 2. module parameter board_id=: stands in for a blank OTP board id (bit 0x1000 = two-radio firmware image)
f=drivers/net/wireless/ath/ath12k/mhi.c; [ -f $f.orig ] || cp $f $f.orig
grep -q "ath12k_board_id_param" $f || perl -0pi -e 's/(#define OTP_VALID_DUALMAC_BOARD_ID_MASK\s+0x1000\n)/$1\nstatic unsigned int ath12k_board_id_param;\nmodule_param_named(board_id, ath12k_board_id_param, uint, 0444);\nMODULE_PARM_DESC(board_id, "board id to assume when the chip has none programmed (0x1000 bit: dual-mac)");\n/; s/(board_id = u32_get_bits\(board_id, OTP_BOARD_ID_MASK\);\n)/$1\t\tif ((!board_id || board_id == OTP_INVALID_BOARD_ID) \&\& ath12k_board_id_param)\n\t\t\tboard_id = ath12k_board_id_param;\n/' $f
grep -c "ath12k_board_id_param" $f
