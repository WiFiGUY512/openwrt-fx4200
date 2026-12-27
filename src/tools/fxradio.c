// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
/* fx-radio: what the modem hears and uses on the cellular side, read straight from its network service
 * (QMI NAS over QRTR). It only asks; it changes nothing in the modem.
 *
 *   fx-radio json     one reading, for the status page: network, carriers, cell, neighbours, heat, traffic counters
 *   fx-radio text     the same for a person at a shell (without the numbers that name the cell)
 *   fx-radio modem    what the modem is: model, firmware, the bands it can use (JSON)
 *   fx-radio identity the modem's own number (IMEI), only when asked for by this word (JSON)
 *   fx-radio raw MSG [TT:HEX...]   one request as given and its answer in hex, for finding out what a modem offers
 *
 * "json" names the cell the router is on (area, cell identity): that says roughly where it is, so it is for the
 * router's own page and not for a report. Only "identity" prints a number that names the modem.
 */
#include "fxq.h"

#define SVC_NAS 3
#define SVC_DMS 2
#define DMS_MODEL 0x0021
#define DMS_REVISION 0x0023
#define DMS_IDS 0x0025
#define DMS_BANDS 0x0045
#define NAS_SERVING_SYSTEM 0x0024
#define NAS_RF_BAND 0x0031
#define NAS_CELL_LOCATION 0x0043
#define NAS_SIGNAL_INFO 0x004F
#define NAS_LTE_CA 0x00AC
#define NAS_NR_CHANNELS 0x00D2	/* not in any public list; on the SDX72 it answers with the 5G channel numbers in use */

#define RADIO_LTE 8
#define RADIO_NR 12

/* The modem's band codes. A code that is not here is shown as "band code N". */
static const struct { uint16_t code; const char *name; } BANDS[] = {
	{ 120, "B1" }, { 121, "B2" }, { 122, "B3" }, { 123, "B4" }, { 124, "B5" }, { 125, "B6" }, { 126, "B7" }, { 127, "B8" },
	{ 128, "B9" }, { 129, "B10" }, { 130, "B11" }, { 131, "B12" }, { 132, "B13" }, { 133, "B14" }, { 134, "B17" },
	{ 135, "B33" }, { 136, "B34" }, { 137, "B35" }, { 138, "B36" }, { 139, "B37" }, { 140, "B38" }, { 141, "B39" },
	{ 142, "B40" }, { 143, "B18" }, { 144, "B19" }, { 145, "B20" }, { 146, "B21" }, { 147, "B24" }, { 148, "B25" },
	{ 149, "B41" }, { 150, "B42" }, { 151, "B43" }, { 152, "B23" }, { 153, "B26" }, { 154, "B32" }, { 158, "B28" },
	{ 159, "B29" }, { 160, "B30" }, { 161, "B66" }, { 163, "B46" }, { 164, "B27" }, { 165, "B31" }, { 166, "B71" },
	{ 167, "B47" }, { 168, "B48" },
	{ 250, "n1" }, { 251, "n2" }, { 252, "n3" }, { 253, "n5" }, { 254, "n7" }, { 255, "n8" }, { 256, "n20" }, { 257, "n28" },
	{ 258, "n38" }, { 259, "n41" }, { 260, "n50" }, { 261, "n51" }, { 262, "n66" }, { 263, "n70" }, { 264, "n71" },
	{ 265, "n74" }, { 266, "n75" }, { 267, "n76" }, { 268, "n77" }, { 269, "n78" }, { 270, "n79" }, { 271, "n80" },
	{ 272, "n81" }, { 273, "n82" }, { 274, "n83" }, { 275, "n84" }, { 276, "n85" }, { 277, "n257" }, { 278, "n258" },
	{ 279, "n259" }, { 280, "n260" }, { 281, "n261" }, { 282, "n12" }, { 283, "n25" }, { 284, "n34" }, { 285, "n39" },
	{ 286, "n40" }, { 287, "n65" }, { 288, "n86" }, { 289, "n48" }, { 290, "n14" }, { 291, "n13" }, { 292, "n18" },
	{ 293, "n26" }, { 294, "n30" }, { 295, "n29" }, { 296, "n53" },
};

