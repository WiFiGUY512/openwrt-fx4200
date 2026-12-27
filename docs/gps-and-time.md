# GPS and time

The SDX72's modem has a GNSS receiver. It is reached through the QMI location service (LOC, service 16) over
QRTR. The antenna is inside the case. Nothing from Inseego or Qualcomm userspace is needed to use it: the tool
`fx-loc` (`src/tools/fxloc.c`) speaks to the service directly, with no libqmi.

First tested 2026-12-26 with the unit indoors.

## What works

- Satellite reports: which satellites are heard, how strongly, where in the sky, which are tracked.
- Time: UTC from the satellites with the receiver's own uncertainty figure and the leap second count.
- A position fix, indoors, given enough time (below).
- All of this while the cellular data session runs. The session was not disturbed.

## What the receiver heard (indoors, internal antenna)

- Up to 15 satellites at once: GPS, GLONASS and Galileo.
- Signals of 25 to 38 dB-Hz.
- Time "from satellites" within about a minute of starting a session when the receiver is warm, with the
  receiver stating an uncertainty under 1 ms.

## Position: slow from cold, because nothing assists it

- A cold start needed about **10 minutes of continuous listening** for a first position. The first fix seen
  came at 606 seconds, with 6 to 7 satellites in use and a stated accuracy of about 11 m.
- Three-minute sessions never produced a fix. An earlier ten-minute session on the same night did not either
  (3 satellites in use), so "about 10 minutes" is one observation, not a promise.
- Why: indoors the signals are strong enough to follow but weak for reading the satellites' orbit data, and
  the receiver needs that data before it can compute a position.
- The stock firmware runs an assistance service (XTRA) that downloads predicted orbits and injects them. The
  port has none. Injecting assistance data is a write to the modem and was left for the owner to decide.
- Outdoors or at a window the result should differ. Not tested.
- Nothing suggests that the receiver can use the external antenna ports.
  Inseego's guide agrees: the unit has nine antennas inside (six cellular, two Wi-Fi, one GPS), and the
  slide switch for external antennas takes only the six cellular ones out of use.

## How well it holds

One record of 90 minutes, indoors, a reading every 30 seconds: after the first fix the position fix and
satellite time were there in every one of the next 160 readings (80 minutes), with 4 to 6 satellites in use,
8 to 16 heard, and the receiver's own accuracy figure between about 13 and 70 m. A session started a few
minutes after that one ended had a fix in 6 seconds.

## One listener only

The receiver restarted itself cold once, seconds after its first fix, while two listening processes ran at the
same time. Since then the rule is one listener: `fx-gps` refuses to start a session while the time feed runs.

## QMI LOC on the SDX72: what differs from the public descriptions

| Message | Finding |
|---|---|
| Register events (0x0021) | **Refused with error 48 (invalid argument) unless TLV 0x11 is present: a 32-bit client type, value 1.** The event mask is TLV 0x01, 64 bits. Event bits the tool knows: position (0), satellites (1), NMEA (2), engine state (7), fix session state (8), raw measurements (24), satellite orbits (25). It asks for the first five, each only if the modem allows it; `fx-loc probe` shows which are allowed. Which were allowed on this unit was not written down |
| Start (0x0022) | Session id in TLV 0x01; periodic fixes with TLV 0x10 = 1; intermediate reports with TLV 0x12 = 1; minimum interval in ms in TLV 0x13 |
| Stop (0x0023) | Session id in TLV 0x01 |
| Satellite report (0x0025) | The list is in **TLV 0x11 with 29-byte entries**, not TLV 0x10 with 28-byte entries as older modems send. One count byte, then the entries |
| Position report (0x0024) | Sent about once a second during a session, also before any fix (status "in progress"), and it carries time even then |
| Get lock (0x003B) | Answers through a report of the same number; value in TLV 0x10 |

Layout of one 29-byte satellite entry, as far as it was needed:

| Offset | Type | Meaning |
|---|---|---|
| 4 | u32 | System: 1 GPS, 2 Galileo, 3 SBAS, 4 BeiDou under its old name (Compass), 5 GLONASS, 6 BeiDou, 7 QZSS, 8 NavIC. What this modem hears of BeiDou comes as 6, with satellite numbers from 201. (Until 2026-12-26 the tool took 6 for QZSS and the page named BeiDou satellites so.) |
| 8 | u16 | Satellite number within its system |
| 11 | u32 | Process state; 3 = tracked |
| 16 | float | Elevation, degrees |
| 20 | float | Azimuth, degrees |
| 24 | float | Signal strength, dB-Hz (0 or less = listed but not heard) |

A satellite heard on two frequencies appears twice in the list. Count satellites, not entries.

Fields of the position report that the tool reads:

