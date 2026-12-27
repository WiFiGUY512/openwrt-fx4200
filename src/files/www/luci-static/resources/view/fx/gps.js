// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require view';
'require fs';
'require poll';
'require ui';
'require view.fx.dom as dom';

// The GPS page: where the modem's GPS receiver puts the router and how sure it is, the time it gives and how sure,
// and every satellite it hears. /usr/sbin/fx-gps reads a file that /usr/sbin/fx-loc keeps while it listens. The
// receiver is off until asked, and the internet connection is not touched.

var E = dom.E, fill = dom.fill;	// text stays text, lists may nest: see view/fx/dom.js
var GPS = '/usr/sbin/fx-gps';
var COLOR = { good: '#1a7f37', fair: '#9a6700', weak: '#c62828' };
var SNR = { from: 10, to: 50, fair: 25, good: 35 };
var LETTER = { 'GPS': 'G', 'GLONASS': 'R', 'Galileo': 'E', 'BeiDou': 'C', 'QZSS': 'J', 'SBAS': 'S', 'NavIC': 'I' };	// as satellite lists commonly letter them
var HELP = {
	snr: 'How strongly the satellite is heard. About 35 dB-Hz and above is good; outdoors with open sky 40 to 50. Below about 26 the receiver can follow a satellite but not read its orbit, which it needs for a position.',
	where: 'North and east in degrees. The figure after it is how far off it may be.',
	time: 'Coordinated universal time as the receiver has it, and how far off it may be.',
	clock: 'The router’s own clock against the receiver’s time as each report arrives. The report takes some thousandths of a second to arrive, so a few of those mean the clock is right.',
	dop: 'How well the satellites in use are spread over the sky: near 1 is ideal, above 5 poor.',
	used: 'Heard: a signal is there. Followed: the receiver keeps track of it. In use: it counts in the position.',
	nmea: 'Sentences in the NMEA 0183 form (GGA, RMC, GSA, GSV) once a second, for programs such as gpsd that expect a GPS receiver. They say where the router is: they go to a port on this router only, never onto the network. Leave off unless a program on the router asks for them.',
	kept: 'What sets the router’s clock, which other devices ask for the time. With "gps" among the NTP server candidates (System > System > Time Synchronization) the receiver is a source too: first in the list to prefer it, last to keep it as a stand-in.'
};
// How chronyd rates a source.
var RATED = { '*': 'the clock follows it', '+': 'used together with the one followed', '-': 'good, not needed now', '?': 'no usable reading yet',
	'x': 'left out: it disagrees with the other sources', '~': 'left out: its readings vary too much' };

function kept(c, g) {
	if (!c) return null;
	if (c.daemon !== 'chronyd') return 'By internet time servers only.' + (c.ready
		? ' To add GPS, put gps among the NTP server candidates under System > System > Time Synchronization: first in the list to prefer it.' : '');
	// stratum 0 (or 16 and up) is the time daemon's way of saying that it follows nothing yet
	var t = !c.stratum || c.stratum >= 16 ? 'No source yet: the time daemon runs and has not chosen one.' :
		'Following ' + (c.source === 'GPS' ? 'GPS' : 'the server ' + c.source) + ' (stratum ' + c.stratum + '): the clock is ' + span(Math.abs(c.offset_ms)) +
		' from it, usually ' + span(c.usual_ms) + ', and may be off by ± ' + span(c.error_ms) + ' in all.';
	if (g && g.held_for_s) return t + ' GPS: its readings are held back, because the receiver is ' + span(Math.abs(g.held_off_s) * 1000) +
		' from the router’s clock (' + g.held_for_s + ' s so far). If that stays so for ' + Math.round(g.hold_s / 60) +
		' minutes and nothing else corrects the clock, they are passed on; the servers then judge them.';
	if (c.gps_state != null) t += ' GPS: ' + (RATED[c.gps_state] || c.gps_state) +
		(c.gps_reach ? ', its reading ' + span(Math.abs(c.gps_offset_ms)) + (c.gps_offset_ms > 0 ? ' ahead of' : ' behind') + ' the clock ± ' + span(c.gps_error_ms) : '') + '.';
	return t;
}

// What is said of the sentences for other programs: the setting, and what the listener does about it now.
function nmea(d, g, always) {
	var p = d.nmea_port;
	if (p == null) return 'off';
	if (!always || !g || g.nmea_port !== p) return 'set to port ' + p + (always ? '; the listener is starting anew' : '. They are sent only while GPS is a time source: the receiver then listens all the time');
	return 'UDP port ' + p + ' on the router itself (for gpsd: udp://127.0.0.1:' + p + '), ' + (g.nmea_out || 0) + ' sentences so far, made by ' +
		(g.nmea_from === 'modem' ? 'the modem' : 'the router from the receiver’s reports');
}

