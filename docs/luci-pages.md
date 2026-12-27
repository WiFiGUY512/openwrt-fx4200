# LuCI pages

Three pages are added under **Status** in LuCI, and a block on LuCI's own overview. All are plain client-side
views that call a script on the router through LuCI's file-exec permission. None needs the internet, and none
needs any manager.

| Page | View | Script it calls | ACL file |
|---|---|---|---|
| Status > Cellular | `www/luci-static/resources/view/fx/cellular.js` with `radio.js` | `/usr/sbin/fx-control`, `/usr/sbin/fx-radio` | `luci-app-fx.json`, `luci-app-fx-radio.json` |
| Status > GPS | `www/luci-static/resources/view/fx/gps.js` | `/usr/sbin/fx-gps` (which runs `fx-loc`) | `luci-app-fx-gps.json` |
| Status > Messages | `www/luci-static/resources/view/fx/sms.js` | `/usr/sbin/fx-sms show`, `/usr/sbin/fx-sms send` | `luci-app-fx-sms.json` |
| Status > Cellular, section "Bands" | `www/luci-static/resources/view/fx/bands.js` | `/usr/sbin/fx-band show`, `/usr/sbin/fx-band start` | `luci-app-fx-bands.json` |
| Status > Cellular, table under "Bands" | `www/luci-static/resources/view/fx/speed.js` | `/usr/sbin/fx-speed show`, `/usr/sbin/fx-speed start` | `luci-app-fx-speed.json` |
| System > Support file | `www/luci-static/resources/view/fx/report.js` | `/usr/sbin/fx-report state`, `start`, `clean` | `luci-app-fx-report.json` |
| Status > Overview, block "Cellular and GPS" | `www/luci-static/resources/view/status/include/12_cellular.js` | the tools above, each asked for its short answer | the files above |

`view/fx/dom.js` is what every one of them builds its page with (see "Text stays text" below), `bands.js`,
`usage.js` and `sighist.js` are the Cellular page's blocks for the band choice, the data used and the signal
history.

All under `src/files/`. They are loose files in the image overlay today, not a `luci-app-*` package.

## Cellular

The purpose: say how the connection does, why it does not, and offer the few things a person can do about it
with nobody else to ask.

### Connection

One plain state line, from files and netifd alone, so it answers even when the modem is dead:

- No cellular connection is set up
- Connecting (with the step it is on)
- Connected, not tested yet / testing the internet
- Internet works over cellular
- Connected, but the internet does not work (with the reason)
- Not connected (with the reason in words, the error word, the time of the last try and of the next one)

### Buttons

| Button | What it does |
|---|---|
| Try again now | Starts the connection again without waiting for the next automatic try. Asks first if it is connected |
| Test the internet | Sends real traffic over cellular alone and gives the verdict |
| Restart the modem | Restarts the modem processor, not the router. The page says "about a minute": the link itself is down for about 15 seconds (`docs/cellular.md`), the rest is the reconnect and the internet test. Wi-Fi and the LAN ports carry on |

Each action runs as a job on the router; the page polls for its result. Only one job of a kind runs at a time.

### SIM and signal

Asked of the modem itself (so it can take some seconds): the path to the modem, SIM state, carrier, network
type, signal.

### Carriers and cell

The block `radio.js` draws from `fx-radio`, refreshed every 3 seconds:

- **Each carrier the modem uses**: band, channel, the frequency at the middle of the channel, width, and how
  well it is heard (RSRP, RSRQ, SNR) with a good / fair / weak colour and the range seen lately.
- **Network and tracking area**, with a short mouseover that says what a tracking area is.
- **Tower and sector**: the cell identity split into the tower's number and the cell on it (see
  `docs/cellular.md` for how the split is chosen).
- **Other 5G channels the modem lists** (from the undocumented message; channel numbers only).
- **Signal history** (`sighist.js`, from `fx-signal`): RSRP and SINR as two charts over the last 3 hours, the
  last 24 hours (a reading a minute) or the last 31 days (an hour each: the average as a line, lowest to highest
  as a band behind it). Faint zones show what counts as good, fair and weak; a minute in which the modem had no
  carrier is a red mark on the floor of the chart, and a stretch without readings is a break in the line. One
  sentence above sums up what is shown (average, range, bands, minutes without a carrier); moving over a chart
  gives the single reading. The minutes are kept in memory and are gone at a restart; the hours are one short
  line each on flash. Nothing of the cell, tower or area is kept in either.
