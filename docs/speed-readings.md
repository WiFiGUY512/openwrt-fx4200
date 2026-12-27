# Speed readings: what each band choice delivers

> **State, 2026-12-26.** The tool has taken readings on the unit in service, and the page's button was
> pressed there by the owner: the table, the progress line and the refusal text showed as built. The last
> full reading on the unit: 669 Mbit/s down, 56 Mbit/s up, 472 MB used, busiest core 88 %. The fall-back to a
> second download server is tested in the lab only: the first server was serving again by then.

The Bands section of Status > Cellular lets a person narrow the bands the modem may use. Whether a choice is
better can only be measured. The first change made on a real modem (`bands.md`) passed every check the tool
had, registered and carrying traffic, and still made the connection smaller. So the page keeps a table of
what each choice delivered at this spot, and a button that takes a reading.

## What a person sees

Under the band boxes: one row for every band choice a reading was taken with, the choice in force first and
in bold.

| Column | What it holds |
|---|---|
| Bands allowed | The choice in words, by how it differs from the lists the router was found with: "As this router was found", "5G only n41", "5G without n25, n26" |
| Carriers under load | The serving band and width, and the bands of the further carriers the modem listed while data flowed |
| Signal | RSRP and SINR of the serving carrier just before the reading |
| Down, Up | Mbit/s: the average of the readings of that choice, and their span when there are several |
| Readings | How many, and how long ago the last one was |

**Measure the speed now** asks first, says how much plan data the last reading used, and then shows how far
it is. While a reading runs the band buttons refuse, and while a band change is tried the reading refuses.
Nothing measures by itself: a reading costs plan data.

A star beside a download speed says that the router's own processor was the limit in a reading of that row.

## How it measures

`/usr/sbin/fx-speed` (a shell script, `src/files/usr/sbin/fx-speed`):

1. Reads the allowed band lists (`fx-band show`) and the signal (`fx-radio json`).
2. Starts six downloads at once with `uclient-fetch`, each asking the server again and again. A stream that
   is refused goes on to the next address in the list at once.
3. Reads the cellular device's own byte count each second. The first two seconds are left out (the ramp);
   the speed is the bytes of the rest over its time. The household's own traffic in those seconds counts
   too: it went over the link as well.
4. Two seconds in, reads the carriers again. A modem joins more carriers under load than at rest, so this
   is the list that says what the choice really used.
5. Does the same for the upload, posting an 8 MB file of random bytes again and again.
6. Adds one line to `/etc/fx/speed-history` (flash, the newest 200): the time, the three band lists, the
   serving band and width, RSRP, RSRQ, SINR, the frequencies of the further carriers, both speeds, the MB
   used, how busy the busiest core was, the number of streams, the server that delivered the download. Every field is `name=value`, so more can be
   added without breaking a reader. Nothing in it says where the router is: no cell, no tower, no area.

Five seconds each way by default. `fx-speed run down=8 up=0 mb=200 streams=4` changes that for one reading;
`/etc/fx/speed.conf` holds other defaults and the two addresses (`DOWN_URL`, `UP_URL`).

For the page it runs as a job, started as the support file is (`start-stop-daemon -b`, see
`luci-pages.md`, "A page that starts a long job"): `fx-speed start` answers at once, `fx-speed show` gives
the job's state and the history as JSON.

## What a reading costs

Plan data, and more of it the faster the link: at 580 Mbit/s the five seconds of download were 363 MB. The
upload adds little. `mb=` (500 by default) ends the download early, checked once a second.

## The server

`DOWN_URL` and `UP_URL` may each hold several addresses. By default the download asks Cloudflare's public
speed-test address first and then two of a hoster's public 1 GB test files; the upload posts to Cloudflare's.
All over plain `http`: with `https` the router's processor would be the limit long before the link. What was
found on 2026-12-26:

