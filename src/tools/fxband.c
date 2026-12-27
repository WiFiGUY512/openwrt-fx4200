// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
/* fx-band: which bands the modem may use, read and changed through its network service (QMI NAS over QRTR).
 * The stock firmware offers no such choice. A carrier or a vendor may like it that way; the owner decides here.
 *
 *   fx-band show      what the modem can use, what it is allowed to use now, how a change is going (JSON)
 *   fx-band text      the same for a person at a shell
 *   fx-band set [keep] [wait=SECONDS] [data=SECONDS] lte=LIST nr=LIST [nsa=LIST]
 *                     allow only these bands. LIST is band numbers with commas (2,4,66 or n41,n71), or "all" for
 *                     everything the modem can use. A kind that is left out stays as it is. "nr" is 5G; "nsa" is
 *                     5G with a 4G anchor and follows "nr" unless it is given. "all" alone is lte=all nr=all.
 *   fx-band set [keep] [wait=SECONDS] first
 *                     back to the choice this router had before fx-band first changed it
 *   fx-band start ... as "set", but it goes on by itself and "show" says how it does (for the web page)
 *   fx-band encode ... / fx-band decode HEX
 *                     the request as bytes, and an answer's bytes as lists: for the tests, the modem is not asked
 *
 * A change holds until the modem next restarts, unless "keep" is given: then the modem stores it. Either way it is
 * tried first. When the modem was registered before the change and is not registered again within the wait (90
 * seconds unless given, never under 15; wait=0 for no trial), the choice from before is put back, and only a
 * choice that came through is made the kept one. So a wrong choice costs a minute, and a restart of the modem
 * undoes whatever was not kept.
 * Registered is not yet internet. Where the router has the helper /usr/sbin/fx-band-after, a choice also has to
 * carry traffic: the helper is asked whether the connection was up before ("before"), then to wait for it and
 * prove it on the new choice ("check SECONDS": 150 unless data= says otherwise, data=0 for no such check), and
 * the choice is taken back when it cannot. A choice is never stored unproven while the helper is there. After a
 * take-back the helper is told ("back"), so that the connection is started again at once and not at its next
 * retry. Without the helper, registration alone decides.
 * Before it first changes anything it writes the choice it found to /etc/fx/bands-first, and never again.
 * Changing the bands drops the connection for some seconds, longer when the band in use is among those taken out.
 * Only the band lists are sent: no other setting of the modem, none of its files, nothing of its calibration.
 */
#include "fxq.h"
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <sys/stat.h>
#include <sys/wait.h>

#define SVC_NAS 3
#define SVC_DMS 2
#define DMS_BANDS 0x0045
#define NAS_SERVING_SYSTEM 0x0024
#define NAS_SET_PREF 0x0033	/* Set System Selection Preference */
#define NAS_GET_PREF 0x0034	/* Get System Selection Preference */
/* The same list has one number in the answer and another in the request (checked against libqmi's
   data/qmi-service-nas.json): LTE as 4 words of 64 bits, 5G as 8, band n being bit n-1. */
#define GET_MODES 0x11
#define GET_LTE 0x23
#define GET_NR_SA 0x2C
#define GET_NR_NSA 0x2D
#define SET_DURATION 0x17	/* 0: until the modem restarts, 1: stored */
#define SET_LTE 0x24
#define SET_NR_SA 0x2F
#define SET_NR_NSA 0x30
#define QMI_NO_EFFECT 26	/* "it is so already": not a failure */

#ifndef TICK_MS
#define TICK_MS 1000		/* one second of waiting; the tests make it short */
#endif
#ifndef ETC_DIR
#define ETC_DIR "/etc/fx"
#endif
#ifndef RUN_DIR
#define RUN_DIR "/var/run/fx-band"
#endif
#ifndef AFTER_CMD
#define AFTER_CMD "/usr/sbin/fx-band-after"	/* the router's side of a change, if it has one */
#endif
#define DATA_WAIT 150		/* seconds for the connection to come back and carry traffic */
#define FIRST ETC_DIR "/bands-first"
#define WORDS 8
#define LTE_WORDS 4
#define MAXBAND (WORDS * 64)
#define MINWAIT 15
#define LIST 2600		/* room for every band number with its comma */

struct mask { uint64_t w[WORDS]; };
struct pref { struct mask lte, sa, nsa; int has_lte, has_sa, has_nsa, has_modes; uint16_t modes; };
struct want { struct mask lte, sa, nsa; int has_lte, has_sa, has_nsa, all_lte, all_sa, all_nsa, first, keep, wait, data; };

static int as_job;
static volatile sig_atomic_t stopped;

static void on_stop(int s) { (void)s; stopped = 1; }

