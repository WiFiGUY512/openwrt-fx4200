// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Christopher Griffin
/*
 * qcom-abslot - read and change the A/B boot slot record of Qualcomm modem
 * platforms (SDX55/SDX65/SDX75 class) that boot from raw NAND.
 *
 * The boot loader keeps the record in the first page of the flash partition
 * "recoveryinfo". It consists of two parts:
 *
 *  - the boot set: which set of partitions (A or B) is the confirmed one, and
 *    which sets are marked unusable;
 *  - the trial boot: "start set X up to N times; if nobody confirms it, go
 *    back to the confirmed set".
 *
 * An update therefore writes the other set, asks for a trial boot of it
 * ("try"), restarts, and the new system confirms itself once it is up
 * ("confirm"). If it never gets that far the boot loader returns to the old
 * set by itself.
 *
 * Record layout (little endian), 0x94 bytes:
 *
 *   0x00 u32 magic "yrcr"            0x60 u32 magic "ibrt"
 *   0x04 u32 version (2)             0x64 u32 version (2)
 *   0x08 u32 unusable sets, bit/set  0x68 u32 trial boot enabled
 *   0x0c u32 owner (2: this OS)      0x6c u32 trial boot attempts allowed
 *   0x10 u16 magic "bm"              0x70 u32 trial boot attempts failed
 *   0x12 u16 confirmed set           0x80 u32 set to trial boot
 *   0x58 u32 checksum                0x84 u32 emergency download if the
 *   0x5c u32 magic "crcr"                     way back fails as well
 *                                    0x88 u32 failed attempts to go back
 *                                    0x8c u32 checksum
 *                                    0x90 u32 magic "crct"
 *
 * The checksums are CRC-32 (polynomial 0x04c11db7, start value all ones, most
 * significant bit first, no final inversion) over the first 0x58 bits of the
 * first part and the first 0x2c bits of the second part. Bits, not bytes.
 */

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <mtd/mtd-user.h>

#define RCI_SIZE		0x94

#define RBI_MAGIC		0x00
#define RBI_VERSION		0x04
#define RBI_UNUSABLE		0x08
#define RBI_OWNER		0x0c
#define RBI_SET_MAGIC		0x10
#define RBI_SET_SELECTED	0x12
#define RBI_CRC			0x58
#define RBI_CRC_MAGIC		0x5c
#define RBI_CRC_BITS		0x58

#define TBI			0x60
#define TBI_MAGIC		0x60
#define TBI_VERSION		0x64
#define TBI_ENABLE		0x68
#define TBI_MAX			0x6c
#define TBI_FAILED		0x70
#define TBI_SET			0x80
#define TBI_EDL			0x84
#define TBI_BACK_FAILED		0x88
#define TBI_CRC			0x8c
#define TBI_CRC_MAGIC		0x90
#define TBI_CRC_BITS		0x2c

#define MAGIC_RBI		0x72637279	/* "yrcr" */
#define MAGIC_RBI_CRC		0x72637263	/* "crcr" */
#define MAGIC_SET		0x6d62		/* "bm" */
#define MAGIC_TBI		0x74726269	/* "ibrt" */
#define MAGIC_TBI_CRC		0x74637263	/* "crct" */
#define RCI_VERSION		2
#define RCI_OWNER_OS		2

#define NUM_SETS		2

static uint32_t get32(const uint8_t *b, unsigned int off)
{
	return b[off] | b[off + 1] << 8 | b[off + 2] << 16 |
	       (uint32_t)b[off + 3] << 24;
}

static void put32(uint8_t *b, unsigned int off, uint32_t v)
{
	b[off] = v;
	b[off + 1] = v >> 8;
	b[off + 2] = v >> 16;
	b[off + 3] = v >> 24;
}

static uint16_t get16(const uint8_t *b, unsigned int off)
{
	return b[off] | b[off + 1] << 8;
}

static void put16(uint8_t *b, unsigned int off, uint16_t v)
{
	b[off] = v;
	b[off + 1] = v >> 8;
}

