#ifndef CSHIMS_H
#define CSHIMS_H

#include <stdint.h>
#include <stddef.h>
#include <sys/types.h>
#include <mach/mach.h>

/* Mach wrappers avoiding direct Swift 6 access to mutable C globals */
static inline mach_port_t cs_mach_task_self(void) { return mach_task_self(); }
static inline int cs_verify_mach_task_self(void) { return cs_mach_task_self() == mach_task_self_; }
static inline vm_size_t cs_vm_kernel_page_size(void) { return vm_kernel_page_size; }
static inline mach_msg_type_number_t cs_host_vm_info64_count(void) { return HOST_VM_INFO64_COUNT; }

/* Cached host port so send rights are never leaked */
mach_port_t cs_mach_host_self_cached(void);

/* Network interface counters parsed from sysctl NET_RT_IFLIST2 */
typedef struct {
    char     name[16];
    uint32_t index;
    uint32_t flags;
    uint8_t  type;
    uint8_t  _pad[7];
    uint64_t ibytes;
    uint64_t obytes;
    uint64_t ipackets;
    uint64_t opackets;
    uint64_t ierrors;
    uint64_t oerrors;
} cs_if_counters;

typedef struct {
    uint32_t index;
    char     name[16];
} cs_if_name_entry;

typedef struct {
    char     name[16];
    uint32_t ipv4_host_order;
    uint32_t flags;
} cs_if_ipv4_entry;

typedef struct {
    char     name[16];
    uint32_t flags;
    uint32_t ibytes32;
    uint32_t obytes32;
} cs_if_link32_entry;

uint32_t cs_iff_up(void);
uint32_t cs_iff_running(void);
uint32_t cs_iff_loopback(void);
int32_t  cs_net_rt_iflist2(void);

/* Parse NET_RT_IFLIST2 buffer safely on arm64 (unaligned 4-byte message stride). Returns count or -1. */
int cs_iflist2_parse(const uint8_t *buf, size_t len, cs_if_counters *out, int cap);

/* Snapshot ifindex -> name table using if_nameindex() / if_freenameindex() */
int cs_list_if_names(cs_if_name_entry *out, int cap);

/* Enumerate active AF_INET addresses (for tailnet utun detection, called only on network change / slow refresh) */
int cs_list_ipv4_interfaces(cs_if_ipv4_entry *out, int cap);

/* Fallback 32-bit link counters via getifaddrs (only if NET_RT_IFLIST2 fails) */
int cs_list_link32_counters(cs_if_link32_entry *out, int cap);

/* Test fixture builders for NET_RT_IFLIST2 alignment unit tests */
size_t cs_test_write_ifinfo2(
    uint8_t *dst,
    size_t dst_cap,
    uint32_t ifindex,
    uint32_t flags,
    const char *name,
    uint64_t ibytes,
    uint64_t obytes
);
size_t cs_test_write_newmaddr2(uint8_t *dst, size_t dst_cap);

/* Process table & libproc helpers */
typedef struct {
    uid_t uid;
    char  comm[17];
} cs_proc_short_info;

typedef struct {
    uint64_t user_time;
    uint64_t system_time;
    uint64_t phys_footprint;
} cs_proc_rusage_info;

uint32_t cs_proc_pidpath_maxsize(void);
int cs_proc_listallpids(pid_t *buffer, int buffersize);
int cs_proc_get_short_info(pid_t pid, cs_proc_short_info *out);
int cs_proc_pidpath(pid_t pid, char *buf, uint32_t bufsize);
int cs_proc_get_rusage(pid_t pid, cs_proc_rusage_info *out);

/* Swap usage via vm.swapusage */
int cs_get_swap_usage(uint64_t *used_bytes, uint64_t *total_bytes);

/* Non-blocking localhost TCP probe (127.0.0.1:port with poll timeout in ms). Returns 1 if open, 0 otherwise. */
int cs_tcp_probe_localhost(uint16_t port, int timeout_ms);

#endif /* CSHIMS_H */
