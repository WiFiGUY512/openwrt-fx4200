/* SPDX-License-Identifier: GPL-2.0-only */
/* Copyright (C) 2026 Christopher Griffin */
/* fxq.h: the little of QMI over QRTR that our own modem tools share. No libqmi.
 * A tool includes this once, calls find_service(), then ask() / send_req() / recv_msg().
 */
#ifndef FXQ_H
#define FXQ_H
#include <errno.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/socket.h>

#ifndef AF_QIPCRTR
#define AF_QIPCRTR 42
#endif
struct sockaddr_qrtr { unsigned short sq_family; uint32_t sq_node; uint32_t sq_port; };
struct qrtr_ctrl_pkt { uint32_t cmd; struct { uint32_t service, instance, node, port; } server; } __attribute__((packed));
#define QRTR_PORT_CTRL 0xfffffffeu
#define QRTR_TYPE_NEW_SERVER 4
#define QRTR_TYPE_NEW_LOOKUP 10

static int sock = -1;
static struct sockaddr_qrtr svc;
static uint16_t txn;
static void (*on_report)(const uint8_t *b, int n);	/* reports that arrive while ask() waits for an answer */

static inline uint16_t rd16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }
static inline uint32_t rd32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static inline uint64_t rd64(const uint8_t *p) { return (uint64_t)rd32(p) | (uint64_t)rd32(p + 4) << 32; }
static inline float rdf(const uint8_t *p) { float f; memcpy(&f, p, 4); return f; }

/* Where the modem offers a service. 0 when found. */
static int find_service(uint32_t service)
{
	struct sockaddr_qrtr me, ctl, from;
	socklen_t l = sizeof me;
	struct qrtr_ctrl_pkt p;
	struct pollfd pf;

	if (sock < 0) sock = socket(AF_QIPCRTR, SOCK_DGRAM, 0);
	if (sock < 0 || getsockname(sock, (struct sockaddr *)&me, &l) < 0) return -1;
	memset(&svc, 0, sizeof svc);
	memset(&p, 0, sizeof p); p.cmd = QRTR_TYPE_NEW_LOOKUP; p.server.service = service;
	ctl.sq_family = AF_QIPCRTR; ctl.sq_node = me.sq_node; ctl.sq_port = QRTR_PORT_CTRL;
	if (sendto(sock, &p, sizeof p, 0, (struct sockaddr *)&ctl, sizeof ctl) < 0) return -1;
	pf.fd = sock; pf.events = POLLIN;
	while (poll(&pf, 1, 2000) > 0) {
		l = sizeof from;
		if (recvfrom(sock, &p, sizeof p, 0, (struct sockaddr *)&from, &l) < (ssize_t)sizeof(uint32_t)) break;
		if (from.sq_port != QRTR_PORT_CTRL || p.cmd != QRTR_TYPE_NEW_SERVER) continue;
		if (!p.server.service && !p.server.node && !p.server.port) break;	/* end of the list */
		if (p.server.service == service && !svc.sq_family) {
			svc.sq_family = AF_QIPCRTR; svc.sq_node = p.server.node; svc.sq_port = p.server.port;
		}
	}
	return svc.sq_family ? 0 : -1;
}

/* One TLV into a request buffer; returns the new length. */
static size_t tlv(uint8_t *b, size_t n, uint8_t type, const void *v, uint16_t len)
{
	b[n] = type; b[n + 1] = (uint8_t)len; b[n + 2] = (uint8_t)(len >> 8); memcpy(b + n + 3, v, len);
	return n + 3 + len;
}

static int send_req(uint16_t msg, const uint8_t *tlvs, size_t len)
{
	uint8_t b[512];
	if (len > sizeof b - 7) return -1;
	txn++;
	b[0] = 0; b[1] = (uint8_t)txn; b[2] = (uint8_t)(txn >> 8); b[3] = (uint8_t)msg; b[4] = (uint8_t)(msg >> 8);
	b[5] = (uint8_t)len; b[6] = (uint8_t)(len >> 8);
	if (len) memcpy(b + 7, tlvs, len);
	return sendto(sock, b, 7 + len, 0, (struct sockaddr *)&svc, sizeof svc) < 0 ? -1 : 0;
}

/* Next message from the service within ms. Returns its length, 0 on timeout. b[0]: 2 = answer, 4 = report. */
static int recv_msg(uint8_t *b, size_t size, int ms)
{
	struct pollfd pf = { .fd = sock, .events = POLLIN };
	struct sockaddr_qrtr from;
	socklen_t l;
	ssize_t n;

	for (;;) {
		if (poll(&pf, 1, ms) <= 0) return 0;
		l = sizeof from;
		n = recvfrom(sock, b, size, 0, (struct sockaddr *)&from, &l);
		if (n < 7) { if (n < 0 && errno != EINTR) return 0; continue; }
		if (from.sq_node != svc.sq_node || from.sq_port != svc.sq_port) continue;
		return (int)n;
	}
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

/* Send a request and wait for its answer, which is left in ans (length in *alen) when ans is given.
   Returns the QMI error, 0 for none, -1 for no answer. */
static int ask_into(uint16_t msg, const uint8_t *tlvs, size_t len, uint8_t *ans, size_t size, int *alen)
{
	uint8_t own[4096], *b = ans ? ans : own;
	const uint8_t *v;
	uint16_t l;
	int n, tries = 0;

	if (!ans) size = sizeof own;
	if (alen) *alen = 0;
	if (send_req(msg, tlvs, len) < 0) return -1;
	while (tries++ < 50 && (n = recv_msg(b, size, 3000)) > 0) {
		if (b[0] == 4) { if (on_report) on_report(b, n); continue; }
		if (b[0] != 2 || rd16(b + 1) != txn || rd16(b + 3) != msg) continue;
		if (alen) *alen = n;
		v = find_tlv(b, n, 0x02, &l);
		if (!v || l < 4) return -1;
		return rd16(v) ? rd16(v + 2) : 0;
	}
	return -1;
}

static __attribute__((unused)) int ask(uint16_t msg, const uint8_t *tlvs, size_t len) { return ask_into(msg, tlvs, len, 0, 0, 0); }
#endif
