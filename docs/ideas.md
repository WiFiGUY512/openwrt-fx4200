# Ideas: features that could put this unit ahead of the router it replaced

The port was built to replace a Teltonika RUTM50 as a house gateway, so that router is the yardstick. This page
separates what the FX4200 already does from what it could do with more work. Nothing here is a promise, the
comparison is with one RUTM50 in one house, and what a RUTM50 can do in general was not studied.

## Already there

What the unit does today under this port. The right-hand column only says something where the notes hold a
fact about the RUTM50 it replaced.

| Point | FX4200 with this port | Noted about the RUTM50 in the same house |
|---|---|---|
| Wired uplink | Two 2.5G jacks; 2.35 Gbit/s measured | |
| Wi-Fi | Wi-Fi 7, two radios, open driver; about 480 to 550 Mbit/s at 40 MHz; over 1 Gbit/s at 160 MHz was measured on Qualcomm's stack | |
| Cellular speed | 354 Mbit/s down at RSRP -84 dBm | About 270 Mbit/s at RSRP -80 dBm, measured through the house network, so not like for like |
| Start-up | Internet 89 seconds after power-on | The owner found the FX4200 boots much faster |
| Power cut | Internal battery | |
| Front screen | Status pages on the unit itself | |
| Second system on flash | A/B slots with the boot loader's own fallback | |
| Saying why | Every cellular failure is named in words on a local page, with the next retry time and a history that survives a restart | |
| Radio detail | Tower and sector split, every carrier in use, the modem's undocumented channel list | |
| Band choice | The owner picks the bands the modem may use, on a page; a wrong pick comes back by itself. Stock offers none | |
| Support file | Readable by its owner, identities hidden, password optional and the owner's own | |
| Largest IPv4 packet that passes | 1400 bytes | About 1408 bytes: the limit is the carrier's, both need a clamp |

## Within reach (the pieces exist)

1. **A time server for the network from GNSS.** Done, and switched on on the unit since 2026-12-26: the
   receiver's time is steady to well under a millisecond through the QMI path, chrony follows it and the
   gateway serves time at stratum 1 with the internet servers as the fallback (`docs/gps-and-time.md`). What
   is left is the long run: days, a lost sky, a receiver that starts itself anew. The RUTM50's own GPS time
   sync left its clock several seconds wrong in this house and had to be switched off, so this is a real
   gain.
2. **Assisted GNSS.** Inject predicted orbits so that a fix takes seconds instead of ten minutes indoors. Then
   position-stamped signal surveys become practical.
3. **Battery awareness.** The microcontroller reports charge, charger state and the USB power contract. On
   mains loss the router could say so (screen, lights, a message to a manager), shed Wi-Fi load, and shut down
   cleanly before the battery is empty. A UPS for the gateway with no extra hardware.
   How to build it: `fx-battery` asks the microcontroller over the same serial port that the lights are set
   through (`fx-led`). Two programs on that port at once can mix their bytes, and the port also takes reset,
   power-off and firmware-upgrade commands, on a unit without a power button. So the lights' service should be
   the only one that opens the port: it asks for the battery state between its own commands and writes it to
   a file, and the page, the screen and everything else read the file. Not built; it wants someone at the
   unit when it first runs.
4. **The screen as a field tool.** Signal bars with RSRP and band for antenna aiming, the reason for a failed
   connection, the LAN address, a QR code for the Wi-Fi network (the panel is only 32 pixels high, so that one
   needs a test).
5. **Carrier fail-over between the two SIM slots.** Slot switching works over QMI; the retry service already
   knows why a SIM was refused. A rule "after N refusals or M minutes without internet, try the other slot" is
   a small step.
6. **Dual SIM dual standby.** The modem firmware is a multi-SIM build with the feature switched off. Whether
   switching it on works on this hardware is unknown, and it means a write to the modem's settings store.
