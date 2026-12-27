/* SPDX-License-Identifier: GPL-2.0-only */
/* Copyright (C) 2026 Christopher Griffin */
/*
 * fxfeed.h: when a receiver's time may be handed to the time daemon.
 *
 * chronyd leaves out a source that disagrees with most of the others, but only once it knows them well: in its
 * first minutes it gives servers it has heard little from so much room that a receiver wrong by most of a second
 * passes as agreeing, and a preferred receiver then moves the clock (seen in a virtual router: 0.8 s, for 23 s).
 * So a reading far from the router's clock is held back here. If it stays the same for FEED_HOLD_S and nothing
 * has corrected the clock in that time, there is nobody better to ask, and it goes through: that is a router with
 * no internet, whose clock only the receiver can set.
 */
#ifndef FXFEED_H
#define FXFEED_H
#include <math.h>

#define FEED_NEAR_S	0.2	/* a reading this close to the clock is passed at once */
#define FEED_SAME_S	0.05	/* held readings count as "the same" within this */
#define FEED_HOLD_S	300.0	/* how long a far reading must stay the same before it is passed */

static double feed_hold_since = -1, feed_hold_ref;

/* feed_gate: 1 to pass a reading that is `offset` seconds from the clock, at monotonic time `mono`.
   *held_for gets the seconds a far reading has been held so far (0 when passing a near one). */
static int feed_gate(double offset, double mono, double *held_for)
{
	*held_for = 0;
	if (fabs(offset) < FEED_NEAR_S) { feed_hold_since = -1; return 1; }
	if (feed_hold_since < 0 || fabs(offset - feed_hold_ref) > FEED_SAME_S) { feed_hold_since = mono; feed_hold_ref = offset; }
	*held_for = mono - feed_hold_since;
	return *held_for >= FEED_HOLD_S;
}
#endif