static void mask_set(struct mask *m, int band) { if (band >= 1 && band <= MAXBAND) m->w[(band - 1) / 64] |= 1ULL << ((band - 1) % 64); }
static int mask_has(const struct mask *m, int band) { return band >= 1 && band <= MAXBAND && (m->w[(band - 1) / 64] >> ((band - 1) % 64) & 1); }
static int mask_eq(const struct mask *a, const struct mask *b) { return !memcmp(a, b, sizeof *a); }
static void mask_or(struct mask *a, const struct mask *b) { int i; for (i = 0; i < WORDS; i++) a->w[i] |= b->w[i]; }
static int mask_empty(const struct mask *m) { int i; for (i = 0; i < WORDS; i++) if (m->w[i]) return 0; return 1; }

/* The first band of a that is not in allowed, 0 when there is none. */
static int mask_outside(const struct mask *a, const struct mask *allowed)
{
	int b;
	for (b = 1; b <= MAXBAND; b++) if (mask_has(a, b) && !mask_has(allowed, b)) return b;
	return 0;
}

/* "2,4,66" into out (LIST bytes); returns out. */
static char *mask_list(char *out, const struct mask *m, const char *sep)
{
	size_t n = 0;
	int b;

	out[0] = 0;
	for (b = 1; b <= MAXBAND && n < LIST - 8; b++)
		if (mask_has(m, b)) n += (size_t)snprintf(out + n, LIST - n, "%s%d", n ? sep : "", b);
	return out;
}

/* Band numbers with commas, each 1 to words*64, an n or b before a number allowed. 0 when it is such a list. */
static int parse_list(const char *s, struct mask *m, int words)
{
	memset(m, 0, sizeof *m);
	if (!*s) return -1;
	while (*s) {
		int v = 0, d = 0;
		if (*s == 'n' || *s == 'N' || *s == 'b' || *s == 'B') s++;
		while (*s >= '0' && *s <= '9' && d < 4) { v = v * 10 + (*s++ - '0'); d++; }
		if (!d || v < 1 || v > words * 64) return -1;
		mask_set(m, v);
		if (*s == ',') { if (!*++s) return -1; }
		else if (*s) return -1;
	}
	return 0;
}

/* One word of a request: its fault as text, 0 when it was taken. */
static const char *parse_word(const char *a, struct want *w)
{
	if (!strncmp(a, "lte=", 4)) {
		w->has_lte = 1; w->all_lte = !strcmp(a + 4, "all");
		if (!w->all_lte && parse_list(a + 4, &w->lte, LTE_WORDS) < 0) return "lte= takes band numbers with commas (1 to 256), or all";
	} else if (!strncmp(a, "nr=", 3)) {
		w->has_sa = 1; w->all_sa = !strcmp(a + 3, "all");
		if (!w->all_sa && parse_list(a + 3, &w->sa, WORDS) < 0) return "nr= takes band numbers with commas (1 to 512), or all";
	} else if (!strncmp(a, "nsa=", 4)) {
		w->has_nsa = 1; w->all_nsa = !strcmp(a + 4, "all");
		if (!w->all_nsa && parse_list(a + 4, &w->nsa, WORDS) < 0) return "nsa= takes band numbers with commas (1 to 512), or all";
	} else return "not understood";
	return 0;
}

static const char *parse_want(int argc, char **argv, int i, struct want *w)
{
	const char *e;

	memset(w, 0, sizeof *w); w->wait = 90; w->data = DATA_WAIT;
	for (; i < argc; i++) {
		const char *a = argv[i];
		if (!strcmp(a, "keep")) w->keep = 1;
		else if (!strncmp(a, "wait=", 5)) {
			char *end; long v = strtol(a + 5, &end, 10);
			if (!a[5] || *end || v < 0 || v > 600) return "wait= takes seconds, 0 to 600";
			w->wait = (int)v;
		}
		else if (!strncmp(a, "data=", 5)) {
			char *end; long v = strtol(a + 5, &end, 10);
			if (!a[5] || *end || v < 0 || v > 600) return "data= takes seconds, 0 to 600";
			w->data = (int)v;
		}
		else if (!strcmp(a, "first")) w->first = 1;
		else if (!strcmp(a, "all")) { w->has_lte = w->all_lte = w->has_sa = w->all_sa = 1; }
		else if ((e = parse_word(a, w))) return e;
	}
	if (w->first && (w->has_lte || w->has_sa || w->has_nsa)) return "\"first\" stands alone";
	if (!w->first && !w->has_lte && !w->has_sa && !w->has_nsa) return "nothing to set: give lte=, nr=, nsa=, all or first";
	if (w->wait && w->wait < MINWAIT) w->wait = MINWAIT;
	if (w->data && w->data < MINWAIT) w->data = MINWAIT;
	return 0;
}

