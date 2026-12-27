// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
/* fx-loc: the modem's location service (QMI LOC over QRTR), without libqmi.
 *
 *   fx-loc probe            which kinds of report the modem lets a client ask for, one by one
 *   fx-loc lock             whether positioning is locked in the modem
 *   fx-loc watch SECONDS    run a positioning session and print what the modem reports
 *   fx-loc status FILE SECONDS   the same session, kept as JSON in FILE (rewritten as reports come) for a status page
 *   fx-loc clock SECONDS    how the receiver's time compares with the router's clock, report by report, and how steady
 *   fx-loc feed SOCKET [FILE]   listen without end and hand each second's satellite time to chronyd (its SOCK
 *                           reference clock at SOCKET); with FILE also keep the status file. Ends by itself when the
 *                           receiver goes silent for a minute, for whoever started it to start it again
 *
 * With FXLOC_NMEA_UDP=PORT in the environment, a listening mode also sends NMEA sentences, one UDP datagram each, to
 * 127.0.0.1:PORT: for gpsd ("udp://127.0.0.1:PORT") or anything else that reads NMEA. A modem that makes sentences
 * itself is handed on as it speaks; the SDX72 in the FX4200 makes none (it grants the reports and sends none), so for
 * it the sentences are made here from the position and satellite reports (fxnmea.h): GGA, RMC, GSA and GSV once a
 * second. They say where the router is, so nothing is sent unless that is set, and never off the router itself.
 *
 * "watch", for a person and for reports, never prints latitude and longitude: it says only that a position is
 * there. "status" keeps them in its file, which only root can read, for the router's own GPS page.
 */
#include "fxq.h"
#include "fxfeed.h"
#include <netinet/in.h>

#ifndef SVC_LOC
#define SVC_LOC 16
#endif
#ifndef RAW_SHOW
#define RAW_SHOW 24
#endif
#define LOC_CLIENT_REVISION 0x0020
#define LOC_REG_EVENTS 0x0021
#define LOC_START 0x0022
#define LOC_STOP 0x0023
#define LOC_IND_POSITION 0x0024
#define LOC_IND_SV 0x0025
#define LOC_IND_NMEA 0x0026
#define LOC_IND_ENGINE 0x002B
#define LOC_IND_FIX_STATE 0x002C
#define LOC_GET_LOCK 0x003B

static const struct { int bit; const char *name; } EVENTS[] = {
	{ 0, "position" }, { 1, "satellites" }, { 2, "NMEA sentences" }, { 7, "engine state" }, { 8, "fix session state" },
	{ 24, "raw measurements" }, { 25, "satellite orbits" },
};
#define NEVENTS (int)(sizeof EVENTS / sizeof EVENTS[0])

static void event(const uint8_t *b, int n);

static const char *sys_name(uint32_t s)
{
	/* the modem's own numbers. 4 is BeiDou under its old name (Compass); what this modem hears of BeiDou comes as 6,
	   with numbers from 201. (An earlier version called 6 QZSS: wrong by one line of the list.) */
	switch (s) { case 1: return "GPS"; case 2: return "Galileo"; case 3: return "SBAS"; case 4: case 6: return "BeiDou";
	case 5: return "GLONASS"; case 7: return "QZSS"; case 8: return "NavIC"; default: return "other"; }
}

static time_t t0;
static int n_pos, n_fix, n_sv, n_nmea, best_heard, best_tracked;
static float best_snr;

/* What the last reports said, for "status". Never the position itself. */
#include <signal.h>
#include <sys/stat.h>
#include <math.h>
#include "fxnmea.h"
static const char *status_path;	/* set: keep the file, print nothing */
static volatile sig_atomic_t stop_now;
static struct { uint8_t sys, state, signals, used; uint16_t id; float snr, el, az; } sats[96];	/* signals: a satellite heard on two frequencies is listed twice by the modem */
static struct {
	int nsats, listed, heard, tracked, engine, pos_status, used, leap, tsrc, secs;
	float top, hunc, tunc;
	uint64_t utc;
	int has_where, has_alt, has_dop, week, first_fix, has_offset;
	double lat, lon, offset_ms;	/* offset: satellite time less the router's clock, as the report arrived */
	float alt, vunc, pdop, hdop, vdop;
	int has_ell, has_spd, has_hdg; float ell, spd, hdg;	/* height above the ellipsoid, speed over ground (m/s), heading: for NMEA */
	uint32_t tow_ms;
	uint16_t used_ids[80]; int nused;
} S = { .engine = -1, .pos_status = -1, .used = -1, .leap = -1, .tsrc = -1, .hunc = -1, .tunc = -1, .vunc = -1, .week = -1, .first_fix = -1 };