- Cloudflare refuses a request for 100 MB (HTTP 403) and serves 50 MB. Hence 50 MB pieces there.
- After about 1.3 GB in half an hour from one address it answered HTTP 429 to 50 MB requests, and still did
  50 minutes later, while 1 MB requests and uploads went on working. 70 minutes after the last large request
  it served again. So it meters volume, and a handful of
  readings on a fast link use the allowance up. Hence the second and third address.
- The hoster's 1 GB file was fetched whole by one stream at about 190 Mbit/s (before the steering fix
  below). Six streams at once on it have not been tried on the unit.
- Readings from different servers are not strictly comparable, which is why a line says which one delivered.

Any web server with a large file, and one that takes a POST, will do; set them in `/etc/fx/speed.conf`.

## A refused download must not look like a slow one

The speed is counted on the device, so the household's own traffic passes for a reading when the server
refuses every stream. The first press of the button on the unit recorded "1.1 Mbit/s down" that way (the
upload beside it, 55 Mbit/s, was real). Now every stream notes whether its last try ended with a fault;
`uclient-fetch` exits with 0 after an HTTP error, so its words are read, not its exit code. When all streams
failed, no reading is taken and the server's answer is shown. The false figure was taken out of the unit's
history by hand; its upload figure stays.

## The router was its own limit, and a fault that showed

The first readings said 290 to 330 Mbit/s, on a link that a wired computer had measured at 760. One core was
at 82 % in softirq and the other three nearly idle: core 0 took every cellular packet.

`fx-tune` had meant to spread that work (receive packet steering, `rps_cpus`) over all cores, and did for
every device that exists at start-up. The cellular data device `rmnet_data0` does not: `fx-datapath` makes it
later, when the data path to the modem is opened. So its `rps_cpus` stayed 0.

With `rps_cpus` set to `e` (the three other cores; core 0 keeps the modem's interrupt and the unpacking) the
same reading gave 579 Mbit/s, without a dropped packet. `etc/hotplug.d/net/20-fx-rps` now sets it when the
device appears. **Not seen yet:** that rule acting at a real start-up (it was run by hand with the event's
variables; the device has not been made anew since).

At 579 Mbit/s the busiest core was still at 89 %, so the router remains the limit for a download that ends
on the router itself. Traffic that is only passed on to a computer behind it costs less per packet. That is
why the table stars such readings, and why readings compare well with each other but are not the link's
true top speed. Whether the steering also raises what computers behind the router get was not measured.

## A download that nobody stops

`uclient-fetch` does not end when the program reading its output goes away, and it does not end when the
shell that started it is killed. While this tool was being tried by hand, two 1 GB test files and parts of
others were fetched to the end that way: about 3.5 GB of plan data for nothing.

The tool therefore never pipes a download anywhere. It keeps every stream's process number and ends each by
name, and each reading has a guard of its own that ends the streams a few seconds after the time is over even
if the tool itself was killed (tested with `kill -9` and with a hangup in the lab: no stream left after 12
seconds and 3 seconds).

## Testing without a modem

The LuCI lab (`src/tools/lucilab/`) runs the real script over the lab router's loopback device against its
own web server: a 24 MB file to download and a small CGI as the upload's target. Checked there: a reading, a
reading ended by the data limit, a server that is not there (exit 4 with the server's words), a server that
refuses every download while other traffic flows on the device (no reading), a first address that refuses
and a second that delivers, wrong arguments, the job with its steps, a second start while one runs ("already
going"), the JSON, the page with three choices in the table, the hold on band changes during a reading, and
the two kills above.

The lab's upload target is a weak stand-in: uhttpd ends the connection on a post of 1 MB and more to a CGI,
so in the lab the upload shows the "refused" path and no figure. A real upload figure exists from the unit
only.

## Not known yet

- The fall-back servers with six streams on a real unit, and how their readings compare with the first
  server's.
- What any choice other than "as found" delivers here: no reading was taken during the n41 hold.
- What the first server's allowance is (it refused for between 50 and 70 minutes once).
- Whether a reading from a wired computer should be entered by hand beside the router's own, for links
  faster than the router can end on itself.
