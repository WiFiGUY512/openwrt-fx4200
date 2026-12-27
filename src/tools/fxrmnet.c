// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
/* fx-rmnet: tells the kernel's IPA driver about the cellular data path on rmnet_ipa0. On stock, Qualcomm's netmgrd
   does this; without it the modem refuses to tie a data session to the network device ("Internal").
     fx-rmnet info [dev]                 endpoint id and the pipe pair, as  EPID=.. RX=.. TX=..  (for QMI "DPM open port")
     fx-rmnet setup [dev] MUX NAME       data format in both directions (QMAP, many sessions on one device), then
                                         names session number MUX as network device NAME (e.g. 1 rmnet_data0)
   Every failure says which step failed and why, on stderr, as "fx-rmnet: STEP: reason"; exit 1. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <stdint.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <net/if.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <linux/if_link.h>

#define RMNET_IOCTL_EXTENDED 0x89FD
enum { GET_FEATURES = 0x00, GET_EPID = 0x03, GET_DRIVER_NAME = 0x04, ADD_MUX = 0x05, SET_EGRESS = 0x06, SET_INGRESS = 0x07, GET_EP_PAIR = 0x10 };
#define EG_MAP (1 << 1)
#define EG_MUX (1 << 3)
#define IN_MAP (1 << 1)
#define IN_DEAGG (1 << 2)
#define IN_DEMUX (1 << 3)
#define IN_AGG (1 << 5)	/* grouped packets are handed up whole and rmnet takes them apart; without it the driver
				   reads each buffer as packet status and stops the kernel at the first packet from the modem */

struct ext {
	uint32_t op;
	union {
		uint32_t data;
		char if_name[IFNAMSIZ];
		struct { uint32_t mux_id; char name[IFNAMSIZ]; } mux;
		struct { uint32_t consumer, producer; } pair;
		struct { uint32_t data, agg_size, agg_count; } ingress;
		char pad[64];
	} u;
};

static int s;
static const char *dev = "rmnet_ipa0";

static int already;	/* a pipe that is open already answers EINVAL ("EP already allocated" in the kernel log) */
static int call(struct ext *e, const char *step)
{
	struct ifreq ifr;
	memset(&ifr, 0, sizeof ifr);
	strncpy(ifr.ifr_name, dev, IFNAMSIZ - 1);
	ifr.ifr_data = (void *)e;
	if (ioctl(s, RMNET_IOCTL_EXTENDED, &ifr) < 0) {
		if (errno == EINVAL && (e->op == SET_INGRESS || e->op == SET_EGRESS)) { already++; return 0; }
		const char *why = strerror(errno);
		if (errno == ENODEV) why = "no such device (is the IPA driver loaded? see fx-ipa-up)";
		else if (errno == EFAULT) why = "the driver refused it (this chip set-up has no data path to the processor, or the modem is not up)";
		else if (errno == EPERM) why = "must be root";
		fprintf(stderr, "fx-rmnet: %s on %s: %s\n", step, dev, why);
		return -1;
	}
	return 0;
}