static void words_in(const uint8_t *v, int n, struct mask *m) { int i; memset(m, 0, sizeof *m); for (i = 0; i < n; i++) m->w[i] = rd64(v + i * 8); }

/* The band lists out of a Get System Selection Preference answer. */
static void decode_pref(const uint8_t *b, int n, struct pref *p)
{
	const uint8_t *v;
	uint16_t l;

	memset(p, 0, sizeof *p);
	if ((v = find_tlv(b, n, GET_MODES, &l)) && l >= 2) { p->modes = rd16(v); p->has_modes = 1; }
	if ((v = find_tlv(b, n, GET_LTE, &l)) && l >= LTE_WORDS * 8) { words_in(v, LTE_WORDS, &p->lte); p->has_lte = 1; }
	if ((v = find_tlv(b, n, GET_NR_SA, &l)) && l >= WORDS * 8) { words_in(v, WORDS, &p->sa); p->has_sa = 1; }
	if ((v = find_tlv(b, n, GET_NR_NSA, &l)) && l >= WORDS * 8) { words_in(v, WORDS, &p->nsa); p->has_nsa = 1; }
}

static size_t words_out(uint8_t *req, size_t n, uint8_t type, const struct mask *m, int count)
{
	uint8_t v[WORDS * 8];
	int i, j;

	for (i = 0; i < count; i++) for (j = 0; j < 8; j++) v[i * 8 + j] = (uint8_t)(m->w[i] >> (8 * j));
	return tlv(req, n, type, v, (uint16_t)(count * 8));
}

/* A Set System Selection Preference request with the lists given (0: leave that one) and how long it holds.
   req needs 3 * (3 + 64) + 4 bytes at most. */
static size_t encode_set(uint8_t *req, const struct mask *lte, const struct mask *sa, const struct mask *nsa, int keep)
{
	uint8_t d = keep ? 1 : 0;
	size_t n = 0;

	if (lte) n = words_out(req, n, SET_LTE, lte, LTE_WORDS);
	if (sa) n = words_out(req, n, SET_NR_SA, sa, WORDS);
	if (nsa) n = words_out(req, n, SET_NR_NSA, nsa, WORDS);
	return tlv(req, n, SET_DURATION, &d, 1);
}

static int open_service(uint32_t s)
{
	if (sock >= 0) { close(sock); sock = -1; }
	return find_service(s);
}

static void band_array(const uint8_t *b, int n, uint8_t type, struct mask *m)
{
	const uint8_t *v;
	uint16_t l;
	int i, count;

	memset(m, 0, sizeof *m);
	if (!(v = find_tlv(b, n, type, &l)) || l < 2) return;
	count = rd16(v);
	for (i = 0; i < count && 2 + (i + 1) * 2 <= l; i++) mask_set(m, rd16(v + 2 + i * 2));
}

/* What the modem can use at all. Leaves the device service open. */
static int read_can(struct mask *lte, struct mask *nr)
{
	uint8_t b[4096];
	int n = 0;

	if (open_service(SVC_DMS) < 0 || ask_into(DMS_BANDS, 0, 0, b, sizeof b, &n) != 0) return -1;
	band_array(b, n, 0x12, lte); band_array(b, n, 0x13, nr);
	return 0;
}

/* The network service must be open for these two. */
static int read_pref(struct pref *p)
{
	uint8_t b[4096];
	int n = 0, r = ask_into(NAS_GET_PREF, 0, 0, b, sizeof b, &n);

	if (r) return r;
	decode_pref(b, n, p);
	return 0;
}

static int registered(void)
{
	uint8_t b[4096];
	const uint8_t *v;
	uint16_t l;
	int n = 0;

	if (ask_into(NAS_SERVING_SYSTEM, 0, 0, b, sizeof b, &n) != 0) return -1;
	return (v = find_tlv(b, n, 0x01, &l)) && l >= 1 && v[0] == 1;
}

static const char *qmi_error(int r)
{
	static char s[64];
	const char *n = r == 3 ? "internal error" : r == 17 ? "missing argument" : r == 48 ? "invalid argument" : r == 52 ? "not ready" :
		r == 70 ? "invalid operation" : r == 82 ? "access denied" : r == 83 ? "hardware restricted" : r == 94 ? "not supported" : 0;

	if (r < 0) return "no answer";
	if (n) snprintf(s, sizeof s, "error %d, %s", r, n); else snprintf(s, sizeof s, "error %d", r);
	return s;
}

static void ticks(int n)
{
	struct timespec t = { TICK_MS / 1000, (long)(TICK_MS % 1000) * 1000000L };
	while (n-- > 0 && !stopped) nanosleep(&t, 0);
}

