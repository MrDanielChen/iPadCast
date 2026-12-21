#include "Interface.h"

#include <errno.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <string.h>

unsigned int lc_link_index;
int lc_link_ipv6;
unsigned int lc_wireless_direct;
int lc_wifi_dual;
static int wifi6Address(const struct sockaddr_in6 *address);
static struct sockaddr_storage local;

int lc_link_select(unsigned int index, int wifi) {
    lc_link_index = 0;
    lc_link_ipv6 = !wifi;
    lc_wifi_dual = wifi && index && index != if_nametoindex("lo0");
    lc_wireless_direct = lc_wifi_dual ? if_nametoindex("awdl0") : 0;
    memset(&local, 0, sizeof local);
    struct ifaddrs *list = NULL;
    if (!index || getifaddrs(&list)) return -1;
    for (struct ifaddrs *p = list; p; p = p->ifa_next) {
        if (!p->ifa_addr || !(p->ifa_flags & IFF_UP) || !(p->ifa_flags & IFF_RUNNING) ||
            if_nametoindex(p->ifa_name) != index) continue;
        if (lc_link_ipv6) {
            if (p->ifa_addr->sa_family != AF_INET6) continue;
            struct sockaddr_in6 addr = *(const struct sockaddr_in6 *)p->ifa_addr;
            if (!IN6_IS_ADDR_LINKLOCAL(&addr.sin6_addr) ||
                (addr.sin6_scope_id && addr.sin6_scope_id != index)) continue;
            addr.sin6_scope_id = index;
            memcpy(&local, &addr, sizeof addr);
        } else {
            if (p->ifa_addr->sa_family != AF_INET) continue;
            const struct sockaddr_in *addr = (const struct sockaddr_in *)p->ifa_addr;
            if (addr->sin_addr.s_addr == INADDR_ANY || addr->sin_addr.s_addr == INADDR_BROADCAST ||
                (ntohl(addr->sin_addr.s_addr) >> 16) == 0xa9fe ||
                IN_MULTICAST(ntohl(addr->sin_addr.s_addr))) continue;
            memcpy(&local, addr, sizeof *addr);
        }
        lc_link_index = index;
        break;
    }
    freeifaddrs(list);
    return lc_link_index ? 0 : -1;
}

static int constrain(int fd) {
    return setsockopt(fd, lc_link_ipv6 ? IPPROTO_IPV6 : IPPROTO_IP,
                      lc_link_ipv6 ? IPV6_BOUND_IF : IP_BOUND_IF,
                      &lc_link_index, sizeof lc_link_index);
}

int lc_link_bind(int fd, unsigned short port) {
    if (!lc_link_index) {
        errno = EADDRNOTAVAIL;
        return -1;
    }
    if (constrain(fd)) return -1;
    struct sockaddr_storage target = local;
    if (lc_link_ipv6) {
        int one = 1;
        if (setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &one, sizeof one)) return -1;
        ((struct sockaddr_in6 *)&target)->sin6_port = htons(port);
    } else {
        ((struct sockaddr_in *)&target)->sin_port = htons(port);
    }
    return bind(fd, (struct sockaddr *)&target, target.ss_len);
}

int lc_link_peer(const struct sockaddr_storage *peer) {
    if (lc_link_index && lc_wifi_dual && peer->ss_family == AF_INET6) {
        const struct sockaddr_in6 *v6 = (const struct sockaddr_in6 *)peer;
        if (IN6_IS_ADDR_LINKLOCAL(&v6->sin6_addr)) return wifi6Address(v6);
        return !IN6_IS_ADDR_UNSPECIFIED(&v6->sin6_addr) && !IN6_IS_ADDR_MULTICAST(&v6->sin6_addr) &&
               !IN6_IS_ADDR_V4MAPPED(&v6->sin6_addr) && !IN6_IS_ADDR_LOOPBACK(&v6->sin6_addr);
    }
    if (!lc_link_index || peer->ss_family != local.ss_family) return 0;
    if (lc_link_ipv6) {
        const struct sockaddr_in6 *remote = (const struct sockaddr_in6 *)peer;
        return IN6_IS_ADDR_LINKLOCAL(&remote->sin6_addr) && remote->sin6_scope_id == lc_link_index;
    }
    uint32_t addr = ((const struct sockaddr_in *)peer)->sin_addr.s_addr;
    return addr != INADDR_ANY && addr != INADDR_BROADCAST && !IN_MULTICAST(ntohl(addr));
}

int lc_link_accept(int fd, const struct sockaddr_storage *peer) {
    if (!lc_link_peer(peer)) return -1;
    // On Darwin the accepted socket inherits the interface from its listener.
    if (lc_wifi_dual && peer->ss_family == AF_INET6) {
        struct sockaddr_in6 bound;
        socklen_t len = sizeof bound;
        if (getsockname(fd, (struct sockaddr *)&bound, &len) || !wifi6Address(&bound)) return -1;
        unsigned int target = bound.sin6_scope_id ? bound.sin6_scope_id : lc_link_index;
        if (setsockopt(fd, IPPROTO_IPV6, IPV6_BOUND_IF, &target, sizeof target)) return -1;
    } else {
        unsigned int index = 0;
        socklen_t size = sizeof index;
        if (getsockopt(fd, lc_link_ipv6 ? IPPROTO_IPV6 : IPPROTO_IP,
                       lc_link_ipv6 ? IPV6_BOUND_IF : IP_BOUND_IF, &index, &size) || index != lc_link_index)
            if (constrain(fd)) return -1;
    }
    int one = 1;
    if (setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one)) return -1;
    struct timeval limit = {2, 0};
    if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof limit) ||
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, sizeof limit)) return -1;
    return 0;
}

// In wireless mode Bonjour may resolve the receiver to IPv6, including
// a link-local address on Apple's direct Wi-Fi interface. Keep the IPv4
// socket pinned. Validate the IPv6 destination and scope on every accept.
static int wifi6Address(const struct sockaddr_in6 *address) {
    if (IN6_IS_ADDR_LINKLOCAL(&address->sin6_addr))
        return address->sin6_scope_id && (address->sin6_scope_id == lc_link_index ||
                                         address->sin6_scope_id == lc_wireless_direct);
    struct ifaddrs *list = NULL;
    int ok = 0;
    if (getifaddrs(&list)) return 0;
    for (struct ifaddrs *p = list; p; p = p->ifa_next) {
        if (p->ifa_addr && p->ifa_addr->sa_family == AF_INET6 && if_nametoindex(p->ifa_name) == lc_link_index &&
            IN6_ARE_ADDR_EQUAL(&address->sin6_addr, &((struct sockaddr_in6 *)p->ifa_addr)->sin6_addr)) {
            ok = 1;
            break;
        }
    }
    freeifaddrs(list);
    return ok;
}

int lc_bind_family(int fd, unsigned short port, int ipv6) {
    if (!ipv6 || !lc_wifi_dual) return lc_link_bind(fd, port);
    int one = 1;
    struct sockaddr_in6 target = { .sin6_len = sizeof(target), .sin6_family = AF_INET6,
                                  .sin6_port = htons(port), .sin6_addr = IN6ADDR_ANY_INIT };
    if (setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &one, sizeof one)) return -1;
    return bind(fd, (struct sockaddr *)&target, sizeof target);
}