static double rdd(const uint8_t *p) { double d; memcpy(&d, p, 8); return d; }

/* The list of satellites in use numbers them in one row for all systems (GLONASS from 65, QZSS from 193, BeiDou from
 * 201, Galileo from 301), while the list of satellites heard may number each system from 1 (GLONASS does, by slot).
 * Both are brought to NMEA's numbers and compared there, system by system: GPS 11 in use does not make GLONASS slot 11
 * in use. */
static int in_use(uint8_t sys, uint16_t id)
{
	int i, own, want = nmea_id(sys, id);
	if (!want) return 0;
	for (i = 0; i < S.nused; i++) if (nmea_used(S.used_ids[i], &own) == want && nmea_group(own) == nmea_group(sys)) return 1;
	return 0;
}

static void stop_me(int sig) { (void)sig; stop_now = 1; }

#include <sys/un.h>
#include <sys/time.h>
/* What chronyd's SOCK reference clock takes: one datagram per sample. */
struct sock_sample { struct timeval tv; double offset; int pulse; int leap; int _pad; int magic; };
#define SOCK_MAGIC 0x534f434b
static int feed_fd = -1;
static struct sockaddr_un feed_to;
static long fed, not_fed, held;
static double held_for, held_off;	/* a far reading: how long it has been held back, and how far it is (s) */
static time_t last_report;
static int nmea_fd = -1;	/* FXLOC_NMEA_UDP: NMEA sentences, the modem's or made here, to a local port */
static struct sockaddr_in nmea_to;
static long nmea_out;
static int nmea_hand(const uint8_t *v, size_t l);
static void nmea_own(void);
static uint64_t granted;	/* the reports the modem allowed this client, as the mask asked for */

static int clock_mode;		/* print each report's time against the router's clock */
static double offs[4096]; static int noffs;
static int by_size(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }

static const char *time_from(int src)
{
	if (src == 1 || src == 2 || src == 11 || src == 12) return "the cellular network";
	if ((src >= 4 && src <= 10) || (src >= 15 && src <= 17)) return "satellites";
	if (src == 3) return "outside the modem";
	return src < 0 ? "" : "the modem's own clock";
}

