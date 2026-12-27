# Choosing the bands: `fx-band`

The modem picks its band among those it is allowed. The stock firmware gives the owner no say in that list;
the vendor's guide answers "can I pick a band" with no. A carrier may like it that way. This port takes the
other side: more features and more control, not less. The owner decides which bands the modem may use, down to
holding it on one.

> **State, 2026-12-26.** Two changes have been made on a real modem, on the unit in service: 5G held on band 41
> (the band in use), not kept, and ten minutes later back to the lists as found. The modem took it, stayed registered, the data session was never dropped, and
> the traffic check passed; 32 seconds from the request to "done", nearly all of it the tool's own waiting.
> libqmi's `qmicli` read the same lists back. It also cost a joined carrier of another band, see "The first
> change on a real modem". Everything else (a change that takes the band in use away,
> taking a choice back on a real modem, keeping, the bands outside the stock list) is proven only against a
> made-up modem and in the LuCI lab ("back to the lists as found" was asked for and went through; the tool's
> own take-back after a failed trial has not happened on a real modem). See "Not known yet". Until more is known, make a change at the unit, not
> over the cellular link.

## What a person sees

On **Status > Cellular**, the section **Bands**: one tick box per band the modem can use, a row for 4G (LTE)
and a row for 5G (and a third row, "5G with a 4G anchor", only when the modem holds a different list for it).
The band in use is bold, and so are the bands of further carriers the modem joins to the connection, marked
"(joined)", or "(joined?)" where the carrier's frequency lies in more than one band (n2 lies inside n25, n38
inside n41). A line under the boxes names those carriers with their frequencies. Untick a band to keep the
modem off it, or leave one ticked to hold it there.

- **Use the ticked bands** asks first, names the band in use when the change would take it away, says so when
  a joined carrier would lose its band ("the connection gets smaller, and likely slower"), and then tries the
  change.
- **Keep it over restarts**: without it the choice holds until the modem or the router next restarts.
- **As this router was found** puts back the lists the modem had before this tool first changed them.
- **Everything the modem can use** allows all of it, which is more than the stock list (see below).

At a shell: `fx-band text`, `fx-band set lte=2,4,66 nr=41,71`, `fx-band set keep nr=41`, `fx-band set all`,
`fx-band set first`. `fx-band` alone prints the rest.

## A change is tried before it is kept

A wrong band list can leave the modem with no network, and on a router whose only uplink is that modem, the
person who made the change can then no longer reach the page to undo it. So:

1. Before its first change ever, the tool writes the lists it found to `/etc/fx/bands-first`, once.
2. The new lists are sent to hold **until the modem restarts**, never stored at first.
3. If the modem was registered before, the tool waits for it to register again: 90 seconds unless told
   otherwise, never under 15, and it wants three readings in a row. If that does not happen, it sends the
   lists from before and says so.
4. Registered is not yet internet. Where the router has the helper `/usr/sbin/fx-band-after` (this port
   does), the connection must also come up again and carry traffic on the new choice, within 150 seconds
   unless told otherwise. If it does not, the old lists are sent back, and the reason is given.
5. Only a choice that came through is then sent a second time to be stored, when "keep" was asked. With the
   helper there, nothing is stored that was not proven to carry traffic, also when the lists were in force
   already.
6. After a take-back the helper starts the connection again at once (see below).

So a wrong choice costs between one minute and about six (90 seconds for the network, 150 for the traffic,
then the connection starting again on the old bands), and whatever was not kept is gone with a restart of
the modem. The
tool ends with the lists as the modem itself reports them, not as it asked for them. If it is stopped while
it waits, it puts the old lists back first. When the modem was not registered before the change either, the
change is made without a trial (there is nothing to compare with) and "keep" is refused at the page.

## The router's side: `fx-band-after`

`fx-band` knows the modem and nothing of the router around it. What a band change means for the connection is
in a small shell script the tool calls if it is there, `src/files/usr/sbin/fx-band-after`:

| Asked | Answer |
|---|---|
| `before` | Exit 0 when the cellular interface is up. Then the trial also asks for traffic afterwards; when it was not up before, there is nothing to compare with (unless "keep" was asked, which always wants the proof) |
| `check SECONDS` | Waits for the interface to be up again and runs the port's traffic check (`fx-cellcheck`: pings, DNS, a download, over the cellular device only). Exit 0 when the check says yes within the time; otherwise its first line is the reason, and the page shows it |
| `back` | The old lists are back. Comes back at once and leaves a watcher that looks for up to four minutes: it ends when the interface is up, and starts it once when it finds it neither up nor on its way |

