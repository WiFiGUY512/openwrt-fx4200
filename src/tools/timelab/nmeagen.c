// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
/* nmeagen: fxnmea.h's sentences for made-up reports, for nmeagen.py to check. The places are nowhere in particular.
 * cc -I.. -o nmeagen nmeagen.c -lm && ./nmeagen | python3 nmeagen.py */
#include "../fxnmea.h"

static void put(const char *line, size_t len, void *ctx) { (void)ctx; fwrite(line, 1, len, stdout); }
static void run(const char *name, const struct nmea_in *in) { printf("== %s\n", name); printf("-- made %d\n", nmea_make(in, put, 0)); }

int main(void)
{
	static struct nmea_sat sats[80];
	static uint16_t used[40];
	struct nmea_in in;
	int i, n = 0, u = 0;

	/* 9 GPS (two without a direction), 1 SBAS, 6 GLONASS by slot, 5 Galileo and 5 BeiDou in the long row (one under the old system number), 1 QZSS, one that is nothing */
	for (i = 0; i < 9; i++) sats[n++] = (struct nmea_sat){ 1, (uint16_t)(2 + i * 3), i < 7 ? 10.4f + i * 9 : -1, i < 7 ? 20.6f + i * 47 : -1, 22.5f + i * 2 };
	sats[n++] = (struct nmea_sat){ 3, 133, 41, 359.7f, 38 };
	for (i = 0; i < 6; i++) sats[n++] = (struct nmea_sat){ 5, (uint16_t)(1 + i * 4), 5.0f + i * 15, 300.0f - i * 50, 30.0f + i };
	for (i = 0; i < 5; i++) sats[n++] = (struct nmea_sat){ 2, (uint16_t)(302 + i * 7), 80.0f - i * 10, 10.0f + i * 70, 41.4f - i };
	for (i = 0; i < 5; i++) sats[n++] = (struct nmea_sat){ (uint8_t)(i ? 6 : 4), (uint16_t)(206 + i * 9), 33, 123, 99.6f + i * 20 };
	sats[n++] = (struct nmea_sat){ 7, 194, 60, 180, 35 };
	sats[n++] = (struct nmea_sat){ 0, 7, 1, 1, 30 };
	used[u++] = 2; used[u++] = 5; used[u++] = 8; used[u++] = 11; used[u++] = 46;	/* GPS and the SBAS one */
	used[u++] = 65; used[u++] = 69; used[u++] = 302; used[u++] = 309; used[u++] = 215; used[u++] = 194; used[u++] = 999;

	memset(&in, 0, sizeof in);
	in.utc_ms = 1798275725250ull; in.fix = 1; in.lat = 10.5; in.lon = -20.25;
	in.has_alt = 1; in.alt_msl = 123.44f; in.has_sep = 1; in.sep = -27.0f; in.has_dop = 1; in.pdop = 1.94f; in.hdop = 0.96f; in.vdop = 1.7f;
	in.has_speed = 1; in.speed_ms = 0.514444f; in.has_heading = 1; in.heading = 359.97f;
	in.used = used; in.nused = u; in.sats = sats; in.nsats = n;
	run("fix lat=10.5 lon=-20.25 alt=123.4 knots=1.00 course=0.0 sats=27", &in);

	in.lat = -45.9999999999; in.lon = 179.99999999; in.has_sep = 0; in.has_heading = 0; in.has_speed = 0;
	run("fix lat=-46 lon=180 alt=123.4 sats=27", &in);	/* minutes that would read 60.00000 */

	in.lat = 0.0000001; in.lon = -0.0000001; in.has_alt = 0; in.has_dop = 0;
	run("fix lat=0 lon=0 sats=27", &in);

	in.fix = 0; in.nused = 0;
	run("nofix sats=27", &in);

	in.utc_ms = 0; in.nsats = 0;
	run("nofix notime sats=0", &in);

	in.fix = 1; in.lat = 91; in.lon = 10; in.utc_ms = 1798275725999ull;
	run("nofix sats=0", &in);	/* a latitude that cannot be: no position goes out */

	{	/* more than any sentence holds: 40 GPS-numbered satellites, 40 in use */
		static struct nmea_sat many[80]; static uint16_t all[40];
		for (i = 0; i < 80; i++) many[i] = (struct nmea_sat){ (uint8_t)(i < 40 ? 6 : 1), (uint16_t)(1 + i % 40), 45, 90, 40 };
		for (i = 0; i < 40; i++) all[i] = (uint16_t)(1 + i % 32);
		in.lat = 10.5; in.lon = -20.25; in.has_alt = 1; in.sats = many; in.nsats = 80; in.used = all; in.nused = 40;
		run("fix lat=10.5 lon=-20.25 alt=123.4 sats=68", &in);	/* 32 real GPS numbers + 36 BeiDou at most */
	}
	return 0;
}
