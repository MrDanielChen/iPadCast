// Optional physical adapter check. Binds ephemeral TCP and UDP sockets without
// listening, making a connection, advertising services, or transmitting traffic.
#include "Interface.h"
#include "netutils.h"
#include <assert.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc != 3 || (strcmp(argv[1], "usb") && strcmp(argv[1], "wifi"))) {
        fprintf(stderr, "Usage: CheckBinding usb|wifi interface-name\n");
        return 2;
    }
    int wifi = !strcmp(argv[1], "wifi");
    unsigned index = if_nametoindex(argv[2]);
    if (lc_link_select(index, wifi)) {
        fprintf(stderr, "The requested interface has no eligible address.\n");
        return 1;
    }
    struct ifaddrs *list;
    assert(!getifaddrs(&list));
    for (int udp = 0; udp < 2; ++udp) {
        unsigned short port = 0;
        int fd = netutils_init_socket(&port, !wifi, udp);
        assert(fd >= 0 && port);
        unsigned actual = 0;
        socklen_t size = sizeof actual;
        assert(!getsockopt(fd, wifi ? IPPROTO_IP : IPPROTO_IPV6, wifi ? IP_BOUND_IF : IPV6_BOUND_IF,
                           &actual, &size));
        assert(actual && actual == index);
        struct sockaddr_storage endpoint;
        size = sizeof endpoint;
        assert(!getsockname(fd, (struct sockaddr *)&endpoint, &size));
        assert(lc_link_peer(&endpoint));
        int matches = 0;
        for (struct ifaddrs *p = list; p; p = p->ifa_next) {
            if (!p->ifa_addr || p->ifa_addr->sa_family != endpoint.ss_family ||
                strcmp(p->ifa_name, argv[2])) continue;
            if (wifi) {
                struct sockaddr_in *v4 = (struct sockaddr_in *)&endpoint;
                struct sockaddr_in *expected = (struct sockaddr_in *)p->ifa_addr;
                matches += v4->sin_addr.s_addr == expected->sin_addr.s_addr && ntohs(v4->sin_port) == port;
            } else {
                struct sockaddr_in6 *v6 = (struct sockaddr_in6 *)&endpoint;
                struct sockaddr_in6 *expected = (struct sockaddr_in6 *)p->ifa_addr;
                matches += IN6_ARE_ADDR_EQUAL(&v6->sin6_addr, &expected->sin6_addr) &&
                           v6->sin6_scope_id == index && ntohs(v6->sin6_port) == port;
            }
        }
        assert(matches > 0);
        if (wifi && lc_wifi_dual) {
            unsigned short samePort = port;
            int fd6 = netutils_init_socket(&samePort, 1, udp);
            assert(fd6 >= 0 && samePort == port);
            int only = 0;
            size = sizeof only;
            assert(!getsockopt(fd6, IPPROTO_IPV6, IPV6_V6ONLY, &only, &size) && only);
            struct sockaddr_storage peer = {0};
            struct sockaddr_in6 *v6 = (struct sockaddr_in6 *)&peer;
            v6->sin6_family = AF_INET6;
            v6->sin6_addr.s6_addr[0] = 0xfe;
            v6->sin6_addr.s6_addr[1] = 0x80;
            v6->sin6_addr.s6_addr[15] = 1;
            v6->sin6_scope_id = index;
            assert(lc_link_peer(&peer));
            v6->sin6_scope_id = if_nametoindex("lo0");
            assert(!lc_link_peer(&peer));
            v6->sin6_scope_id = 0;
            assert(!lc_link_peer(&peer));
            close(fd6);
        }
        close(fd);
    }
    freeifaddrs(list);
    printf("%s %s: TCP and UDP bound to the expected address and interface.\n", argv[1], argv[2]);
}