static uint32_t rci_crc(const uint8_t *b, unsigned int bits)
{
	uint32_t crc = 0xffffffff;
	unsigned int i;

	for (i = 0; i < bits; i++) {
		unsigned int bit = (b[i / 8] >> (7 - i % 8)) & 1;
		unsigned int top = crc >> 31;

		crc <<= 1;
		if (top ^ bit)
			crc ^= 0x04c11db7;
	}

	return crc;
}

static const char *rci_check(const uint8_t *b)
{
	if (get32(b, RBI_MAGIC) != MAGIC_RBI)
		return "no boot set record";
	if (get32(b, TBI_MAGIC) != MAGIC_TBI)
		return "no trial boot record";
	if (get32(b, RBI_VERSION) != RCI_VERSION ||
	    get32(b, TBI_VERSION) != RCI_VERSION)
		return "record version is not 2";
	if (get16(b, RBI_SET_MAGIC) != MAGIC_SET)
		return "boot set magic is missing";
	if (get16(b, RBI_SET_SELECTED) >= NUM_SETS ||
	    get32(b, TBI_SET) >= NUM_SETS)
		return "set number out of range";
	if (get32(b, RBI_CRC_MAGIC) == MAGIC_RBI_CRC &&
	    get32(b, RBI_CRC) != rci_crc(b, RBI_CRC_BITS))
		return "boot set checksum is wrong";
	if (get32(b, TBI_CRC_MAGIC) == MAGIC_TBI_CRC &&
	    get32(b, TBI_CRC) != rci_crc(b + TBI, TBI_CRC_BITS))
		return "trial boot checksum is wrong";

	return NULL;
}

static void rci_seal(uint8_t *b)
{
	if (get32(b, RBI_CRC_MAGIC) == MAGIC_RBI_CRC)
		put32(b, RBI_CRC, rci_crc(b, RBI_CRC_BITS));
	if (get32(b, TBI_CRC_MAGIC) == MAGIC_TBI_CRC)
		put32(b, TBI_CRC, rci_crc(b + TBI, TBI_CRC_BITS));
}

static void rci_show(const uint8_t *b, int running)
{
	uint32_t unusable = get32(b, RBI_UNUSABLE);

	if (running >= 0)
		printf("running set: %c\n", 'a' + running);
	printf("confirmed set: %c\n", 'a' + get16(b, RBI_SET_SELECTED));
	printf("unusable sets: %s%s%s\n", unusable & 1 ? "a " : "",
	       unusable & 2 ? "b" : "", unusable & 3 ? "" : "none");
	printf("trial boot: %s\n", get32(b, TBI_ENABLE) ? "on" : "off");
	printf("trial set: %c\n", 'a' + get32(b, TBI_SET));
	printf("trial attempts: %u of %u failed\n",
	       (unsigned int)get32(b, TBI_FAILED),
	       (unsigned int)get32(b, TBI_MAX));
	printf("failed attempts to go back: %u\n",
	       (unsigned int)get32(b, TBI_BACK_FAILED));
	printf("emergency download if going back fails: %s\n",
	       get32(b, TBI_EDL) ? "yes" : "no");
}

/* Ask for a trial boot of a set. The confirmed set stays as it is. */
static void rci_try(uint8_t *b, unsigned int set)
{
	put32(b, TBI_ENABLE, 1);
	put32(b, TBI_FAILED, 0);
	put32(b, TBI_BACK_FAILED, 0);
	put32(b, TBI_SET, set);
}

/* The running set works: make it the confirmed one and end the trial. */
static void rci_confirm(uint8_t *b, unsigned int set)
{
	put32(b, TBI_ENABLE, 0);
	put16(b, RBI_SET_MAGIC, MAGIC_SET);
	put16(b, RBI_SET_SELECTED, set);
	put32(b, RBI_UNUSABLE, get32(b, RBI_UNUSABLE) & ~(1u << set));
	put32(b, RBI_OWNER, RCI_OWNER_OS);
}

