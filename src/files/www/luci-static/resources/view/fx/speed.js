// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require baseclass';
'require fs';
'require view.fx.dom as dom';

// The Cellular page's speed readings: what each band choice delivered at this spot. /usr/sbin/fx-speed takes a
// reading (downloads and uploads at once, counted on the cellular device) and keeps it beside the band lists that
// were allowed and the carriers the modem used under load. This block shows the readings choice by choice and
// starts a new one. It costs plan data, so nothing here measures by itself.
//   speed.section(bands)  the block; "bands" is view.fx.bands, asked for the lists and whether a change is going on
//   speed.busy()          a reading is being taken right now

var E = dom.E, fill = dom.fill;	// text stays text, lists may nest: see view/fx/dom.js
var SPEED = '/usr/sbin/fx-speed';
var EVERY = 60000, BUSY = 1500;	// between askings, ms: at rest, and while a reading is taken
var LIMITED = 85;	// the busiest core from this many % on: the router, not the link, was the limit
var HELP = {
	choice: 'The bands the modem was allowed when the reading was taken.',
	carriers: 'The serving carrier and the further carriers the modem listed while data flowed. A modem joins more carriers under load than at rest.',
	signal: 'RSRP and SINR of the serving carrier just before the reading.',
	down: 'Download speed over the cellular connection: the average of the readings, and their span when there are several.',
	up: 'Upload speed, likewise.',
	n: 'How many readings, and when the last one was taken.',
	go: 'Several downloads and then uploads at once for about 15 seconds, counted on the cellular device. It costs plan data and slows the household while it runs.'
};

function same(a, b) { return !!a && !!b && a.length === b.length && a.every(function(x, i) { return x === b[i]; }); }
function mbit(k) { return k >= 100000 ? String(Math.round(k / 1000)) : (k / 1000).toFixed(1); }
function span(l) {
	if (!l.length) return '-';
	var lo = Math.min.apply(null, l), hi = Math.max.apply(null, l), avg = l.reduce(function(a, b) { return a + b; }, 0) / l.length;
	return mbit(avg) + (l.length > 1 && hi - lo >= 1000 ? ' (' + mbit(lo) + ' to ' + mbit(hi) + ')' : '');
}

// a choice in words, by how it differs from the lists the router was found with
function label(t, d) {
	var first = d && (d.first || d.now), can = d && d.can, parts = [];
	if (!first) return '4G ' + t.lte.join(', ') + '; 5G ' + t.nr.join(', ');
	if (can && same(t.lte, can.lte) && same(t.nr, can.nr) && same(t.nsa, can.nr) && !(same(t.lte, first.lte) && same(t.nr, first.nr))) return 'Everything the modem can use';
	[ [ 'lte', '4G', 'B' ], [ 'nr', '5G', 'n' ], [ 'nsa', '5G with a 4G anchor', 'n' ] ].forEach(function(k) {
		var l = t[k[0]] || [], f = first[k[0]] || [];
		if (same(l, f) || (k[0] === 'nsa' && same(l, t.nr))) return;
		var gone = f.filter(function(b) { return l.indexOf(b) < 0; }), more = l.filter(function(b) { return f.indexOf(b) < 0; });
		var name = function(b) { return k[2] + b; };
		if (l.length <= 4) parts.push(k[1] + ' only ' + l.map(name).join(', '));
		else parts.push(k[1] + (gone.length ? ' without ' + gone.map(name).join(', ') : '') + (more.length ? ' with ' + more.map(name).join(', ') + ' added' : ''));
	});
	return parts.length ? parts.join('; ') : 'As this router was found';
}