/* How it stands: kept in RUN_DIR/state for "show" and the page; a person at a shell reads the steps on stderr and
   the end on stdout. The text is this tool's own; quotes are taken out all the same, as it goes into JSON. */
static void report(const char *state, const char *result, const char *fmt, ...)
{
	char says[900], line[1100], *c;
	va_list ap;
	FILE *f;

	va_start(ap, fmt); vsnprintf(says, sizeof says, fmt, ap); va_end(ap);
	for (c = says; *c; c++) if (*c == '"' || *c == '\\' || (unsigned char)*c < 0x20) *c = ' ';
	snprintf(line, sizeof line, "{\"state\":\"%s\",\"result\":\"%s\",\"says\":\"%s\",\"at\":%ld}", state, result, says, (long)time(0));
	mkdir(RUN_DIR, 0755);
	if ((f = fopen(RUN_DIR "/state.new", "w"))) { fprintf(f, "%s\n", line); fclose(f); rename(RUN_DIR "/state.new", RUN_DIR "/state"); }
	if (as_job) return;
	if (!strcmp(state, "done")) printf("%s\n", line); else fprintf(stderr, "fx-band: %s\n", says);
}

static int job_alive(void)
{
	FILE *f = fopen(RUN_DIR "/pid", "r");
	long p = 0;

	if (!f) return 0;
	if (fscanf(f, "%ld", &p) != 1) p = 0;
	fclose(f);
	return p > 1 && p != (long)getpid() && kill((pid_t)p, 0) == 0;
}

static void write_pid(long p)
{
	FILE *f = fopen(RUN_DIR "/pid", "w");
	if (f) { fprintf(f, "%ld\n", p); fclose(f); }
}

/* The choice as found, written once and never again: "lte=... nr=... nsa=...", as "set" takes it. */
static void keep_first(const struct pref *p)
{
	char a[LIST];
	FILE *f;

	if (access(FIRST, F_OK) == 0) return;
	mkdir(ETC_DIR, 0755);
	if (!(f = fopen(FIRST ".new", "w"))) return;
	if (p->has_lte && !mask_empty(&p->lte)) fprintf(f, "lte=%s ", mask_list(a, &p->lte, ","));
	if (p->has_sa && !mask_empty(&p->sa)) fprintf(f, "nr=%s ", mask_list(a, &p->sa, ","));
	if (p->has_nsa && !mask_empty(&p->nsa)) fprintf(f, "nsa=%s", mask_list(a, &p->nsa, ","));
	fprintf(f, "\n");
	if (fclose(f) == 0) rename(FIRST ".new", FIRST);
}

static int read_first(struct want *w)
{
	char s[3 * LIST], *t;
	FILE *f = fopen(FIRST, "r");
	size_t n;

	if (!f) return -1;
	n = fread(s, 1, sizeof s - 1, f); fclose(f); s[n] = 0;
	for (t = strtok(s, " \t\r\n"); t; t = strtok(0, " \t\r\n")) if (parse_word(t, w)) return -1;
	return w->has_lte || w->has_sa || w->has_nsa ? 0 : -1;
}

static void jlist(const char *key, const struct mask *m, const char *after)
{
	char a[LIST];
	printf("\"%s\":[%s]%s", key, mask_list(a, m, ","), after);
}

static const char *mode_name[] = { "cdma", "evdo", "gsm", "umts", "lte", "td-scdma", "5g" };

