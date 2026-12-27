// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
/* nmeatest: fx-loc's NMEA hand-on, without a modem. Builds fxloc.c into this program, gives its report handler a made-up
 * NMEA report, and reads what arrives on the local port. cc -I.. -o nmeatest nmeatest.c -lm && ./nmeatest */
#define main fxloc_main
#include "../fxloc.c"
#undef main
#include <arpa/inet.h>

static int one_t(int rx, int tlv, const char *sent, int len, const char *want);
static int one(int rx, const char *sent, int len, const char *want) { return one_t(rx, 0x01, sent, len, want); }
static int one_t(int rx, int tlvid, const char *sent, int len, const char *want)
{
	uint8_t b[400]; char got[400]; int n = 7; ssize_t k;
	struct pollfd p = { .fd = rx, .events = POLLIN };

	memset(b, 0, sizeof b);
	b[0] = 4; b[3] = LOC_IND_NMEA & 0xff; b[4] = LOC_IND_NMEA >> 8;
	if (tlvid == 0x10) { b[n++] = 0x01; b[n++] = 1; b[n++] = 0; b[n++] = 0; }	/* the short field, empty, as newer modems send it */
	b[n++] = (uint8_t)tlvid; b[n++] = (uint8_t)len; b[n++] = (uint8_t)(len >> 8); memcpy(b + n, sent, (size_t)len); n += len;
	event(b, n);
	k = 0; got[0] = 0;
	while (poll(&p, 1, 300) > 0) { ssize_t g = recv(rx, got + k, sizeof got - 1 - (size_t)k, 0); if (g <= 0) break; k += g; }	/* every datagram of this report, joined */
	got[k] = 0;
	if (strcmp(got, want)) { printf("FAIL sent %d bytes, wanted %zu, got %zd: [%s]\n", len, strlen(want), k, got); return 1; }
	printf("PASS %-3d bytes in -> %zd out\n", len, k);
	return 0;
}

/* The router's own sentences: a made-up list of satellites and a made-up position report, as the modem sends them,
 * go through the report handler; what arrives on the port is counted and each checksum checked. */
static size_t put(uint8_t *b, size_t n, uint8_t id, const void *v, size_t len) { b[n++] = id; b[n++] = (uint8_t)len; b[n++] = (uint8_t)(len >> 8); memcpy(b + n, v, len); return n + len; }
static int own(int rx)
{
	uint8_t b[1200], sv[1 + 6 * 29]; char got[4096]; size_t n; ssize_t k = 0; int i, lines = 0, bad = 0;
	struct pollfd p = { .fd = rx, .events = POLLIN };
	double lat = 10.5, lon = -20.25; float f[3]; uint32_t u; uint64_t utc = 1798275725250ull;
	uint8_t usedlist[1 + 4 * 2] = { 4, 2, 0, 5, 0, 66, 0, 46, 1 };	/* GPS 2 and 5, GLONASS 66, Galileo 302 */

	memset(sv, 0, sizeof sv); sv[0] = 6;
	for (i = 0; i < 6; i++) {
		uint8_t *e = sv + 1 + i * 29; uint32_t sys = i < 3 ? 1 : i < 5 ? 5 : 2, proc = 3; uint16_t id = (uint16_t)(i < 3 ? 2 + i * 3 : i < 5 ? i - 1 : 302);
		float el = 20.0f + i * 10, az = 40.0f * i, snr = 30.0f + i;
		memcpy(e + 4, &sys, 4); memcpy(e + 8, &id, 2); memcpy(e + 11, &proc, 4); memcpy(e + 16, &el, 4); memcpy(e + 20, &az, 4); memcpy(e + 24, &snr, 4);
	}
	memset(b, 0, sizeof b); b[0] = 4; b[3] = LOC_IND_SV & 0xff; b[4] = LOC_IND_SV >> 8; n = put(b, 7, 0x11, sv, sizeof sv); event(b, (int)n);
	memset(b, 0, sizeof b); b[0] = 4; b[3] = LOC_IND_POSITION & 0xff; b[4] = LOC_IND_POSITION >> 8;
	u = 0; n = put(b, 7, 0x01, &u, 4); n = put(b, n, 0x10, &lat, 8); n = put(b, n, 0x11, &lon, 8);
	f[0] = 96.4f; n = put(b, n, 0x1A, f, 4); f[0] = 123.4f; n = put(b, n, 0x1B, f, 4);
	f[0] = 1.9f; f[1] = 1.0f; f[2] = 1.7f; n = put(b, n, 0x24, f, 12); n = put(b, n, 0x25, &utc, 8); n = put(b, n, 0x2C, usedlist, sizeof usedlist);
	event(b, (int)n);
	while (poll(&p, 1, 300) > 0) { ssize_t g = recv(rx, got + k, sizeof got - 1 - (size_t)k, 0); if (g <= 0) break; k += g; }
	got[k] = 0;
	for (char *l = strtok(got, "\n"); l; l = strtok(0, "\n")) {
		unsigned sum = 0, said = 0; char *star = strchr(l, '*');
		lines++;
		if (l[0] != '$' || !star || sscanf(star + 1, "%2X", &said) != 1) { printf("FAIL not a sentence: %s\n", l); bad = 1; continue; }
		for (char *c = l + 1; c < star; c++) sum ^= (unsigned char)*c;
		if (sum != said) { printf("FAIL checksum: %s\n", l); bad = 1; }
		if (!strncmp(l, "$GNGGA", 6) && !strstr(l, ",1030.00000,N,02015.00000,W,1,04,1.0,123.4,M,-27.0,M,")) { printf("FAIL GGA: %s\n", l); bad = 1; }
		if (!strncmp(l, "$GNRMC", 6) && !strstr(l, "090205.25,A,1030.00000,N,02015.00000,W,,,261226,,,A")) { printf("FAIL RMC: %s\n", l); bad = 1; }
	}
	/* GGA, RMC, GSA for GPS, GLONASS and Galileo, GSV for the same three */
	if (lines != 8) { printf("FAIL %d sentences, wanted 8\n", lines); bad = 1; }
	if (!bad) printf("PASS the router's own sentences: %d from one position report\n", lines);
	return bad;
}