/* Channel width codes, in tenths of MHz. LTE first, then 5G. */
static const uint16_t WIDTHS[] = { 14, 30, 50, 100, 150, 200, 50, 100, 150, 200, 250, 300, 400, 500, 600, 800, 900, 1000, 2000, 4000 };

/* LTE downlink channel numbers: band, lowest frequency in tenths of MHz, first number, last number. */
static const struct { uint8_t band; uint32_t low; uint32_t first, last; } EARFCN[] = {
	{ 1, 21100, 0, 599 }, { 2, 19300, 600, 1199 }, { 3, 18050, 1200, 1949 }, { 4, 21100, 1950, 2399 }, { 5, 8690, 2400, 2649 },
	{ 7, 26200, 2750, 3449 }, { 8, 9250, 3450, 3799 }, { 12, 7290, 5010, 5179 }, { 13, 7460, 5180, 5279 }, { 14, 7580, 5280, 5379 },
	{ 17, 7340, 5730, 5849 }, { 20, 7910, 6150, 6449 }, { 25, 19300, 8040, 8689 }, { 26, 8590, 8690, 9039 }, { 28, 7580, 9210, 9659 },
	{ 29, 7170, 9660, 9769 }, { 30, 23500, 9770, 9869 }, { 38, 25700, 37750, 38249 }, { 39, 18800, 38250, 38649 },
	{ 40, 23000, 38650, 39649 }, { 41, 24960, 39650, 41589 }, { 42, 34000, 41590, 43589 }, { 43, 36000, 43590, 45589 },
	{ 46, 51500, 46790, 54539 }, { 48, 35500, 55240, 56739 }, { 66, 21100, 66436, 67335 }, { 71, 6170, 68586, 68935 },
};

static const char *band_name(uint16_t code, char *buf, size_t size)
{
	size_t i;
	for (i = 0; i < sizeof BANDS / sizeof BANDS[0]; i++) if (BANDS[i].code == code) return BANDS[i].name;
	snprintf(buf, size, "band code %u", code);
	return buf;
}

/* Centre frequency in kHz; 0 when the number is in no table. */
static uint32_t nr_khz(uint32_t n)
{
	if (n < 600000) return n * 5;
	if (n < 2016667) return 3000000 + (n - 600000) * 15;
	return 24250080 + (n - 2016667) * 60;
}

static uint32_t lte_khz(uint32_t n)
{
	size_t i;
	for (i = 0; i < sizeof EARFCN / sizeof EARFCN[0]; i++)
		if (n >= EARFCN[i].first && n <= EARFCN[i].last) return EARFCN[i].low * 100 + (n - EARFCN[i].first) * 100;
	return 0;
}

struct carrier {
	int there;
	const char *tech;	/* "5G" or "LTE" */
	char band[24];
	uint32_t channel, khz;
	int width;		/* tenths of MHz, 0 = not said */
	int pci;		/* -1 = not said */
	int rsrp10, rsrq10, sinr10;	/* tenths; INT32_MIN = not said */
	long area;		/* tracking area, -1 = not said */
	uint64_t id;		/* the cell's full identity, 0 = not said */
	uint64_t tower; unsigned sector;
};
struct neighbour { const char *tech; uint32_t channel; int pci, rsrp10, rsrq10; };
#define NONE INT32_MIN

static struct {
	int registered, roaming;
	char plmn[12], name[40];
	int radios[4], nradios;
	struct carrier nr, lte;
	uint32_t also[8];	/* further 5G channels the modem lists beside the serving one */
	int nalso;
	struct neighbour nb[24];
	int nnb;
	unsigned mcc, mnc;
} R;