| TLV | Type | Meaning |
|---|---|---|
| 0x01 | u32 | Status: 0 fix, 1 in progress, 3 timed out |
| 0x10, 0x11 | double | Latitude, longitude |
| 0x12 | float | Horizontal uncertainty, metres |
| 0x1B, 0x1C | float | Altitude and its uncertainty |
| 0x24 | 3 floats | PDOP, HDOP, VDOP |
| 0x25 | u64 | UTC in milliseconds |
| 0x26 | u8 | Leap seconds |
| 0x27 | u16 + u32 | GPS week and milliseconds into it |
| 0x28 | float | Time uncertainty, milliseconds |
| 0x29 | u32 | Where the time comes from (see below) |
| 0x2C | u8 count + u16 each | Satellites in use, numbered in one row for all systems: GLONASS from 65, QZSS from 193, BeiDou from 201, Galileo from 301 |

Time source codes as the tool groups them: 1, 2, 11, 12 = the cellular network; 4 to 10 and 15 to 17 =
satellites; 3 = set from outside the modem; anything else = the modem's own clock.

## Time quality

`fx-loc clock SECONDS` compares the receiver's time in each position report with the router's own clock at the
moment the report arrives, and prints the spread at the end.

What was measured on the unit (2026-12-26, indoors, cellular link up):

- **Steadiness.** Receiver time minus router clock, read once a second, stays within 1 ms of itself from one
  second to the next (70 readings in a row sat at 4 to 5 ms, the router's clock being kept by BusyBox ntpd at
  the time). A first five-minute run showed about 0.1 ms of scatter around a slowly moving middle; the slow
  movement was the router's own clock being steered, not the receiver.
- **Against internet time.** A second time daemon was run beside the router's own in watch-only mode
  (`chronyd -x`: it measures and never sets the clock), fed by `fx-loc feed` and by four public NTP servers
  reached over the cellular link. With the receiver holding a position fix it rated the GPS readings at
  0.2 ms uncertainty and reached them without a miss, and saw GPS and the servers disagree by **about 8 ms**.
- **Which of the two is right cannot be told from the unit.** NTP over a cellular link is biased by unequal
  delay up and down, by several milliseconds; the message path from the modem's receiver has a delay of its
  own. Nothing here has a pulse-per-second signal to settle it. `gps_offset_ms` (below) is there for whoever
  can measure it.

So: through this message path the receiver gives time that is steady to well under a millisecond and right to
within some milliseconds. That is more than a house needs, and it works with no internet. It is not a
pulse-per-second clock; a PPS signal was not looked for.

The receiver gives satellite time only after it has read the satellites for a while. After its cold restart
(above) it reported "the modem's own clock, good to 150 seconds" for about ten minutes before satellite time
came back. Indoors on the built-in antenna, expect GPS time to come and go.

Caution that applies to any GNSS time source: take time only when the receiver says it came from satellites,
states a small uncertainty and knows the leap second count. A wrong leap second count is the classic way a GPS
clock misleads a network.

## GPS as a time source for the router (built, tested off the unit, on the unit since 2026-12-26)

The design the owner asked for: GPS is one more entry among OpenWrt's "NTP server candidates", and its place
in the list is its priority.

- `list server 'gps'` under `config timeserver 'ntp'` in `/etc/config/system` (or the word `gps` in LuCI's
  list of candidates under System > System > Time Synchronization). The first candidate in the list is the
  preferred one; the others check it and stand in for it.
- BusyBox `ntpd` can only follow servers. So when `gps` is listed and `chronyd` is installed, chronyd keeps the
  time in ntpd's place. Without `gps` in the list, or without chronyd, ntpd runs exactly as before and never
  hears the word.
- `src/files/lib/fx/time.sh` does it: it writes chronyd's configuration from the candidates (a `refclock SOCK`
  line for GPS, `server` lines for the rest), starts chronyd under its own user and one `fx-loc feed` listener
  under procd, and tells the system when the clock is synchronised, as ntpd would. With "Provide NTP server"
  on, chronyd answers on port 123 as ntpd did.
- It needs a two-line hook in OpenWrt's own `/etc/init.d/sysntpd`:
  `src/patches-openwrt/sysntpd-gps-candidate.patch`. The chrony package's own start script and interface hook
  are switched off, or two daemons would keep the time.
- `option gps_offset_ms` is added to each GPS reading, for the receiver's fixed lateness.
- `fx-loc feed SOCKET [FILE]` hands one sample per second to chronyd's SOCK reference clock (a datagram per
  sample on a Unix socket). It only passes a sample when the time source is satellites, the stated uncertainty
  is under 10 ms and the leap second field is present. It ends by itself when the receiver goes silent for a
  minute, and procd starts it again.