- **Other cells heard**, where the modem reports any.
- **Traffic now** and since the router started, from the kernel's counters.
- **Heat**: the hottest of the modem's sensors, of its radio parts and of the power amplifier.
- **Modem**: model, firmware, and the modem's number (IMEI).

Nothing in this block changes the connection.

Privacy note: this block shows the IMEI, the cell identity and the tracking area to anyone logged in to LuCI.
A screenshot of it identifies the unit and roughly where it is. `fx-radio` prints the IMEI only when asked
for the `identity` block.

### Bands

The block `bands.js`: a tick box for every band the modem can use, the band in use and the bands of joined
carriers in bold, and buttons to
allow only the ticked ones, everything, or what the router had when it was found. It asks `fx-band show`
every 10 seconds, and every second while a change runs, and shows the tool's own words for how the change
goes ("Working: waiting for the network on the new choice (12 of 90 s)", "Last change: ...", or in red
"Not changed. ..."). The ticks a person has set stay while the page refreshes, and after a refusal. While a change is being
tried, the page's own "Restart the modem" and "Try again now" are refused with a note. What
the change does, and why it is tried before it is kept, is in `bands.md`.

### Data used

The block `usage.js` draws from `fx-usage`, refreshed every 30 seconds:

- **Today**, down and up.
- **This plan month**, from the day of the month the plan starts on, against the plan's allowance when one is
  set (a bar that turns amber at 80 % and red at 100 %), and where the month would end at the same daily rate.
- **The plan month before.**
- **The last 14 days** as bars on one scale.
- The two settings: the day the plan's month starts on, and the allowance in GB. Nothing acts on the
  allowance; it is for the bar.

`fx-usage` is a small keeper started at boot. Every 5 minutes it reads the kernel's byte counters of the
cellular device and adds the step since its last reading to the running day; a counter lower than before (the
modem or the router restarted) counts whole. The day's line goes to flash once an hour and when the keeper
stops, so a sudden loss of power costs at most an hour of the count. It is the router's own count of
everything on the cellular device, its own traffic included, and not the carrier's bill. The page says from
which day it has counted, so a first month is not taken for a whole one. `fx-usage brief` gives the same in
one line (today's bytes, the plan month's, the allowance or a dash) for the front screen's Data page.

### History

What happened, with times: the last 200 lines of the on-flash history that the retry service keeps (it
survives a restart). A short and a long view.

## GPS

The purpose: show what the modem's GNSS receiver hears and what it makes of it.

- The receiver is off until asked. Buttons: **Listen for 3 minutes**, **Listen for 15 minutes**, and a button
  that turns the receiver off now. The cellular connection is not touched.
- **State**: listening (with the time left), or when it last listened.
- **Position**: north and east in degrees with how far off it may be, height, and the spread of the satellites
  (dilution of precision). Empty until there is a fix.
- **First fix**: how long the first position took.
- **Time**: the receiver's time, where it came from (satellites, the cellular network, the modem's own clock),
  how sure the receiver is, and the difference to the router's clock.
- **Router's time is kept**: by internet time servers only, or following GPS, with the offset (when GPS is a
  time source the page says the receiver listens all the time, and the listen buttons step aside). When the
  receiver's readings are being held back because they are far from the router's clock, the row says so, with
  how far and for how long.
- **Satellites**: a sky plot and a table with system, satellite number, signal in dB-Hz with a colour, height
  above the horizon, direction from north clockwise, and its state (heard, followed, in use).
- **NMEA for other programs**: off, or the port and how many sentences have gone out and who makes them (this
  router, since this modem makes none). The line below the table sets it: a UDP port from 1024 to 65535 on the
  router itself, or empty for off (the access file lists the command among what a login may change). Saving
  runs `fx-gps nmea PORT` or `fx-gps nmea off`, which stores `system.ntp.gps_nmea_port` and reloads the time
  service; of its parts only the listener starts again, the time daemon keeps running and keeps GPS chosen
  (seen on the unit: same chronyd process before and after, no new source selection in the log).

`fx-loc status` writes what the page reads to a file in RAM that only root can read. The position is on the
page and in that file, never in the system log.

## Messages

Written 2026-12-26 and installed on the unit the same night. The reader ran against the real modem; the page
was tested only against made-up messages (also in a real LuCI, see "Checking the pages" below), and no text has
been sent from the unit yet.

