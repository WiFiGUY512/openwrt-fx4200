// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
/* fx-sms: the modem's text message service (QMI WMS over QRTR), without libqmi. It reads; it changes nothing in the
 * modem or on the SIM (a message that was "not read" stays so).
 *
 *   fx-sms count           how many messages the SIM and the modem hold, by kind
 *   fx-sms list FILE       read and decode them all into FILE as JSON (root only), for the router's own page;
 *                          prints only how many it read and understood
 *   fx-sms show            the same JSON on standard output: what the router's own Messages page asks for
 *   fx-sms decode HEX      decode one stored message given as hex digits and print it as JSON (for tests)
 *   fx-sms encode NUMBER TEXT   what "send" would hand to the modem, as hex, one line per part; sends nothing
 *   fx-sms send NUMBER TEXT     send a text message. The one command here that does more than read: it goes out
 *                          under the SIM's number and the carrier may charge for it. Long texts go as up to 6 parts
 *
 * "count" and "list" never print a message, a sender or a number.
 */
#include "fxq.h"
#include <sys/stat.h>

#define SVC_WMS 5
#define WMS_RAW_SEND 0x0020
#define WMS_RAW_READ 0x0022
#define WMS_LIST_MESSAGES 0x0031

static const char *STORE[] = { "SIM", "modem" };
static const char *TAG[] = { "received, read", "received, not read", "sent", "written, not sent" };

/* GSM 03.38 default alphabet, as Unicode code points; 0x1B switches to the second table for one character. */
static const uint16_t GSM7[128] = {
	'@', 0xA3, '$', 0xA5, 0xE8, 0xE9, 0xF9, 0xEC, 0xF2, 0xC7, '\n', 0xD8, 0xF8, '\r', 0xC5, 0xE5,
	0x394, '_', 0x3A6, 0x393, 0x39B, 0x3A9, 0x3A0, 0x3A8, 0x3A3, 0x398, 0x39E, 0, 0xC6, 0xE6, 0xDF, 0xC9,
	' ', '!', '"', '#', 0xA4, '%', '&', '\'', '(', ')', '*', '+', ',', '-', '.', '/',
	'0', '1', '2', '3', '4', '5', '6', '7', '8', '9', ':', ';', '<', '=', '>', '?',
	0xA1, 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', 'N', 'O',
	'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z', 0xC4, 0xD6, 0xD1, 0xDC, 0xA7,
	0xBF, 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm', 'n', 'o',
	'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z', 0xE4, 0xF6, 0xF1, 0xFC, 0xE0 };
static uint32_t gsm7_second(uint8_t c)
{
	switch (c) {
	case 0x0A: return '\f'; case 0x14: return '^'; case 0x28: return '{'; case 0x29: return '}'; case 0x2F: return '\\';
	case 0x3C: return '['; case 0x3D: return '~'; case 0x3E: return ']'; case 0x40: return '|'; case 0x65: return 0x20AC;
	}
	return '?';
}

struct out { char *p; size_t n, max; };
static void put(struct out *o, char c) { if (o->n + 1 < o->max) o->p[o->n++] = c; o->p[o->n] = 0; }
static void put_cp(struct out *o, uint32_t c)	/* one code point as UTF-8, escaped for a JSON string */
{
	char e[8];
	if (c == '"' || c == '\\') { put(o, '\\'); put(o, (char)c); }
	else if (c < 0x20) { int i; snprintf(e, sizeof e, "\\u%04x", (unsigned)c); for (i = 0; e[i]; i++) put(o, e[i]); }
	else if (c < 0x80) put(o, (char)c);
	else if (c < 0x800) { put(o, (char)(0xC0 | c >> 6)); put(o, (char)(0x80 | (c & 0x3F))); }
	else if (c < 0x10000) { put(o, (char)(0xE0 | c >> 12)); put(o, (char)(0x80 | (c >> 6 & 0x3F))); put(o, (char)(0x80 | (c & 0x3F))); }
	else { put(o, (char)(0xF0 | c >> 18)); put(o, (char)(0x80 | (c >> 12 & 0x3F))); put(o, (char)(0x80 | (c >> 6 & 0x3F))); put(o, (char)(0x80 | (c & 0x3F))); }
}
/* septets packed from bit "skip" of d on: "count" of them */
static void unpack7(struct out *o, const uint8_t *d, int len, int skip_septets, int count)
{
	int i, esc = 0;
	for (i = skip_septets; i < count; i++) {
		int bit = i * 7, at = bit >> 3, sh = bit & 7;
		uint8_t c;
		if (at >= len) break;
		c = (uint8_t)((d[at] >> sh | (at + 1 < len ? d[at + 1] << (8 - sh) : 0)) & 0x7F);
		if (esc) { put_cp(o, gsm7_second(c)); esc = 0; }
		else if (c == 0x1B) esc = 1;
		else put_cp(o, GSM7[c]);
	}
}
static int bcd(uint8_t b) { return (b & 15) * 10 + (b >> 4); }	/* two digits, low half first */

