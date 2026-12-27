// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
/* fx-lcd: draw on the FX4200 front screen.
   Panel as found on hardware (2026-12-23): 256 x 32, 16 grey levels, 4 bits per pixel, 128 bytes per row,
   the left pixel of each pair in the LOW nibble. The Inseego kernel driver (nvtl_st7789v2) calls /dev/fb0 a
   16-bit colour 256x32 buffer, and only updates the glass on ioctl 0x9999 with a rectangle {x, y, w, h}.
   On our own kernel there is no such driver: fx-lcd then drives the panel itself through /dev/spidev0.0 (SSD1362-class
   OLED controller; reset, power and start-up commands copied from what the Inseego driver sends, read out of the stock kernel).
   Usage: fx-lcd info | fx-lcd raw < 4096 bytes | fx-lcd on | fx-lcd off | fx-lcd < commands
          fx-lcd key [device]   wait for one press of the DISPLAY button (default /dev/input/event3), then exit 0
   Commands, one per line (screen starts black):  B x y level text   big text
                                                   S x y level text   small text
                                                   R x y w h level    filled box        (level 0-15) */
#include <fcntl.h>
#include <dirent.h>
#include <stdlib.h>
#include <linux/spi/spidev.h>
#include <linux/input.h>
#include <linux/fb.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include "fxfont.h"
#define W 256
#define H 32
static unsigned char img[W / 2 * H];
static void px(int x, int y, int l) {
	if (x < 0 || y < 0 || x >= W || y >= H) return;
	unsigned char *p = &img[y * (W / 2) + x / 2];
	*p = (x & 1) ? (*p & 0x0f) | (l << 4) : (*p & 0xf0) | l;
}
static void text(int big, int x, int y, int l, const char *s) {
	for (; *s && *s != '\n'; s++) {
		int c = (unsigned char)*s; if (c < 32 || c > 126) c = '?'; c -= 32;
		int w = big ? FB_w[c] : FS_w[c], h = big ? FB_H : FS_H;
		for (int r = 0; r < h; r++) { unsigned int b = big ? FB_g[c][r] : FS_g[c][r]; for (int i = 0; i < w; i++) if (b >> i & 1) px(x + i, y + r, l); }
		x += w;
	}
}

