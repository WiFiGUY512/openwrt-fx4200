# The support file: `fx-report`

One file that tells a helper what state the router is in, made so that its owner can read every line of it
before it goes anywhere.

The stock firmware has a "get device log" button too. Its file is encrypted with a key the owner does not
have, so the owner cannot see what they are handing over. This port does the opposite on purpose:

- The file is a plain `.tar.gz` of text files. Nothing is sent anywhere; the command only reads.
- Identities, the position and every key are hidden before the file is written, and its `README.txt` says how
  many of each kind were hidden.
- A password is optional and is the owner's own. A sealed file is standard AES-256 that the `openssl` command
  on any computer opens. There is no key of ours in it and no way of ours around it.

## Using it

On the page **System > Support file**: one button makes the file, a link downloads it. Two optional fields
take a password (typed twice). The box "Hide what identifies this router, its SIM, its place and the devices on
the network" is ticked to begin with; with the tick taken out, and after a question, only keys and passwords
are hidden (the kind for your own record).

At a shell:

```
fx-report                     make it; prints where it is (/tmp/fx-report, the newest only is kept)
fx-report --full              hide only keys and passwords
fx-report -o FILE             write it there ("-" for standard output), keep nothing in /tmp
fx-report -p                  ask for a password and seal the file with it
fx-report -P FILE             the same, the password being FILE's first line
fx-report list                what goes in, and what never does
fx-report howto               how to open a sealed file on another computer
fx-report clean               remove the kept files
```

A password is never taken as an argument, where the process list would show it. `FXREPORT_PASS` in the
environment works too.

To open a sealed file (`.tar.gz.enc`):

```
openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -md sha256 -in fx-report-....tar.gz.enc -out fx-report.tar.gz
tar -xzf fx-report.tar.gz
```

A wrong password ends with "bad decrypt". A forgotten password cannot be recovered by anybody: make the file
again.

## What is in it

| Folder | Holds |
|---|---|
| `about/` | Board, release, kernel command line, uptime, which system slot runs |
| `system/` | Kernel log, system log, processes, memory, flash use, packages, services, heat, interrupts |
| `network/` | Addresses, routes, rules, neighbours, bridges, interface state, firewall rules, queues, OSPF |
| `wifi/` | Radios, stations per radio, the access point daemons' logs |
| `cell/` | The connection and why it failed, signal, carriers, signal and data history, the traffic check |
| `time/` | The time daemon's source and offsets, what the GPS receiver hears (not where it is) |
| `config/` | All settings (`uci show`), the port's own state files in `/etc/fx`, start-up logs |
| `README.txt` | What was asked, how each command ended, what was hidden |

On the unit it was written on: 67 files, about 56 kB, 16 to 17 seconds. Every command has a time limit, so a
tool that hangs costs its limit and is named in `README.txt`.

## What is hidden

Unless `--full` is given:

- hardware addresses: the maker's half stays, the rest becomes a number that is the same for the same device
  all through the file, so a helper can still follow one device;
- public IPv4 and IPv6 addresses, numbered likewise (private ranges stay);
- Wi-Fi network names, the network's own domain and the router's name;
- numbers of 14 digits and more (IMEI, IMSI, SIM number), phone numbers, the serial number;
- the position, and the cell, tower, sector and tracking area;
- DHCP clients' names, key fingerprints.

Always, also with `--full`: every key, password, passphrase, secret, token and PIN.

Never read at all: text messages, the password file, SSH and TLS key files, saved Wi-Fi keys.

The hiding works in two nets. The first knows the shapes (a setting whose name says "password", an address,
a long number). The second takes this router's own keys, Wi-Fi names, domain and name from its settings and
removes them word for word wherever the first missed them: in a log line, a process list, a JSON list that
runs over several lines. The second net is there because the first did miss things when it was first run on
a real router (a key in a multi-line list, network names in a daemon's log).

**Read the file before you send it.** The hiding was checked on one router, by counting what was left of
that router's own values (none). Your router may log something in a shape this one never did.

## A note for whoever builds the image

`fx-report` seals with the `openssl` command. On a native OpenWrt build that is the package `openssl-util`.
On the vendor-kernel build described in `building.md` it must not be installed the normal way: the image
keeps the stock firmware's `libcrypto` in `/usr/lib` for Qualcomm's programs, and the package would replace
it. There the command and its libraries are unpacked into `/opt/ossl` and called through
`/usr/sbin/fx-openssl` (the same arrangement as `/opt/qmi`). `fx-report` takes `fx-openssl` when it exists
and plain `openssl` otherwise. Without either, the page's password fields are off and name the missing package, and the
plain file still works.

## How the page hands over the password

LuCI's `fs.exec` can pass arguments but, for a page's session, no environment (rpcd refuses the call), and an
argument would show in the process list. So the page writes the password to `/var/run/fx-report/pass` (a
folder only root reads; the access file allows the page to write that one path and not to read it) and starts
`fx-report start sealed`. The command reads the file and removes it at once; started without the word
"sealed", it removes a left-over file unread.

## Checked

- Plain, `--full`, `-o -`, `-P`, sealed and opened again with the right password (68 entries), refused with a
  wrong one. The password was never in the process list.
- On the page in the LuCI lab (`src/tools/lucilab`): plain file, passwords that differ, sealed file opened
  with the typed password, the password file gone afterwards and not readable through the page's rights.
- What was left of the router's own values in a bundle, counted, never printed: keys, settings that look
  like secrets, the IMEI whole and in parts, position, cell values, public addresses, Wi-Fi names, domain,
  router name, hardware addresses, 14-digit runs, fingerprints. All zero.
- The masker alone against made-up lines of every class, on the router's own awk (BusyBox).