static void write_status(int listening)
{
	char tmp[256];
	FILE *f;
	int i;

	if (!status_path || snprintf(tmp, sizeof tmp, "%s.new", status_path) >= (int)sizeof tmp) return;
	umask(077);	/* it says where the router is */
	if (!(f = fopen(tmp, "w"))) return;
	fprintf(f, "{\"listening\":%s,\"stamp\":%ld,\"at\":%d,\"for\":%d,", listening ? "true" : "false", (long)time(0), (int)(time(0) - t0), S.secs);
	if (S.engine >= 0) fprintf(f, "\"engine\":%s,", S.engine ? "true" : "false");
	fprintf(f, "\"fix\":%s,\"fixes\":%d,", S.pos_status == 0 ? "true" : "false", n_fix);
	if (nmea_fd >= 0) fprintf(f, "\"nmea_port\":%u,\"nmea_from\":\"%s\",\"nmea_out\":%ld,", (unsigned)ntohs(nmea_to.sin_port), n_nmea ? "modem" : "router", nmea_out);
	fprintf(f, "\"reports\":%llu,", (unsigned long long)granted);
	if (S.used >= 0) fprintf(f, "\"used\":%d,", S.used);
	if (S.hunc >= 0) fprintf(f, "\"within_m\":%.1f,", S.hunc);
	if (S.has_where) fprintf(f, "\"lat\":%.6f,\"lon\":%.6f,", S.lat, S.lon);
	if (S.has_alt) fprintf(f, "\"alt_m\":%.1f,", S.alt);
	if (S.vunc >= 0) fprintf(f, "\"alt_within_m\":%.1f,", S.vunc);
	if (S.has_dop) fprintf(f, "\"pdop\":%.1f,\"hdop\":%.1f,\"vdop\":%.1f,", S.pdop, S.hdop, S.vdop);
	if (S.first_fix >= 0) fprintf(f, "\"first_fix_s\":%d,", S.first_fix);
	if (S.week >= 0) fprintf(f, "\"gps_week\":%d,\"gps_week_s\":%u,", S.week, S.tow_ms / 1000);
	if (S.has_offset) fprintf(f, "\"clock_offset_ms\":%.0f,", S.offset_ms);
	if (S.utc) {
		time_t u = (time_t)(S.utc / 1000); struct tm tm; char t[32];
		gmtime_r(&u, &tm); strftime(t, sizeof t, "%Y-%m-%d %H:%M:%S", &tm);
		fprintf(f, "\"utc\":\"%s\",", t);
	}
	if (S.tunc >= 0 && S.tunc < 1e7) fprintf(f, "\"time_within_ms\":%.1f,", S.tunc);
	if (S.tsrc >= 0) fprintf(f, "\"time_from\":\"%s\",", time_from(S.tsrc));
	if (S.leap >= 0) fprintf(f, "\"leap\":%d,", S.leap);
	if (feed_fd >= 0) {
		fprintf(f, "\"feeding\":true,\"fed\":%ld,\"not_fed\":%ld,\"held\":%ld,", fed, not_fed, held);
		if (held_for > 0) fprintf(f, "\"held_for_s\":%.0f,\"held_off_s\":%.3f,\"hold_s\":%.0f,", held_for, held_off, FEED_HOLD_S);
	}
	fprintf(f, "\"listed\":%d,\"heard\":%d,\"tracked\":%d,\"strongest\":%.1f,\"most_heard\":%d,\"sats\":[", S.listed, S.heard, S.tracked, S.top, best_heard);
	for (i = 0; i < S.nsats; i++)
		fprintf(f, "%s{\"sys\":\"%s\",\"id\":%u,\"snr\":%.1f,\"el\":%.0f,\"az\":%.0f,\"tracked\":%s,\"signals\":%u,\"used\":%s}", i ? "," : "",
			sys_name(sats[i].sys), sats[i].id, sats[i].snr, sats[i].el, sats[i].az, sats[i].state == 3 ? "true" : "false", sats[i].signals,
			in_use(sats[i].sys, sats[i].id) ? "true" : "false");
	fprintf(f, "]}\n");
	if (fclose(f) == 0) rename(tmp, status_path);
}