function grade(v) { return v >= SNR.good ? 'good' : v >= SNR.fair ? 'fair' : 'weak'; }

function meter(v) {
	var q = grade(v), wide = Math.max(4, Math.min(100, (v - SNR.from) / (SNR.to - SNR.from) * 100));
	return E('div', { 'style': 'min-width:8em', 'title': q }, [
		E('span', { 'style': 'font-weight:600;color:' + COLOR[q] }, v.toFixed(1)), ' dB-Hz',
		E('div', { 'style': 'height:4px;margin:2px 0;border-radius:2px;background:rgba(128,128,128,.25)' },
			E('div', { 'style': 'height:4px;border-radius:2px;width:' + wide.toFixed(0) + '%;background:' + COLOR[q] }))
	]);
}

function head(list) {
	return E('tr', { 'class': 'tr table-titles' }, list.map(function(h) { return E('th', { 'class': 'th left', 'title': h[1] || '' }, h[0]); }));
}
function row(list) { return E('tr', { 'class': 'tr' }, list.map(function(c) { return E('td', { 'class': 'td left' }, c); })); }
function fact(name, value, help) {
	return E('tr', { 'class': 'tr' }, [ E('td', { 'class': 'td left', 'style': 'width:30%', 'title': help || '' }, name), E('td', { 'class': 'td left' }, value) ]);
}

function ago(s) {
	if (s < 90) return Math.max(0, Math.round(s)) + ' s ago';
	if (s < 5400) return Math.round(s / 60) + ' min ago';
	return Math.round(s / 3600) + ' h ago';
}
function far(m) { return m >= 1000 ? (m / 1000).toFixed(m >= 10000 ? 0 : 1) + ' km' : m >= 10 ? Math.round(m) + ' m' : m.toFixed(1) + ' m'; }
function degrees(v, plus, minus) { return Math.abs(v).toFixed(6) + '° ' + (v >= 0 ? plus : minus); }
function span(ms) { return ms < 1 ? 'under 1 ms' : ms < 1000 ? ms.toFixed(0) + ' ms' : (ms / 1000).toFixed(1) + ' s'; }

// The sky from below: north up, the horizon the outer ring, straight up the middle.
function sky(sats) {
	var NS = 'http://www.w3.org/2000/svg', C = 110, R = 92;
	function el(name, attrs, text) {
		var n = document.createElementNS(NS, name);
		for (var a in attrs) n.setAttribute(a, attrs[a]);
		if (text != null) n.textContent = text;
		return n;
	}
	var svg = el('svg', { 'viewBox': '0 0 220 220', 'width': '220', 'height': '220', 'style': 'flex:none' });
	[ 0, 30, 60 ].forEach(function(h) { svg.appendChild(el('circle', { 'cx': C, 'cy': C, 'r': R * (90 - h) / 90, 'fill': 'none', 'stroke': 'rgba(128,128,128,.5)' })); });
	svg.appendChild(el('line', { 'x1': C - R, 'y1': C, 'x2': C + R, 'y2': C, 'stroke': 'rgba(128,128,128,.3)' }));
	svg.appendChild(el('line', { 'x1': C, 'y1': C - R, 'x2': C, 'y2': C + R, 'stroke': 'rgba(128,128,128,.3)' }));
	[ [ 'N', C, 12 ], [ 'E', 214, C + 4 ], [ 'S', C, 218 ], [ 'W', 6, C + 4 ] ].forEach(function(w) {
		svg.appendChild(el('text', { 'x': w[1], 'y': w[2], 'text-anchor': 'middle', 'font-size': '11', 'fill': 'currentColor', 'opacity': '.7' }, w[0]));
	});
	sats.forEach(function(s) {
		var r = R * (90 - Math.max(0, Math.min(90, s.el))) / 90, a = s.az * Math.PI / 180, x = C + r * Math.sin(a), y = C - r * Math.cos(a);
		var dot = el('circle', { 'cx': x.toFixed(1), 'cy': y.toFixed(1), 'r': s.used ? 6 : 4.5, 'fill': COLOR[grade(s.snr)], 'stroke': s.used ? 'currentColor' : 'none', 'stroke-width': '1.5' });
		dot.appendChild(el('title', {}, s.sys + ' ' + s.id + ', ' + s.snr.toFixed(0) + ' dB-Hz' + (s.used ? ', in use' : '')));
		svg.appendChild(dot);
		svg.appendChild(el('text', { 'x': (x + 7).toFixed(1), 'y': (y + 4).toFixed(1), 'font-size': '10', 'fill': 'currentColor' }, (LETTER[s.sys] || '?') + s.id));
	});
	return svg;
}

