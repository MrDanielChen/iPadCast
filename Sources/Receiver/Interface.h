#pragma once
#include <netinet/in.h>
#include <sys/socket.h>

// One validated interface is constant until all UxPlay workers have stopped.
extern unsigned int lc_link_index;
extern int lc_link_ipv6;
int lc_link_select(unsigned int index, int wifi);
int lc_link_bind(int fd, unsigned short port);
int lc_link_peer(const struct sockaddr_storage *peer);
int lc_link_accept(int fd, const struct sockaddr_storage *peer);
void lc_service_name(const char *name, int error);
extern unsigned int lc_wireless_direct;
extern int lc_wifi_dual;
int lc_bind_family(int fd, unsigned short port, int ipv6);