/* How many of a 5G cell identity's 36 bits number the tower; the rest number the cell (sector) on it. The carrier
   chooses, 22 to 32. 24 is what most use; a carrier known to differ goes here. */
static const struct { unsigned mcc, mnc; int bits; } TOWER_BITS[] = { { 310, 260, 24 } };

static int tower_bits(void)
{
	size_t i;
	for (i = 0; i < sizeof TOWER_BITS / sizeof TOWER_BITS[0]; i++)
		if (TOWER_BITS[i].mcc == R.mcc && TOWER_BITS[i].mnc == R.mnc) return TOWER_BITS[i].bits;
	return 24;
}

static void neighbour(const char *tech, uint32_t channel, const uint8_t *e)	/* e: cell, rsrq, rsrp (tenths), ... */
{
	struct neighbour *n;
	if (R.nnb >= (int)(sizeof R.nb / sizeof R.nb[0])) return;
	n = &R.nb[R.nnb++];
	n->tech = tech; n->channel = channel; n->pci = rd16(e); n->rsrq10 = (int16_t)rd16(e + 2); n->rsrp10 = (int16_t)rd16(e + 4);
}

static void carrier_init(struct carrier *c, const char *tech)
{
	memset(c, 0, sizeof *c); c->tech = tech; c->pci = -1; c->rsrp10 = c->rsrq10 = c->sinr10 = NONE; c->area = -1;
}

