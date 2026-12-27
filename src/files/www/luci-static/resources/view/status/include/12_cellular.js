// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require baseclass';
'require fs';
'require view.fx.dom as dom';

// The overview's block for what this router has beyond a plain one: the cellular connection in one line, how well the
// carrier is heard, the data used, and what keeps the clock. Each line comes from the tool its own page uses, and a
// line whose tool does not answer is left out; the pages say more. The overview asks every few seconds: the modem is
// asked for the signal at most every 15 s and for its text messages once a minute, the rest is read from files.
// A line for messages is there only when one has not been read.

var E = dom.E;	// text stays text, lists may nest: see view/fx/dom.js
var SLOW = 15000, RARE = 60000;
var COLOR = { ok: '#1a7f37', bad: '#c62828', wait: '#9a6700' };
var kept = {};

function ask(cmd, word, every) {
	var k = cmd + ' ' + word, now = Date.now();
	if (kept[k] && now - kept[k].at < every) return Promise.resolve(kept[k].value);
	return fs.exec(cmd, [ word ]).then(function(r) {
		var v = r.code === 0 ? JSON.parse(r.stdout) : null;
		kept[k] = { at: now, value: v };
		return v;
	}).catch(function() { return null; });
}
function bytes(n) { return n >= 1e9 ? (n / 1e9).toFixed(2) + ' GB' : n >= 1e6 ? (n / 1e6).toFixed(1) + ' MB' : Math.round(n / 1e3) + ' kB'; }
function ago(s) { return s < 60 ? 'just now' : s < 5400 ? Math.round(s / 60) + ' min ago' : Math.round(s / 3600) + ' h ago'; }
function tone(word, text) { return E('span', { 'style': 'font-weight:600;color:' + COLOR[word] }, text); }

function connection(d) {
	if (!d.there) return tone('bad', 'No cellular connection is set up');
	if (d.up && d.verdict) return d.verdict.works === 'yes'
		? [ tone('ok', 'Internet works'), ' (' + d.verdict.says + ', ' + ago(d.verdict.ago) + ')' ]
		: [ tone('bad', 'Connected, but the internet does not work'), ' (' + d.verdict.says + ')' ];
	if (d.up) return tone('wait', 'Connected, not tested yet');
	if (d.pending) return tone('wait', 'Connecting');
	return [ tone('bad', 'Not connected'), d.why ? ' (' + (d.why.says || d.why.code) + ')' : '' ];
}
function signal(r) {
	var c = (r.carriers || [])[0], out = [ [ r.name || 'carrier not said', r.tech, r.roaming ? 'roaming' : null ].filter(function(x) { return x; }).join(', ') ];
	if (!c) return out.concat(': no carrier heard');
	var q = c.sinr == null ? null : c.sinr >= 13 ? 'ok' : c.sinr >= 3 ? 'wait' : 'bad';
	out.push(', ' + (c.band || 'band not said') + (c.width_mhz ? ' ' + c.width_mhz + ' MHz' : '') + ': ');
	if (c.rsrp != null) out.push(tone(c.rsrp >= -90 ? 'ok' : c.rsrp >= -105 ? 'wait' : 'bad', c.rsrp.toFixed(0) + ' dBm'));
	if (q) out.push(', SINR ', tone(q, c.sinr.toFixed(0) + ' dB'));
	var more = (r.carriers || []).length - 1 + (r.also || []).length;
	if (more > 0) out.push(', ' + more + ' more ' + (more === 1 ? 'carrier' : 'carriers') + ' joined');
	return out;
}
function used(u) {
	var today = u.today, cycle = u.cycle_day || 1, p = today.split('-').map(Number), y = p[0], m = p[1];
	if (p[2] < cycle) { m--; if (m < 1) { m = 12; y--; } }
	var start = y + '-' + (m < 10 ? '0' : '') + m + '-' + (cycle < 10 ? '0' : '') + cycle, day = 0, month = 0;
	(u.days || []).forEach(function(d) { if (d.date === today) day = d.rx + d.tx; if (d.date >= start) month += d.rx + d.tx; });
	if (!u.limit_gb) return 'today ' + bytes(day) + ', this plan month ' + bytes(month);
	// against the allowance in the Cellular page's colours: plain, from 80 % a warning, from 100 % over
	var part = month / (u.limit_gb * 1e9), text = (month / 1e9).toFixed(1) + ' of ' + u.limit_gb + ' GB';
	return [ 'today ' + bytes(day) + ', this plan month ', part >= 1 ? tone('bad', text) : part >= 0.8 ? tone('wait', text) : text,
		part >= 1 ? ' (over the allowance)' : part >= 0.8 ? ' (' + Math.round(part * 100) + ' %)' : '' ];
}
function clock(g) {
	var c = g.clock || {};
	if (c.daemon !== 'chronyd') return 'internet time servers';
	if (!c.stratum || c.stratum >= 16) return tone('wait', 'no source chosen yet');
	if (c.source === 'GPS') return [ tone('ok', 'GPS'), ', the router’s clock within ' + (c.error_ms < 1 ? c.error_ms.toFixed(2) : c.error_ms.toFixed(0)) + ' ms; serves time at stratum ' + c.stratum ];
	return [ 'internet time servers', c.gps_state ? ' (GPS is heard, not chosen now)' : ' (GPS not heard)' ];
}

return baseclass.extend({
	title: _('Cellular and GPS'),

	load: function() {
		return Promise.all([
			ask('/usr/sbin/fx-control', 'look', 0), ask('/usr/sbin/fx-radio', 'json', SLOW),
			ask('/usr/sbin/fx-usage', 'show', SLOW), ask('/usr/sbin/fx-gps', 'look', SLOW), ask('/usr/sbin/fx-sms', 'show', RARE)
		]);
	},

	render: function(d) {
		var rows = [], table = E('table', { 'class': 'table' });
		if (d[0]) rows.push([ 'Connection', [ connection(d[0]), ' ', E('a', { 'href': L.url('admin/status/cellular') }, 'more') ] ]);
		if (d[1]) rows.push([ 'Signal', signal(d[1]) ]);
		if (d[2]) rows.push([ 'Data used', used(d[2]) ]);
		if (d[3]) rows.push([ 'Clock kept by', [ clock(d[3]), ' ', E('a', { 'href': L.url('admin/status/gps') }, 'more') ] ]);
		var unread = d[4] && Array.isArray(d[4].messages) ? d[4].messages.filter(function(m) { return m.kind === 'received, not read'; }).length : 0;
		if (unread) rows.push([ 'Text messages', [ tone('wait', unread + ' not read'), ' ', E('a', { 'href': L.url('admin/status/messages') }, 'read') ] ]);
		if (!rows.length) rows.push([ 'Cellular', 'the router’s cellular tools do not answer' ]);
		rows.forEach(function(r) {
			table.appendChild(E('tr', { 'class': 'tr' }, [ E('td', { 'class': 'td left', 'width': '33%' }, r[0]), E('td', { 'class': 'td left' }, r[1]) ]));
		});
		return table;
	}
});
