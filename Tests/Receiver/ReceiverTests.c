#include "Receiver.h"
#include "Interface.h"
#include "netutils.h"
#include <arpa/inet.h>
#include <assert.h>
#include <dns_sd.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <net/if.h>
#include <plist/plist.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// Stub only mDNS registration in the test executable. No announcements leave
// this process. The actual TCP/UDP and RTSP server run on loopback.
static int active, failAt, ready, failures, names;
static uint16_t port;
static atomic_int pinCount;
static char identifier[19];

DNSServiceErrorType DNSServiceRegister(DNSServiceRef *ref, DNSServiceFlags flags, uint32_t index,
        const char *name, const char *type, const char *domain, const char *host, uint16_t p,
        uint16_t size, const void *txt, DNSServiceRegisterReply reply, void *context) {
    assert(index == if_nametoindex("lo0") && index > 0);
    assert(p && txt && (active == 0 ? !reply : !!reply));
    if (failAt == active + 1) return kDNSServiceErr_BadInterfaceIndex;
    if (active == 0) {
        assert(strcmp(type, "_raop._tcp") == 0 && strstr(name, "@iPadCast Test"));
        uint8_t len;
        const char *sf = TXTRecordGetValuePtr(size, txt, "sf", &len);
        assert(sf && len == 4 && !memcmp(sf, "0x8c", 4));
        port = p;
    } else {
        assert(strcmp(type, "_airplay._tcp") == 0 && !strcmp(name, "iPadCast Test"));
        assert(p == port);
        uint8_t len;
        const char *pw = TXTRecordGetValuePtr(size, txt, "pw", &len);
        assert(pw && len == 4 && !memcmp(pw, "true", 4));
        const char *id = TXTRecordGetValuePtr(size, txt, "deviceid", &len);
        assert(id && len == 17);
        if (identifier[0]) assert(!memcmp(identifier, id, len));
        else memcpy(identifier, id, len);
    }
    *ref = (DNSServiceRef)malloc(1);
    if (reply) reply(*ref, 0, 0, "iPadCast Test (2)", type, "local.", context);
    active++;
    return kDNSServiceErr_NoError;
}

void DNSServiceRefDeallocate(DNSServiceRef ref) {
    assert(active > 0 && ref);
    free(ref);
    active--;
}

static void event(void *ctx, int event, const char *message) {
    assert(ctx == &active && message);
    if (event == LC_NAME) { assert(!strcmp(message, "iPadCast Test (2)")); names++; }
    if (event == LC_READY) ready++;
    if (event == LC_ERROR) failures++;
    if (event == LC_PIN) {
        assert(strlen(message) == 4 && strspn(message, "0123456789") == 4);
        atomic_fetch_add(&pinCount, 1);
    }
}

static void stream(void *ctx, const uint8_t *data, int length, int flag) {
    assert(!"unexpected stream in control test");
}

static void audio(void *ctx, const uint8_t *data, int length, int ct, uint32_t rtp_time) {
    assert(!"unexpected audio in control test");
}

static uint64_t number(plist_t dict, const char *key) {
    uint64_t value = 0;
    plist_get_uint_val(plist_dict_get_item(dict, key), &value);
    return value;
}

static void checkDisplay(int fd, int width, int height, int fps, int hevc) {
    const char *query = "GET /info RTSP/1.0\r\nCSeq: 1\r\n\r\n";
    assert(write(fd, query, strlen(query)) == (ssize_t)strlen(query));
    char response[8192] = {0};
    size_t used = 0;
    char *body = NULL;
    int length = 0;
    do {
        ssize_t n = read(fd, response + used, sizeof response - used - 1);
        if (n < 1) perror("reading RTSP response");
        assert(n > 0);
        used += n;
        body = strstr(response, "\r\n\r\n");
        if (body) {
            body += 4;
            assert(!strncmp(response, "RTSP/1.0 200", 12));
            char *h = strcasestr(response, "content-length:");
            assert(h);
            length = atoi(h + 15);
            assert(length > 0 && length < (int)sizeof response);
        }
    } while (!body || body + length > response + used);

    plist_t info = NULL;
    assert(plist_from_bin(body, length, &info) == PLIST_ERR_SUCCESS);
    plist_t display = plist_array_get_item(plist_dict_get_item(info, "displays"), 0);
    assert(number(display, "widthPixels") == (uint64_t)width);
    assert(number(display, "heightPixels") == (uint64_t)height);
    assert(number(display, "maxFPS") == (uint64_t)fps);
    assert(((number(info, "features") >> 42) & 1) == hevc);
    plist_free(info);

    int before = atomic_load(&pinCount);
    const char *pair = "POST /pair-pin-start RTSP/1.0\r\nCSeq: 2\r\nContent-Length: 0\r\n\r\n";
    assert(write(fd, pair, strlen(pair)) == (ssize_t)strlen(pair));
    assert(read(fd, response, sizeof response) > 0);
    assert(atomic_load(&pinCount) == before + 1);
}