static int show(int text)
{
	struct mask can_lte, can_nr;
	struct pref p;
	struct want first;
	char a[LIST], job[1200];
	int reg, i, any = 0;
	FILE *f;

	if (read_can(&can_lte, &can_nr) < 0 || open_service(SVC_NAS) < 0 || read_pref(&p) != 0) {
		if (text) { fprintf(stderr, "fx-band: the modem does not answer\n"); return 2; }
		printf("{\"error\":\"the modem does not answer\"}\n"); return 0;
	}
	reg = registered();
	if (text) {
		printf("4G bands allowed:  %s\n", p.has_lte ? mask_list(a, &p.lte, ", ") : "the modem does not say");
		printf("5G bands allowed:  %s\n", p.has_sa ? mask_list(a, &p.sa, ", ") : "the modem does not say");
		if (p.has_nsa && !mask_eq(&p.sa, &p.nsa)) printf("5G with a 4G anchor: %s\n", mask_list(a, &p.nsa, ", "));
		printf("The modem can use: 4G %s\n", mask_list(a, &can_lte, ", "));
		printf("                   5G %s\n", mask_list(a, &can_nr, ", "));
		printf("Registered on a network: %s\n", reg == 1 ? "yes" : reg == 0 ? "no" : "the modem does not say");
		if (access(FIRST, F_OK) == 0) printf("The choice found before the first change is kept in " FIRST " (fx-band set first).\n");
		return 0;
	}
	printf("{\"can\":{"); jlist("lte", &can_lte, ","); jlist("nr", &can_nr, "},");
	printf("\"now\":{"); jlist("lte", &p.lte, ","); jlist("nr", &p.sa, ","); jlist("nsa", &p.nsa, "},");
	printf("\"told\":{\"lte\":%s,\"nr\":%s,\"nsa\":%s},", p.has_lte ? "true" : "false", p.has_sa ? "true" : "false", p.has_nsa ? "true" : "false");
	printf("\"modes\":[");
	for (i = 0; i < 7; i++) if (p.has_modes && (p.modes >> i & 1)) { printf("%s\"%s\"", any ? "," : "", mode_name[i]); any = 1; }
	printf("],\"registered\":%s", reg == 1 ? "true" : "false");
	memset(&first, 0, sizeof first);
	if (read_first(&first) == 0) { printf(",\"first\":{"); jlist("lte", &first.lte, ","); jlist("nr", &first.sa, ","); jlist("nsa", first.has_nsa ? &first.nsa : &first.sa, "}"); }
	if ((f = fopen(RUN_DIR "/state", "r"))) {
		size_t n = fread(job, 1, sizeof job - 1, f);
		fclose(f); job[n] = 0;
		while (n && (job[n - 1] == '\n' || job[n - 1] == '\r')) job[--n] = 0;
		if (n > 2 && job[0] == '{' && job[n - 1] == '}') {
			if (strstr(job, "\"state\":\"working\"") && !job_alive())
				printf(",\"job\":{\"state\":\"done\",\"result\":\"failed\",\"says\":\"the change ended without saying how: look at the lists\",\"at\":0}");
			else printf(",\"job\":%s", job);
		}
	}
	printf("}\n");
	return 0;
}

/* The change itself. Returns 0 when the choice is in force (or was already), 2 the modem does not answer,
   3 refused before anything was sent, 4 the modem refused, 5 the old choice could not be put back,
   6 put back because no network came, 7 in force but not kept. */
/* Ask the router's helper one thing: "before", "check SECONDS" or "back". Its exit code comes back (0 is yes), -1
   when there is no helper, -2 when it did not end within its limit and a little more, or this was told to stop.
   The first line it prints goes to say, as the reason for a no. While it runs, "doing" is reported with the time. */
static int helper(const char *word, int limit, char *say, size_t sayn, const char *doing, int heed_stop)
{
	char lim[16], drop[256], *nl;
	int fd[2], st = 0, t = 0, nul;
	size_t got = 0;
	ssize_t k;
	pid_t pid;

	if (say && sayn) say[0] = 0;
	if (access(AFTER_CMD, X_OK) != 0 || pipe(fd) < 0) return -1;
	snprintf(lim, sizeof lim, "%d", limit);
	pid = fork();
	if (pid < 0) { close(fd[0]); close(fd[1]); return -1; }
	if (pid == 0) {
		setpgid(0, 0);		/* a group of its own, so that what it started ends with it */
		signal(SIGTERM, SIG_DFL); signal(SIGINT, SIG_DFL); signal(SIGHUP, SIG_DFL);
		if ((nul = open("/dev/null", O_RDWR)) >= 0) { dup2(nul, 0); dup2(nul, 2); if (nul > 2) close(nul); }
		dup2(fd[1], 1); close(fd[0]); close(fd[1]);
		execl(AFTER_CMD, AFTER_CMD, word, lim, (char *)0);
		_exit(127);
	}
	close(fd[1]);
	fcntl(fd[0], F_SETFL, fcntl(fd[0], F_GETFL) | O_NONBLOCK);
	for (;;) {
		pid_t r = waitpid(pid, &st, WNOHANG);
		for (;;) {
			if (say && got + 1 < sayn) { k = read(fd[0], say + got, sayn - 1 - got); if (k > 0) { got += (size_t)k; say[got] = 0; } }
			else k = read(fd[0], drop, sizeof drop);
			if (k <= 0) break;
		}
		if (r == pid) break;
		if (r < 0 && errno != EINTR) { close(fd[0]); return -2; }
		if ((heed_stop && stopped) || t >= limit + 10) {
			kill(-pid, SIGKILL); kill(pid, SIGKILL);
			while (waitpid(pid, &st, 0) < 0 && errno == EINTR);
			close(fd[0]);
			if (say && (nl = strchr(say, '\n'))) *nl = 0;
			return -2;
		}
		if (doing) report("working", "", "%s (%d of %d s)", doing, t, limit);
		if (heed_stop) ticks(1);
		else { struct timespec one = { TICK_MS / 1000, (long)(TICK_MS % 1000) * 1000000L }; nanosleep(&one, 0); }
		t++;
	}
	close(fd[0]);
	if (say && (nl = strchr(say, '\n'))) *nl = 0;
	return WIFEXITED(st) ? WEXITSTATUS(st) : -2;
}