7. **Band and cell locking from LuCI**, with the page showing what each band delivers at this spot. Band
   choice and the table of speed readings per choice are there (`bands.md`, `speed-readings.md`); cell
   locking is not.
   *The band half is built (2026-12-26): tick boxes on the Cellular page, a change tried before it is kept;
   `bands.md`. Two changes were made on the unit in service (5G held on n41, and back: no drop at all, but the hold cost a joined n25 carrier). Still open:
   locking to one cell, and a table of what each band gave at this spot (the signal history could feed it).*
8. **A proper MTU story.** The port knows the real limits of the carrier path. It could advertise them (router
   advertisement MTU, DHCP option) so that non-TCP traffic fits too, not only clamp TCP.
9. **OSPF-aware fail-over.** Already there: the default route is announced only while the router has a way
   out. Add a second FX4200 or a wired WAN and the core picks the live one without scripts.
10. **External antenna check.** Record the signal figures with the slide switch on and off and show the
    difference, so that an owner can tell whether external antennas help at their spot.

11. **Text messages, the rest.** Reading is built and sending is written (`fx-sms` and Status > Messages).
    "Tell a manager when one arrives", and a text from the router itself when the internet is down, would replace a feature people buy cellular routers for: an alert that
    still gets out when the internet is down, since the SIM keeps its signalling.
12. **Smart queueing on the cellular link.** The vendor kernel has `fq_codel`, HTB and the ingress pieces
    built in, so OpenWrt's SQM scripts can shape below the carrier's rate and take the loaded delay away
    (measured: median 55 to 64 ms and worst 160 to 500 ms under load against 35 ms idle, all of it queued
    beyond the router, `docs/open-questions.md`). A shaper that follows the signal would be the real thing. No CAKE in this kernel; that comes with the native one.
13. **Position and time for other programs.** NMEA sentences on a local port for `gpsd`, so that anything
    that already speaks NMEA gets the receiver without knowing about QMI. Done for UDP: the modem makes no
    NMEA, so `fx-loc` makes it (`docs/gps-and-time.md`). A pseudo-terminal for OpenWrt's `ugps` is the next
    step, and with it `ubus call gps info` for everything on OpenWrt that asks where it is.

## With real work

14. **Hardware-accelerated routing through the IPA.** The packet engine is on the board and loaded. Qualcomm's
    stack uses it for routed and Wi-Fi traffic; the port uses it only as the modem's data pipe. On mainline
    this depends on the IPA 6.0 work in `native/`.
15. **QMAPv5 with checksum offload and larger aggregation**, as stock uses, for more cellular throughput per
    CPU cycle.
16. **MLO across the two radios**, 160 MHz on the open driver, and DFS at 160 MHz.
17. **A native OpenWrt target** (`docs/upstream-plan.md`). The gain over any vendor firmware: current kernels,
    package feeds, and no dependence on one vendor's update schedule.
18. **LED and screen kernel drivers**, so that standard OpenWrt LED triggers and a frame buffer console work.
19. **A modem signalling trace on demand.** DIAG works from the router itself, so "record what the network said
    when it refused us" could be a button on the Cellular page.
20. **USB host mode**, once the USB-C controller has a driver: a second modem, storage, or a serial console
    server.
21. **The stock firmware's Wi-Fi fast path, opened.** On Qualcomm's stack Wi-Fi frames bypass the CPU through
    the IPA. An open equivalent does not exist; it would need ath12k and IPA work upstream.

## From the vendor's own cloud manager

Inseego sells a cloud service for its routers, Inseego Connect. Its user guide (all 84 sections, read on
2026-12-26) describes what that service shows and does with a unit like this one. It is a guide to the cloud
service, not to the router: it leaves each model's own settings to the model's guide, which was not read
here; it has its own section below. The list is what is worth having on an OpenWrt unit without any cloud,
in our own words, with where this port stands. The numbers run on from the lists above.

