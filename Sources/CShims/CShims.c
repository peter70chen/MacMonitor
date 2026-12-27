#include "CShims.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <libproc.h>
#include <net/if.h>
#include <net/if_dl.h>
#include <net/route.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <sys/types.h>
#include <unistd.h>

static mach_port_t g_host = MACH_PORT_NULL;
static pthread_once_t g_host_once = PTHREAD_ONCE_INIT;

static void cs_init_host(void) {
    g_host = mach_host_self();
}

mach_port_t cs_mach_host_self_cached(void) {
    pthread_once(&g_host_once, cs_init_host);
    return g_host;
}

uint32_t cs_iff_up(void) { return (uint32_t)IFF_UP; }
uint32_t cs_iff_running(void) { return (uint32_t)IFF_RUNNING; }
uint32_t cs_iff_loopback(void) { return (uint32_t)IFF_LOOPBACK; }
int32_t cs_net_rt_iflist2(void) { return (int32_t)NET_RT_IFLIST2; }

int cs_iflist2_parse(const uint8_t *buf, size_t len, cs_if_counters *out, int cap) {
    if (!buf || !out || cap <= 0) return -1;
    size_t off = 0;
    int n = 0;
    const size_t data_off = offsetof(struct sockaddr_dl, sdl_data);

    while (off + 4 <= len && n < cap) {
        uint16_t msglen = 0;
        memcpy(&msglen, buf + off, sizeof msglen);
        if (msglen < 4 || off + msglen > len) break;
        uint8_t type = buf[off + offsetof(struct if_msghdr, ifm_type)];

        if (type == RTM_IFINFO2 && msglen >= sizeof(struct if_msghdr2)) {
            struct if_msghdr2 ifm;
            memcpy(&ifm, buf + off, sizeof ifm);
            cs_if_counters *c = &out[n];
            memset(c, 0, sizeof *c);
            c->index    = ifm.ifm_index;
            c->flags    = (uint32_t)ifm.ifm_flags;
            c->type     = ifm.ifm_data.ifi_type;
            c->ibytes   = ifm.ifm_data.ifi_ibytes;
            c->obytes   = ifm.ifm_data.ifi_obytes;
            c->ipackets = ifm.ifm_data.ifi_ipackets;
            c->opackets = ifm.ifm_data.ifi_opackets;
            c->ierrors  = ifm.ifm_data.ifi_ierrors;
            c->oerrors  = ifm.ifm_data.ifi_oerrors;

            size_t remain = msglen - sizeof(struct if_msghdr2);
            if ((ifm.ifm_addrs & RTA_IFP) && remain >= data_off) {
                const uint8_t *sa = buf + off + sizeof(struct if_msghdr2);
                uint8_t sa_len = sa[offsetof(struct sockaddr_dl, sdl_len)];
                uint8_t family = sa[offsetof(struct sockaddr_dl, sdl_family)];
                uint8_t nlen   = sa[offsetof(struct sockaddr_dl, sdl_nlen)];
                size_t limit = remain < sa_len ? remain : sa_len;
                if (family == AF_LINK && nlen > 0 && data_off + nlen <= limit) {
                    size_t cp = nlen < sizeof c->name - 1 ? nlen : sizeof c->name - 1;
                    memcpy(c->name, sa + data_off, cp);
                }
            }
            n++;
        }
        off += msglen;
    }
    return n;
}

int cs_list_if_names(cs_if_name_entry *out, int cap) {
    if (!out || cap <= 0) return -1;
    struct if_nameindex *list = if_nameindex();
    if (!list) return -1;
    int n = 0;
    for (struct if_nameindex *p = list; p->if_index != 0 && p->if_name != NULL && n < cap; ++p) {
        out[n].index = p->if_index;
        memset(out[n].name, 0, sizeof out[n].name);
        strncpy(out[n].name, p->if_name, sizeof out[n].name - 1);
        n++;
    }
    if_freenameindex(list);
    return n;
}

int cs_list_ipv4_interfaces(cs_if_ipv4_entry *out, int cap) {
    if (!out || cap <= 0) return -1;
    struct ifaddrs *ifap = NULL;
    if (getifaddrs(&ifap) != 0 || !ifap) return -1;
    int n = 0;
    for (struct ifaddrs *ifa = ifap; ifa != NULL && n < cap; ifa = ifa->ifa_next) {
        if (!ifa->ifa_name || !ifa->ifa_addr) continue;
        if (ifa->ifa_addr->sa_family != AF_INET) continue;
        struct sockaddr_in sin;
        memcpy(&sin, ifa->ifa_addr, sizeof sin);
        memset(&out[n], 0, sizeof out[n]);
        strncpy(out[n].name, ifa->ifa_name, sizeof out[n].name - 1);
        out[n].ipv4_host_order = ntohl(sin.sin_addr.s_addr);
        out[n].flags = ifa->ifa_flags;
        n++;
    }
    freeifaddrs(ifap);
    return n;
}

int cs_list_link32_counters(cs_if_link32_entry *out, int cap) {
    if (!out || cap <= 0) return -1;
    struct ifaddrs *ifap = NULL;
    if (getifaddrs(&ifap) != 0 || !ifap) return -1;
    int n = 0;
    for (struct ifaddrs *ifa = ifap; ifa != NULL && n < cap; ifa = ifa->ifa_next) {
        if (!ifa->ifa_name || !ifa->ifa_addr || !ifa->ifa_data) continue;
        if (ifa->ifa_addr->sa_family != AF_LINK) continue;
        struct if_data data;
        memcpy(&data, ifa->ifa_data, sizeof data);
        memset(&out[n], 0, sizeof out[n]);
        strncpy(out[n].name, ifa->ifa_name, sizeof out[n].name - 1);
        out[n].flags = ifa->ifa_flags;
        out[n].ibytes32 = data.ifi_ibytes;
        out[n].obytes32 = data.ifi_obytes;
        n++;
    }
    freeifaddrs(ifap);
    return n;
}