static int do_set(struct want *w)
{
	struct mask can_lte, can_nr, all;
	struct pref before, after;
	struct want found;
	uint8_t req[256];
	char a[LIST], b[LIST], why[200] = "";
	const char *proof;
	size_t n;
	int r, was, same, ok = 1, t = 0, streak = 0, bad, exact = 1, has_helper, prove, proven = 0, nodata = 0;

	report("working", "", "asking the modem what it can use");
	if (read_can(&can_lte, &can_nr) < 0) { report("done", "failed", "the modem does not answer: nothing was changed"); return 2; }
	if (open_service(SVC_NAS) < 0 || (r = read_pref(&before)) != 0) { report("done", "failed", "the modem does not say which bands it is allowed now: nothing was changed"); return 2; }
	if (w->first && read_first(w) < 0) {
		report("done", "refused", "no choice from before is kept on this router (" FIRST "): fx-band has changed nothing here yet"); return 3;
	}
	if (w->all_lte) w->lte = can_lte;
	if (w->all_sa) w->sa = can_nr;
	if (w->all_nsa) w->nsa = can_nr;
	if (w->has_sa && !w->has_nsa) { w->nsa = w->sa; w->has_nsa = 1; }
	/* What may be asked for: what the modem says it can use, what it is allowed already, and what it was allowed
	   when this router was first found (the stock list has a band that the modem does not name among those it
	   can use). */
	memset(&found, 0, sizeof found);
	if (read_first(&found) < 0) memset(&found, 0, sizeof found);
	if (found.has_sa && !found.has_nsa) found.nsa = found.sa;
	if (w->has_lte) {
		all = can_lte; mask_or(&all, &before.lte); mask_or(&all, &found.lte);
		if (!before.has_lte) { report("done", "refused", "this modem does not give its 4G bands as a list that can be set: nothing was changed"); return 3; }
		if (mask_empty(&w->lte)) { report("done", "refused", "no 4G band would be left: nothing was changed"); return 3; }
		if ((bad = mask_outside(&w->lte, &all))) { report("done", "refused", "the modem cannot use 4G band %d. It can use: %s. Nothing was changed", bad, mask_list(a, &all, ", ")); return 3; }
	}
	if (w->has_sa) {
		all = can_nr; mask_or(&all, &before.sa); mask_or(&all, &found.sa);
		if (!before.has_sa) { report("done", "refused", "this modem does not give its 5G bands as a list that can be set: nothing was changed"); return 3; }
		if (mask_empty(&w->sa)) { report("done", "refused", "no 5G band would be left: nothing was changed"); return 3; }
		if ((bad = mask_outside(&w->sa, &all))) { report("done", "refused", "the modem cannot use 5G band %d. It can use: %s. Nothing was changed", bad, mask_list(a, &all, ", ")); return 3; }
	}
	if (w->has_nsa) {
		all = can_nr; mask_or(&all, &before.nsa); mask_or(&all, &found.nsa);
		if (!before.has_nsa) { report("done", "refused", "this modem does not give its 5G bands with a 4G anchor as a list that can be set: nothing was changed"); return 3; }
		if (mask_empty(&w->nsa)) { report("done", "refused", "no 5G band with a 4G anchor would be left: nothing was changed"); return 3; }
		if ((bad = mask_outside(&w->nsa, &all))) { report("done", "refused", "the modem cannot use 5G band %d with a 4G anchor. It can use: %s. Nothing was changed", bad, mask_list(a, &all, ", ")); return 3; }
	}
	same = (!w->has_lte || mask_eq(&w->lte, &before.lte)) && (!w->has_sa || mask_eq(&w->sa, &before.sa)) && (!w->has_nsa || mask_eq(&w->nsa, &before.nsa));
	if (same && !w->keep) { report("done", "same", "these are the bands allowed already: nothing was changed"); return 0; }
	was = registered() == 1;
	has_helper = access(AFTER_CMD, X_OK) == 0;
	if (w->keep && w->wait && !was && (!same || (has_helper && w->data))) {
		report("done", "refused", "the modem is not registered on a network right now, so a new choice cannot be tried before it is kept. Try again once it is registered, or make the change without keeping it (at a shell, wait=0 keeps it untried). Nothing was changed");
		return 3;
	}
	/* With the router's helper, a choice must carry traffic as well: when the connection was up before, and always
	   before the modem is told to store it. */
	prove = has_helper && w->wait && w->data && was && (w->keep || helper("before", 10, 0, 0, 0, 1) == 0);
	if (same && prove) {
		r = helper("check", w->data, why, sizeof why, "checking that the internet works on this choice", 1);
		if (r != 0 && r != -1) {
			report("done", "refused", "not stored: the internet does not work over this choice right now (%s). Nothing was changed",
				stopped ? "stopped while checking" : why[0] ? why : "the check did not end in time");
			return 3;
		}
		proven = r == 0;
	}
	keep_first(&before);
	proof = same ? "They were in force already." : !w->wait ? "Not tried: no wait was asked for." : !was ? "Not tried: the modem was not registered before either." : "";
	if (!same) {
		report("working", "", "telling the modem");
		n = encode_set(req, w->has_lte ? &w->lte : 0, w->has_sa ? &w->sa : 0, w->has_nsa ? &w->nsa : 0, 0);
		r = ask(NAS_SET_PREF, req, n);
		if (r && r != QMI_NO_EFFECT) { report("done", "failed", "the modem refused the choice (%s): nothing was changed", qmi_error(r)); return 4; }
		if (w->wait && was) {
			ok = 0;
			while (t < w->wait && !stopped) {
				report("working", "", "waiting for the network on the new choice (%d of %d s)", t, w->wait);
				ticks(2); t += 2;
				streak = registered() == 1 ? streak + 1 : 0;
				if (streak >= 3 && t >= MINWAIT) { ok = 1; break; }
			}
			if (stopped) ok = 0;
		}
		if (ok && prove) {
			r = helper("check", w->data, why, sizeof why, "checking that the internet works on the new choice", 1);
			if (r == 0) proven = 1;
			else if (r != -1) { ok = 0; nodata = 1; }
		}
		if (!ok) {
			n = encode_set(req, w->has_lte ? &before.lte : 0, w->has_sa ? &before.sa : 0, w->has_nsa ? &before.nsa : 0, 0);
			r = ask(NAS_SET_PREF, req, n);
			if (r && r != QMI_NO_EFFECT) {
				report("done", "failed", "%s on the new choice, and the modem would not take the old one back (%s). Restart the modem: the old choice returns with that",
					stopped ? "stopped while waiting" : nodata ? "the internet did not work" : "no network came", qmi_error(r));
				return 5;
			}
			/* The connection may be waiting out a long pause before its next try: have it start now. */
			if (has_helper) helper("back", 30, 0, 0, "the choice from before is back; starting the connection again", 0);
			if (stopped) report("done", "reverted", "stopped while waiting, so the choice from before is back");
			else if (nodata) report("done", "reverted", "the network was there again after %d s, but the internet did not work over the new choice (%s), so the choice from before is back",
				t, why[0] ? why : "the check did not end in time");
			else report("done", "reverted", "no network within %d seconds on the new choice, so the choice from before is back", w->wait);
			return 6;
		}
	}
	if (w->keep) {
		report("working", "", "having the modem keep it");
		n = encode_set(req, w->has_lte ? &w->lte : 0, w->has_sa ? &w->sa : 0, w->has_nsa ? &w->nsa : 0, 1);
		r = ask(NAS_SET_PREF, req, n);
		if (r && r != QMI_NO_EFFECT) {
			report("done", "set", "the new choice is in force until the modem restarts, but the modem would not keep it (%s)", qmi_error(r));
			return 7;
		}
	}
	/* What stands now is what the modem says, not what was asked. */
	if (read_pref(&after) != 0) after = before;
	else exact = (!w->has_lte || mask_eq(&after.lte, &w->lte)) && (!w->has_sa || mask_eq(&after.sa, &w->sa)) && (!w->has_nsa || mask_eq(&after.nsa, &w->nsa));
	if (ok && w->wait && was && !same) {
		report("done", w->keep ? "kept" : "set", "%sAllowed now: 4G %s; 5G %s. The network was there again after %d s%s. %s",
			exact ? "" : "The modem did not take the choice exactly as asked. ", mask_list(a, &after.lte, ", "), mask_list(b, &after.sa, ", "), t,
			proven ? ", and the internet works over it" : "",
			w->keep ? "The modem keeps it over restarts." : "It holds until the modem restarts.");
	} else {
		report("done", w->keep ? "kept" : "set", "%sAllowed now: 4G %s; 5G %s. %s %s",
			exact ? "" : "The modem did not take the choice exactly as asked. ", mask_list(a, &after.lte, ", "), mask_list(b, &after.sa, ", "),
			proven ? "The internet works over them." : proof,
			w->keep ? "The modem keeps it over restarts." : "It holds until the modem restarts.");
	}
	return 0;
}

