/* Minimal dependency-free sd_notify(3) implementation for Linux systemd.
 * Copyright (c) 2026 Florian Fischer
 * SPDX-License-Identifier: MIT
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int kostal_sd_notify(const char *state) {
    const char *sock_path;
    struct sockaddr_un addr;
    size_t path_len;
    socklen_t addr_len;
    int fd;
    ssize_t sent;

    if (state == NULL || state[0] == '\0') {
        return 0;
    }

    sock_path = getenv("NOTIFY_SOCKET");
    if (sock_path == NULL || sock_path[0] == '\0') {
        return 0;
    }

    path_len = strlen(sock_path);
    if (path_len < 2 || path_len >= sizeof(addr.sun_path)) {
        return -1;
    }

    if (sock_path[0] != '/' && sock_path[0] != '@') {
        return -1;
    }

    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    memcpy(addr.sun_path, sock_path, path_len);

    if (sock_path[0] == '@') {
        addr.sun_path[0] = '\0';
        addr_len = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + path_len);
    } else {
        addr_len = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + path_len + 1);
    }

    fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0) {
        return -1;
    }

    sent = sendto(fd, state, strlen(state), MSG_NOSIGNAL,
                  (const struct sockaddr *)&addr, addr_len);
    close(fd);

    return (sent >= 0) ? 1 : -1;
}

long kostal_getpid(void) {
    return (long)getpid();
}