static void checkSockets(int wifi, int width, int height, int fps, int hevc) {
    unsigned short localPort = 0;
    assert(netutils_init_socket(&localPort, wifi, 0) < 0); // fail closed for wrong family
    int d = netutils_init_socket(&localPort, !wifi, 1);
    assert(d >= 0 && localPort > 0);
    unsigned int i = 0;
    socklen_t len = sizeof i;
    assert(getsockopt(d, wifi ? IPPROTO_IP : IPPROTO_IPV6,
        wifi ? IP_BOUND_IF : IPV6_BOUND_IF, &i, &len) == 0 && i == lc_link_index);
    struct sockaddr_storage endpoint;
    socklen_t size = sizeof endpoint;
    assert(!getsockname(d, (struct sockaddr *)&endpoint, &size));
    close(d);
    assert(lc_link_peer(&endpoint));
    if (wifi) {
        struct sockaddr_in *v4 = (struct sockaddr_in *)&endpoint;
        assert(v4->sin_addr.s_addr == htonl(INADDR_LOOPBACK));
        v4->sin_port = port;
    } else {
        struct sockaddr_in6 *v6 = (struct sockaddr_in6 *)&endpoint;
        assert(IN6_IS_ADDR_LINKLOCAL(&v6->sin6_addr) && v6->sin6_scope_id == i);
        v6->sin6_port = port;
        struct sockaddr_storage copy;
        char addr[80];
        snprintf(addr, sizeof addr, "fe80::1%%%u", i);
        assert(netutils_parse_address(AF_INET6, addr, &copy, sizeof copy) > 0);
        assert(lc_link_peer(&copy));
        assert(netutils_parse_address(AF_INET6, "fe80::1", &copy, sizeof copy) < 0);
        assert(netutils_parse_address(AF_INET6, "::1", &copy, sizeof copy) < 0);
    }
    // Some macOS network filters wait for authorization on a link-local
    // self-connection, even on lo0. Avoid initiating one in unattended runs.
    if (!wifi && !getenv("IPADCAST_TEST_LINK_LOCAL")) return;
    int fd = socket(endpoint.ss_family, SOCK_STREAM, 0);
    assert(fd >= 0);
    int flags = fcntl(fd, F_GETFL);
    assert(flags >= 0 && !fcntl(fd, F_SETFL, flags | O_NONBLOCK));
    struct timeval timeout = {2, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout);
    if (connect(fd, (struct sockaddr *)&endpoint, size)) {
        assert(errno == EINPROGRESS);
        struct pollfd out = {fd, POLLOUT, 0};
        assert(poll(&out, 1, 3000) == 1 && (out.revents & POLLOUT));
        int error;
        socklen_t size = sizeof error;
        assert(!getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) && !error);
    }
    assert(!fcntl(fd, F_SETFL, flags));
    checkDisplay(fd, width, height, fps, hevc);
    close(fd);
}

int main(void) {
    unsigned int index = if_nametoindex("lo0");
    assert(index);
    assert(lc_receiver_start("iPadCast Test", 1920, 1080, 30, 0, stream, event, &active, 0, 0));
    assert(!active && !ready && failures == 1);
    for (failAt = 1; failAt <= 2; failAt++) {
        assert(lc_receiver_start("iPadCast Test", 1920, 1080, 30, 0, stream, event, &active, index, 1));
        assert(!active && !ready && failures == failAt + 1);
    }
    failAt = 0;
    int widths[] = {1920, 2560, 3840};
    uint16_t previous = 0;
    for (int t = 0; t < 12; t++) {
        int wifi = !(t % 2), hevc = !!(t % 4 >= 2);
        int width = widths[t % 3], height = width * 9 / 16, fps = hevc ? 60 : 30;
        lc_receiver_set_audio(audio);
        assert(!lc_receiver_start("iPadCast Test", width, height, fps, hevc, stream, event, &active, index, wifi));
        assert(active == 2 && ready == t + 1 && names == ready);
        // A cached Bonjour entry should keep working across a route change.
        if (previous) assert(previous == port);
        previous = port;
        checkSockets(wifi, width, height, fps, hevc);
        lc_receiver_stop();
        lc_receiver_stop();
        assert(active == 0 && lc_link_index == 0);
    }
    assert(atomic_load(&pinCount) == (getenv("IPADCAST_TEST_LINK_LOCAL") ? 12 : 6));
    printf("Receiver OK: 12 IPv4/IPv6 starts, scoped sockets, %d RTSP display + PIN checks, simulated DNS-SD\n",
           atomic_load(&pinCount));
}