static void hex_out(const uint8_t *b, size_t n) { size_t i; for (i = 0; i < n; i++) printf("%02x", b[i]); printf("\n"); }

int main(int argc, char **argv)
{
	struct want w;
	const char *e;
	struct sigaction sa;

	if (argc < 2) goto usage;
	if (!strcmp(argv[1], "show") && argc == 2) return show(0);
	if (!strcmp(argv[1], "text") && argc == 2) return show(1);
	if (!strcmp(argv[1], "decode") && argc == 3) {
		uint8_t b[4096];
		struct pref p;
		const char *h = argv[2];
		int n = 7;

		memset(b, 0, 7);
		for (; h[0] && h[1] && n < (int)sizeof b; h += 2) { unsigned x; if (sscanf(h, "%2x", &x) != 1) goto usage; b[n++] = (uint8_t)x; }
		decode_pref(b, n, &p);
		printf("{"); jlist("lte", &p.lte, ","); jlist("nr", &p.sa, ","); jlist("nsa", &p.nsa, ",");
		printf("\"told\":{\"lte\":%s,\"nr\":%s,\"nsa\":%s},\"modes\":%u}\n", p.has_lte ? "true" : "false", p.has_sa ? "true" : "false", p.has_nsa ? "true" : "false", p.modes);
		return 0;
	}
	if (strcmp(argv[1], "set") && strcmp(argv[1], "start") && strcmp(argv[1], "encode")) goto usage;
	if ((e = parse_want(argc, argv, 2, &w))) {
		if (!strcmp(argv[1], "start")) printf("%s\n", e); else fprintf(stderr, "fx-band: %s\n", e);
		return 1;
	}
	if (!strcmp(argv[1], "encode")) {
		uint8_t req[256];
		if (w.first || w.all_lte || w.all_sa || w.all_nsa) { fprintf(stderr, "fx-band: encode takes lists only\n"); return 1; }
		hex_out(req, encode_set(req, w.has_lte ? &w.lte : 0, w.has_sa ? &w.sa : 0, w.has_nsa ? &w.nsa : 0, w.keep));
		return 0;
	}
	mkdir(RUN_DIR, 0755);
	if (job_alive()) {
		if (!strcmp(argv[1], "start")) { printf("already going\n"); return 0; }
		fprintf(stderr, "fx-band: a change is going already (fx-band show says how)\n"); return 1;
	}
	memset(&sa, 0, sizeof sa); sa.sa_handler = on_stop;
	sigaction(SIGTERM, &sa, 0); sigaction(SIGINT, &sa, 0); sigaction(SIGHUP, &sa, 0);
	if (!strcmp(argv[1], "start")) {
		pid_t pid;
		int fd, gate[2];
		char c;

		as_job = 1;
		report("working", "", "starting");	/* before the answer: the page asks at once how it goes */
		fflush(stdout);
		if (pipe(gate) < 0) { report("done", "failed", "could not start: %s", strerror(errno)); printf("could not start\n"); return 1; }
		pid = fork();
		if (pid < 0) { report("done", "failed", "could not start: %s", strerror(errno)); printf("could not start\n"); return 1; }
		if (pid > 0) {
			/* Answer only when the other half has let go of what the caller gave this one. rpcd (which runs this
			   for the web page) waits for its pipes to close: when this half ended while the other still held
			   them for a moment, it now and then never saw them close and answered nobody. */
			close(gate[1]);
			while (read(gate[0], &c, 1) < 0 && errno == EINTR);
			write_pid((long)pid); printf("started\n"); return 0;
		}
		/* On by itself: nothing of the caller's is kept open, or the web server would wait for this to end. */
		close(gate[0]);
		setsid();
		if ((fd = open("/dev/null", O_RDWR)) >= 0) { dup2(fd, 0); dup2(fd, 1); dup2(fd, 2); if (fd > 2) close(fd); }
		close(gate[1]);		/* the first half answers now */
		return do_set(&w);
	}
	write_pid((long)getpid());
	return do_set(&w);

usage:
	fprintf(stderr, "usage: fx-band show | text\n"
		"       fx-band set [keep] [wait=SECONDS] [data=SECONDS] lte=LIST nr=LIST [nsa=LIST]   LIST: 2,4,66 or all\n"
		"       fx-band set [keep] [wait=SECONDS] all | first\n"
		"       fx-band start ...   as set, on by itself (fx-band show says how it goes)\n"
		"A change holds until the modem restarts unless \"keep\" is given, and is taken back by itself when no\n"
		"network comes within the wait (90 s; wait=0: no trial).\n");
	return 1;
}