/* One stored message (service centre address, then the message as the network sent it) as a JSON object into o.
 * Returns 0, or -1 for what it does not understand. */
static int decode(const uint8_t *d, int len, struct out *o)
{
	char text[2048], from[64];
	struct out t = { text, 0, sizeof text }, f = { from, 0, sizeof from };
	int at, first, mti, alen, toa, abytes, dcs, udl, udhl = 0, alpha, i, ref = -1, parts = 0, part = 0, tz;

	text[0] = from[0] = 0;
	if (len < 2 || 1 + d[0] >= len) return -1;
	at = 1 + d[0];	/* past the service centre */
	first = d[at++]; mti = first & 3;
	if (mti == 1) {	/* a message this side wrote: reference, then the address */
		if (at >= len) return -1;
		at++;
	} else if (mti != 0) return -1;	/* a status report or something newer */
	if (at + 2 > len) return -1;
	alen = d[at++]; toa = d[at++]; abytes = (alen + 1) / 2;
	if (at + abytes > len) return -1;
	if ((toa >> 4 & 7) == 5) {	/* a name, not a number */
		unpack7(&f, d + at, abytes, 0, alen * 4 / 7);
		/* seven letters fill 49 of 56 bits: the rest reads as an eighth letter '@', which is only padding */
		if (alen * 4 / 7 % 8 == 0 && f.n && from[f.n - 1] == '@') from[--f.n] = 0;
	}
	else {
		if ((toa >> 4 & 7) == 1) put(&f, '+');
		for (i = 0; i < alen; i++) { int v = i & 1 ? d[at + i / 2] >> 4 : d[at + i / 2] & 15; put(&f, v < 10 ? (char)('0' + v) : v == 10 ? '*' : v == 11 ? '#' : '?'); }
	}
	at += abytes;
	if (at + 2 > len) return -1;
	at++;	/* protocol identifier */
	dcs = d[at++];
	o->n = 0;
	{ const char *k = mti == 0 ? "from" : "to"; const char *c; put(o, '{'); put(o, '"'); for (c = k; *c; c++) put(o, *c); put(o, '"'); put(o, ':'); put(o, '"'); for (c = from; *c; c++) put(o, *c); put(o, '"'); }
	if (mti == 0) {	/* the service centre's time stamp, with its zone in quarter hours */
		char w[64];
		const char *c;
		if (at + 7 > len) return -1;
		tz = bcd(d[at + 6] & 0xF7) * 15; if (d[at + 6] & 0x08) tz = -tz;
		snprintf(w, sizeof w, ",\"when\":\"20%02d-%02d-%02dT%02d:%02d:%02d%c%02d:%02d\"", bcd(d[at]), bcd(d[at + 1]), bcd(d[at + 2]), bcd(d[at + 3]), bcd(d[at + 4]), bcd(d[at + 5]),
			 tz < 0 ? '-' : '+', abs(tz) / 60, abs(tz) % 60);
		for (c = w; *c; c++) put(o, *c);
		at += 7;
	} else if (first & 0x18) at += (first & 0x18) == 0x10 ? 1 : 7;	/* how long it is valid */
	if (at >= len) return -1;
	udl = d[at++];
	if ((dcs & 0xC0) == 0) alpha = dcs >> 2 & 3; else if ((dcs & 0xF0) == 0xF0) alpha = dcs & 4 ? 1 : 0; else if ((dcs & 0xF0) == 0xE0) alpha = 2; else alpha = 0;
	if (first & 0x40) {	/* a header before the text: which part of a long message this is */
		int h;
		if (at >= len) return -1;
		udhl = d[at];
		if (at + 1 + udhl > len) return -1;
		for (h = at + 1; h + 2 <= at + 1 + udhl; h += 2 + d[h + 1]) {
			if (h + 2 + d[h + 1] > at + 1 + udhl) break;
			if (d[h] == 0 && d[h + 1] == 3) { ref = d[h + 2]; parts = d[h + 3]; part = d[h + 4]; }
			if (d[h] == 8 && d[h + 1] == 4) { ref = d[h + 2] << 8 | d[h + 3]; parts = d[h + 4]; part = d[h + 5]; }
		}
	}
	if (alpha == 0) unpack7(&t, d + at, len - at, first & 0x40 ? ((udhl + 1) * 8 + 6) / 7 : 0, udl);
	else {
		int from_ = at + (first & 0x40 ? udhl + 1 : 0), end = at + udl;
		if (end > len) end = len;
		if (alpha == 2) for (i = from_; i + 2 <= end; i += 2) {
			uint32_t c = (uint32_t)d[i] << 8 | d[i + 1];
			if (c >= 0xD800 && c < 0xDC00 && i + 4 <= end) { uint32_t lo = (uint32_t)d[i + 2] << 8 | d[i + 3]; if (lo >= 0xDC00 && lo < 0xE000) { c = 0x10000 + ((c - 0xD800) << 10) + (lo - 0xDC00); i += 2; } }
			if (c >= 0xD800 && c < 0xE000) c = 0xFFFD;	/* half a pair */
			put_cp(&t, c);
		} else for (i = from_; i < end; i++) put_cp(&t, d[i] < 0x80 ? d[i] : 0xFFFD);	/* 8-bit data: not text */
	}
	{ char w[96]; const char *c;
	  if (ref >= 0) { snprintf(w, sizeof w, ",\"ref\":%d,\"part\":%d,\"parts\":%d", ref, part, parts); for (c = w; *c; c++) put(o, *c); }
	  for (c = ",\"text\":\""; *c; c++) put(o, *c);
	  for (c = text; *c; c++) put(o, *c);
	  put(o, '"'); put(o, '}'); }
	return o->n + 2 < o->max ? 0 : -1;
}