static void rci_bad(uint8_t *b, unsigned int set)
{
	put32(b, RBI_UNUSABLE, get32(b, RBI_UNUSABLE) | 1u << set);
	put32(b, RBI_OWNER, RCI_OWNER_OS);
}

static int find_mtd(const char *name, char *path, size_t len)
{
	char line[128], want[64];
	FILE *f = fopen("/proc/mtd", "r");
	int found = -1;

	if (!f)
		return -1;

	snprintf(want, sizeof(want), "\"%s\"", name);
	while (fgets(line, sizeof(line), f)) {
		unsigned int n;

		if (sscanf(line, "mtd%u:", &n) == 1 && strstr(line, want)) {
			snprintf(path, len, "/dev/mtd%u", n);
			found = 0;
			break;
		}
	}
	fclose(f);

	return found;
}

/* The boot loader names the root volume of the set it started. */
static int running_set(void)
{
	char buf[2048], *p;
	FILE *f = fopen("/proc/cmdline", "r");
	size_t n;

	if (!f)
		return -1;
	n = fread(buf, 1, sizeof(buf) - 1, f);
	fclose(f);
	buf[n] = '\0';

	p = strstr(buf, "androidboot.slot_suffix=_");
	if (p) {
		p += strlen("androidboot.slot_suffix=_");
	} else {
		p = strstr(buf, "root=ubi0:rootfs_");
		if (p)
			p += strlen("root=ubi0:rootfs_");
		else if (strstr(buf, "root=ubi0:rootfs"))
			return 0;
	}

	if (p && (*p == 'a' || *p == 'b'))
		return *p - 'a';

	return -1;
}

static int full_read(int fd, uint8_t *b, size_t len)
{
	size_t done = 0;

	while (done < len) {
		ssize_t r = read(fd, b + done, len - done);

		if (r < 0 && errno == EINTR)
			continue;
		if (r <= 0)
			return -1;
		done += r;
	}

	return 0;
}

static int full_write(int fd, const uint8_t *b, size_t len)
{
	size_t done = 0;

	while (done < len) {
		ssize_t r = write(fd, b + done, len - done);

		if (r < 0 && errno == EINTR)
			continue;
		if (r <= 0)
			return -1;
		done += r;
	}

	return 0;
}

/*
 * On flash the record is the first page of the partition, filled up with
 * zeroes, in a freshly erased first block. On anything else (a copy in a
 * file) it is written in place.
 */
static int rci_write(const char *path, const uint8_t *rec)
{
	struct mtd_info_user info;
	uint8_t back[RCI_SIZE], *page;
	size_t len = RCI_SIZE;
	int fd, ret = -1;

	fd = open(path, O_RDWR | O_SYNC);
	if (fd < 0) {
		perror(path);
		return -1;
	}

	if (!ioctl(fd, MEMGETINFO, &info)) {
		struct erase_info_user erase = {
			.start = 0,
			.length = info.erasesize,
		};
		long long first = 0;	/* the kernel's loff_t */

		if (info.writesize < RCI_SIZE) {
			fprintf(stderr, "%s: page too small\n", path);
			goto out;
		}
		if (ioctl(fd, MEMGETBADBLOCK, &first) > 0) {
			fprintf(stderr, "%s: first block is bad\n", path);
			goto out;
		}
		len = info.writesize;
		ioctl(fd, MEMUNLOCK, &erase);
		if (ioctl(fd, MEMERASE, &erase)) {
			perror("erase");
			goto out;
		}
	}

	page = calloc(1, len);
	if (!page)
		goto out;
	memcpy(page, rec, RCI_SIZE);
	if (lseek(fd, 0, SEEK_SET) || full_write(fd, page, len)) {
		perror("write");
		free(page);
		goto out;
	}
	free(page);

	if (lseek(fd, 0, SEEK_SET) || full_read(fd, back, RCI_SIZE) ||
	    memcmp(back, rec, RCI_SIZE)) {
		fprintf(stderr, "%s: record does not read back\n", path);
		goto out;
	}
	ret = 0;
out:
	close(fd);
	return ret;
}