- With GPS as a time source the receiver listens all the time, and the GPS page says so.

### Two layers against a wrong receiver

1. **chronyd's own vote.** A source that disagrees with most of the others is left out, GPS included. In
   steady state this works: a receiver made one second wrong was marked as a false source and the clock
   stayed with the servers.
2. **A hold-back in the feeder (`src/tools/fxfeed.h`).** The vote alone is not enough. In its first minutes
   chronyd knows the clock's rate poorly and gives servers it has not heard from for a minute a wide margin.
   In the virtual router a preferred receiver that was 0.8 s wrong fell inside that margin at a fresh start,
   was followed, and **moved the clock by 0.8 s for 23 seconds** until the servers' next answers threw it out.
   So a reading more than 0.2 s from the router's clock is not passed on. If it stays the same (within 50 ms)
   for five minutes and nothing has corrected the clock in that time, it is passed: that is a router with no
   internet, whose clock only the receiver can set. With servers reachable, chronyd is well past its first
   minutes by then and its vote holds.

What this does not cover: a receiver wrong by less than 0.2 s, and a clock that is itself wrong while the
receiver is right and servers are unreachable (that case waits five minutes, then the receiver sets the clock).

### The test (`src/tools/timelab/`)

A plain OpenWrt 23.05.4 x86 image under QEMU, with chrony from the official package feed, the files above and a
stand-in receiver (`fakegps`) that uses the same hold-back code. Its "satellite time" is the clock as set from
the internet at its start, carried on by a timer no time daemon steers; a file moves it or silences it while
it runs.

Result of the full run on 2026-12-26 (about 30 minutes; 26 of 27 checks passed, and the one failure, a helper
process that outlived its service, was fixed and re-run clean):

| Case | What was seen |
|---|---|
| `gps` not listed | ntpd runs exactly as stock; no chronyd |
| `gps` first, receiver right | chronyd (under its own user) and one listener run, ntpd does not; the clock follows GPS within a minute; port 123 answers a client as stratum 1 with reference "GPS"; the "clock is right" notice that DNSSEC waits for is sent |
| Receiver jumps 1 s while followed | Held back at once. 200 s into the hold the clock had not moved. When the readings passed after five minutes chronyd marked the receiver a false source and followed a server. No correction of the clock at any point |
| Receiver right again | Followed again within a minute |
| Receiver silent | A server took over after about three and a half minutes (chronyd waits for eight missed readings). Still on a server after five more minutes. Followed again within 20 s of its return |
| Fresh start with the receiver 0.8 s wrong | Held back from its first reading; the clock never moved; left out as a false source after the hold. This is the case that moved the clock by 0.8 s before the hold-back existed |
| Listener killed | Started again by procd |
| `gps` last in the list | The first server is followed |
| `gps` alone, no servers, clock 5 s wrong | Readings held for five minutes, then passed; chronyd stepped the clock by 5.005 s |
| "Provide NTP server" off | Port 123 closed |
| `gps` listed, chronyd not installed | ntpd runs with the servers and is never given the word; one line in the log says why |
| `gps` taken out again | ntpd again within 3 s; chronyd, the listener and the helper gone |
| The chrony package's own service switched on again (as an upgrade of the package can do) | At the next start of the time service it is stopped and switched off, with a line in the log: one daemon, ours |
| `gps_nmea_port` empty, set, set to something that is not a number | The listener is told of a port only in the second case |

What the test cannot show: the real receiver. The stand-in is steadier than a modem and never loses the sky.

## On the unit (since 2026-12-26)

Switched on with `gps` first and the four default pool names after it, "Provide NTP server" on:

| Measured | Result |
|---|---|
| Switching on with the receiver warm | chronyd chose GPS 49 s after the time service restarted; the servers kept the time until then |
| A restart of the whole router, receiver cold | Internet servers within seconds of the cellular link, GPS chosen 3 min 25 s after the start and kept since. One reading was held back by the 0.2 s rule on the way |
| What the router tells its clients | Stratum 1, reference `GPS` |
| GPS against the router's clock, once settled | 0.2 to 0.3 ms, with a stated error of 0.1 to 0.2 ms |
| The four internet servers, as chronyd sees them beside GPS | 0.06 to 30 ms away, each with a stated error of 36 to 89 ms: over a cellular link they cannot say more than that |
| A Windows client on the LAN asking the router | An answer at once; 33 to 36 ms between its own clock and the router's, which measures that client's clock |
| Listeners on the receiver | One, the feeder. The GPS page reads the feeder's status file and starts none |

Not yet known: how it holds over days, through a loss of the sky, and through the receiver starting itself anew.
The log line to look for is `Selected source`: each change between GPS and a server is one line.