| No. | What the cloud service offers | Where this port stands | What it would take |
|---|---|---|---|
| 22 | **A speed test run on the router**, with download, upload, delay and its variation, each result kept for 90 days with the connection it ran on, and a chart. Meant for finding the best spot for the unit | `fx-speed` exists as a bench tool and is not in the image; nothing is kept | A page that runs it, keeps the results, and says what a run costs: on this unit's link one run moves from 170 MB to about 1 GB, and an hourly test from another machine in the house used several GB a day before anyone noticed |
| 23 | **Data use per day, a running total with a forecast** to the end of the billing month, a billing day per carrier, cellular and wired counted apart | A count per day with an allowance and a month day (Status > Cellular); cellular only; no forecast | The forecast is arithmetic on the days already kept. The wired uplink needs a second counter |
| 24 | **Who used the data.** The service ranks routers; on one router the same question is about its clients | Not there. On 2026-12-26 it took an hour of sampling the connection table to find which house device moved the data | A per-client count by hour (`nlbwmon` does this on OpenWrt) and a "top users today" table beside the data count |
| 25 | **Alarms with rules**: no connection, data use over a limit (per unit, carrier, SIM, wired), a signal figure past a threshold, the unit leaving an area (geofence), a tunnel down, a switch between uplinks, a SIM chosen by itself, battery state. A priority, and a cap on alerts per unit per day | The Cellular page says why a connection failed; nothing is sent anywhere | A small rule file and a sender. This unit can do what the cloud cannot: send the alert **as a text message**, which still gets out when the internet is down (item 11) |
| 26 | **Webhooks** for alarms: an address, a secret, extra headers, a test button and a preview of what is sent, and the state of the last call | Not there | The second sender for item 25, for a home automation system or a notification service |
| 27 | **A geofence**: an alarm when the unit's position leaves an area | The position is known (Status > GPS) | One comparison in the alarm rules. For a unit that is meant to stay put it is a theft alarm |
| 28 | **Choosing the SIM by itself**, with the reasons shown | Slot switching works; no rule (item 5) | Item 5, plus the "why" on the page |
| 29 | **A console server**: a USB-C to serial cable from the router to another device's console port, opened from afar, with the line settings on a page | USB works as a device only; host mode has no driver here (item 20) | Host mode first. Then `ser2net` or a terminal page. For a gateway in a rack this reaches the switch's console over cellular when the network itself is down |
| 30 | **A diagnostics terminal that is not a shell**: ping, traceroute, name lookup, packet capture and the interface list, in sessions of 15 minutes, with the session's log and the capture to download | LuCI has ping, traceroute and name lookup. No capture page | A capture page with a limit in time and size and a file to download |
| 31 | **"Get device log"**: one button collects a log for support | Not there. A person reporting a fault has to know which commands to run | One command that collects the state files, the kernel log and the tool outputs into one file, **with identities, position and keys masked by default**. The vendor's is encrypted so that the owner cannot read it; ours should be plain text the owner reads before sending. **Built (2026-12-26):** `fx-report` and the page System > Support file; an optional password is the owner's own and opens with plain `openssl` (`support-file.md`) |
| 32 | **Charts of any measurement** over a chosen range: signal figures, data sent and received, battery voltage, temperature and level; average, lowest, highest or raw; 90 days kept; a file to download | Signal history for hours and a day (Status > Cellular) | Lowest and highest per hour beside the average, a longer keep on flash, a CSV download. Battery figures come with item 3 |
| 33 | **A timeline of online and offline** over 7 or 30 days | The connection history is kept as a list | Draw the list as a bar |
| 34 | **Connected devices** in one table and as a drawing: name, what they hang on, Wi-Fi, wire or USB, addresses, signal; **block and unblock** a Wi-Fi client with one click; a name of one's own for a client | LuCI shows leases and Wi-Fi stations on different pages; blocking is a setting, not a button | One page that joins them, with a block button that writes the access point's deny list |
| 35 | **Things done at a set time**: a restart, a settings change, an update, "now or later" on every action; updates only in a night window | Not there on the router | A restart at a set time is a cron line with a page. The rest belongs to a manager |
| 36 | **A login that may change only the Wi-Fi name and password** | LuCI has one all-powerful login | rpcd's access lists allow a second login limited to the wireless settings. Useful where the person who owns the router is not the person who uses it |
| 37 | **Notes on a unit**, shown in the list | Not there | A text field. Small, and people use it |