static void read_all(void)
{
	uint8_t b[4096];
	const uint8_t *v;
	uint16_t l;
	char tmp[24];
	int n, i;

	carrier_init(&R.nr, "5G"); carrier_init(&R.lte, "LTE");

	if (ask_into(NAS_SERVING_SYSTEM, 0, 0, b, sizeof b, &n) == 0) {
		if ((v = find_tlv(b, n, 0x01, &l)) && l >= 5) {
			R.registered = v[0] == 1;
			for (i = 0; i < v[4] && i < 4 && 5 + i < l; i++) R.radios[R.nradios++] = v[5 + i];
		}
		if ((v = find_tlv(b, n, 0x10, &l)) && l >= 1) R.roaming = v[0] == 0;	/* 0 = roaming, 1 = home */
		if ((v = find_tlv(b, n, 0x12, &l)) && l >= 5) {
			R.mcc = rd16(v); R.mnc = rd16(v + 2);
			snprintf(R.plmn, sizeof R.plmn, "%03u-%02u", rd16(v), rd16(v + 2));
			i = v[4] < l - 5 ? v[4] : l - 5; if (i > (int)sizeof R.name - 1) i = sizeof R.name - 1;
			memcpy(R.name, v + 5, (size_t)i); R.name[i] = 0;
			for (i = 0; R.name[i]; i++) if (R.name[i] < 0x20 || R.name[i] > 0x7e || R.name[i] == '"' || R.name[i] == '\\') R.name[i] = ' ';
		}
	}
	if (ask_into(NAS_RF_BAND, 0, 0, b, sizeof b, &n) == 0) {
		if ((v = find_tlv(b, n, 0x11, &l)) && l >= 1)
			for (i = 0; i < v[0] && 1 + (i + 1) * 7 <= l; i++) {
				const uint8_t *e = v + 1 + i * 7;
				struct carrier *c = e[0] == RADIO_NR ? &R.nr : e[0] == RADIO_LTE ? &R.lte : 0;
				if (!c) continue;
				c->there = 1; c->channel = rd32(e + 3);
				snprintf(c->band, sizeof c->band, "%s", band_name(rd16(e + 1), tmp, sizeof tmp));
				c->khz = c == &R.nr ? nr_khz(c->channel) : lte_khz(c->channel);
			}
		if ((v = find_tlv(b, n, 0x12, &l)) && l >= 1)
			for (i = 0; i < v[0] && 1 + (i + 1) * 5 <= l; i++) {
				const uint8_t *e = v + 1 + i * 5;
				struct carrier *c = e[0] == RADIO_NR ? &R.nr : e[0] == RADIO_LTE ? &R.lte : 0;
				uint32_t w = rd32(e + 1);
				if (c && w < sizeof WIDTHS / sizeof WIDTHS[0]) c->width = WIDTHS[w];
			}
	}
	if (ask_into(NAS_SIGNAL_INFO, 0, 0, b, sizeof b, &n) == 0) {
		if ((v = find_tlv(b, n, 0x14, &l)) && l >= 6) {	/* LTE: rssi, rsrq (whole dB), rsrp, snr (tenths) */
			R.lte.there = 1; R.lte.rsrq10 = (int8_t)v[1] * 10; R.lte.rsrp10 = (int16_t)rd16(v + 2) * 10; R.lte.sinr10 = (int16_t)rd16(v + 4);
		}
		if ((v = find_tlv(b, n, 0x17, &l)) && l >= 4 && (int16_t)rd16(v) != -32768) {
			R.nr.there = 1; R.nr.rsrp10 = (int16_t)rd16(v) * 10; R.nr.sinr10 = (int16_t)rd16(v + 2);
		}
		if ((v = find_tlv(b, n, 0x18, &l)) && l >= 2 && (int16_t)rd16(v) != -32768) R.nr.rsrq10 = (int16_t)rd16(v) * 10;
	}
	if (ask_into(NAS_CELL_LOCATION, 0, 0, b, sizeof b, &n) == 0) {
		/* 5G serving cell: network (3), area (3), cell (8), then physical cell, rsrq, rsrp, snr in tenths */
		if ((v = find_tlv(b, n, 0x2f, &l)) && l >= 22) {
			int bits = tower_bits();
			R.nr.there = 1; R.nr.pci = rd16(v + 14);
			R.nr.area = (long)v[3] << 16 | (long)v[4] << 8 | v[5];	/* high byte first, unlike the rest */
			R.nr.id = rd64(v + 6) & 0xfffffffffull;
			R.nr.tower = R.nr.id >> (36 - bits); R.nr.sector = (unsigned)(R.nr.id & ((1ull << (36 - bits)) - 1));
			R.nr.rsrq10 = (int16_t)rd16(v + 16); R.nr.rsrp10 = (int16_t)rd16(v + 18); R.nr.sinr10 = (int16_t)rd16(v + 20);
		}
		if ((v = find_tlv(b, n, 0x2e, &l)) && l >= 4 && !R.nr.channel) { R.nr.channel = rd32(v); R.nr.khz = nr_khz(R.nr.channel); }
		/* LTE serving cell: idle (1), network (3), area (2), cell (4), channel (2), physical cell (2) */
		if ((v = find_tlv(b, n, 0x13, &l)) && l >= 14) {
			R.lte.there = 1; R.lte.pci = rd16(v + 12);
			if (!R.lte.channel) { R.lte.channel = rd16(v + 10); R.lte.khz = lte_khz(R.lte.channel); }
			R.lte.area = rd16(v + 4);
			R.lte.id = rd32(v + 6) & 0xfffffff; R.lte.tower = R.lte.id >> 8; R.lte.sector = (unsigned)(R.lte.id & 0xff);
			/* then the cells heard on this channel, 10 bytes each: the serving one is among them */
			if (l >= 19) for (i = 0; i < v[18] && 19 + (i + 1) * 10 <= l; i++)
				if (rd16(v + 19 + i * 10) != (unsigned)R.lte.pci) neighbour("LTE", rd16(v + 10), v + 19 + i * 10);
		}
		/* LTE cells on other channels: per channel 7 bytes (number, three settings, how many cells), then the cells */
		if ((v = find_tlv(b, n, 0x14, &l)) && l >= 2) {
			int at = 2, f, k;
			for (f = 0; f < v[1] && at + 6 <= l; f++) {
				uint32_t ch = rd16(v + at); int cells = v[at + 5];
				at += 6;
				for (k = 0; k < cells && at + 10 <= l; k++, at += 10) neighbour("LTE", ch, v + at);
			}
		}
	}
	if (R.nr.there && ask_into(NAS_NR_CHANNELS, 0, 0, b, sizeof b, &n) == 0 && (v = find_tlv(b, n, 0x1c, &l)) && l >= 1)
		for (i = 0; i < v[0] && 1 + (i + 1) * 4 <= l && R.nalso < 8; i++)
			if (rd32(v + 1 + i * 4) != R.nr.channel) R.also[R.nalso++] = rd32(v + 1 + i * 4);
}