The text messages the SIM and the modem hold: when, from whom, the text, and whether it was read. A long
message arrives in parts; the page puts them together and marks a part that is not there. Not-read messages
are bold. Reading changes nothing on the SIM, and a message's text is shown as text whatever it contains.

`fx-sms` talks to the modem's message service (QMI WMS, service 5) with two requests: list messages (0x0031,
per storage and kind) and raw read (0x0022). The stored bytes are the service centre's address followed by the
message as the network sent it, which the tool decodes itself. On the unit it read and decoded all 23 messages
on the test SIM, and the counts before and after were the same.

Sending: a number, a text, and a line that says how many messages the text will take and how many characters
are left (160 plain characters or 70 others in one message; 153 or 67 in each part of a longer one, six parts
at most). The page asks once more before it sends. `fx-sms send` builds the message itself and hands it to the
modem with one request (raw send, 0x0020); what the modem or the network answers is shown in words with the
error numbers. `fx-sms encode` prints what would be sent without sending, and the tests read that back with the
decoder (`src/tools/tests/smstest.py`).

Not there: deleting, marking as read, and telling a manager when a message arrives.

## Support file

System > Support file (`report.js`). One button makes the file, a link downloads it (through LuCI's own
file read, as a blob), and the page says how large it is, how many files it holds and whether it is sealed.
The work runs apart from the page (`fx-report start`, then `fx-report state` once a second), so a slow
command on the router cannot hang the browser. `support-file.md` has the rest, also how the password gets
from the page to the command without ever being an argument.

## The overview's block

`view/status/include/12_cellular.js` adds a block "Cellular and GPS" to LuCI's own overview page, four or five
lines, each from the tool its page uses:

- **Connection**: the same headline as the Cellular page, in one line.
- **Signal**: carrier, technology, band and width, RSRP and SINR in the same colours, and how many more
  carriers are joined.
- **Data used**: today and this plan month; against an allowance it turns to a warning from 80 % and says
  "over the allowance" from 100 %, in the Cellular page's colours.
- **Clock kept by**: GPS with the clock's error and the stratum served, or internet time servers.
- **Text messages**: only when one has not been read.

A line whose tool does not answer is left out. The overview asks every few seconds; the modem is asked for the
signal at most every 15 seconds and for messages once a minute.

## Text stays text

Much of what these pages show comes from outside the router: a text message and its sender, the name the
network gives itself, a band name, what a tool says when it fails. None of it may ever be read as HTML by the
browser of whoever is logged in to the router.

LuCI's own `E()` is easy to get wrong here, in two ways that both happened in this port:

- A list of children is taken as it is. An element is added, everything else becomes text, so a list inside
  the list prints as `[object HTMLSpanElement], ...` and an empty place prints as `null`. The overview block's
  first line did exactly that on its first night, and the test pages did not show it, because their stand-in
  for `E()` was kinder than the real one.
- A lone child that is not a list and not an element is set as HTML. `E('td', {}, text)` with a text from a
  message is a way in.

So every page here builds through `view/fx/dom.js`: `dom.E(tag, attrs, children)` and
`dom.fill(node, children)` make one flat list of the children first (lists may nest, empty places are left
out, text stays text) and hand LuCI only that. The one place that writes HTML is the signal history's charts
(SVG as a string); every value that goes into it is a number it formatted itself or is escaped.

## Checking the pages

Three checks, each for what the one before cannot see:

1. **Each page alone in a browser** with a stand-in for LuCI and made-up answers: every state a page can be
   in (no carrier, no fix, tool fails, login gone, empty, one reading), quickly. The stand-in's `E()` must
   behave exactly as LuCI's does, list handling and HTML included; ours did not at first. These test pages
   are not in this repository (each holds a copy of the page it tests); the two checks below can be repeated
   from here.
2. **`src/tools/lucilab/audit.py`** lists every `E(...)` in the page files whose children are neither a list
   nor a plain string, for a person to look at. With `dom.js` in place the list is a reminder, not an alarm.