/* ---- writing a message ---- */
#define MAX_PARTS 6
struct part { uint8_t d[200]; int n; };

static int utf8_next(const char **p, uint32_t *c)	/* one code point; -1 for bytes that are not UTF-8 */
{
	const uint8_t *s = (const uint8_t *)*p;
	int k, need = s[0] < 0x80 ? 0 : (s[0] & 0xE0) == 0xC0 ? 1 : (s[0] & 0xF0) == 0xE0 ? 2 : (s[0] & 0xF8) == 0xF0 ? 3 : -1;
	if (need < 0) return -1;
	*c = need == 0 ? s[0] : s[0] & (0x3F >> need);
	for (k = 1; k <= need; k++) { if ((s[k] & 0xC0) != 0x80) return -1; *c = *c << 6 | (s[k] & 0x3F); }
	*p += need + 1;
	return 0;
}
static int gsm7_of(uint32_t c, uint8_t *out)	/* septets for one character: 1, 2 (second table), or 0 if it has none */
{
	static const struct { uint32_t c; uint8_t s; } second[] = { { '\f', 0x0A }, { '^', 0x14 }, { '{', 0x28 }, { '}', 0x29 }, { '\\', 0x2F }, { '[', 0x3C }, { '~', 0x3D }, { ']', 0x3E }, { '|', 0x40 }, { 0x20AC, 0x65 } };
	unsigned i;
	for (i = 0; i < 128; i++) if (GSM7[i] == c && i != 0x1B) { out[0] = (uint8_t)i; return 1; }
	for (i = 0; i < sizeof second / sizeof second[0]; i++) if (second[i].c == c) { out[0] = 0x1B; out[1] = second[i].s; return 2; }
	return 0;
}
/* NUMBER and TEXT as one or more messages ready for the modem. Returns the number of parts, or -1 with why. */
static int encode(const char *number, const char *text, struct part *parts, const char **why, uint8_t ref)
{
	static uint8_t sept[1024]; static uint16_t u16[1024];
	uint8_t addr[16];
	int nd = 0, intl = number[0] == '+', ns = 0, nu = 0, seven = 1, i, np, per, alen;
	const char *p;
	uint32_t c;

	for (p = number + intl; *p; p++) { if (*p < '0' || *p > '9' || nd >= 15) { *why = "the number must be 3 to 15 digits, with + in front for another country"; return -1; } nd++; }
	if (nd < 3) { *why = "the number must be 3 to 15 digits, with + in front for another country"; return -1; }
	memset(addr, 0, sizeof addr);
	for (i = 0; i < nd; i++) addr[i / 2] |= (uint8_t)((number[intl + i] - '0') << (i & 1 ? 4 : 0));
	if (nd & 1) addr[nd / 2] |= 0xF0;
	alen = (nd + 1) / 2;
	if (!*text) { *why = "there is no text"; return -1; }
	for (p = text; *p; ) {
		uint8_t g[2]; int k;
		if (utf8_next(&p, &c) || c == 0) { *why = "the text is not valid UTF-8"; return -1; }
		if (nu + 2 > 1000 || ns + 2 > 1000) { *why = "the text is too long"; return -1; }
		if (c >= 0x10000) { u16[nu++] = (uint16_t)(0xD800 + ((c - 0x10000) >> 10)); u16[nu++] = (uint16_t)(0xDC00 + ((c - 0x10000) & 0x3FF)); seven = 0; continue; }
		u16[nu++] = (uint16_t)c;
		if (seven && (k = gsm7_of(c, g))) { memcpy(sept + ns, g, (size_t)k); ns += k; } else seven = 0;
	}
	/* one message holds 160 of the 7-bit characters or 70 of the 16-bit ones; a part of a long one, 153 or 67 */
	if (seven) { np = ns <= 160 ? 1 : 0; per = 153; } else { np = nu <= 70 ? 1 : 0; per = 67; }
	if (!np) {
		int left = seven ? ns : nu, at = 0;
		for (np = 0; left > 0; np++) {
			int take = left < per ? left : per;
			if (seven && take == per && sept[at + take - 1] == 0x1B) take--;	/* never split a two-septet character */
			if (!seven && take == per && u16[at + take - 1] >= 0xD800 && u16[at + take - 1] < 0xDC00) take--;	/* nor a pair */
			at += take; left -= take;
		}
		if (np > MAX_PARTS) { *why = "the text is too long: more than 6 parts"; return -1; }
	}
	{
		int total = np, at = 0, left = seven ? ns : nu, k;
		for (k = 0; k < total; k++) {
			uint8_t *d = parts[k].d; int n = 0, take, udl_at, h = total > 1 ? 6 : 0;
			take = total == 1 ? left : left < per ? left : per;
			if (total > 1 && seven && take == per && sept[at + take - 1] == 0x1B) take--;
			if (total > 1 && !seven && take == per && u16[at + take - 1] >= 0xD800 && u16[at + take - 1] < 0xDC00) take--;
			d[n++] = 0;	/* service centre: the one the SIM names */
			d[n++] = (uint8_t)(0x01 | (total > 1 ? 0x40 : 0));	/* a message to send; with a header when in parts */
			d[n++] = 0;	/* reference: the modem numbers it */
			d[n++] = (uint8_t)nd; d[n++] = intl ? 0x91 : 0x81; memcpy(d + n, addr, (size_t)alen); n += alen;
			d[n++] = 0;	/* plain text message */
			d[n++] = seven ? 0x00 : 0x08;
			udl_at = n++;
			if (total > 1) { d[n++] = 5; d[n++] = 0; d[n++] = 3; d[n++] = ref; d[n++] = (uint8_t)total; d[n++] = (uint8_t)(k + 1); }
			if (seven) {
				int fill = h ? 7 : 0, bits = 0, acc = 0, base = n - h;	/* text starts on a septet boundary after the header */
				d[udl_at] = (uint8_t)(fill + take);
				if (h) { n = base + 6; acc = 0; bits = 1; }	/* 6 header bytes = 48 bits; 7 septets = 49: one fill bit */
				for (i = 0; i < take; i++) {
					acc |= sept[at + i] << bits; bits += 7;
					while (bits >= 8) { d[n++] = (uint8_t)acc; acc >>= 8; bits -= 8; }
				}
				if (bits) d[n++] = (uint8_t)acc;
			} else {
				d[udl_at] = (uint8_t)(h + take * 2);
				for (i = 0; i < take; i++) { d[n++] = (uint8_t)(u16[at + i] >> 8); d[n++] = (uint8_t)u16[at + i]; }
			}
			parts[k].n = n; at += take; left -= take;
		}
	}
	return np;
}