static int parse_set(const char *s)
{
	if (!strcmp(s, "a") || !strcmp(s, "0"))
		return 0;
	if (!strcmp(s, "b") || !strcmp(s, "1"))
		return 1;
	return -1;
}

static void usage(void)
{
	fprintf(stderr,
		"Usage: qcom-abslot [-d device] [-s a|b] [-n] command\n"
		"  show         print the slot record\n"
		"  running      print the set this system was started from\n"
		"  try a|b      trial boot that set from the next start on\n"
		"  confirm      the running set works: keep it, end the trial\n"
		"  bad a|b      mark a set unusable\n"
		"  -d device    record to use (default: flash partition \"recoveryinfo\")\n"
		"  -s a|b       take this as the running set\n"
		"  -n           do not write, say what would change\n");
}

int main(int argc, char **argv)
{
	uint8_t rec[RCI_SIZE], old[RCI_SIZE];
	char path[64] = "";
	const char *dev = NULL, *err, *cmd;
	int running = -1, dry = 0, set = -1, fd, c;
	unsigned int i;

	while ((c = getopt(argc, argv, "d:s:nh")) != -1) {
		switch (c) {
		case 'd':
			dev = optarg;
			break;
		case 's':
			running = parse_set(optarg);
			if (running < 0) {
				usage();
				return 2;
			}
			break;
		case 'n':
			dry = 1;
			break;
		default:
			usage();
			return 2;
		}
	}
	if (optind >= argc) {
		usage();
		return 2;
	}
	cmd = argv[optind++];

	if (running < 0)
		running = running_set();

	if (!strcmp(cmd, "running")) {
		if (running < 0) {
			fprintf(stderr, "cannot tell the running set\n");
			return 1;
		}
		printf("%c\n", 'a' + running);
		return 0;
	}

	if (!dev) {
		if (find_mtd("recoveryinfo", path, sizeof(path))) {
			fprintf(stderr, "no flash partition \"recoveryinfo\"\n");
			return 1;
		}
		dev = path;
	}

	fd = open(dev, O_RDONLY);
	if (fd < 0 || full_read(fd, rec, RCI_SIZE)) {
		perror(dev);
		return 1;
	}
	close(fd);

	/*
	 * A record that does not check out is never rewritten: this tool
	 * does not know better than the boot loader what belongs there.
	 */
	err = rci_check(rec);
	if (err) {
		fprintf(stderr, "%s: %s\n", dev, err);
		return 1;
	}
	memcpy(old, rec, RCI_SIZE);

	if (!strcmp(cmd, "show")) {
		rci_show(rec, running);
		return 0;
	} else if (!strcmp(cmd, "try") || !strcmp(cmd, "bad")) {
		if (optind < argc)
			set = parse_set(argv[optind]);
		if (set < 0) {
			usage();
			return 2;
		}
		if (!strcmp(cmd, "try")) {
			if (get32(rec, RBI_UNUSABLE) & 1u << set) {
				fprintf(stderr, "set %c is marked unusable\n",
					'a' + set);
				return 1;
			}
			rci_try(rec, set);
		} else {
			if (set == running) {
				fprintf(stderr, "set %c is the running one\n",
					'a' + set);
				return 1;
			}
			rci_bad(rec, set);
		}
	} else if (!strcmp(cmd, "confirm")) {
		if (running < 0) {
			fprintf(stderr, "cannot tell the running set\n");
			return 1;
		}
		rci_confirm(rec, running);
	} else {
		usage();
		return 2;
	}

	rci_seal(rec);

	if (!memcmp(old, rec, RCI_SIZE)) {
		printf("nothing to change\n");
		return 0;
	}

	if (dry) {
		for (i = 0; i < RCI_SIZE; i++)
			if (old[i] != rec[i])
				printf("0x%02x: %02x -> %02x\n", i, old[i],
				       rec[i]);
		return 0;
	}

	return rci_write(dev, rec) ? 1 : 0;
}
