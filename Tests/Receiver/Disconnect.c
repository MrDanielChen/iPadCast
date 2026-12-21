// Close the sending side without sending media. Each EOF must release the
// accepted socket, while the same loopback listener stays available.
#include "Interface.h"
#include "raop_rtp_mirror.h"
#include <assert.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <poll.h>
#include <stdio.h>
#include <unistd.h>

int main(void) {
    assert(lc_link_select(if_nametoindex("lo0"), 1) == 0);
    logger_t *log = logger_init();
    raop_callbacks_t callbacks = {0};
    unsigned char fixture[16] = {0};
    raop_rtp_mirror_t *mirror = raop_rtp_mirror_init(log, &callbacks, NULL, "127.0.0.1", 4, fixture);
    assert(mirror);
    unsigned short port = 0;
    raop_rtp_mirror_start(mirror, &port, 0);
    assert(port);
    struct sockaddr_in address = {.sin_len=sizeof(address), .sin_family=AF_INET,
        .sin_addr.s_addr=htonl(INADDR_LOOPBACK), .sin_port=htons(port)};
    int failed = 0;
    for (int i = 0; i < 20; i++) {
        int fd = socket(AF_INET, SOCK_STREAM, 0);
        assert(fd >= 0 && !connect(fd, (struct sockaddr *)&address, sizeof address));
        assert(!shutdown(fd, SHUT_WR));
        struct pollfd check = {fd, POLLIN, 0};
        char data;
        if (poll(&check, 1, 1000) < 1 || recv(fd, &data, 1, MSG_DONTWAIT) != 0) {
            fprintf(stderr, "The receiver kept the previous stream open on disconnect %d.\n", i + 1);
            failed = 1;
        }
        close(fd);
        if (failed) break;
    }
    raop_rtp_mirror_destroy(mirror);
    logger_destroy(log);
    if (!failed) puts("Mirror socket closed on all 20 disconnects.");
    return failed;
}