/* ---- direct SPI route (our own kernel) ---- */
static int gbase = -1, sfd = -1;
static void wfile(const char *p, const char *v) { int f = open(p, O_WRONLY); if (f >= 0) { if (write(f, v, strlen(v)) < 0) {} close(f); } }
static void gpio(int n, int val) {
	char p[288], v[16];	/* room for a whole directory entry name (255) after the folder */
	if (gbase < 0) {
		DIR *d = opendir("/sys/class/gpio"); struct dirent *e;
		while (d && (e = readdir(d))) {
			if (strncmp(e->d_name, "gpiochip", 8)) continue;
			char l[64] = ""; snprintf(p, sizeof p, "/sys/class/gpio/%s/label", e->d_name);
			FILE *f = fopen(p, "r"); if (f) { if (!fgets(l, sizeof l, f)) l[0] = 0; fclose(f); }
			if (!strncmp(l, "f000000.pinctrl", 15)) gbase = atoi(e->d_name + 8);
		}
		if (d) closedir(d);
		if (gbase < 0) { fprintf(stderr, "no gpio chip\n"); exit(1); }
	}
	snprintf(p, sizeof p, "/sys/class/gpio/gpio%d/direction", gbase + n);
	if (access(p, F_OK)) { snprintf(v, sizeof v, "%d", gbase + n); wfile("/sys/class/gpio/export", v); }
	wfile(p, val ? "high" : "low");
}
static void spi_tx(const unsigned char *b, int n) {
	while (n > 0) {
		int c = n > 900 ? 900 : n;
		struct spi_ioc_transfer t = { .tx_buf = (unsigned long)b, .len = c, .speed_hz = 5000000, .bits_per_word = 8 };
		if (ioctl(sfd, SPI_IOC_MESSAGE(1), &t) < 0) { perror("spi"); exit(1); }
		b += c; n -= c;
	}
}
static void cmds(const unsigned char *b, int n) { gpio(98, 0); spi_tx(b, n); }
#define INITFLAG "/tmp/fx-lcd-init"
static int spi_main(int argc, char **argv, int draw) {
	static const unsigned char init[] = { 0xfd, 0x12, 0xae, 0x15, 0x00, 0x7f, 0x75, 0x00, 0x1f, 0x81, 0x27, 0x87, 0xa0, 0x05, 0xa1, 0x00,
		0xa2, 0x00, 0xa8, 0x1f, 0xb1, 0x71, 0xb3, 0xf0, 0xb8, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0xbb, 0x35, 0xff, 0xbc, 0x1f, 0xbe, 0x0f };
	static const unsigned char win[] = { 0x15, 0x00, 0x7f, 0x75, 0x00, 0x1f }, on = 0xaf, off = 0xae;
	sfd = open("/dev/spidev0.0", O_RDWR);
	if (sfd < 0) { perror("no /dev/fb0 and no /dev/spidev0.0"); return 1; }
	unsigned char mode = SPI_MODE_0; ioctl(sfd, SPI_IOC_WR_MODE, &mode);
	if (access(INITFLAG, F_OK)) {
		gpio(77, 1);                                   /* panel logic supply */
		gpio(99, 0); usleep(10000); gpio(99, 1);        /* reset */
		gpio(74, 1);                                   /* panel drive supply (fx-hw unbinds the "green-led" node that claims this pin) */
		usleep(1000);
		cmds(init, sizeof init);
		static unsigned char z[sizeof img]; cmds(win, sizeof win); gpio(98, 1); spi_tx(z, sizeof z);
		cmds(&on, 1); usleep(1000);
		close(open(INITFLAG, O_CREAT | O_WRONLY, 0644));
	}
	if (argc > 1 && !strcmp(argv[1], "off")) { cmds(&off, 1); return 0; }
	if (argc > 1 && !strcmp(argv[1], "on")) { cmds(&on, 1); return 0; }
	if (draw) { cmds(win, sizeof win); gpio(98, 1); spi_tx(img, sizeof img); }
	return 0;
}
static void render(int argc, char **argv) {
	if (argc > 1 && !strcmp(argv[1], "raw")) { size_t n = 0; ssize_t r; while (n < sizeof img && (r = read(0, img + n, sizeof img - n)) > 0) n += r; return; }
	char line[300];
	while (fgets(line, sizeof line, stdin)) {
		int x, y, w, h, l, n = 0;
		if ((line[0] == 'B' || line[0] == 'S') && sscanf(line + 1, "%d %d %d %n", &x, &y, &l, &n) >= 3) text(line[0] == 'B', x, y, l & 15, line + 1 + n);
		else if (line[0] == 'R' && sscanf(line + 1, "%d %d %d %d %d", &x, &y, &w, &h, &l) == 5) for (int j = 0; j < h; j++) for (int i = 0; i < w; i++) px(x + i, y + j, l & 15);
	}
}
int main(int argc, char **argv) {
	if (argc > 1 && !strcmp(argv[1], "key")) {
		int k = open(argc > 2 ? argv[2] : "/dev/input/event3", O_RDONLY); struct input_event e;
		if (k < 0) { perror("key"); return 1; }
		while (read(k, &e, sizeof e) == sizeof e) if (e.type == EV_KEY && e.value == 1) return 0;
		return 1;
	}
	int onoff = argc > 1 && (!strcmp(argv[1], "on") || !strcmp(argv[1], "off"));
	if (access("/dev/fb0", F_OK)) { if (!onoff) render(argc, argv); return spi_main(argc, argv, !onoff); }
	if (onoff) { int f = open("/sys/bus/spi/devices/spi0.0/on", O_WRONLY); if (f < 0 || write(f, argv[1][1] == 'n' ? "1" : "0", 1) < 0) return 1; return 0; }
	struct fb_fix_screeninfo f; struct fb_var_screeninfo v;
	int fd = open("/dev/fb0", O_RDWR);
	if (fd < 0 || ioctl(fd, FBIOGET_FSCREENINFO, &f) || ioctl(fd, FBIOGET_VSCREENINFO, &v)) { perror("fb0"); return 1; }
	if (argc > 1 && !strcmp(argv[1], "info")) { printf("xres %u yres %u bpp %u line %u len %u\n", v.xres, v.yres, v.bits_per_pixel, f.line_length, f.smem_len); return 0; }
	if (f.smem_len < sizeof img) { fprintf(stderr, "fb0 too small\n"); return 1; }
	render(argc, argv);
	unsigned char *m = mmap(0, f.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (m == MAP_FAILED) { perror("mmap"); return 1; }
	memcpy(m, img, sizeof img);
	unsigned int rect[6] = { 0, 0, v.xres, v.yres, 0, 0 };
	if (ioctl(fd, 0x9999, rect)) { perror("refresh"); return 1; }
	return 0;
}