static void event(const uint8_t *b, int n)
{
	uint16_t msg = rd16(b + 3), l;
	const uint8_t *v;
	int at = (int)(time(0) - t0);

	last_report = time(0);	/* any report: the receiver is alive */
	if (clock_mode && msg != LOC_IND_POSITION) return;
	if (msg == LOC_IND_SV) {
		int count, i, heard = 0, tracked = 0, per[9] = { 0 };
		float top = 0;
		n_sv++;
		int size = 29;	/* the newer list: the older entry plus one byte */
		v = find_tlv(b, n, 0x11, &l);
		if (!v) { v = find_tlv(b, n, 0x10, &l); size = 28; }
		count = v && l ? v[0] : 0;
		for (i = 0; i < count && 1 + (i + 1) * size <= l; i++) {
			const uint8_t *s = v + 1 + i * size;
			uint32_t sys = rd32(s + 4), process = rd32(s + 11);
			float snr = rdf(s + 24);
			int k;
			if (!i) S.nsats = 0;
			if (snr <= 0) continue;
			if (snr > top) top = snr;
			for (k = 0; k < S.nsats; k++) if (sats[k].sys == (uint8_t)(sys <= 8 ? sys : 0) && sats[k].id == rd16(s + 8)) break;
			if (k < S.nsats) {	/* the same satellite on its second frequency */
				sats[k].signals++;
				if (process == 3 && sats[k].state != 3) { sats[k].state = 3; tracked++; }
				if (snr > sats[k].snr) sats[k].snr = snr;
				continue;
			}
			heard++; per[sys <= 8 ? sys : 0]++;
			if (process == 3) tracked++;
			if (S.nsats < (int)(sizeof sats / sizeof sats[0])) {
				sats[S.nsats].sys = (uint8_t)(sys <= 8 ? sys : 0); sats[S.nsats].id = rd16(s + 8); sats[S.nsats].state = (uint8_t)process; sats[S.nsats].signals = 1;
				sats[S.nsats].snr = snr; sats[S.nsats].el = rdf(s + 16); sats[S.nsats].az = rdf(s + 20); S.nsats++;
			}
		}
		if (!count) S.nsats = 0;
		S.listed = count; S.heard = heard; S.tracked = tracked; S.top = top;
		if (heard > best_heard) best_heard = heard;
		if (tracked > best_tracked) best_tracked = tracked;
		if (top > best_snr) best_snr = top;
		if (status_path) { write_status(1); return; }
		printf("%4d s  satellites: %d listed, %d heard, %d tracked, strongest %.0f dB-Hz", at, count, heard, tracked, top);
		for (i = 0; i < 9; i++) if (per[i]) printf("  %s %d", sys_name((uint32_t)i), per[i]);
		if (getenv("FXLOC_PARTS")) {	/* which parts the report has, and how long: for a modem that lists them elsewhere */
			printf("  parts:");
			for (i = 7; i + 3 <= n; i += 3 + rd16(b + i + 1)) printf(" %02x=%u", b[i], rd16(b + i + 1));
			if ((v = find_tlv(b, n, 0x11, &l)) && l > 1) {
				printf("\n        first entries of part 11 (%u):", v[0]);
				for (i = 1; i < l && i <= 29 * 4; i++) printf("%s%02x", (i - 1) % 29 ? "" : " | ", v[i]);
			}
		}
		printf("\n");
	} else if (msg == LOC_IND_POSITION) {
		uint32_t status = 99;
		n_pos++;
		if ((v = find_tlv(b, n, 0x01, &l)) && l >= 4) status = rd32(v);
		S.pos_status = (int)status; if (status == 0) n_fix++;
		if (status == 0 && S.first_fix < 0) S.first_fix = at;
		if (status_path || nmea_fd >= 0) {	/* only the router's own page, and a local program that reads NMEA, are told where it is */
			const uint8_t *w;
			if ((v = find_tlv(b, n, 0x10, &l)) && l >= 8 && (w = find_tlv(b, n, 0x11, &l)) && l >= 8) { S.lat = rdd(v); S.lon = rdd(w); S.has_where = 1; }
			if ((v = find_tlv(b, n, 0x1B, &l)) && l >= 4) { S.alt = rdf(v); S.has_alt = 1; }
		}
		if ((v = find_tlv(b, n, 0x1C, &l)) && l >= 4) S.vunc = rdf(v);
		if ((v = find_tlv(b, n, 0x24, &l)) && l >= 12) { S.pdop = rdf(v); S.hdop = rdf(v + 4); S.vdop = rdf(v + 8); S.has_dop = 1; }
		if ((v = find_tlv(b, n, 0x27, &l)) && l >= 6) { S.week = rd16(v); S.tow_ms = rd32(v + 2); }
		if ((v = find_tlv(b, n, 0x2C, &l)) && l >= 1) {
			int k;
			for (k = 0, S.nused = 0; k < v[0] && 1 + (k + 1) * 2 <= l && S.nused < 80; k++) S.used_ids[S.nused++] = rd16(v + 1 + k * 2);
		}
		if ((v = find_tlv(b, n, 0x25, &l)) && l >= 8) {
			struct timespec now;
			clock_gettime(CLOCK_REALTIME, &now);
			S.offset_ms = (double)rd64(v) - ((double)now.tv_sec * 1000.0 + (double)now.tv_nsec / 1e6); S.has_offset = 1;
			/* Only time the receiver took from satellites and stands behind, with its leap seconds known: a
			   wrong second count is the classic way a GPS clock misleads a network. */
			if (feed_fd >= 0) {
				const uint8_t *t; uint16_t tl;
				int src = (t = find_tlv(b, n, 0x29, &tl)) && tl >= 4 ? (int)rd32(t) : -1;
				float unc = (t = find_tlv(b, n, 0x28, &tl)) && tl >= 4 ? rdf(t) : 1e9f;
				if (((src >= 4 && src <= 10) || (src >= 15 && src <= 17)) && unc < 10 && find_tlv(b, n, 0x26, &tl)) {
					struct sock_sample smp;
					struct timespec mono;
					clock_gettime(CLOCK_MONOTONIC, &mono);
					memset(&smp, 0, sizeof smp);
					smp.tv.tv_sec = now.tv_sec; smp.tv.tv_usec = now.tv_nsec / 1000;
					smp.offset = S.offset_ms / 1000.0; smp.magic = SOCK_MAGIC;
					held_off = smp.offset;
					/* far from the router's clock: see fxfeed.h */
					if (!feed_gate(smp.offset, (double)mono.tv_sec + (double)mono.tv_nsec / 1e9, &held_for)) held++;
					else if (sendto(feed_fd, &smp, sizeof smp, 0, (struct sockaddr *)&feed_to, sizeof feed_to) == (ssize_t)sizeof smp) fed++;
					else not_fed++;
				} else {
					not_fed++; held_for = 0;
				}
			}
		}
		if ((v = find_tlv(b, n, 0x12, &l)) && l >= 4) S.hunc = rdf(v);
		if ((v = find_tlv(b, n, 0x25, &l)) && l >= 8) S.utc = rd64(v);
		else { S.utc = 0; S.has_offset = 0; }	/* a report without a time: what stood there is no longer true */
		if (!find_tlv(b, n, 0x10, &l)) S.has_where = S.has_alt = 0;
		if ((v = find_tlv(b, n, 0x26, &l)) && l >= 1) S.leap = v[0];
		if ((v = find_tlv(b, n, 0x28, &l)) && l >= 4) S.tunc = rdf(v);
		if ((v = find_tlv(b, n, 0x29, &l)) && l >= 4) S.tsrc = (int)rd32(v);
		if ((v = find_tlv(b, n, 0x2C, &l)) && l >= 1) S.used = v[0];
		if (nmea_fd >= 0) {
			S.has_ell = (v = find_tlv(b, n, 0x1A, &l)) && l >= 4; if (S.has_ell) S.ell = rdf(v);
			S.has_spd = (v = find_tlv(b, n, 0x18, &l)) && l >= 4; if (S.has_spd) S.spd = rdf(v);
			S.has_hdg = (v = find_tlv(b, n, 0x20, &l)) && l >= 4; if (S.has_hdg) S.hdg = rdf(v);
			if (!n_nmea) nmea_own();	/* a modem that makes its own sentences is handed on instead */
		}
		if (status_path) { write_status(1); return; }
		if (clock_mode) {
			if (!S.has_offset) return;
			printf("%4d s  %+8.2f ms  time from %s, good to %.1f ms, receiver's own stamp ends .%03u\n", at, S.offset_ms, time_from(S.tsrc), S.tunc, (unsigned)(S.utc % 1000));
			if (noffs < 4096 && S.tsrc >= 4 && S.tsrc != 13 && S.tsrc != 14) offs[noffs++] = S.offset_ms;
			fflush(stdout);
			return;
		}
		printf("%4d s  position report: %s", at, status == 0 ? "FIX" : status == 1 ? "in progress" : status == 3 ? "timed out" : "failed");
		if (status > 3 && status != 99) printf(" (%u)", status);
		if (find_tlv(b, n, 0x10, &l) && find_tlv(b, n, 0x11, &l)) printf(", position present (not shown)");
		if ((v = find_tlv(b, n, 0x12, &l)) && l >= 4) printf(", within %.0f m", rdf(v));
		if ((v = find_tlv(b, n, 0x25, &l)) && l >= 8) {
			time_t u = (time_t)(rd64(v) / 1000); struct tm tm; char s[32];
			gmtime_r(&u, &tm); strftime(s, sizeof s, "%Y-%m-%d %H:%M:%S", &tm); printf(", UTC %s.%03u", s, (unsigned)(rd64(v) % 1000));
		}
		if ((v = find_tlv(b, n, 0x26, &l)) && l >= 1) printf(", leap seconds %u", v[0]);
		if ((v = find_tlv(b, n, 0x28, &l)) && l >= 4) printf(", time within %.0f ms", rdf(v));
		if ((v = find_tlv(b, n, 0x2C, &l)) && l >= 1) printf(", %u satellites used", v[0]);
		printf("\n");
	} else if (msg == LOC_IND_NMEA) {
		n_nmea++;
		/* TLV 0x01 holds a sentence of up to 200 characters; newer modems leave it empty and put the text in
		 * TLV 0x10 (up to 4095 characters, possibly more than one sentence) */
		if (nmea_fd >= 0 && !((v = find_tlv(b, n, 0x01, &l)) && l > 6 && v[0] == '$' && nmea_hand(v, l)) &&
		    (v = find_tlv(b, n, 0x10, &l))) nmea_hand(v, l);
		if (status_path) return;
		if ((v = find_tlv(b, n, 0x01, &l)) && l > 6 && (!memcmp(v + 3, "GSV", 3) || !memcmp(v + 3, "GSA", 3)))
			printf("%4d s  %.*s\n", at, (int)strcspn((const char *)v, "\r\n") < l ? (int)strcspn((const char *)v, "\r\n") : l, v);
	} else if (msg == LOC_IND_ENGINE) {
		if ((v = find_tlv(b, n, 0x01, &l)) && l >= 4) S.engine = rd32(v) == 1;
		if (status_path) return;
		if ((v = find_tlv(b, n, 0x01, &l)) && l >= 4) printf("%4d s  positioning engine: %s\n", at, rd32(v) == 1 ? "on" : "off");
	} else if (status_path) {
		return;
	} else if (msg == LOC_IND_FIX_STATE) {
		if ((v = find_tlv(b, n, 0x01, &l)) && l >= 4) printf("%4d s  fix session: %s\n", at, rd32(v) == 1 ? "started" : "ended");
	} else
		printf("%4d s  report 0x%04x, %d bytes\n", at, msg, n - 7);
	fflush(stdout);
}

