/* Minimal AF_UNIX SOCK_DGRAM test helper for verifying sd_notify datagrams.
 * Copyright (c) 2026 Florian Fischer
 * SPDX-License-Identifier: MIT
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <stddef.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

int kostal_test_dgram_bind(const char *path) {
    struct sockaddr_un addr;
    struct timeval tv;
    size_t path_len;
    int fd;

    if (path == NULL || path[0] == '\0') {
        return -1;
    }

    path_len = strlen(path);
    if (path_len >= sizeof(addr.sun_path)) {
        return -1;
    }

    unlink(path);

    fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0) {
        return -1;
    }

    tv.tv_sec = 0;
    tv.tv_usec = 500000;
    (void)setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    memcpy(addr.sun_path, path, path_len + 1);

    if (bind(fd, (const struct sockaddr *)&addr,
             (socklen_t)(offsetof(struct sockaddr_un, sun_path) + path_len + 1)) < 0) {
        close(fd);
        return -1;
    }

    return fd;
}

int kostal_test_dgram_recv(int fd, char *buf, int buf_len) {
    ssize_t n;

    if (fd < 0 || buf == NULL || buf_len <= 1) {
        return -1;
    }

    n = recv(fd, buf, (size_t)(buf_len - 1), 0);
    if (n < 0) {
        buf[0] = '\0';
        return -1;
    }

    buf[n] = '\0';
    return (int)n;
}

void kostal_test_dgram_close(int fd, const char *path) {
    if (fd >= 0) {
        close(fd);
    }
    if (path != NULL && path[0] != '\0') {
        unlink(path);
    }
}
