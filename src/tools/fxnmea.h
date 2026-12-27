/* SPDX-License-Identifier: GPL-2.0-only */
/* Copyright (C) 2026 Christopher Griffin */
/* fxnmea.h: NMEA 0183 sentences made from what a receiver reports in another form.
 *
 * Some modems make NMEA themselves and hand it over as text. The SDX72 in the FX4200 does not: it grants the request
 * for NMEA reports and then sends none, and it answers the question for its sentence types with "not supported". What
 * it does report, once a second, is a position (time, latitude, longitude, height, speed, the satellites used, how
 * good the geometry is) and the list of satellites heard. This file turns those into the sentences that gpsd, ugps,
 * chrony's NMEA drivers and everything else already read: GGA, RMC, one GSA per satellite system in use, and GSV for
 * each system heard.
 *
 * It knows nothing of the modem: nmea_make() takes a plain structure and gives each finished sentence, with its
 * checksum and CR LF, to a function of the caller. Nothing is kept between calls.
 *
 * Numbering. The systems are numbered as the modem numbers them in its list of satellites (1 GPS, 2 Galileo, 3 SBAS,
 * 4 BeiDou under its old name Compass, 5 GLONASS, 6 BeiDou, 7 QZSS, 8 NavIC). A satellite's own number may arrive either as its number within its system or in the one long row the
 * modem uses for the satellites in use (GLONASS from 65, QZSS from 193, BeiDou from 201, Galileo from 301); both are
 * taken. Out go the numbers NMEA wants: GPS 1 to 32, SBAS 33 to 64, GLONASS 65 to 96, QZSS 193 to 202 with GPS (the
 * older convention: gpsd 3.25 drops QZSS under its own talker GQ), and Galileo, BeiDou and NavIC from 1 under their own
 * talkers (GA, GB, GI) and their own system numbers in GSA (NMEA 4.10 and later).
 */
#ifndef FXNMEA_H
#define FXNMEA_H
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

struct nmea_sat { uint8_t sys; uint16_t id; float el, az, snr; };	/* el, az in degrees (below 0: not known), snr in dB-Hz */
struct nmea_in {
	uint64_t utc_ms;		/* the time of the report, ms since 1970; 0: not known */
	int fix;			/* a position stands behind lat and lon */
	double lat, lon;		/* degrees, north and east positive */
	int has_alt; float alt_msl;	/* metres above mean sea level */
	int has_sep; float sep;		/* metres the geoid lies above the ellipsoid there */
	int has_dop; float pdop, hdop, vdop;
	int has_speed; float speed_ms;	/* over ground */
	int has_heading; float heading;	/* degrees from true north */
	const uint16_t *used; int nused;	/* the satellites in use, in the modem's one row */
	const struct nmea_sat *sats; int nsats;	/* the satellites heard */
};
typedef void (*nmea_out_fn)(const char *line, size_t len, void *ctx);

/* The sentences group the systems: QZSS and SBAS go with GPS, both names of BeiDou are one. For one of our systems:
 * its group (0: none), and that group's talker letters and GSA system number. */
enum { NMEA_GP = 1, NMEA_GL, NMEA_GA, NMEA_GB, NMEA_GI, NMEA_GROUPS = NMEA_GI };
static int nmea_group(int sys)
{
	switch (sys) {
	case 1: case 3: case 7: return NMEA_GP;
	case 5: return NMEA_GL;
	case 2: return NMEA_GA;
	case 4: case 6: return NMEA_GB;
	case 8: return NMEA_GI;
	}
	return 0;
}
static const char *const nmea_talker[NMEA_GROUPS + 1] = { "", "GP", "GL", "GA", "GB", "GI" };
static const int nmea_sysno[NMEA_GROUPS + 1] = { 0, 1, 2, 3, 4, 6 };

/* a heard satellite's number as NMEA wants it; 0: no such number */
static int nmea_id(int sys, int id)
{
	switch (sys) {
	case 1: return id >= 1 && id <= 32 ? id : 0;
	case 3: if (id >= 120 && id <= 151) id -= 87; return id >= 33 && id <= 64 ? id : 0;
	case 5: if (id >= 1 && id <= 32) id += 64; return id >= 65 && id <= 96 ? id : 0;
	case 2: if (id > 300) id -= 300; return id >= 1 && id <= 36 ? id : 0;
	case 4: case 6: if (id > 200) id -= 200; return id >= 1 && id <= 63 ? id : 0;
	case 7: if (id >= 1 && id <= 10) id += 192; return id >= 193 && id <= 202 ? id : 0;
	case 8: if (id > 400) id -= 400; return id >= 1 && id <= 14 ? id : 0;
	}
	return 0;
}