## From the router's own guide

Inseego's user guide for the FX4200 itself (113 sections on the web, the same text as the 134-page PDF of
May 2026, and the quick start guide) was read on 2026-12-26 for what its stock firmware does that this port
does not. Plain OpenWrt already covers much of it (port forwards, a DMZ host, address reservations, MAC
filters, any port as WAN or LAN, a guest network with isolation, a readable backup file), so those are left
out. What is left:

| No. | What the stock firmware does | Where this port stands | What it would take |
|---|---|---|---|
| 38 | **The display is a menu.** A short press goes to the next page, a press of three seconds enters a list of details or starts an action, with a 3-2-1 countdown. Details: address, band, signal in dBm, APN, wired address, Wi-Fi client count | Seven pages turn by themselves; the button switches the screen on and off | Telling a short press from a long one. Whether the key driver reports the release is not checked |
| 39 | **An alerts page on the display**: a count, and one line each: SIM not valid, no service, Wi-Fi off, data limit reached, low battery | The reason for a failed cellular connection is on a page; nothing collects the rest | One file of current alerts that the screen, LuCI and item 25 all read |
| 40 | **Off and on without a power button.** Off: a display entry, held. On: the display button | No way to switch off: `poweroff` restarts (`docs/hardware.md`) | Stock's "off" must be the microcontroller's power-off command, which this port has never sent. It needs someone at the unit, and a known way back on |
| 41 | **Battery modes.** At a chosen charge the unit drops what the owner ticked: guest Wi-Fi, a band, single jacks, the speed test. Fixed in stock: LAN jacks 3 and 4 go off at 40 % on battery, a clean shutdown starts at 5 %, updates wait. The page shows charge, a run-time estimate, temperature, voltage and current | Not built (item 3) | Item 3, with these thresholds as the model. Stock shows a current, so a reading exists that this port has not found |
| 42 | **Lights off**, and the display dark after 60 seconds | Lights always on; display dark after 10 minutes | A flag file the light service reads, and a setting for the time |
| 43 | **SIM choice with rules.** At power-on: test each SIM's speed and take the best, or the first above a minimum. In service: change SIM when the signal stays under a figure for so many seconds, or when a SIM's data allowance is used up (with a warning level before), and look every so many seconds whether to go back | Switching works; no rule (items 5 and 28) | The signal and allowance rules are cheap: both figures are already kept. A speed test of each SIM at every start costs data and time; leave it as a button |
| 44 | **Radio choices**: 4G only, 5G only or both; standalone 5G, non-standalone or both; roaming allowed or not; cellular data off; choose the network by hand after a scan | None of these on a page | Settings in the modem over QMI, so each is a write to the modem and wants care. "4G only" is the vendor's own cure for a unit at the edge of 5G cover that keeps changing over |
| 45 | **No band choice.** The vendor's answer to "can I pick a band" is no | Built; one change made on the unit in service (item 7, `bands.md`) | The page takes its choices from the modem itself, not from the guide: it reports eight LTE bands as usable that the stock list does not allow |
| 46 | **APN profiles**: several, in an order, chosen by the SIM's network code, with a login where a private network needs one | One `apn` option per interface | A small table "network code to APN" that the protocol handler looks up. Needed before item 5 can change carriers by itself |
| 47 | **A list of internet sessions**: start, length, bytes each way, addresses; a file to download | Connection history is kept as a list, without bytes | Write the counters at each end of a connection |
| 48 | **Uplink checks worth copying**: the test is a name lookup against up to three addresses, not a ping; after a fail, some retries at a shorter interval; going back to the first uplink needs the last two checks in a row to pass | The default route is announced only while the router has a way out (item 9) | The "two in a row" rule against flapping, in whatever watches the uplinks |
| 49 | **Rate limits per uplink**: a highest download and upload speed, with queueing | `fq_codel` everywhere, no limit (item 12) | OpenWrt's SQM scripts; the modules are in this kernel |
| 50 | **IP passthrough**: one device behind the router gets the carrier's own address, for using the unit as a modem for another router | Not there | Real work, and on a carrier that gives only IPv6 with translated IPv4 (as here) there is no public IPv4 to pass. Passing the IPv6 prefix on is the useful form |
| 51 | **VPN client**: OpenVPN from the provider's file, IPsec tunnels | Not installed, not tested | OpenWrt has both and WireGuard, but their kernel modules must be built for this kernel. On the native kernel they come with the feed |
| 52 | **Updates by themselves**: a check a day, installed between 2 and 4 in the night, about 18 minutes without service, held back on a low battery, with a history | No updates | The two slots are the better base: write the other slot, start it as a trial, keep it only if it comes up (`docs/boot-and-slots.md`). Needs images to be published somewhere first |
| 53 | **A speed test with a cap**: at most 20 runs in 30 minutes and 40 in 12 hours | See item 22 | Copy the cap. It is the vendor admitting what a run costs |
| 54 | **A name instead of an address**: the unit answers at a `.local` name | Only by address | The `umdns` package |
| 55 | **A restart every two weeks**, offered as a setting, Sunday 2 in the night | Not there, and not wanted as a default | A cron line for who wants it (item 35). A router that needs it has a leak to find |