Why "back" matters: when a try at the connection fails, the port's handler waits before the next one, two
minutes after a failed registration and ten after a refused SIM. A failed band trial can leave the
connection in that wait with the right bands long back. A try may also be under way that began on the bands
of the trial; one look right after the take-back would see it pending and do nothing, and it may still
fail. So the watcher keeps looking. The helper never cuts off a try that is going on: it starts the
interface only when netifd reports it neither up nor pending. The same single start is given
during `check` when the interface stays down for 15 seconds with nothing on its way.

What the connection's own scripts do during a change, from reading them: neither the handler nor the watcher
ever restarts the modem, so they do not undo a choice. When the modem ends the data session, the handler
notices within seconds, netifd takes the interface down and starts it again, and the handler waits for
registration (up to two minutes). One case sets the radio to low power and back: a network that refuses the
SIM. Whether a choice made "until the modem restarts" survives that is not known, which is one more reason
the tool ends by reading the lists back from the modem.

The Cellular page's own buttons "Restart the modem" and "Try again now" are refused while a band change is
being tried: either would spoil the trial, and a modem restart undoes a choice that was not kept.

If `fx-band` is killed outright in the middle of a trial (not asked to stop, which it answers by putting the
old lists back), nothing sends the old lists back. The choice was made "until the modem restarts", so a
restart of the modem does. `fx-band show` then reports the job as failed.

## What the stock list leaves out

On the unit this was written on (an FX4200 sold through AT&T, unlocked):

| | 4G (LTE) | 5G |
|---|---|---|
| The modem says it can use | 1, 2, 3, 4, 5, 7, 8, 12, 13, 14, 17, 18, 19, 20, 25, 26, 29, 30, 38, 39, 40, 41, 42, 43, 46, 48, 66, 70, 71 | 2, 5, 7, 12, 13, 14, 25, 26, 30, 38, 41, 48, 66, 70, 71, 77, 78 |
| Allowed as found | 2, 4, 5, 7, 12, 13, 14, 17, 25, 26, 29, 30, 38, 41, 42, 43, 46, 48, 66, 70, 71 | 2, 5, 7, 12, 13, 14, 25, 26, 29, 30, 38, 41, 48, 66, 70, 71, 77, 78 |

Eight LTE bands the hardware reports as usable are not allowed as found: 1, 3, 8, 18, 19, 20, 39 and 40, the
ones used outside North America. Whether the radio front end really works on them is not known (a modem's
capability list comes from its configuration, not from a measurement). 5G band 29 is allowed but not in the
capability list; the tool accepts it because it was in the list it found.

The mode preference as found is 4G and 5G. The tool shows it and does not change it.

## What is sent

`src/tools/fxband.c`, on the port's own small QMI client (`fxq.h`), no libqmi. The numbers below were checked
against libqmi's service description (`data/qmi-service-nas.json`).

| Message | Field | Content |
|---|---|---|
| NAS Get System Selection Preference (0x0034) | 0x11 | mode preference, 16 bits (bit 4 LTE, bit 6 5G) |
| | 0x23 | extended LTE band list, 4 words of 64 bits |
| | 0x2C | 5G standalone band list, 8 words of 64 bits |
| | 0x2D | 5G non-standalone band list, 8 words of 64 bits |
| NAS Set System Selection Preference (0x0033) | 0x24 | extended LTE band list |
| | 0x2F | 5G standalone band list |
| | 0x30 | 5G non-standalone band list |
| | 0x17 | how long: 0 until the modem restarts, 1 stored |
| DMS Get Band Capabilities (0x0045) | 0x12, 0x13 | LTE and 5G bands as lists of 16-bit numbers |
| NAS Get Serving System (0x0024) | 0x01 | first byte 1: registered |

Band n is bit n-1, counted through the words. The fields for reading and for setting have different numbers,
which is easy to get wrong. Only the three lists and the duration are sent, as ModemManager does it: not the
mode preference, not the old 64-bit LTE field, nothing else. The modem's answer "no effect" (error 26) counts
as done.

Nothing but these lists is written: no file of the modem's settings store, nothing of its calibration.

## The page starts it and asks how it goes

`fx-band start ...` goes on by itself and writes its progress to `/var/run/fx-band/state`; `fx-band show`
gives that back as JSON with the lists, and the page asks once a second while a change runs. The access file
(`luci-app-fx-bands.json`) allows a page `show` to read and `start` to write, nothing else.

