// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require baseclass';
'require fs';
'require view.fx.sighist as history';
'require view.fx.dom as dom';

// What the Cellular page shows of the air: each carrier the modem uses, where it is and how well it is heard, the cell
// and tower behind it, the cells heard beside it, traffic, heat and what the modem is. /usr/sbin/fx-radio asks the modem
// (and the kernel for heat and traffic); nothing here changes the connection. Under the carriers: how they were heard
// over the last hours and days (view/fx/sighist.js).
//   radio.section()  the block, which keeps itself up to date

var E = dom.E, fill = dom.fill;	// text stays text, lists may nest: see view/fx/dom.js
var RADIO = '/usr/sbin/fx-radio';
var EVERY = 3000, KEPT = 40;	// between readings, ms; readings kept for the "lately" range
var COLOR = { good: '#1a7f37', fair: '#9a6700', weak: '#c62828' };
// What each bar spans, and from where a value counts as fair and as good.
var SCALE = {
	rsrp: { from: -125, to: -65, fair: -105, good: -90, unit: 'dBm' },
	rsrq: { from: -20, to: -5, fair: -16, good: -12, unit: 'dB' },
	sinr: { from: -5, to: 30, fair: 3, good: 13, unit: 'dB' }
};
var HELP = {
	cell: 'The number the cell sends on this channel (its physical cell ID). Neighbouring cells have different ones.',
	rsrp: 'RSRP: how strongly the carrier arrives. About -90 dBm and above is good, below -105 weak.',
	rsrq: 'RSRQ: the carrier against everything else heard on its channel. On 5G about -11 dB is the best there is.',
	sinr: 'SINR: the carrier against noise and other cells. It decides the speed: 13 dB and above is good, 20 and above very good.',
	tower: 'The carrier’s own numbers for the tower and for the cell (sector) on it, taken from the cell’s full identity. Tower-map sites list cells by these.',
	area: 'The tracking area: the group of cells the network pages the modem in.',
	heat: 'Read from the sensors in the modem. It slows itself down from about 95 °C.'
};

function meter(v, kind, lately) {
	var s = SCALE[kind];
	if (v == null) return E('span', { 'style': 'opacity:.6' }, 'not said');
	var q = v >= s.good ? 'good' : v >= s.fair ? 'fair' : 'weak', wide = Math.max(4, Math.min(100, (v - s.from) / (s.to - s.from) * 100));
	return E('div', { 'style': 'min-width:8em', 'title': q }, [
		E('span', { 'style': 'font-weight:600;color:' + COLOR[q] }, v.toFixed(1)), ' ' + s.unit,
		E('div', { 'style': 'height:4px;margin:2px 0;border-radius:2px;background:rgba(128,128,128,.25)' },
			E('div', { 'style': 'height:4px;border-radius:2px;width:' + wide.toFixed(0) + '%;background:' + COLOR[q] })),
		lately ? E('small', { 'style': 'opacity:.7' }, lately) : ''
	]);
}

function head(list) {
	return E('tr', { 'class': 'tr table-titles' }, list.map(function(h) { return E('th', { 'class': 'th left', 'title': h[1] || '' }, h[0]); }));
}
function row(list) { return E('tr', { 'class': 'tr' }, list.map(function(c) { return E('td', { 'class': 'td left' }, c); })); }
function fact(name, value, help) {
	return E('tr', { 'class': 'tr' }, [ E('td', { 'class': 'td left', 'style': 'width:30%', 'title': help || '' }, name), E('td', { 'class': 'td left' }, value) ]);
}

function bytes(n) { return n >= 1e9 ? (n / 1e9).toFixed(2) + ' GB' : n >= 1e6 ? (n / 1e6).toFixed(1) + ' MB' : Math.round(n / 1e3) + ' kB'; }
function rate(bits) { return bits >= 1e6 ? (bits / 1e6).toFixed(1) + ' Mbit/s' : (bits / 1e3).toFixed(0) + ' kbit/s'; }

function ask(word) {
	return fs.exec(RADIO, [ word ]).then(function(r) {
		if (r.code !== 0) throw new Error((r.stderr || r.stdout || 'it ended with ' + r.code).split('\n')[0]);
		return JSON.parse(r.stdout);
	});
}