int main(void)
{
	struct sockaddr_in a = { .sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
	socklen_t al = sizeof a;
	int rx = socket(AF_INET, SOCK_DGRAM, 0), bad = 0;
	char longline[400];
	const char *gga = "$GPGGA,000000.00,0000.0000,N,00000.0000,E,1,06,1.2,10.0,M,0.0,M,,*00";	/* made up: nowhere */

	if (bind(rx, (struct sockaddr *)&a, sizeof a) || getsockname(rx, (struct sockaddr *)&a, &al)) { perror("bind"); return 2; }
	nmea_fd = socket(AF_INET, SOCK_DGRAM, 0); nmea_to = a;
	status_path = "/dev/null/none";	/* quiet, as when feeding */
	bad += own(rx);	/* first: once the modem has spoken NMEA itself, the router makes none */
	{ char w[128]; snprintf(w, sizeof w, "%s\r\n", gga);
	  char s1[128]; int l1 = snprintf(s1, sizeof s1, "%s\r\n", gga) + 1;	/* as the modem sends it: CR LF and a zero byte */
	  bad += one(rx, s1, l1, w);
	  bad += one(rx, gga, (int)strlen(gga), w);		/* bare: the ending is added */
	  bad += one(rx, "\0\0\0\0\0\0\0\0", 8, "");		/* not a sentence: nothing sent */
	  bad += one(rx, "GPGGA,1,2,3,4,5", 15, "");		/* no '$': nothing sent */
	  memset(longline, 'x', sizeof longline); longline[0] = '$';
	  { char want[300]; memset(want, 'x', 253); want[0] = '$'; want[253] = '\r'; want[254] = '\n'; want[255] = 0;
	    bad += one(rx, longline, 390, want); }		/* too long: cut, never past the buffer */
	}
	{ char two[300], want[300], s1[128];
	  snprintf(s1, sizeof s1, "%s\r\n", gga);
	  bad += one_t(rx, 0x10, s1, (int)strlen(s1) + 1, s1);			/* the long field alone */
	  snprintf(two, sizeof two, "%s\r\n$GPGSA,A,1,,,,,,,,,,,,,,,*1E\n\nnoise\r\n", gga);
	  snprintf(want, sizeof want, "%s\r\n$GPGSA,A,1,,,,,,,,,,,,,,,*1E\r\n", gga);
	  bad += one_t(rx, 0x10, two, (int)strlen(two), want);			/* two sentences and noise in one report: two datagrams */
	}
	{ long before = nmea_out; uint8_t b[64]; uint32_t u = 0; size_t n;	/* after the modem's own sentences: none made here */
	  memset(b, 0, sizeof b); b[0] = 4; b[3] = LOC_IND_POSITION & 0xff; b[4] = LOC_IND_POSITION >> 8; n = put(b, 7, 0x01, &u, 4); event(b, (int)n);
	  if (nmea_out != before) { printf("FAIL the router made sentences beside the modem's\n"); bad++; } else printf("PASS none made beside the modem's own\n"); }
	printf("%s (%ld handed on)\n", bad ? "FAILED" : "all pass", nmea_out);
	return bad != 0;
}
