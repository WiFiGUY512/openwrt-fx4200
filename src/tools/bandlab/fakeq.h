/* SPDX-License-Identifier: GPL-2.0-only */
/* Copyright (C) 2026 Christopher Griffin */
/* fakeq.h: a stand-in for fxq.h in the band tool's tests: the same calls, answered by a made-up modem that keeps
 * its state in files under ./modem. Built in with
 *     gcc -include bandlab/fakeq.h ... fxband.c
 * (it defines FXQ_H, so the tool's own #include "fxq.h" adds nothing: the tool is compiled as it is).
 * What the modem does comes from the environment:
 *   FAKE_DEAD=1         it offers no service
 *   FAKE_NEED_NR=41     it is registered only while 5G band 41 is allowed (FAKE_NEED_LTE=66 likewise; either is enough)
 *   FAKE_GAP=3          after a change it is off the network for this many askings
 *   FAKE_SET_ERR=48     it refuses a change with this error; with FAKE_SET_ERR_AT=2 only from the second change on
 *   FAKE_IGNORE=1       it accepts a change and does not make it
 * A change "until the modem restarts" goes to modem/temp, a kept one to modem/perm too; removing modem/temp is the
 * modem's restart. Each change is a line in modem/log.
 */
#ifndef FXQ_H
#define FXQ_H
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/stat.h>

static int sock = -1;
static uint32_t fake_service;

static inline uint16_t rd16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }
static inline uint32_t rd32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static inline uint64_t rd64(const uint8_t *p) { return (uint64_t)rd32(p) | (uint64_t)rd32(p + 4) << 32; }

static size_t tlv(uint8_t *b, size_t n, uint8_t type, const void *v, uint16_t len)
{
	b[n] = type; b[n + 1] = (uint8_t)len; b[n + 2] = (uint8_t)(len >> 8); memcpy(b + n + 3, v, len);
	return n + 3 + len;
}

static const uint8_t *find_tlv(const uint8_t *b, int n, uint8_t type, uint16_t *len)
{
	int i = 7;
	while (i + 3 <= n) {
		uint16_t l = rd16(b + i + 1);
		if (i + 3 + l > n) break;
		if (b[i] == type) { *len = l; return b + i + 3; }
		i += 3 + l;
	}
	return 0;
}

struct fake_pref { uint64_t lte[4], sa[8], nsa[8]; };

static int fake_env(const char *k) { const char *v = getenv(k); return v ? atoi(v) : 0; }
static void fake_bit(uint64_t *w, int band) { w[(band - 1) / 64] |= 1ULL << ((band - 1) % 64); }
static int fake_has(const uint64_t *w, int band) { return (int)(w[(band - 1) / 64] >> ((band - 1) % 64) & 1); }

static const int fake_can_lte[] = { 1, 2, 3, 4, 5, 7, 8, 12, 13, 14, 17, 18, 19, 20, 25, 26, 29, 30, 38, 39, 40, 41, 42, 43, 46, 48, 66, 70, 71, 0 };
static const int fake_can_nr[] = { 2, 5, 7, 12, 13, 14, 25, 26, 30, 38, 41, 48, 66, 70, 71, 77, 78, 0 };
static const int fake_now_lte[] = { 2, 4, 5, 7, 12, 13, 14, 17, 25, 26, 29, 30, 38, 41, 42, 43, 46, 48, 66, 70, 71, 0 };
static const int fake_now_nr[] = { 2, 5, 7, 12, 13, 14, 25, 26, 29, 30, 38, 41, 48, 66, 70, 71, 77, 78, 0 };

static int fake_count(const char *name, int set, int value)
{
	char p[64]; FILE *f; int v = 0;
	snprintf(p, sizeof p, "modem/%s", name);
	if (set) { if ((f = fopen(p, "w"))) { fprintf(f, "%d\n", value); fclose(f); } return value; }
	if ((f = fopen(p, "r"))) { if (fscanf(f, "%d", &v) != 1) v = 0; fclose(f); }
	return v;
}

static void fake_load(struct fake_pref *p)
{
	FILE *f; int i;
	memset(p, 0, sizeof *p);
	if ((f = fopen("modem/temp", "rb")) || (f = fopen("modem/perm", "rb"))) { if (fread(p, sizeof *p, 1, f) != 1) memset(p, 0, sizeof *p); fclose(f); return; }
	for (i = 0; fake_now_lte[i]; i++) fake_bit(p->lte, fake_now_lte[i]);
	for (i = 0; fake_now_nr[i]; i++) { fake_bit(p->sa, fake_now_nr[i]); fake_bit(p->nsa, fake_now_nr[i]); }
}

static void fake_save(const char *name, const struct fake_pref *p)
{
	FILE *f = fopen(name, "wb");
	if (f) { fwrite(p, sizeof *p, 1, f); fclose(f); }
}

static void fake_log_list(FILE *f, const char *key, const uint64_t *w, int words)
{
	int b, any = 0;
	fprintf(f, " %s=", key);
	for (b = 1; b <= words * 64; b++) if (fake_has(w, b)) { fprintf(f, "%s%d", any ? "," : "", b); any = 1; }
}

static int find_service(uint32_t service)
{
	mkdir("modem", 0755);
	if (fake_env("FAKE_DEAD")) { errno = ENODEV; return -1; }
	fake_service = service; sock = 100;	/* never a real descriptor: close() on it just fails */
	return 0;
}