/* Hand on each sentence in v[0..l) (lines starting with '$', any ending, a zero byte ends the text), one datagram each
 * with a CR LF ending, cut at 253 characters. Returns how many were sent. */
static int nmea_hand(const uint8_t *v, size_t l)
{
	size_t i = 0, k, e;
	int sent = 0;
	char line[256];

	l = strnlen((const char *)v, l);
	while (i < l) {
		for (e = i; e < l && v[e] != '\r' && v[e] != '\n'; e++) ;
		if (v[i] == '$' && e - i > 6) {
			k = e - i < sizeof line - 3 ? e - i : sizeof line - 3;
			memcpy(line, v + i, k);
			line[k++] = '\r'; line[k++] = '\n';
			if (sendto(nmea_fd, line, k, 0, (struct sockaddr *)&nmea_to, sizeof nmea_to) == (ssize_t)k) { nmea_out++; sent++; }
		}
		for (i = e; i < l && (v[i] == '\r' || v[i] == '\n'); i++) ;
	}
	return sent;
}

/* This modem sends no NMEA (it grants the reports and sends none): make the sentences here, from the last position
 * report and the last list of satellites. See fxnmea.h. */
static void nmea_send(const char *line, size_t len, void *ctx)
{
	(void)ctx;
	if (sendto(nmea_fd, line, len, 0, (struct sockaddr *)&nmea_to, sizeof nmea_to) == (ssize_t)len) nmea_out++;
}
static void nmea_own(void)
{
	static struct nmea_sat list[sizeof sats / sizeof sats[0]];
	struct nmea_in in;
	int i;

	memset(&in, 0, sizeof in);
	for (i = 0; i < S.nsats; i++) list[i] = (struct nmea_sat){ sats[i].sys, sats[i].id, sats[i].el, sats[i].az, sats[i].snr };
	in.utc_ms = S.utc; in.fix = S.pos_status == 0 && S.has_where; in.lat = S.lat; in.lon = S.lon;
	in.has_alt = S.has_alt; in.alt_msl = S.alt;
	in.has_sep = S.has_alt && S.has_ell; in.sep = S.ell - S.alt;
	in.has_dop = S.has_dop; in.pdop = S.pdop; in.hdop = S.hdop; in.vdop = S.vdop;
	in.has_speed = S.has_spd; in.speed_ms = S.spd; in.has_heading = S.has_hdg; in.heading = S.hdg;
	in.used = S.used_ids; in.nused = in.fix ? S.nused : 0; in.sats = list; in.nsats = S.nsats;
	nmea_make(&in, nmea_send, 0);
}

