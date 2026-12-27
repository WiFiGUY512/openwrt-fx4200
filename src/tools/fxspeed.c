// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
/* fx-speed: tiny TCP throughput endpoint. Listens on a port; each connection sends one byte:
   'U' = client uploads (we read and discard), 'D' = we send zeros until the client closes. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <signal.h>
#include <sys/socket.h>
#include <netinet/in.h>
static char buf[1 << 18];
int main(int argc, char **argv) {
	int port = argc > 1 ? atoi(argv[1]) : 5201, one = 1;
	if (port < 1 || port > 65535) { fprintf(stderr, "the port is a number from 1 to 65535\n"); return 1; }
	int s = socket(AF_INET, SOCK_STREAM, 0);
	if (s < 0) { perror("socket"); return 1; }
	struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
	setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
	if (bind(s, (void *)&a, sizeof a) || listen(s, 16)) { perror("listen"); return 1; }
	signal(SIGCHLD, SIG_IGN); signal(SIGPIPE, SIG_IGN);
	for (;;) {
		int c = accept(s, 0, 0); char m;
		if (c < 0) continue;
		if (fork() == 0) {
			if (read(c, &m, 1) == 1) {
				if (m == 'D') while (write(c, buf, sizeof buf) > 0);
				else while (read(c, buf, sizeof buf) > 0);
			}
			_exit(0);
		}
		close(c);
	}
}