/* a satellite in use, from the modem's one row: which of our systems, and its NMEA number (0: none) */
static int nmea_used(int row, int *sys)
{
	if (row >= 1 && row <= 32) { *sys = 1; return row; }
	if (row >= 33 && row <= 64) { *sys = 3; return row; }
	if (row >= 65 && row <= 96) { *sys = 5; return row; }
	if (row >= 193 && row <= 200) { *sys = 7; return row; }
	if (row >= 201 && row <= 263) { *sys = 6; return row - 200; }
	if (row >= 301 && row <= 336) { *sys = 2; return row - 300; }
	if (row >= 401 && row <= 414) { *sys = 8; return row - 400; }
	*sys = 0; return 0;
}

static int nmea_emit(char *s, size_t size, size_t len, nmea_out_fn out, void *ctx)
{
	unsigned sum = 0;
	size_t i;

	if (len + 6 > size) return 0;	/* never a cut sentence */
	for (i = 1; i < len; i++) sum ^= (unsigned char)s[i];
	len += (size_t)snprintf(s + len, size - len, "*%02X\r\n", sum & 0xff);
	out(s, len, ctx);
	return 1;
}

/* degrees as NMEA writes them: whole degrees, then minutes to five places; rounded as one number, so that the
 * minutes never read 60.00000 */
static size_t nmea_angle(char *s, size_t size, double deg, int width, char pos, char neg)
{
	long long t = llround(fabs(deg) * 60.0 * 100000.0);
	return (size_t)snprintf(s, size, "%0*lld%02lld.%05lld,%c", width, t / 6000000, t % 6000000 / 100000, t % 100000, deg < 0 ? neg : pos);
}