3. **A real LuCI** (`src/tools/lucilab/run.sh`): a plain OpenWrt 23.05.4 under QEMU gets the page, menu and
   access files as they are, the port's shell tools as they are (`fx-usage`, `fx-signal`, `fx-gps`) and
   stand-ins for the tools that need the modem, which answer with made-up figures from
   `src/tools/lucilab/fixtures/`. It seeds 40 days of data use, a day of signal minutes and a month of signal
   hours, and serves LuCI at `http://127.0.0.1:8088`. This is where the menu entries, the access files and the
   real `E()` are tested. `push.sh` copies the pages in again after a change; `push.sh hostile` makes every
   text from outside carry markup (`<img src=x onerror=...><b>B</b>`), and the check is that no `img` and no
   `b` element appears on any page and the markup is read on the screen as text. All pages passed on
   2026-12-26: overview, Cellular with its history lines, GPS, Messages.

   The same run was repeated on two newer LuCI versions, since the port's own move to a newer OpenWrt is
   planned and LuCI's client side changes between releases:

   | Base image | How | Result (2026-12-26) |
   |---|---|---|
   | OpenWrt 23.05.4 | `run.sh` | All pages render; hostile texts stay text |
   | OpenWrt 24.10.8 | `get24.sh`, then `BASE=... run.sh` | The same |
   | Development snapshot r39764 (LuCI master 26.359, apk) | `getmain.sh` | The same |

   On each: the overview's block, Cellular with the history at 3 hours, 24 hours and 31 days and the data
   count, GPS with the NMEA setting saved (a port, off again, and a refused wrong port with its message),
   Messages. No "undefined", "NaN" or "[object" anywhere, and with the hostile figures no injected element.

   Two things the lab taught that are worth knowing before repeating it. A page that sits on "Loading view"
   for ever in an automated browser may only be hidden: LuCI's overview waits on animation frames, which a
   hidden tab does not get. And a time daemon that runs but has chosen no source reports stratum 0 with an
   empty name; the GPS page and the overview say "no source yet" for that (tested with a real chronyd without
   sources in the lab), where an earlier version wrote "Following the server (stratum 0)".

What none of them shows is the real modem's answers. For that, the router lists what its tools answer by key
name and type only (no values leave it) and that list is compared with the fixtures: same keys, same types.

What a logged-in person sees on the unit itself has not been looked at yet.

## A page that starts a long job

Two pages start work that outlasts a request: a band change (up to a few minutes) and the support file
(about 20 seconds). What was learned about doing that through rpcd's `file exec`:

- The command must come back at once and leave the work to a process of its own, with none of the pipes rpcd
  gave it still open, or rpcd waits for the work to end and the page's request runs into its limit.
- Coming back too early is a fault as well. When the starting half ended while the other half still held
  those pipes for a moment, about one call in ten never answered. `fx-band` now answers only once the other
  half has let go (`bands.md`); `fx-report` starts its work through `start-stop-daemon -b` and never showed
  the fault (40 starts).
- A page cannot hand a command an environment: rpcd refuses `fs.exec(cmd, args, env)` for a page's session.
  Arguments show in the process list. For a secret that leaves a file only root can read, written by the page
  and removed by the command as it reads it (`support-file.md`).
- An access rule such as `"/usr/sbin/fx-band start *"` covers every argument after it. The command, not the
  rule, must then refuse what makes no sense; `fx-band` checks every word and takes band numbers only.

## A changed page must reach the browser: `fx-pagestamp`

LuCI fetches every page file as `<file>.js?v=<tag>`. The tag is not a setting: `luci.js` reads it from its own
address in the header template (`/usr/share/ucode/luci/template/header.ut`), where the LuCI package's version
is written in at build time. uhttpd sends the files with a date and an ETag but no lifetime, so the browser
works one out from the file's age, about a tenth of it. A file dated at the image's build (here July 2024) is
then kept for months without a question to the router.

So a page file changed by hand, or by an image built with the same LuCI package, keeps its address, and a
browser that has seen the page before goes on showing its stored copy. That happened on this unit on
2026-12-26: the Cellular page's files were tonight's on the router, the tools answered, the login held the
rights, and the owner still saw the page of the day before.

`usr/sbin/fx-pagestamp` adds a part of its own to the tag (`<LuCI's version>_fx-<stamp>`) in that template.
`compose.sh` runs it on the image's root with the build time, and it is to be run on the router after any
change under `/www/luci-static`. It was tried in the lab's real LuCI 23.05.4 first (every page file and the
overview's boxes then came with the new tag) and then on the unit, where the login page and the page files
answer with it. A package upgrade of `luci-base` puts the plain header back: run it again after one.

## What is not there yet

- Packaging as `luci-app-*` with translations.
- A cell lock (the band choice is there), SIM slot choice, and APN editing on the page (the APN is set in
  `/etc/config/network` today).
- A page for the lights and the screen.
- A battery read-out.