## NMEA for other programs (runs on the unit since 2026-12-26)

Programs that want a GNSS receiver want NMEA sentences. `fx-loc` sends them, one UDP datagram per sentence, to
a port on the router's own loopback address:

- `FXLOC_NMEA_UDP=PORT` in the environment of any listening mode, or
- `option gps_nmea_port 'PORT'` beside the NTP candidates when GPS is a time source (the one listener then
  does both, since only one may run). The GPS page sets it (a blank and Save), and so does
  `fx-gps nmea PORT` or `fx-gps nmea off` in a shell: a port from 1024 to 65535, anything else is refused
  and nothing is stored. The time service is reloaded, which starts only the listener again; the time daemon
  keeps running with GPS chosen.

`gpsd` reads that as `udp://127.0.0.1:PORT`. Nothing is sent unless the port is set, and never off the router:
the sentences say where it is.

**This modem makes no NMEA.** It grants the registration for NMEA reports (the mask comes back as asked) and
then sends none, and it answers the question for its sentence types (LOC message 0x003F) with error 94, not
supported. On modems of this generation the sentences are made on the application processor, by vendor
software this port does not carry. So `fx-loc` makes them itself, in `src/tools/fxnmea.h`, from the position
report and the satellite list it already reads, once a second:

| Sentence | From |
|---|---|
| `GNGGA` | Time, position, satellites in use, HDOP, height above sea level, and the geoid's height as the difference of the report's two heights |
| `GNRMC` | Time and date, valid or not, position, speed in knots, course when the modem gives one (it gives none standing still) |
| `GNGSA` | One per satellite system in use: up to 12 satellites and the three DOPs, with the NMEA 4.10 system number |
| `GPGSV`, `GLGSV`, `GAGSV`, `GBGSV` | The satellites heard, four to a sentence: number, elevation, azimuth, signal |

A modem that does make its own sentences is handed on as it speaks instead (both the short text field, TLV
0x01, and the long one newer modems use, TLV 0x10, possibly several sentences in one report), and then none
are made here.

Satellite numbers are the part that needs care. The list of satellites in use counts all systems in one row
(GLONASS from 65, QZSS from 193, BeiDou from 201, Galileo from 301). The list of satellites heard does the same
for BeiDou and Galileo on this modem but numbers GLONASS by slot from 1. Both are brought to NMEA's numbers
(GPS 1 to 32, SBAS 33 to 64, GLONASS 65 to 96, Galileo and BeiDou from 1 under their own talkers) and compared
there system by system; before that, GPS 11 in use would also have marked GLONASS slot 11 as in use. QZSS goes
out with GPS as 193 to 202, the older convention: gpsd 3.25 drops QZSS sent under its own talker `GQ`.

Tests:

| Test | Result |
|---|---|
| `timelab/nmeagen.c` + `nmeagen.py`: seven made-up reports (a fix, minutes that would round to 60.00000, the equator, no fix, no time, a latitude that cannot be, more satellites than any sentence holds), every sentence checked for checksum, length, field count, and the figures read back | All pass, under a memory checker |
| `timelab/nmeatest.c`: made-up modem reports through `fx-loc`'s own handler, and the hand-on of a modem's own sentences | All pass |
| `timelab/gpsdtest.sh`: gpsd 3.25 fed the sentences over UDP, its JSON read back | Position, height, time, speed, mode, HDOP, 27 satellites in 6 systems and the 11 in use, all as put in |
| On the unit, 12 s captured on loopback | 132 sentences (11 a second: GGA, RMC, 4 GSA, 5 or 6 GSV), every checksum right, the longest 75 characters, a position in every GGA, time stepping by exactly 1.00 s, 7 satellites in use across four systems |

Not done: gpsd itself on the router, and a pseudo-terminal for programs that want a serial port (OpenWrt's
`ugps`). The generator knows nothing of the modem and could serve any receiver that reports in another form.

## Using it

```
fx-loc probe            # which report kinds the modem allows this client
fx-loc lock             # whether positioning is locked in the modem
fx-loc watch 180        # a session; prints satellites and time, never the position itself
fx-loc clock 120        # receiver time against the router's clock
fx-gps listen | long | stop | look     # what the LuCI page calls (3 or 15 minute sessions)
fx-gps nmea 10110 | off                # NMEA sentences for other programs, when GPS is a time source
```

`fx-loc watch` never prints latitude and longitude; it only says that a position is present. `fx-loc status`
writes them to a file that only root can read, for the router's own GPS page. The file is in RAM and is gone
at a restart.

The receiver is off unless a session is running. Nothing listens by default; where `gps` is among the time
candidates, one listener runs all the time and feeds the time daemon (above).

The LuCI page is described in `docs/luci-pages.md`.