/* Make the sentences for one report. Returns how many were given to out. */
static int nmea_make(const struct nmea_in *in, nmea_out_fn out, void *ctx)
{
	char s[128], hms[32] = "", dmy[40] = "", where[40] = ",,,";
	size_t n;
	int made = 0, i, k, sys, g;

	if (in->utc_ms) {
		time_t t = (time_t)(in->utc_ms / 1000);
		struct tm tm;
		if (gmtime_r(&t, &tm)) {
			snprintf(hms, sizeof hms, "%02d%02d%02d.%02d", tm.tm_hour, tm.tm_min, tm.tm_sec, (int)(in->utc_ms % 1000 / 10));
			snprintf(dmy, sizeof dmy, "%02d%02d%02d", tm.tm_mday, tm.tm_mon + 1, tm.tm_year % 100);
		}
	}
	if (in->fix && fabs(in->lat) <= 90 && fabs(in->lon) <= 180) {
		n = nmea_angle(where, sizeof where, in->lat, 2, 'N', 'S');
		where[n++] = ',';
		nmea_angle(where + n, sizeof where - n, in->lon, 3, 'E', 'W');
	}
	int fix = strcmp(where, ",,,") != 0, inuse = 0;
	for (i = 0; i < in->nused; i++) if (nmea_used(in->used[i], &sys)) inuse++;

	/* GGA: time, place, quality, satellites in use, HDOP, height above sea level, height of the geoid */
	n = (size_t)snprintf(s, sizeof s, "$GNGGA,%s,%s,%d,%02d,", hms, where, fix ? 1 : 0, inuse > 99 ? 99 : inuse);
	if (in->has_dop && fix) n += (size_t)snprintf(s + n, sizeof s - n, "%.1f", in->hdop);
	n += (size_t)snprintf(s + n, sizeof s - n, ",");
	if (in->has_alt && fix) n += (size_t)snprintf(s + n, sizeof s - n, "%.1f", in->alt_msl);
	n += (size_t)snprintf(s + n, sizeof s - n, ",M,");
	if (in->has_sep && fix) n += (size_t)snprintf(s + n, sizeof s - n, "%.1f", in->sep);
	n += (size_t)snprintf(s + n, sizeof s - n, ",M,,");
	made += nmea_emit(s, sizeof s, n, out, ctx);

	/* RMC: time, valid or not, place, speed in knots, course, date, how the position was made */
	n = (size_t)snprintf(s, sizeof s, "$GNRMC,%s,%c,%s,", hms, fix ? 'A' : 'V', where);
	if (in->has_speed && fix && in->speed_ms >= 0) n += (size_t)snprintf(s + n, sizeof s - n, "%.2f", in->speed_ms * 1.9438445);
	n += (size_t)snprintf(s + n, sizeof s - n, ",");
	if (in->has_heading && fix && in->heading >= 0 && in->heading < 360.05f) n += (size_t)snprintf(s + n, sizeof s - n, "%.1f", in->heading >= 359.95f ? 0.0 : in->heading);
	n += (size_t)snprintf(s + n, sizeof s - n, ",%s,,,%c", dmy, fix ? 'A' : 'N');
	made += nmea_emit(s, sizeof s, n, out, ctx);

	/* GSA: for each system with satellites in use, up to 12 of them and the three DOPs. With none in use, one
	 * sentence that says so. */
	int any = 0;
	for (g = 1; g <= NMEA_GROUPS; g++) {
		int ids[12], c = 0, own;
		for (i = 0; i < in->nused && c < 12; i++) {
			int id = nmea_used(in->used[i], &own);
			if (id && nmea_group(own) == g) ids[c++] = id;
		}
		if (!c) continue;
		any = 1;
		n = (size_t)snprintf(s, sizeof s, "$GNGSA,A,%d", fix ? (in->has_alt ? 3 : 2) : 1);
		for (i = 0; i < 12; i++) n += i < c ? (size_t)snprintf(s + n, sizeof s - n, ",%02d", ids[i]) : (size_t)snprintf(s + n, sizeof s - n, ",");
		if (in->has_dop && fix) n += (size_t)snprintf(s + n, sizeof s - n, ",%.1f,%.1f,%.1f", in->pdop, in->hdop, in->vdop);
		else n += (size_t)snprintf(s + n, sizeof s - n, ",,,");
		n += (size_t)snprintf(s + n, sizeof s - n, ",%d", nmea_sysno[g]);
		made += nmea_emit(s, sizeof s, n, out, ctx);
	}
	if (!any) {
		n = (size_t)snprintf(s, sizeof s, "$GNGSA,A,1,,,,,,,,,,,,,,,,1");
		made += nmea_emit(s, sizeof s, n, out, ctx);
	}

	/* GSV: for each system heard, its satellites four to a sentence: number, elevation, azimuth, signal */
	for (g = 1; g <= NMEA_GROUPS; g++) {
		int idx[64], c = 0, total, m;
		for (i = 0; i < in->nsats && c < 36; i++)	/* 36: nine sentences, the most NMEA's one digit counts */
			if (nmea_group(in->sats[i].sys) == g && nmea_id(in->sats[i].sys, in->sats[i].id)) idx[c++] = i;
		if (!c) continue;
		total = (c + 3) / 4;
		for (m = 0; m < total; m++) {
			n = (size_t)snprintf(s, sizeof s, "$%sGSV,%d,%d,%02d", nmea_talker[g], total, m + 1, c);
			for (k = m * 4; k < c && k < m * 4 + 4; k++) {
				const struct nmea_sat *v = &in->sats[idx[k]];
				long snr = lroundf(v->snr);
				n += (size_t)snprintf(s + n, sizeof s - n, ",%02d,", nmea_id(v->sys, v->id));
				if (v->el >= 0 && v->el <= 90) n += (size_t)snprintf(s + n, sizeof s - n, "%02ld", lroundf(v->el));
				n += (size_t)snprintf(s + n, sizeof s - n, ",");
				if (v->el >= 0 && v->el <= 90 && v->az >= 0 && v->az <= 360) n += (size_t)snprintf(s + n, sizeof s - n, "%03ld", lroundf(v->az) % 360);
				n += (size_t)snprintf(s + n, sizeof s - n, ",");
				if (snr > 0) n += (size_t)snprintf(s + n, sizeof s - n, "%02ld", snr > 99 ? 99 : snr);
			}
			made += nmea_emit(s, sizeof s, n, out, ctx);
		}
	}
	return made;
}
#endif