size_t cs_test_write_ifinfo2(
    uint8_t *dst,
    size_t dst_cap,
    uint32_t ifindex,
    uint32_t flags,
    const char *name,
    uint64_t ibytes,
    uint64_t obytes
) {
    if (!dst) return 0;
    size_t name_len = name ? strlen(name) : 0;
    if (name_len > 255) name_len = 255;
    size_t sdl_raw = offsetof(struct sockaddr_dl, sdl_data) + name_len;
    if (sdl_raw < sizeof(struct sockaddr_dl)) sdl_raw = sizeof(struct sockaddr_dl);
    size_t sdl_aligned = (sdl_raw + 3U) & ~3U;
    size_t total = sizeof(struct if_msghdr2) + sdl_aligned;
    if (total > dst_cap || total > UINT16_MAX) return 0;

    memset(dst, 0, total);
    struct if_msghdr2 ifm;
    memset(&ifm, 0, sizeof ifm);
    ifm.ifm_msglen = (u_short)total;
    ifm.ifm_version = RTM_VERSION;
    ifm.ifm_type = RTM_IFINFO2;
    ifm.ifm_addrs = RTA_IFP;
    ifm.ifm_flags = (int)flags;
    ifm.ifm_index = (u_short)ifindex;
    ifm.ifm_data.ifi_ibytes = ibytes;
    ifm.ifm_data.ifi_obytes = obytes;
    memcpy(dst, &ifm, sizeof ifm);

    uint8_t *sa = dst + sizeof(struct if_msghdr2);
    sa[offsetof(struct sockaddr_dl, sdl_len)] = (uint8_t)sdl_raw;
    sa[offsetof(struct sockaddr_dl, sdl_family)] = AF_LINK;
    sa[offsetof(struct sockaddr_dl, sdl_nlen)] = (uint8_t)name_len;
    if (name_len > 0) {
        memcpy(sa + offsetof(struct sockaddr_dl, sdl_data), name, name_len);
    }
    return total;
}

size_t cs_test_write_newmaddr2(uint8_t *dst, size_t dst_cap) {
    size_t total = 16;
    if (!dst || dst_cap < total) return 0;
    memset(dst, 0, total);
    uint16_t msglen = (uint16_t)total;
    memcpy(dst, &msglen, sizeof msglen);
    dst[offsetof(struct if_msghdr, ifm_type)] = RTM_NEWMADDR2;
    return total;
}

uint32_t cs_proc_pidpath_maxsize(void) {
    return (uint32_t)PROC_PIDPATHINFO_MAXSIZE;
}

int cs_proc_listallpids(pid_t *buffer, int buffersize) {
    return proc_listallpids(buffer, buffersize);
}

int cs_proc_get_short_info(pid_t pid, cs_proc_short_info *out) {
    if (!out) return -1;
    struct proc_bsdshortinfo info;
    int ret = proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, (int)sizeof info);
    if (ret != (int)sizeof info) return -1;
    out->uid = info.pbsi_uid;
    memset(out->comm, 0, sizeof out->comm);
    memcpy(out->comm, info.pbsi_comm, sizeof info.pbsi_comm);
    out->comm[sizeof out->comm - 1] = '\0';
    return 0;
}

int cs_proc_pidpath(pid_t pid, char *buf, uint32_t bufsize) {
    return proc_pidpath(pid, buf, bufsize);
}

int cs_proc_get_rusage(pid_t pid, cs_proc_rusage_info *out) {
    if (!out) return -1;
    struct rusage_info_v4 ri;
    memset(&ri, 0, sizeof ri);
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&ri) != 0) {
        return -1;
    }
    out->user_time = ri.ri_user_time;
    out->system_time = ri.ri_system_time;
    out->phys_footprint = ri.ri_phys_footprint;
    return 0;
}

int cs_get_swap_usage(uint64_t *used_bytes, uint64_t *total_bytes) {
    if (!used_bytes || !total_bytes) return -1;
    struct xsw_usage xsw;
    size_t sz = sizeof xsw;
    if (sysctlbyname("vm.swapusage", &xsw, &sz, NULL, 0) != 0) {
        return -1;
    }
    *used_bytes = xsw.xsu_used;
    *total_bytes = xsw.xsu_total;
    return 0;
}

int cs_tcp_probe_localhost(uint16_t port, int timeout_ms) {
    if (port == 0) return 0;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return 0;

    int flags = fcntl(fd, F_GETFL, 0);
    if (flags < 0 || fcntl(fd, F_SETFL, flags | O_NONBLOCK) < 0) {
        close(fd);
        return 0;
    }

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);

    int rc = connect(fd, (struct sockaddr *)&addr, sizeof addr);
    if (rc == 0) {
        close(fd);
        return 1;
    }
    if (errno != EINPROGRESS) {
        close(fd);
        return 0;
    }

    struct pollfd pfd;
    pfd.fd = fd;
    pfd.events = POLLOUT;
    pfd.revents = 0;

    int prc = poll(&pfd, 1, timeout_ms > 0 ? timeout_ms : 300);
    int ok = 0;
    if (prc > 0 && (pfd.revents & (POLLOUT | POLLERR | POLLHUP))) {
        int err = 0;
        socklen_t errlen = sizeof err;
        if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &errlen) == 0 && err == 0) {
            ok = 1;
        }
    }
    close(fd);
    return ok;
}