static long file_number(const char *path)
{
	FILE *f = fopen(path, "r");
	long long v = -1;
	if (!f) return -1;
	if (fscanf(f, "%lld", &v) != 1) v = -1;
	fclose(f);
	return v < 0 ? -1 : (long)(v > 0x7fffffffffffLL ? 0x7fffffffffffLL : v);
}

/* The hottest of the kernel's heat sensors whose name starts with this, in thousandths of a degree; -1 for none. */
static long heat(const char *name)
{
	char path[96], type[40];
	long best = -1, t;
	int z;
	FILE *f;

	for (z = 0; z < 64; z++) {
		snprintf(path, sizeof path, "/sys/class/thermal/thermal_zone%d/type", z);
		if (!(f = fopen(path, "r"))) break;
		type[0] = 0; if (!fgets(type, sizeof type, f)) type[0] = 0;
		fclose(f);
		type[strcspn(type, "\n")] = 0;
		if (strncmp(type, name, strlen(name)) || (name[strlen(name) - 1] != '-' && type[strlen(name)])) continue;
		snprintf(path, sizeof path, "/sys/class/thermal/thermal_zone%d/temp", z);
		t = file_number(path);
		if (t > best && t < 200000) best = t;
	}
	return best;
}

static void clean(char *s)	/* what may stand between quotes */
{
	for (; *s; s++) if (*s < 0x20 || *s > 0x7e || *s == '"' || *s == '\\') *s = ' ';
}

static void dms_string(uint16_t msg, uint8_t type, char *out, size_t size)
{
	uint8_t b[1024];
	const uint8_t *v;
	uint16_t l;
	int n;

	out[0] = 0;
	if (ask_into(msg, 0, 0, b, sizeof b, &n) || !(v = find_tlv(b, n, type, &l))) return;
	if (l > size - 1) l = (uint16_t)(size - 1);
	memcpy(out, v, l); out[l] = 0; clean(out);
}

static void band_list(const char *key, const uint8_t *b, int n, uint8_t type, int last)
{
	const uint8_t *v;
	uint16_t l;
	int i, count;

	printf("\"%s\":[", key);
	if ((v = find_tlv(b, n, type, &l)) && l >= 2) {
		count = rd16(v);
		for (i = 0; i < count && 2 + (i + 1) * 2 <= l; i++) printf("%s%u", i ? "," : "", rd16(v + 2 + i * 2));
	}
	printf("]%s", last ? "" : ",");
}

static void num10(const char *key, int v, int last)
{
	if (v == NONE) printf("\"%s\":null%s", key, last ? "" : ",");
	else printf("\"%s\":%s%d.%d%s", key, v < 0 ? "-" : "", abs(v) / 10, abs(v) % 10, last ? "" : ",");
}