One fault worth knowing for anyone writing such a tool for LuCI: at first the starting half ended as soon as
it had forked, while the other half still held the pipes rpcd had given it for a moment longer. About one
start in ten then never answered: rpcd's `file exec` call ran into the page's 20-second limit, though the
change itself went on. The starting half now waits (on a pipe of its own) until the other half has let go
of everything it inherited, and only then answers. After that: 60 starts in a row, none lost. Our reading is
that rpcd misses the closing of the pipes when it comes after the process has ended; we did not look further
into rpcd.

## Testing without a modem

`src/tools/bandlab/fakeq.h` stands in for `fxq.h`: a made-up modem that keeps its lists in files, drops off
the network when a band it needs is taken away, and can be told to refuse, to stay silent, to ignore a
request or to fail at the second one. `bandlab/test.py` runs about 75 cases against the real tool built on
it: the bytes of a request against the test's own packing, reading back, a change that comes through, one
that does not and is taken back, one that comes back late, keeping, a modem that refuses, a failed take-back,
bad arguments (also `lte=2;reboot`), a stopped job, and with a stand-in helper: traffic proven, traffic
missing, no traffic before, a check that never ends, a stop while it checks, nothing stored unproven. `bandlab/build.sh` builds with the address and
undefined-behaviour checkers, runs the tests, then builds for the router.

The LuCI lab (`src/tools/lucilab/run.sh`) carries the same real tool on the made-up modem, with seconds a
fifth as long, so the page's whole course can be seen: there the modem is on the network only while 5G band
41 is allowed, and the stand-in helper says the internet works unless the file `/etc/fxlab/nodata` exists.

## The first change on a real modem

2026-12-26, T-Mobile, 5G standalone on n41, the unit carrying a house: `fx-band start nr=41`.

| Seconds | What was seen |
|---|---|
| 0 | Request. Allowed before: the 18 5G bands of the stock list |
| 1 | The modem reports 5G allowed: 41 (both lists). Still registered, interface up, n41 in use |
| 1 to 17 | The tool's own wait: registered at every reading (three in a row and 15 seconds are its minimum) |
| 18 to 31 | The helper's traffic check (pings, DNS, a download over the cellular device): yes |
| 32 | Done: "Allowed now: ... 5G 41. The network was there again after 16 s, and the internet works over it" |

The interface's uptime ran on through the change, so the data session was not set up anew. The LTE list was
not sent and did not change.

**But it cost something, seen only afterwards in the signal history.** Before the change the modem listed
two more 5G channels beside the serving one, every minute for the nine hours on record: one at 2606.55 MHz
(a second n41 carrier) and one at 1964.55 MHz, which is band n25 (or n2). From the minute of the change the
second of them was gone: holding 5G on n41 took away a carrier of another band that the modem had been
joining to the connection. In the same minute the reported RSRP fell by 10 dB (from -84 to about -94 dBm)
on the same channel, with RSRQ and SINR as before; `qmicli` reads the same figure, so it is the modem's own.
Why the RSRP moved is not known.

Ten minutes later the lists were put back as found (`fx-band start first`, on the owner's word). One second
after the request the modem reported the 18 bands again; one second after that the n25 channel was listed
again and the RSRP read -87, then -84 dBm. Again nothing dropped. So the cause is shown in both directions.

The lesson for the page: "the band in use" is not only the serving carrier's band. A band whose carrier is
joined to the connection is in use too, and holding the modem on one band can make the connection smaller,
not better. The page now marks those bands and says so before such a change. The further carriers come from
an undocumented message of this modem (`cellular.md`, "Reading the radio"), which gives channel numbers and
no band; the page works the band out from the frequency. And look at the signal history after any change:
the tool's own proof (registered, traffic passes) cannot see a connection that merely got smaller.

## Not known yet

- Whether the SDX72 honours "until the modem restarts" for band lists, or stores every change at once. If it
  stores at once, the trial still protects against a list with no network, but "not kept" would be untrue.
- How long the modem is off the network when the band in use is taken away (with it kept: not at all, see
  above).
- Whether the data session survives a change that moves the modem to another band, and how long setting it
  up anew takes on a real network. The 150 seconds for the traffic proof are a guess from the handler's own
  limits.
- The tool's own take-back after a failed trial, and "keep", on a real modem.
- Why the reported RSRP of the serving carrier is 10 dB higher while the n25 carrier is joined.
- What each choice is worth in speed. The table that shows it is there (`speed-readings.md`), but holds only
  readings of the lists as found.
- Whether the eight LTE bands outside the found list work at all on this hardware.
- Whether a carrier's settings file in the modem puts its own list back at the next start of the modem, even
  after "keep".
- A cell lock (one cell, not one band) is not built. On this chip family it is a different, less documented
  request.