function look() {
	return fs.exec(GPS, [ 'look' ]).then(function(r) {
		if (r.code !== 0) throw new Error((r.stderr || r.stdout || 'it ended with ' + r.code).split('\n')[0]);
		return JSON.parse(r.stdout);
	}).catch(function(e) { return { error: e.message }; });
}

return view.extend({
	handleSave: null, handleSaveApply: null, handleReset: null,

	load: function() { return look(); },

	render: function(first) {
		var self = this;
		this.line = E('div', { 'style': 'font-size:1.3em;font-weight:600;margin:.2em 0 .6em' });
		this.facts = E('table', { 'class': 'table' });
		this.sky = E('div');
		this.sats = E('table', { 'class': 'table', 'style': 'flex:1' });
		this.buttons = {
			listen: this.button('listen', 'Listen for 3 minutes', 'Turns the receiver on for three minutes'),
			long: this.button('long', 'Listen for 15 minutes', 'A first position after a long silence can take this long'),
			stop: this.button('stop', 'Stop', 'Turns the receiver off now')
		};
		this.port = E('input', { 'class': 'cbi-input-text', 'type': 'text', 'inputmode': 'numeric', 'maxlength': '5', 'style': 'width:6em;min-width:0', 'placeholder': 'off' });
		this.said = E('span', { 'style': 'margin-left:.8em' });
		this.take(first);
		poll.add(function() { return look().then(function(d) { self.take(d); }); }, 2);
		return E('div', {}, [
			E('h2', {}, 'GPS'),
			this.line,
			E('div', { 'style': 'margin-bottom:.8em' }, [ this.buttons.listen, ' ', this.buttons.long, ' ', this.buttons.stop ]),
			this.facts,
			E('div', { 'style': 'margin:.6em 0' }, [
				E('span', { 'title': HELP.nmea }, 'Send NMEA sentences for other programs to UDP port '), this.port, ' on this router ',
				E('button', { 'class': 'btn cbi-button', 'title': 'Empty for off. 1024 to 65535; gpsd’s custom is 10110', 'click': function() { return self.save(); } }, 'Save'), this.said
			]),
			E('h3', {}, 'Satellites'),
			E('div', { 'style': 'display:flex;gap:1.5em;align-items:flex-start;flex-wrap:wrap' }, [ this.sky, this.sats ]),
			E('p', { 'style': 'opacity:.8' }, 'The receiver is off until asked; what stands here is from the last time it listened. The internet connection is not touched by it.')
		]);
	},

	button: function(word, name, says) {
		var self = this;
		return E('button', { 'class': 'btn cbi-button' + (word === 'stop' ? '' : ' cbi-button-action'), 'title': says, 'click': function() {
			return fs.exec(GPS, [ word ]).then(function(r) {
				if (r.code !== 0) throw new Error((r.stderr || r.stdout || 'it ended with ' + r.code).split('\n')[0]);
				return look().then(function(d) { self.take(d); });
			}).catch(function(e) { ui.addNotification(null, E('p', {}, 'GPS: ' + e.message), 'error'); });
		} }, name);
	},

	save: function() {
		var self = this, p = this.port.value.trim();
		if (p !== '' && (!/^[0-9]{4,5}$/.test(p) || +p < 1024 || +p > 65535)) { this.said.textContent = 'The port is a number from 1024 to 65535, or empty for off.'; return; }
		this.said.textContent = 'Saving';
		return fs.exec(GPS, [ 'nmea', p === '' ? 'off' : p ]).then(function(r) {
			if (r.code !== 0) throw new Error((r.stderr || r.stdout || 'it ended with ' + r.code).split('\n')[0]);
			self.said.textContent = 'Saved'; self.set = false; window.setTimeout(function() { self.said.textContent = ''; }, 6000);
			return look().then(function(d) { self.take(d); });
		}).catch(function(e) { self.said.textContent = 'Not saved: ' + e.message; });
	},

	take: function(d) {
		var g = d.gps, now = d.now, b = this.buttons;
		// the blank shows what is set, but not over what a person is typing into it
		if (!d.error && !this.set && document.activeElement !== this.port) { this.port.value = d.nmea_port != null ? String(d.nmea_port) : ''; this.set = true; }
		if (d.error || !g) {
			this.line.style.color = d.error ? COLOR.weak : '';
			fill(this.line, d.error ? 'The GPS reading failed: ' + d.error : 'Not listened yet since the router started');
			fill(this.facts, []); fill(this.sky, ''); fill(this.sats, []);
			b.listen.disabled = b.long.disabled = !!d.error; b.stop.disabled = true;
			return;
		}
		// A listener that died says "listening" for ever: believe it only while it keeps writing.
		var on = g.listening && now - g.stamp < 15, always = on && !!g.feeding, sats = (g.sats || []).slice().sort(function(x, y) { return y.snr - x.snr; });
		var inuse = sats.filter(function(s) { return s.used; }).length || g.used || 0;
		b.listen.disabled = b.long.disabled = on; b.stop.disabled = !on || always;
		this.line.style.color = g.fix ? COLOR.good : on ? COLOR.fair : '';
		fill(this.line, (always ? 'Listening all the time, as a time source' : on ? 'Listening, ' + g.at + ' s of ' + g['for'] : 'Not listening (last listened ' + ago(now - g.stamp) + ')') + ': ' +
			(g.fix ? 'position fixed' : g.heard ? 'no position fix' + (on ? ' yet' : '') : on && g.at < 45 ? 'no satellite heard yet' : 'no satellite heard'));

		var where = g.lat != null && g.lon != null ? degrees(g.lat, 'N', 'S') + ', ' + degrees(g.lon, 'E', 'W') : null;
		var facts = [
			fact('Position', where ? where + (g.within_m != null ? ' ± ' + far(g.within_m) : '') + (g.fix ? '' : ' (rough: not fixed by satellites)') : 'not known', HELP.where),
			fact('Height', g.alt_m != null && g.fix ? g.alt_m.toFixed(1) + ' m above sea level' + (g.alt_within_m != null ? ' ± ' + far(g.alt_within_m) : '') : 'not known'),
			fact('Time', g.utc ? g.utc + ' UTC' + (g.time_within_ms != null ? ' ± ' + span(g.time_within_ms) : '') + (g.time_from ? ', from ' + g.time_from : '') +
				(g.leap != null ? ' (leap seconds ' + g.leap + ')' : '') : 'not known', HELP.time),
			fact('Router’s clock', g.clock_offset_ms != null ? (Math.abs(g.clock_offset_ms) < 1 ? 'the same as the receiver’s time to the thousandth of a second'
				: span(Math.abs(g.clock_offset_ms)) + (g.clock_offset_ms > 0 ? ' behind' : ' ahead of') + ' the receiver’s time') : 'not compared', HELP.clock),
			fact('Router’s time is kept', kept(d.clock, g) || 'not known', HELP.kept),
			fact('NMEA for other programs', nmea(d, g, always), HELP.nmea),
			fact('Satellites', g.heard + ' heard, ' + g.tracked + ' followed, ' + inuse + ' in use' + (g.heard ? ', strongest ' + g.strongest.toFixed(0) + ' dB-Hz' : '') +
				(g.most_heard > g.heard ? ' (most at once: ' + g.most_heard + ')' : ''), HELP.used)
		];
		if (g.pdop != null && g.pdop < 99) facts.push(fact('Spread of the satellites', 'overall ' + g.pdop.toFixed(1) + ', across ' + g.hdop.toFixed(1) + ', up and down ' + g.vdop.toFixed(1), HELP.dop));
		if (g.first_fix_s != null) facts.push(fact('First fix', 'after ' + g.first_fix_s + ' s of listening'));
		if (g.gps_week != null) facts.push(fact('GPS week', g.gps_week + ', second ' + g.gps_week_s));
		fill(this.facts, facts);

		fill(this.sky, sats.length ? sky(sats) : '');
		var rows = sats.map(function(s) {
			return row([ s.sys, String(s.id), meter(s.snr), s.el.toFixed(0) + '°', s.az.toFixed(0) + '°',
				(s.used ? 'in use' : s.tracked ? 'followed' : 'heard') + (s.signals > 1 ? ', on ' + s.signals + ' frequencies' : '') ]);
		});
		if (rows.length) rows.unshift(head([ [ 'System' ], [ 'Satellite' ], [ 'Signal', HELP.snr ], [ 'Height', 'Above the horizon' ],
			[ 'Direction', 'From north, clockwise' ], [ 'State', HELP.used ] ]));
		fill(this.sats, rows);
	}
});