static void carrier_json(const struct carrier *c)
{
	printf("{\"tech\":\"%s\",\"band\":\"%s\",\"channel\":%u,", c->tech, c->band, c->channel);
	if (c->khz) printf("\"mhz\":%u.%02u,", c->khz / 1000, c->khz % 1000 / 10); else printf("\"mhz\":null,");
	num10("width_mhz", c->width ? c->width : NONE, 0);
	if (c->pci >= 0) printf("\"cell\":%d,", c->pci); else printf("\"cell\":null,");
	if (c->area >= 0) printf("\"area\":%ld,", c->area);
	if (c->id) printf("\"id\":%llu,\"tower\":%llu,\"sector\":%u,", (unsigned long long)c->id, (unsigned long long)c->tower, c->sector);
	num10("rsrp", c->rsrp10, 0); num10("rsrq", c->rsrq10, 0); num10("sinr", c->sinr10, 1);
	printf("}");
}

static const char *tech_name(void)
{
	int i, nr = 0, lte = 0;
	for (i = 0; i < R.nradios; i++) { if (R.radios[i] == RADIO_NR) nr = 1; if (R.radios[i] == RADIO_LTE) lte = 1; }
	return nr && lte ? "5G with an LTE anchor" : nr ? "5G standalone" : lte ? "LTE" : R.nradios ? "other" : "none";
}

static void text10(const char *what, int v, const char *unit)
{
	if (v != NONE) printf("  %s %s%d.%d %s", what, v < 0 ? "-" : "", abs(v) / 10, abs(v) % 10, unit);
}

static void carrier_text(const struct carrier *c)
{
	printf("%-4s %-6s channel %u", c->tech, c->band, c->channel);
	if (c->khz) printf("  %u.%02u MHz", c->khz / 1000, c->khz % 1000 / 10);
	if (c->width) printf("  %d.%d MHz wide", c->width / 10, c->width % 10);
	if (c->pci >= 0) printf("  cell %d", c->pci);
	text10("RSRP", c->rsrp10, "dBm"); text10("RSRQ", c->rsrq10, "dB"); text10("SINR", c->sinr10, "dB");
	printf("\n");
}