return baseclass.extend({
	busy: function() { return !!this.going; },

	section: function(bands) {
		var self = this;
		this.bands = bands;
		this.rows = E('table', { 'class': 'table' });
		this.said = E('div', { 'style': 'margin:.5em 0' });
		this.note = E('p', { 'style': 'opacity:.8' });
		this.go = E('button', { 'class': 'btn cbi-button cbi-button-action', 'title': HELP.go, 'click': function() { return self.start(); } }, 'Measure the speed now');
		this.ask();
		return E('div', {}, [
			E('p', {}, 'What each band choice delivered here. Take a reading after a change to see what the change is worth.'),
			this.rows, E('div', {}, this.go), this.said, this.note
		]);
	},

	later: function(ms) {
		var self = this;
		window.clearTimeout(this.timer);
		this.timer = window.setTimeout(function() { if (document.hidden) self.later(ms); else self.ask(); }, ms);
	},

	ask: function() {
		var self = this;
		return fs.exec(SPEED, [ 'show' ]).then(function(r) {
			if (r.code !== 0) throw new Error((r.stderr || r.stdout || 'it ended with ' + r.code).split('\n')[0]);
			self.d = JSON.parse(r.stdout); self.failed = null;
			self.going = self.d.job && self.d.job.state === 'working';
			self.draw(); self.later(self.going ? BUSY : EVERY);
		}).catch(function(e) { self.failed = e.message; self.going = false; self.draw(); self.later(EVERY); });
	},

	draw: function() {
		var d = this.d, b = this.bands, lists = b.lists(), groups = {}, order = [], limited = false, j, text;
		if (!d) { if (this.failed) fill(this.said, 'The readings could not be read: ' + this.failed); return; }
		(d.tests || []).forEach(function(t) {
			if (!t.lte || !t.nr) return;
			t.nsa = t.nsa && t.nsa.length ? t.nsa : t.nr;
			var key = t.lte.join(',') + '|' + t.nr.join(',') + '|' + t.nsa.join(',');
			if (!groups[key]) { groups[key] = { tests: [] }; order.push(key); }
			groups[key].tests.push(t);
		});
		var now = lists && lists.now, isNow = function(g) { var t = g.tests[0]; return !!now && same(t.lte, now.lte) && same(t.nr, now.nr) && same(t.nsa, now.nsa); };
		order.sort(function(x, y) {
			var gx = groups[x], gy = groups[y];
			return (isNow(gy) ? 1 : 0) - (isNow(gx) ? 1 : 0) || gy.tests[gy.tests.length - 1].at - gx.tests[gx.tests.length - 1].at;
		});
		var head = E('tr', { 'class': 'tr table-titles' }, [ [ 'Bands allowed', 'choice' ], [ 'Carriers under load', 'carriers' ], [ 'Signal', 'signal' ], [ 'Down, Mbit/s', 'down' ], [ 'Up, Mbit/s', 'up' ], [ 'Readings', 'n' ] ].map(function(h) {
			return E('th', { 'class': 'th left', 'title': HELP[h[1]] }, h[0]);
		}));
		var rows = order.map(function(key) {
			var g = groups[key], last = g.tests[g.tests.length - 1], cur = isNow(g);
			var num = function(f) { return g.tests.map(function(t) { return t[f]; }).filter(function(v) { return typeof v === 'number'; }); };
			var hit = g.tests.some(function(t) { return typeof t.busy === 'number' && t.busy >= LIMITED; });
			var serving = /(\d+)\s*$/.exec(last.band || ''), used = serving ? [ +serving[1] ] : [];
			var carriers = [ (last.band || '?') + (last.width ? ' ' + Math.round(last.width) + ' MHz' : '') ].concat((last.joined || []).map(function(m) { return b.carrier(m, used); }));
			limited = limited || hit;
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left', 'style': cur ? 'font-weight:700' : '' }, label(last, lists) + (cur ? ' (now)' : '')),
				E('td', { 'class': 'td left' }, carriers.join(' + ')),
				E('td', { 'class': 'td left', 'style': 'white-space:nowrap' }, last.rsrp != null ? last.rsrp + ' dBm' + (last.sinr != null ? ', ' + last.sinr + ' dB' : '') : '-'),
				E('td', { 'class': 'td left', 'style': 'white-space:nowrap' }, span(num('down')) + (hit ? ' *' : '')),
				E('td', { 'class': 'td left', 'style': 'white-space:nowrap' }, span(num('up'))),
				E('td', { 'class': 'td left', 'style': 'white-space:nowrap' }, g.tests.length + ', last ' + (b.ago(last.at) || 'just now'))
			]);
		});
		fill(this.rows, rows.length ? [ head ].concat(rows) : E('tr', { 'class': 'tr' }, E('td', { 'class': 'td left' }, 'Nothing measured yet.')));
		this.go.disabled = !!this.going;
		j = d.job;
		if (this.asked) { this.said.style.color = '#c62828'; text = this.asked; }
		else if (this.failed) { this.said.style.color = '#c62828'; text = 'Not read just now: ' + this.failed; }
		else if (j && j.state === 'working') { this.said.style.color = ''; text = 'Working: ' + j.says + '.'; }
		else if (j && j.state === 'failed') { this.said.style.color = '#c62828'; text = [ E('strong', {}, 'Not measured. '), j.says + (b.ago(j.at) ? ' (' + b.ago(j.at) + ')' : '') ]; }
		else if (j && j.state === 'done') { this.said.style.color = ''; text = [ E('strong', {}, 'Last reading: '), j.says + (b.ago(j.at) ? ' (' + b.ago(j.at) + ')' : '') ]; }
		else { this.said.style.color = ''; text = ''; }
		fill(this.said, text);
		fill(this.note, [ 'A reading is taken on the router itself and uses plan data: ' + this.cost() + '.',
			limited ? ' * In a reading of this choice the router’s own processor was the limit, so the link can do more than shown; a speed test on a wired computer shows how much.' : '' ]);
	},

	// what a reading will use, from the last one taken
	cost: function() {
		var t = this.d && this.d.tests && this.d.tests.length ? this.d.tests[this.d.tests.length - 1] : null, cap = this.d && this.d.mb;
		if (t && typeof t.mb === 'number' && t.mb > 0) return 'the last one used ' + t.mb + ' MB';
		return 'the faster the link, the more, up to about ' + (cap ? cap + 50 : 550) + ' MB';
	},

	start: function() {
		var self = this;
		this.asked = null;
		if (this.bands.busy()) { this.asked = 'A band change is being tried right now: measure when it has ended.'; this.draw(); return; }
		if (!confirm('Measure the speed over the cellular connection now?\n\n'
			+ 'It takes about 15 seconds and uses plan data: ' + this.cost() + '.\n'
			+ 'Whatever else uses the connection is slowed while it runs.')) return;
		this.going = true; this.draw(); fill(this.said, 'Starting…'); this.said.style.color = '';
		return fs.exec(SPEED, [ 'start' ]).then(function(r) {
			var out = (r.stdout || r.stderr || '').split('\n')[0];
			if (r.code !== 0 || (out !== 'started' && out !== 'already going')) { self.going = false; self.asked = 'Not started: ' + (out || 'it ended with ' + r.code); self.draw(); return; }
			return self.ask();
		}).catch(function(e) { self.going = false; self.asked = 'Not started: ' + e.message; self.draw(); });
	}
});