int main(int argc, char **argv)
{
	struct ext e;
	int a = 2;
	if (argc < 2) goto usage;
	s = socket(AF_INET, SOCK_DGRAM, 0);
	if (s < 0) { fprintf(stderr, "fx-rmnet: socket: %s\n", strerror(errno)); return 1; }
	if (argc > a && !strncmp(argv[a], "rmnet_ipa", 9)) dev = argv[a++];

	if (!strcmp(argv[1], "info")) {
		uint32_t epid;
		memset(&e, 0, sizeof e); e.op = GET_EPID;
		if (call(&e, "ask for the endpoint id")) return 1;
		epid = e.u.data;
		memset(&e, 0, sizeof e); e.op = GET_EP_PAIR;
		if (call(&e, "ask for the pipe pair")) return 1;
		printf("EPID=%u RX=%u TX=%u\n", epid, e.u.pair.consumer, e.u.pair.producer);
		return 0;
	}
	if (!strcmp(argv[1], "setup") && argc >= a + 2) {
		memset(&e, 0, sizeof e); e.op = SET_INGRESS;
		e.u.ingress.data = IN_MAP | IN_DEAGG | IN_DEMUX | IN_AGG; e.u.ingress.agg_size = 8192; e.u.ingress.agg_count = 10;	/* stock netmgr_config.xml: the driver's receive buffers are 8192 bytes */
		if (call(&e, "set the format from the modem (opens the pipe modem -> processor)")) return 1;
		memset(&e, 0, sizeof e); e.op = SET_EGRESS; e.u.data = EG_MAP | EG_MUX;
		if (call(&e, "set the format to the modem (opens the pipe processor -> modem)")) return 1;
		memset(&e, 0, sizeof e); e.op = ADD_MUX;
		e.u.mux.mux_id = (uint32_t)atoi(argv[a]); strncpy(e.u.mux.name, argv[a + 1], IFNAMSIZ - 1);
		if (call(&e, "name the session's network device")) return 1;
		printf("ok mux %u = %s%s\n", e.u.mux.mux_id, argv[a + 1], already ? " (pipes were open already)" : "");
		return 0;
	}
	if (!strcmp(argv[1], "flags") && argc >= a + 2) {
		/* fx-rmnet flags [dev] NAME N: how rmnet reads what the shared device hands it. 1 = take grouped packets apart
		   (without it only the first packet of each group arrives), 2 = act on the modem's own commands. */
		struct { struct nlmsghdr n; struct ifinfomsg i; char buf[256]; } req;
		struct rtattr *li, *da, *r;
		struct { uint32_t flags, mask; } f;
		struct sockaddr_nl nl = { .nl_family = AF_NETLINK };
		char ans[512];
		int fd = socket(AF_NETLINK, SOCK_RAW, NETLINK_ROUTE), len;
		unsigned idx = if_nametoindex(argv[a]), real = if_nametoindex(dev);
		if (fd < 0 || !idx || !real) { fprintf(stderr, "fx-rmnet: set flags: no such device %s (on %s)\n", argv[a], dev); return 1; }
		f.flags = (uint32_t)strtoul(argv[a + 1], 0, 0); f.mask = 0xffffffff;
		memset(&req, 0, sizeof req);
		req.n.nlmsg_len = NLMSG_LENGTH(sizeof req.i); req.n.nlmsg_type = RTM_NEWLINK; req.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK;
		req.i.ifi_family = AF_UNSPEC; req.i.ifi_index = (int)idx;
	#define TAIL ((struct rtattr *)((char *)&req + NLMSG_ALIGN(req.n.nlmsg_len)))
	#define ADD(type, data, dlen) do { r = TAIL; r->rta_type = (type); r->rta_len = RTA_LENGTH(dlen); \
		if (dlen) memcpy(RTA_DATA(r), (data), (dlen)); req.n.nlmsg_len = NLMSG_ALIGN(req.n.nlmsg_len) + RTA_ALIGN(r->rta_len); } while (0)
		ADD(IFLA_LINK, &real, sizeof real);
		li = TAIL; ADD(IFLA_LINKINFO, 0, 0);
		ADD(IFLA_INFO_KIND, "rmnet", 5);
		da = TAIL; ADD(IFLA_INFO_DATA, 0, 0);
		ADD(2 /* IFLA_RMNET_FLAGS */, &f, sizeof f);
		da->rta_len = (char *)TAIL - (char *)da;
		li->rta_len = (char *)TAIL - (char *)li;
		if (sendto(fd, &req, req.n.nlmsg_len, 0, (struct sockaddr *)&nl, sizeof nl) < 0) { fprintf(stderr, "fx-rmnet: set flags: %s\n", strerror(errno)); return 1; }
		len = recv(fd, ans, sizeof ans, 0);
		if (len >= (int)NLMSG_LENGTH(sizeof(struct nlmsgerr)) && ((struct nlmsghdr *)ans)->nlmsg_type == NLMSG_ERROR) {
			int er = ((struct nlmsgerr *)NLMSG_DATA((struct nlmsghdr *)ans))->error;
			if (er) { fprintf(stderr, "fx-rmnet: set flags on %s: the kernel refused it: %s\n", argv[a], strerror(-er)); return 1; }
		}
		printf("ok %s flags %u\n", argv[a], f.flags);
		return 0;
	}
usage:
	fprintf(stderr, "usage: fx-rmnet info [dev] | setup [dev] MUX NAME | flags [dev] NAME N\n");
	return 1;
}