int main(int argc, char **argv)
{
	uint8_t b[4096], req[256];
	size_t n = 0;
	int i, r;

	if (argc < 2) goto usage;
	if (!strcmp(argv[1], "modem") || !strcmp(argv[1], "identity")) {
		char model[64], rev[96];
		if (find_service(SVC_DMS) < 0) { printf("{\"error\":\"the modem does not answer\"}\n"); return 0; }
		if (argv[1][0] == 'i') {
			dms_string(DMS_IDS, 0x11, model, sizeof model);
			printf("{\"imei\":\"%s\"}\n", model);
			return 0;
		}
		dms_string(DMS_MODEL, 0x01, model, sizeof model); dms_string(DMS_REVISION, 0x01, rev, sizeof rev);
		printf("{\"model\":\"%s\",\"firmware\":\"%s\",", model, rev);
		r = 0; ask_into(DMS_BANDS, 0, 0, b, sizeof b, &r);
		band_list("lte_bands", b, r, 0x12, 0); band_list("nr_bands", b, r, 0x13, 1);
		printf("}\n");
		return 0;
	}
	if (find_service(!strcmp(argv[1], "raw") && getenv("FXRADIO_SERVICE") ? (uint32_t)atoi(getenv("FXRADIO_SERVICE")) : SVC_NAS) < 0) {
		if (!strcmp(argv[1], "json")) { printf("{\"error\":\"the modem does not answer\"}\n"); return 0; }
		fprintf(stderr, "fx-radio: the modem offers no network service (or QRTR is not there): %s\n", strerror(errno)); return 2;
	}
	if (!strcmp(argv[1], "raw") && argc >= 3) {
		uint16_t msg = (uint16_t)strtoul(argv[2], 0, 0), l;
		int j, q;
		for (i = 3; i < argc && n < sizeof req - 40; i++) {
			uint8_t val[32]; char *h = strchr(argv[i], ':'); size_t vl = 0;
			if (!h) goto usage;
			for (h++; h[0] && h[1] && vl < sizeof val; h += 2) { unsigned x; sscanf(h, "%2x", &x); val[vl++] = (uint8_t)x; }
			n = tlv(req, n, (uint8_t)strtoul(argv[i], 0, 16), val, (uint16_t)vl);
		}
		ask_into(msg, req, n, b, sizeof b, &r);
		if (!r) { printf("no answer\n"); return 1; }
		printf("answer 0x%04x:", msg);
		for (j = 7; j + 3 <= r; j += 3 + l) {
			l = rd16(b + j + 1);
			printf(" [%02x:%u]", b[j], l);
			for (q = 0; q < l && j + 3 + q < r && q < 400; q++) printf("%02x", b[j + 3 + q]);
		}
		printf("\n");
		return 0;
	}
	read_all();
	if (!strcmp(argv[1], "json")) {
		printf("{\"registered\":%s,\"roaming\":%s,\"network\":\"%s\",\"name\":\"%s\",\"tech\":\"%s\",\"carriers\":[",
		       R.registered ? "true" : "false", R.roaming ? "true" : "false", R.plmn, R.name, tech_name());
		if (R.nr.there) carrier_json(&R.nr);
		if (R.lte.there) { if (R.nr.there) printf(","); carrier_json(&R.lte); }
		printf("],\"also\":[");
		for (i = 0; i < R.nalso; i++) printf("%s{\"channel\":%u,\"mhz\":%u.%02u}", i ? "," : "", R.also[i], nr_khz(R.also[i]) / 1000, nr_khz(R.also[i]) % 1000 / 10);
		printf("],\"neighbours\":[");
		for (i = 0; i < R.nnb; i++) {
			uint32_t k = lte_khz(R.nb[i].channel);
			printf("%s{\"tech\":\"%s\",\"channel\":%u,", i ? "," : "", R.nb[i].tech, R.nb[i].channel);
			if (k) printf("\"mhz\":%u.%02u,", k / 1000, k % 1000 / 10);
			printf("\"cell\":%d,", R.nb[i].pci); num10("rsrp", R.nb[i].rsrp10, 0); num10("rsrq", R.nb[i].rsrq10, 1);
			printf("}");
		}
		printf("]");
		{
			const char *dev = getenv("FXRADIO_DEV") ? getenv("FXRADIO_DEV") : "rmnet_data0";
			char path[128];
			long t;
			if (!strchr(dev, '/') && strlen(dev) < 32) {
				snprintf(path, sizeof path, "/sys/class/net/%s/statistics/rx_bytes", dev);
				if ((t = file_number(path)) >= 0) printf(",\"rx_bytes\":%ld", t);
				snprintf(path, sizeof path, "/sys/class/net/%s/statistics/tx_bytes", dev);
				if ((t = file_number(path)) >= 0) printf(",\"tx_bytes\":%ld", t);
			}
			if ((t = heat("mdmss-")) >= 0) printf(",\"heat_modem\":%ld.%ld", t / 1000, t % 1000 / 100);
			if ((t = heat("sdr0_pa")) >= 0) printf(",\"heat_amplifier\":%ld.%ld", t / 1000, t % 1000 / 100);
			if ((t = heat("sdr0")) >= 0) printf(",\"heat_radio\":%ld.%ld", t / 1000, t % 1000 / 100);
		}
		printf("}\n");
		return 0;
	}
	if (!strcmp(argv[1], "text")) {
		printf("%s on %s %s, %s%s\n", R.registered ? "registered" : "NOT registered", R.plmn, R.name, tech_name(), R.roaming ? ", roaming" : "");
		if (R.nr.there) carrier_text(&R.nr);
		if (R.lte.there) carrier_text(&R.lte);
		for (i = 0; i < R.nalso; i++) printf("also listed: 5G channel %u  %u.%02u MHz\n", R.also[i], nr_khz(R.also[i]) / 1000, nr_khz(R.also[i]) % 1000 / 10);
		return 0;
	}
usage:
	fprintf(stderr, "usage: fx-radio json | text | modem | identity | raw MSG [TT:HEX...]\n");
	return 1;
}