Three things from the guide that are not features but help an owner:

- A modem that sees no network although it should: the vendor's cure is one start with another carrier's
  SIM, which makes the modem load its carrier settings anew. Not tried here.
- External antennas only help when each has at least 4 dBi after cable loss, and all four ports must be
  fitted. With three to five bars the vendor expects no gain. This fits what was measured here (item 10).
- An old Wi-Fi client that cannot join: 2.4 GHz set to 802.11n, WPA2 only, a password of at most 16
  characters. The same advice holds for this port.

What the two guides show that this port should **not** copy:

- A unit is added to the cloud by typing its admin password into the cloud. A manager should be joined with a
  key of its own, as OpenWrt managers do.
- A default admin password shared by a product family.
- A support log the owner cannot read.
- A "forgot password" page that shows the admin password after a security question.
- A backup file the owner cannot read or edit, and that only the same model takes back.
- Wi-Fi and admin passwords printed on the label as the defaults.
- Any of the above depending on a service outside the house.

## For a manager

The gateway speaks standard OpenWrt (netifd, UCI, ubus). A Wi-Fi manager that already runs OpenWrt access
points can take it as one more node and add what only a gateway has:

- ordered internet connections (primary and backup) with the reason for each state;
- cellular signal, carriers and tower beside the Wi-Fi view;
- battery and mains state as alerts;
- time quality of the GNSS clock.

The vendor's cloud service (the section above) adds a list of its own for a manager: one report from each
gateway on a schedule and on request (inventory, the uplink in use, cellular, Wi-Fi, tunnels, battery,
position); a map of the gateways; reports by e-mail on a schedule (data use, signal, alarm history,
inventory); every action as a job that can be scheduled, stopped and tried again, kept for 90 days; an audit
log per person; roles; keys for an API.

The owner's manager is Aeolus (open source). Its Internet tab was written against this port's `qrtr`
protocol handler.

## What a supported router still does better

To keep this honest:

- It is a product: an installer, updates, a warranty, documentation.
- It does not depend on a way in that the vendor can close, or on files copied out of its own stock firmware.
- Its firmware is complete. Here many things are untested (`docs/open-questions.md`).
- The FX4200 has been in service for days, not months.