static size_t fake_words(uint8_t *out, size_t n, uint8_t type, const uint64_t *w, int count)
{
	uint8_t v[64]; int i, j;
	for (i = 0; i < count; i++) for (j = 0; j < 8; j++) v[i * 8 + j] = (uint8_t)(w[i] >> (8 * j));
	return tlv(out, n, type, v, (uint16_t)(count * 8));
}

static size_t fake_array(uint8_t *out, size_t n, uint8_t type, const int *bands)
{
	uint8_t v[200]; int i, c = 0;
	for (i = 0; bands[i]; i++) { v[2 + c * 2] = (uint8_t)bands[i]; v[3 + c * 2] = (uint8_t)(bands[i] >> 8); c++; }
	v[0] = (uint8_t)c; v[1] = 0;
	return tlv(out, n, type, v, (uint16_t)(2 + c * 2));
}

static int ask_into(uint16_t msg, const uint8_t *tlvs, size_t len, uint8_t *ans, size_t size, int *alen)
{
	uint8_t out[1024], res[4] = { 0, 0, 0, 0 };
	size_t n = 7, i;
	struct fake_pref p;
	int err = 0;

	if (alen) *alen = 0;
	memset(out, 0, 7); out[0] = 2; out[3] = (uint8_t)msg; out[4] = (uint8_t)(msg >> 8);
	if (fake_service == 2 && msg == 0x0045) {
		n = tlv(out, n, 0x02, res, 4);
		n = fake_array(out, n, 0x12, fake_can_lte); n = fake_array(out, n, 0x13, fake_can_nr);
	} else if (fake_service == 3 && msg == 0x0034) {
		uint8_t modes[2] = { 0x50, 0 };
		fake_load(&p);
		n = tlv(out, n, 0x02, res, 4); n = tlv(out, n, 0x11, modes, 2);
		n = fake_words(out, n, 0x23, p.lte, 4); n = fake_words(out, n, 0x2C, p.sa, 8); n = fake_words(out, n, 0x2D, p.nsa, 8);
	} else if (fake_service == 3 && msg == 0x0024) {
		uint8_t s[5] = { 0, 0, 0, 0, 0 };
		int gap = fake_count("gap", 0, 0), nr = fake_env("FAKE_NEED_NR"), lte = fake_env("FAKE_NEED_LTE");
		fake_load(&p);
		if (gap > 0) fake_count("gap", 1, gap - 1);
		else s[0] = (!nr && !lte) || (nr && fake_has(p.sa, nr)) || (lte && fake_has(p.lte, lte)) ? 1 : 0;
		n = tlv(out, n, 0x02, res, 4); n = tlv(out, n, 0x01, s, 5);
	} else if (fake_service == 3 && msg == 0x0033) {
		int sets = fake_count("sets", 0, 0) + 1, dur = -1, at = fake_env("FAKE_SET_ERR_AT");
		FILE *f = fopen("modem/log", "a");
		fake_count("sets", 1, sets);
		fake_load(&p);
		if (f) fprintf(f, "set");
		for (i = 0; i + 3 <= len; i += 3 + rd16(tlvs + i + 1)) {
			uint16_t l = rd16(tlvs + i + 1); const uint8_t *v = tlvs + i + 3; int k;
			if (i + 3 + l > len) { err = 1; break; }
			if (tlvs[i] == 0x17 && l == 1) dur = v[0];
			else if (tlvs[i] == 0x24 && l == 32) { for (k = 0; k < 4; k++) p.lte[k] = rd64(v + k * 8); if (f) fake_log_list(f, "lte", p.lte, 4); }
			else if (tlvs[i] == 0x2F && l == 64) { for (k = 0; k < 8; k++) p.sa[k] = rd64(v + k * 8); if (f) fake_log_list(f, "nr", p.sa, 8); }
			else if (tlvs[i] == 0x30 && l == 64) { for (k = 0; k < 8; k++) p.nsa[k] = rd64(v + k * 8); if (f) fake_log_list(f, "nsa", p.nsa, 8); }
			else err = 48;	/* a TLV this modem does not know, or of the wrong length */
		}
		if (dur < 0 && !err) err = 17;
		if (!err && fake_env("FAKE_SET_ERR") && sets >= (at ? at : 1)) err = fake_env("FAKE_SET_ERR");
		if (f) { fprintf(f, " dur=%d err=%d\n", dur, err); fclose(f); }
		if (!err && !fake_env("FAKE_IGNORE")) {
			fake_save("modem/temp", &p);
			if (dur == 1) fake_save("modem/perm", &p);
			fake_count("gap", 1, fake_env("FAKE_GAP"));
		}
		if (err) { res[0] = 1; res[2] = (uint8_t)err; }
		n = tlv(out, n, 0x02, res, 4);
	} else return -1;
	out[5] = (uint8_t)(n - 7); out[6] = (uint8_t)((n - 7) >> 8);
	if (ans) { if (n > size) return -1; memcpy(ans, out, n); if (alen) *alen = (int)n; }
	return err;
}

static __attribute__((unused)) int ask(uint16_t msg, const uint8_t *tlvs, size_t len) { return ask_into(msg, tlvs, len, 0, 0, 0); }
#endif