return baseclass.extend({
	section: function() {
		var self = this;
		this.seen = {}; this.before = null; this.modem = null; this.imei = null; this.gone = false;
		this.carriers = E('table', { 'class': 'table' });
		this.also = E('p', { 'style': 'opacity:.8' });
		this.near = E('div');
		this.facts = E('table', { 'class': 'table' });
		this.loop();
		ask('modem').then(function(m) { self.modem = m; }, function() {});
		return E('div', {}, [ this.carriers, this.also, E('h4', {}, 'Signal history'), history.section(), this.near, this.facts ]);
	},

	loop: function() {
		var self = this;
		ask('json').catch(function(e) { return { error: e.message }; }).then(function(d) {
			// A restart of the router ends every login; the page above says so. Nothing more is asked then.
			if (d.error && /expired|denied/i.test(d.error)) self.gone = true;
			self.show(d);
			if (!self.gone) window.setTimeout(function() { self.loop(); }, EVERY);
		});
	},

	// The lowest and highest of the last readings, so that an antenna can be turned and the change seen.
	lately: function(key, v) {
		if (v == null) return '';
		var a = this.seen[key] = (this.seen[key] || []).concat([ v ]).slice(-KEPT);
		if (a.length < 3) return '';
		return 'lately ' + Math.min.apply(null, a).toFixed(1) + ' to ' + Math.max.apply(null, a).toFixed(1);
	},

	show: function(d) {
		var self = this, now = Date.now();
		if (d.error) {
			fill(this.carriers, [ row([ this.gone ? 'Not known now.' : /does not answer/.test(d.error) ? 'The modem does not answer.' : 'The reading failed: ' + d.error ]) ]);
			fill(this.also, ''); fill(this.near, ''); fill(this.facts, []);
			this.before = null;
			return;
		}
		var rows = [ head([ [ 'Carrier' ], [ 'Band' ], [ 'Frequency', 'The middle of the channel' ], [ 'Width' ], [ 'Cell', HELP.cell ],
			[ 'RSRP', HELP.rsrp ], [ 'RSRQ', HELP.rsrq ], [ 'SINR', HELP.sinr ] ]) ];
		(d.carriers || []).forEach(function(c) {
			var k = c.tech + c.channel;
			rows.push(row([ c.tech, c.band || 'not said',
				[ c.mhz != null ? c.mhz.toFixed(2) + ' MHz' : 'not known', E('br'), E('small', { 'style': 'opacity:.7' }, 'channel ' + c.channel) ],
				c.width_mhz != null ? c.width_mhz + ' MHz' : 'not said', c.cell != null ? String(c.cell) : 'not said',
				meter(c.rsrp, 'rsrp', self.lately(k + 'p', c.rsrp)), meter(c.rsrq, 'rsrq', self.lately(k + 'q', c.rsrq)),
				meter(c.sinr, 'sinr', self.lately(k + 's', c.sinr)) ]));
		});
		if (rows.length < 2) rows.push(row([ 'No carrier is heard', '', '', '', '', '', '', '' ]));
		fill(this.carriers, rows);
		fill(this.also, (d.also || []).length
			? 'The modem also lists 5G channels at ' + d.also.map(function(a) { return a.mhz.toFixed(2) + ' MHz'; }).join(' and ') +
			  ', most likely further carriers joined to this one. It gives no signal figures for them.'
			: '');

		var near = (d.neighbours || []).slice().sort(function(a, b) { return (b.rsrp == null ? -999 : b.rsrp) - (a.rsrp == null ? -999 : a.rsrp); });
		fill(this.near, near.length ? [ E('h4', {}, 'Other cells heard'), E('table', { 'class': 'table' },
			[ head([ [ 'Carrier' ], [ 'Frequency' ], [ 'Cell', HELP.cell ], [ 'RSRP', HELP.rsrp ], [ 'RSRQ', HELP.rsrq ] ]) ].concat(near.map(function(n) {
				return row([ n.tech, [ n.mhz != null ? n.mhz.toFixed(2) + ' MHz' : 'not known', E('br'), E('small', { 'style': 'opacity:.7' }, 'channel ' + n.channel) ],
					String(n.cell), meter(n.rsrp, 'rsrp'), meter(n.rsrq, 'rsrq') ]);
			}))) ] : '');

		var facts = [ fact('Network', (d.name || 'not said') + (d.network ? ' (' + d.network + ')' : '') + ', ' + d.tech + (d.roaming ? ', roaming' : '')) ];
		(d.carriers || []).forEach(function(c) {
			if (c.tower == null) return;
			facts.push(fact('Tower and sector (' + c.tech + ')', 'tower ' + c.tower + ', sector ' + c.sector + ' (cell identity ' + c.id + ')', HELP.tower));
			if (c.area != null) facts.push(fact('Tracking area (' + c.tech + ')', String(c.area), HELP.area));
		});
		if (d.rx_bytes != null && d.tx_bytes != null) {
			var b = this.before, s = b ? (now - b.at) / 1000 : 0;
			facts.push(fact('Traffic now', b && s > 0.5 && d.rx_bytes >= b.rx && d.tx_bytes >= b.tx
				? 'down ' + rate((d.rx_bytes - b.rx) * 8 / s) + ', up ' + rate((d.tx_bytes - b.tx) * 8 / s) : 'measuring'));
			facts.push(fact('Since the router started', 'down ' + bytes(d.rx_bytes) + ', up ' + bytes(d.tx_bytes)));
			this.before = { at: now, rx: d.rx_bytes, tx: d.tx_bytes };
		}
		var heat = [ [ 'modem', d.heat_modem ], [ 'radio', d.heat_radio ], [ 'amplifier', d.heat_amplifier ] ].filter(function(h) { return h[1] != null; });
		if (heat.length) facts.push(fact('Heat', heat.map(function(h) { return h[0] + ' ' + h[1].toFixed(0) + ' °C'; }).join(', '), HELP.heat));
		var m = this.modem;
		if (m && !m.error) {
			facts.push(fact('Modem', (m.model || 'not said') + (m.firmware ? ', firmware ' + m.firmware : '')));
			if ((m.nr_bands || []).length) facts.push(fact('5G bands it can use', m.nr_bands.map(function(n) { return 'n' + n; }).join(' ')));
			if ((m.lte_bands || []).length) facts.push(fact('LTE bands it can use', m.lte_bands.map(function(n) { return 'B' + n; }).join(' ')));
		}
		facts.push(fact('Modem’s number (IMEI)', this.imei || E('button', { 'class': 'btn cbi-button', 'click': function() {
			return ask('identity').then(function(i) { self.imei = i.imei || 'not said'; }, function(e) { self.imei = 'not read: ' + e.message; });
		} }, 'Show')));
		fill(this.facts, facts);
	}
});