static int list(uint8_t store, uint8_t tag, uint8_t *b, size_t size, int *n)
{
	uint8_t t[32], mode = 1;	/* mode 1: GSM/LTE/5G messages, not CDMA */
	size_t k = tlv(t, 0, 0x01, &store, 1);
	k = tlv(t, k, 0x10, &tag, 1);
	return ask_into(WMS_LIST_MESSAGES, t, tlv(t, k, 0x11, &mode, 1), b, size, n);
}

int main(int argc, char **argv)
{
	static uint8_t b[4096], m[4096];
	static char js[8192];
	struct out o = { js, 0, sizeof js };
	const uint8_t *v;
	uint16_t l;
	int s, g, r, n, total = 0, answered = 0;

	if (argc >= 3 && !strcmp(argv[1], "decode")) {
		int k = 0; unsigned x;
		while (k < (int)sizeof m && sscanf(argv[2] + k * 2, "%2x", &x) == 1 && strlen(argv[2] + k * 2) >= 2) m[k++] = (uint8_t)x;
		if (decode(m, k, &o)) { printf("not understood\n"); return 1; }
		printf("%s\n", js);
		return 0;
	}
	if (argc >= 4 && (!strcmp(argv[1], "encode") || !strcmp(argv[1], "send"))) {
		static struct part parts[MAX_PARTS];
		const char *why = "";
		int k, i, sending = argv[1][0] == 's';
		int np = encode(argv[2], argv[3], parts, &why, (uint8_t)(time(0) & 0xFF));
		if (np < 0) { fprintf(sending ? stdout : stderr, sending ? "{\"sent\":false,\"why\":\"%s\"}\n" : "fx-sms: %s\n", why); return 1; }
		if (!sending) {
			for (k = 0; k < np; k++) { for (i = 0; i < parts[k].n; i++) printf("%02X", parts[k].d[i]); printf("\n"); }
			return 0;
		}
		if (find_service(SVC_WMS) < 0) { printf("{\"sent\":false,\"why\":\"the modem offers no message service\"}\n"); return 2; }
		for (k = 0; k < np; k++) {
			uint8_t t[260], raw[220];
			raw[0] = 6; raw[1] = (uint8_t)parts[k].n; raw[2] = (uint8_t)(parts[k].n >> 8); memcpy(raw + 3, parts[k].d, (size_t)parts[k].n);	/* format 6: an ordinary message */
			r = ask_into(WMS_RAW_SEND, t, tlv(t, 0, 0x01, raw, (uint16_t)(3 + parts[k].n)), b, sizeof b, &n);
			if (r) {
				/* the network's own reason, when it gave one: cause code in TLV 0x10 */
				int cause = (v = find_tlv(b, n, 0x10, &l)) && l >= 2 ? rd16(v) : -1;
				printf("{\"sent\":false,\"parts\":%d,\"parts_sent\":%d,\"why\":\"%s\",\"qmi_error\":%d,\"cause\":%d}\n", np, k,
				       r < 0 ? "the modem gave no answer" : r == 0x36 ? "the network or the SIM refused it" : r == 0x3A ? "no network to send it on" : "the modem refused it", r, cause);
				return 3;
			}
		}
		printf("{\"sent\":true,\"parts\":%d}\n", np);
		return 0;
	}
	if (argc < 2 || (strcmp(argv[1], "count") && strcmp(argv[1], "show") && !(argc >= 3 && !strcmp(argv[1], "list")))) { fprintf(stderr, "usage: fx-sms count | list FILE | show | decode HEX | encode NUMBER TEXT | send NUMBER TEXT\n"); return 1; }
	if (find_service(SVC_WMS) < 0) {
		if (!strcmp(argv[1], "show")) { printf("{\"error\":\"the modem offers no message service\"}\n"); return 0; }
		fprintf(stderr, "fx-sms: the modem offers no message service (or QRTR is not there): %s\n", strerror(errno)); return 2;
	}
	if (!strcmp(argv[1], "count")) {
		for (s = 0; s < 2; s++) for (g = 0; g < 4; g++) {
			r = list((uint8_t)s, (uint8_t)g, b, sizeof b, &n);
			if (r) { printf("%-5s %-20s no answer to give (%s %d)\n", STORE[s], TAG[g], r < 0 ? "none came" : "QMI error", r); continue; }
			answered++;
			if ((v = find_tlv(b, n, 0x01, &l)) && l >= 4) { printf("%-5s %-20s %u\n", STORE[s], TAG[g], rd32(v)); total += (int)rd32(v); }
			else printf("%-5s %-20s answer without a list\n", STORE[s], TAG[g]);
		}
		printf("== %d messages in all (%d of 8 questions answered)\n", total, answered);
		return answered ? 0 : 3;
	} else {
		char tmp[256];
		FILE *f;
		int understood = 0, unread_n = 0, i, mn, show = argv[1][0] == 's';
		if (show) f = stdout;
		else {
			if (snprintf(tmp, sizeof tmp, "%s.new", argv[2]) >= (int)sizeof tmp) return 1;
			umask(077);	/* people's messages */
			if (!(f = fopen(tmp, "w"))) { fprintf(stderr, "fx-sms: cannot write %s\n", tmp); return 1; }
		}
		fprintf(f, "{\"stamp\":%ld,\"messages\":[", (long)time(0));
		for (s = 0; s < 2; s++) for (g = 0; g < 4; g++) {
			if (list((uint8_t)s, (uint8_t)g, b, sizeof b, &n) || !(v = find_tlv(b, n, 0x01, &l)) || l < 4) continue;
			for (i = 0; i < (int)rd32(v) && 4 + (i + 1) * 5 <= l; i++) {
				uint8_t t[32], at[5], mode = 1;
				const uint8_t *d;
				uint16_t dl;
				size_t k;
				at[0] = (uint8_t)s; memcpy(at + 1, v + 4 + i * 5, 4);
				k = tlv(t, 0, 0x01, at, 5);
				if (ask_into(WMS_RAW_READ, t, tlv(t, k, 0x10, &mode, 1), m, sizeof m, &mn)) continue;
				total++; if (g == 1) unread_n++;
				/* tag, format (6 = an ordinary message), length, then the stored bytes */
				if (!(d = find_tlv(m, mn, 0x01, &dl)) || dl < 4 || d[1] != 6 || 4 + rd16(d + 2) > dl || decode(d + 4, rd16(d + 2), &o)) {
					fprintf(f, "%s{\"store\":\"%s\",\"index\":%u,\"kind\":\"%s\",\"understood\":false}", total > 1 ? "," : "", STORE[s], rd32(at + 1), TAG[g]);
					continue;
				}
				understood++;
				fprintf(f, "%s{\"store\":\"%s\",\"index\":%u,\"kind\":\"%s\",\"understood\":true,\"message\":%s}", total > 1 ? "," : "", STORE[s], rd32(at + 1), TAG[g], js);
			}
		}
		fprintf(f, "],\"count\":%d,\"not_read\":%d}\n", total, unread_n);
		if (show) return 0;
		if (fclose(f) == 0) rename(tmp, argv[2]);
		printf("%d messages read, %d understood, %d not read yet\n", total, understood, unread_n);
		return 0;
	}
}
