// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
// fakegps: a stand-in for a GPS receiver, for trying /lib/fx/time.sh in a virtual router.
// It hands chronyd one reading a second over its SOCK interface. Its "satellite time" is the clock as it stood
// when this started (the test sets it from the internet just before) carried on by the machine's raw timer,
// which no time daemon steers: so it does not follow the clock it is meant to correct. A chosen number of
// milliseconds is added (read anew from a file each second, so a test can make the "receiver" go wrong or
// silent while it runs). A file holding the word "silent" stops the readings.
//   fakegps SOCKET OFFSETFILE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
#include "../fxfeed.h"	/* the same hold-back rule the real listener uses */

static double now(clockid_t c) { struct timespec t; clock_gettime(c, &t); return t.tv_sec + t.tv_nsec / 1e9; }

struct sock_sample { struct timeval tv; double offset; int pulse; int leap; int _pad; int magic; };

int main(int argc, char **argv)
{
	if (argc < 3) { fprintf(stderr, "use: fakegps SOCKET OFFSETFILE\n"); return 2; }
	int s = socket(AF_UNIX, SOCK_DGRAM, 0);
	struct sockaddr_un a = { .sun_family = AF_UNIX };
	strncpy(a.sun_path, argv[1], sizeof a.sun_path - 1);
	double real0 = now(CLOCK_REALTIME), raw0 = now(CLOCK_MONOTONIC_RAW);
	for (;;) {
		char w[64] = "0";
		FILE *f = fopen(argv[2], "r");
		if (f) { if (!fgets(w, sizeof w, f)) strcpy(w, "0"); fclose(f); }
		if (strncmp(w, "silent", 6)) {
			struct sock_sample m = { .magic = 0x534f434b };
			struct timespec t; clock_gettime(CLOCK_REALTIME, &t);
			m.tv.tv_sec = t.tv_sec; m.tv.tv_usec = t.tv_nsec / 1000;
			double sat = real0 + (now(CLOCK_MONOTONIC_RAW) - raw0);
			// a little noise, as a real receiver has: up to +-0.1 ms
			m.offset = sat - (t.tv_sec + t.tv_nsec / 1e9) + atof(w) / 1000.0 + ((rand() % 201) - 100) / 1e6;
			double held;
			int pass = feed_gate(m.offset, now(CLOCK_MONOTONIC), &held);
			if (pass) sendto(s, &m, sizeof m, 0, (struct sockaddr *)&a, sizeof a);
			// what it is doing, for the test to read
			FILE *st = fopen("/tmp/fakegps.state", "w");
			if (st) { fprintf(st, "%s %.3f %.0f\n", pass ? "fed" : "held", m.offset, held); fclose(st); }
		}
		sleep(1);
	}
}