static int reg_events(uint64_t mask)
{
	uint8_t t[32];
	uint32_t kind = 1;	/* an ordinary client. This modem (SDX72) refuses the request as "invalid argument" without it. */
	size_t n = tlv(t, 0, 0x01, &mask, 8);
	return ask(LOC_REG_EVENTS, t, tlv(t, n, 0x11, &kind, 4));
}

int main(int argc, char **argv)
{
	uint8_t t[64], b[4096];
	uint64_t mask = 0;
	uint32_t u;
	uint8_t id = 1;
	size_t n;
	int i, r;

	if (argc < 2) goto usage;
	on_report = event;
	if (find_service(SVC_LOC) < 0) { fprintf(stderr, "fx-loc: the modem offers no location service (or QRTR is not there): %s\n", strerror(errno)); return 2; }
	t0 = time(0);

	if (!strcmp(argv[1], "probe")) {
		printf("location service at node %u port %u\n", svc.sq_node, svc.sq_port);
		for (i = 0; i < NEVENTS; i++) {
			r = reg_events(1ull << EVENTS[i].bit);
			printf("%-18s %s", EVENTS[i].name, r == 0 ? "allowed" : r < 0 ? "no answer" : "refused");
			if (r > 0) printf(" (QMI error %d)", r);
			printf("\n");
		}
		reg_events(0);
		return 0;
	}
	if (!strcmp(argv[1], "lock")) {
		static const char *kinds[] = { "?", "none: positioning is free", "sessions the device starts are locked", "sessions the network starts are locked", "all positioning is locked" };
		r = ask(LOC_GET_LOCK, 0, 0);
		if (r) { printf("lock: the modem did not say (%s %d)\n", r < 0 ? "no answer" : "QMI error", r); return 1; }
		while ((r = recv_msg(b, sizeof b, 3000)) > 0) {
			const uint8_t *v; uint16_t l;
			if (b[0] != 4 || rd16(b + 3) != LOC_GET_LOCK) continue;
			if ((v = find_tlv(b, r, 0x10, &l)) && l >= 4) { u = rd32(v); printf("lock: %s\n", u < 5 ? kinds[u] : "?"); return 0; }
			printf("lock: the modem answered without a value\n"); return 1;
		}
		printf("lock: no answer\n"); return 1;
	}
	if ((!strcmp(argv[1], "watch") && argc >= 3) || (!strcmp(argv[1], "status") && argc >= 4) || (!strcmp(argv[1], "clock") && argc >= 3) ||
	    (!strcmp(argv[1], "feed") && argc >= 3)) {
		int feeding = argv[1][0] == 'f';
		int secs = feeding ? 0 : atoi(argv[argv[1][0] == 's' ? 3 : 2]);
		clock_mode = argv[1][0] == 'c';
		if (getenv("FXLOC_NMEA_UDP") && atoi(getenv("FXLOC_NMEA_UDP")) > 0 && atoi(getenv("FXLOC_NMEA_UDP")) < 65536 &&
		    (nmea_fd = socket(AF_INET, SOCK_DGRAM, 0)) >= 0) {
			nmea_to.sin_family = AF_INET; nmea_to.sin_port = htons((uint16_t)atoi(getenv("FXLOC_NMEA_UDP")));
			nmea_to.sin_addr.s_addr = htonl(INADDR_LOOPBACK);	/* this router only */
		}
		if (feeding) {
			if (strlen(argv[2]) >= sizeof feed_to.sun_path || (feed_fd = socket(AF_UNIX, SOCK_DGRAM, 0)) < 0) { fprintf(stderr, "fx-loc: no socket for %s\n", argv[2]); return 1; }
			feed_to.sun_family = AF_UNIX; strcpy(feed_to.sun_path, argv[2]);
			status_path = argc >= 4 ? argv[3] : "/dev/null/none";	/* quiet either way */
			signal(SIGTERM, stop_me); signal(SIGINT, stop_me);
			last_report = time(0);
			write_status(1);
		}
		if (argv[1][0] == 's') {
			status_path = argv[2]; S.secs = secs;
			signal(SIGTERM, stop_me); signal(SIGINT, stop_me);
			write_status(1);
		}
		for (i = 0; i < 3; i++) if (reg_events(mask | 1ull << EVENTS[i].bit) == 0) mask |= 1ull << EVENTS[i].bit;
		for (i = 3; i < 5; i++) if (reg_events(mask | 1ull << EVENTS[i].bit) == 0) mask |= 1ull << EVENTS[i].bit;
		r = reg_events(mask);
		granted = r ? 0 : mask;
		if (!status_path) {
			printf("reports asked for:"); for (i = 0; i < NEVENTS; i++) if (mask >> EVENTS[i].bit & 1) printf(" %s;", EVENTS[i].name);
			printf("%s\n", mask ? "" : " none allowed");
		}
		if (!mask || r) { write_status(0); fprintf(stderr, "fx-loc: the modem allows this client no reports (QMI error %d)\n", r); return 1; }
		n = tlv(t, 0, 0x01, &id, 1);
		u = 1; n = tlv(t, n, 0x10, &u, 4);	/* fixes one after another */
		u = 1; n = tlv(t, n, 0x12, &u, 4);	/* and say what it has before the first fix */
		u = 1000; n = tlv(t, n, 0x13, &u, 4);
		r = ask(LOC_START, t, n);
		if (r) { write_status(0); fprintf(stderr, "fx-loc: the modem would not start a positioning session (%s %d)\n", r < 0 ? "no answer" : "QMI error", r); return 1; }
		if (!status_path) { printf("session started; watching %d s\n", secs); fflush(stdout); }
		while ((feeding ? time(0) - last_report < 60 : time(0) - t0 < secs) && !stop_now) if ((r = recv_msg(b, sizeof b, 1000)) > 0 && b[0] == 4) event(b, r);
		ask(LOC_STOP, t, tlv(t, 0, 0x01, &id, 1));
		reg_events(0);
		if (feeding) { write_status(0); return stop_now ? 0 : 3; }	/* 3: the receiver went silent */
		if (status_path) { write_status(0); return 0; }
		if (clock_mode) {
			double sum = 0, mean, dev = 0;
			if (noffs < 3) { printf("== too few reports with satellite time (%d)\n", noffs); return 1; }
			for (i = 0; i < noffs; i++) sum += offs[i];
			mean = sum / noffs;
			for (i = 0; i < noffs; i++) dev += (offs[i] - mean) * (offs[i] - mean);
			qsort(offs, (size_t)noffs, sizeof offs[0], by_size);
			printf("== %d reports with satellite time: receiver less router's clock: middle %+.2f ms, average %+.2f, lowest %+.2f, highest %+.2f, spread (one sigma) %.2f ms, middle half within %.2f ms\n",
			       noffs, offs[noffs / 2], mean, offs[0], offs[noffs - 1], sqrt(dev / noffs), offs[noffs * 3 / 4] - offs[noffs / 4]);
			return 0;
		}
		printf("== %d s: %d satellite reports (most heard at once %d, tracked %d, strongest %.0f dB-Hz), %d position reports, %d with a fix, %d NMEA sentences\n",
		       secs, n_sv, best_heard, best_tracked, best_snr, n_pos, n_fix, n_nmea);
		return 0;
	}
	if (!strcmp(argv[1], "raw") && argc >= 3) {
		/* fx-loc raw MSG [TT:HEX...]: one request as given, its answer and the report of the same number, in hex.
		   For finding out what a modem wants; not for position reports. */
		uint16_t msg = (uint16_t)strtoul(argv[2], 0, 0), l;
		uint8_t req[256];
		int k, j;
		n = 0;
		for (i = 3; i < argc && n < sizeof req - 40; i++) {
			uint8_t val[32]; char *h = strchr(argv[i], ':'); size_t vl = 0;
			if (!h) goto usage;
			for (h++; h[0] && h[1] && vl < sizeof val; h += 2) { unsigned x; sscanf(h, "%2x", &x); val[vl++] = (uint8_t)x; }
			n = tlv(req, n, (uint8_t)strtoul(argv[i], 0, 16), val, (uint16_t)vl);
		}
		if (send_req(msg, req, n) < 0) { perror("send"); return 1; }
		for (k = 0; k < 6 && (r = recv_msg(b, sizeof b, 2500)) > 0; k++) {
			if (rd16(b + 3) != msg) continue;
			printf("%s 0x%04x:", b[0] == 2 ? "answer" : "report", msg);
			for (j = 7; j + 3 <= r; j += 3 + l) {
				int q;
				l = rd16(b + j + 1);
				printf(" [%02x:%u]", b[j], l);
				for (q = 0; q < l && j + 3 + q < r && q < RAW_SHOW; q++) printf("%02x", b[j + 3 + q]);
			}
			printf("\n");
		}
		return 0;
	}
usage:
	fprintf(stderr, "usage: fx-loc probe | lock | watch SECONDS | status FILE SECONDS | clock SECONDS | feed SOCKET [FILE] | raw MSG [TT:HEX...]\n");
	return 1;
}
