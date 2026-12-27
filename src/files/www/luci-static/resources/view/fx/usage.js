// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require baseclass';
'require fs';
'require view.fx.dom as dom';

// What the Cellular page shows of the data used: today, the plan's month so far against its allowance, the month
// before, and the last two weeks day by day. /usr/sbin/fx-usage keeps the count on the router; this is the router's
// own count of everything that went over the cellular device, not the carrier's bill.
//   usage.section()  the block, which keeps itself up to date

var E = dom.E, fill = dom.fill;	// text stays text, lists may nest: see view/fx/dom.js
var USE = '/usr/sbin/fx-usage';
var EVERY = 30000, SHOWN = 14;
var MONTH = [ 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec' ];
var HELP = {
	month: 'From the day of the month your plan starts on. Set that day below; the carrier’s bill or app says which it is.',
	rate: 'This month’s use so far, carried on at the same daily average to the end of the plan’s month.',
	count: 'Counted by the router on the cellular device, its own traffic included. The carrier counts for itself and may differ.'
};

function bytes(n) { return n >= 1e9 ? (n / 1e9).toFixed(2) + ' GB' : n >= 1e6 ? (n / 1e6).toFixed(1) + ' MB' : Math.round(n / 1e3) + ' kB'; }
function two(n) { return (n < 10 ? '0' : '') + n; }
function iso(y, m, d) { return y + '-' + two(m) + '-' + two(d); }
function parts(s) { return s.split('-').map(Number); }
function nice(s) { var p = parts(s); return p[2] + ' ' + MONTH[p[1] - 1]; }
// days between two dates given as text, and a date some days from another: by the calendar, no clock in it
function stamp(s) { var p = parts(s); return Date.UTC(p[0], p[1] - 1, p[2]); }
function apart(a, b) { return Math.round((stamp(b) - stamp(a)) / 86400000); }
function shift(s, days) { return new Date(stamp(s) + days * 86400000).toISOString().slice(0, 10); }
// the first day of the plan's month that holds the day given, and of the months around it
function monthOf(day, cycle) { var p = parts(day), y = p[0], m = p[1]; if (p[2] < cycle) { m--; if (m < 1) { m = 12; y--; } } return iso(y, m, cycle); }
function monthAfter(start) { var p = parts(start), y = p[0], m = p[1] + 1; if (m > 12) { m = 1; y++; } return iso(y, m, p[2]); }
function monthBefore(start) { var p = parts(start), y = p[0], m = p[1] - 1; if (m < 1) { m = 12; y--; } return iso(y, m, p[2]); }

function sum(days, from, before) {
	var s = { rx: 0, tx: 0, n: 0 };
	days.forEach(function(d) { if (d.date >= from && d.date < before) { s.rx += d.rx; s.tx += d.tx; s.n++; } });
	return s;
}
function both(s) { return bytes(s.rx + s.tx) + ' (down ' + bytes(s.rx) + ', up ' + bytes(s.tx) + ')'; }
function fact(name, value, help) {
	return E('tr', { 'class': 'tr' }, [ E('td', { 'class': 'td left', 'style': 'width:30%', 'title': help || '' }, name), E('td', { 'class': 'td left' }, value) ]);
}
function run(args) {
	return fs.exec(USE, args).then(function(r) {
		if (r.code !== 0) throw new Error((r.stderr || r.stdout || 'it ended with ' + r.code).split('\n')[0]);
		return r.stdout || '';
	});
}

return baseclass.extend({
	section: function() {
		var self = this;
		this.facts = E('table', { 'class': 'table' }, fact('Data used', 'asking the router'));
		this.chart = E('div', {});
		this.said = E('span', { 'style': 'margin-left:.8em' });
		this.day = E('select', { 'class': 'cbi-input-select', 'style': 'width:5em;min-width:0' });
		for (var i = 1; i <= 28; i++) this.day.appendChild(E('option', { 'value': String(i) }, String(i)));
		this.limit = E('input', { 'class': 'cbi-input-text', 'type': 'text', 'inputmode': 'numeric', 'maxlength': '6', 'style': 'width:6em;min-width:0', 'placeholder': 'none' });
		this.look();
		window.setInterval(function() { if (!document.hidden) self.look(); }, EVERY);
		return E('div', {}, [
			this.facts, this.chart,
			E('div', { 'style': 'margin:.6em 0' }, [
				E('span', { 'title': HELP.month }, 'The plan’s month starts on day '), this.day,
				E('span', { 'title': 'Only for the bar above. The router does nothing when it is reached.' }, ' and allows '), this.limit, ' GB ',
				E('button', { 'class': 'btn cbi-button', 'click': function() { return self.save(); } }, 'Save'), this.said
			])
		]);
	},

	look: function() {
		var self = this;
		return run([ 'show' ]).then(function(t) { self.draw(JSON.parse(t)); }).catch(function(e) {
			fill(self.facts, fact('Data used', 'not known now (' + e.message + ')'));
			fill(self.chart, '');
		});
	},

	save: function() {
		var self = this, gb = this.limit.value.trim();
		if (gb !== '' && !/^[0-9]{1,6}$/.test(gb)) { this.said.textContent = 'The allowance is a whole number of GB, or empty for none.'; return; }
		this.said.textContent = 'Saving';
		return run([ 'set', 'cycle', this.day.value ]).then(function() { return run([ 'set', 'limit', gb === '' ? 'none' : gb ]); }).then(function() {
			self.said.textContent = 'Saved'; self.set = false; window.setTimeout(function() { self.said.textContent = ''; }, 6000); return self.look();
		}, function(e) { self.said.textContent = 'Not saved: ' + e.message; });
	},

	draw: function(d) {
		var days = d.days || [], today = d.today, cycle = d.cycle_day || 1;
		var start = monthOf(today, cycle), next = monthAfter(start), before = monthBefore(start);
		var now = sum(days, today, shift(today, 1)), month = sum(days, start, next), last = sum(days, before, start);
		var first = days.length ? days[0].date : today, rows = [];
		// the form shows what is kept, but not over what a person is typing into it
		if (!this.set) { this.day.value = String(cycle); this.limit.value = d.limit_gb != null ? String(d.limit_gb) : ''; this.set = true; }

		if (!d.there) rows.push(fact('Cellular device', 'not there now (' + d.device + '); what was counted is kept'));
		if (!d.keeper) rows.push(fact('Counting', 'the keeper has not counted since the router started; it does so within 5 minutes'));
		rows.push(fact('Today', both(now), HELP.count));

		var used = month.rx + month.tx, since = first > start ? first : start, value = [ both(month) ];
		if (d.limit_gb) {
			var part = used / (d.limit_gb * 1e9), color = part >= 1 ? '#c62828' : part >= 0.8 ? '#9a6700' : '#1a7f37';
			value = [ E('span', { 'style': 'font-weight:600;color:' + color }, (used / 1e9).toFixed(1) + ' of ' + d.limit_gb + ' GB'),
				' (' + Math.round(part * 100) + ' %), down ' + bytes(month.rx) + ', up ' + bytes(month.tx),
				E('div', { 'style': 'height:6px;margin:3px 0;border-radius:3px;max-width:30em;background:rgba(128,128,128,.25)' },
					E('div', { 'style': 'height:6px;border-radius:3px;width:' + Math.max(1, Math.min(100, part * 100)).toFixed(0) + '%;background:' + color })) ];
		}
		if (first > start) value.push(E('small', { 'style': 'opacity:.7;display:block' }, 'Counting began on ' + nice(first) + ', so this month is not whole.'));
		rows.push(fact('This plan month, since ' + nice(start), value, HELP.month));

		var gone = apart(since, today) + 1, whole = apart(start, next), left = apart(today, next);
		if (gone >= 3 && first <= start) {
			var guess = used / gone * whole;
			rows.push(fact('At this rate', 'about ' + bytes(guess) + ' by ' + nice(shift(next, -1)) + ' (' + left + (left === 1 ? ' day' : ' days') + ' left)' +
				(d.limit_gb ? (guess > d.limit_gb * 1e9 ? ': over the allowance' : ': within the allowance') : ''), HELP.rate));
		}
		rows.push(fact('The plan month before', last.n ? both(last) + (first > before ? ', not whole: counting began on ' + nice(first) : '') : 'not counted'));
		fill(this.facts, rows);

		// the last days as bars: one scale for all, the day's figures on the bar itself
		var shown = [], top = 1, by = {};
		days.forEach(function(x) { by[x.date] = x; });
		for (var i = SHOWN - 1; i >= 0; i--) { var k = shift(today, -i), x = by[k] || { date: k, rx: 0, tx: 0, none: k < first }; shown.push(x); top = Math.max(top, x.rx + x.tx); }
		fill(this.chart, E('div', { 'style': 'display:flex;align-items:flex-end;gap:3px;height:76px;max-width:44em;margin:.4em 0' }, shown.map(function(x) {
			var t = x.rx + x.tx, high = Math.round(t / top * 56);
			return E('div', { 'style': 'flex:1;text-align:center;font-size:.75em;line-height:1.2', 'title': nice(x.date) + ': ' + (x.none ? 'not counted' : both(x)) }, [
				E('div', { 'style': 'opacity:.75;white-space:nowrap;overflow:hidden' }, x.none ? '' : t >= 1e9 ? (t / 1e9).toFixed(1) + 'G' : t >= 1e6 ? Math.round(t / 1e6) + 'M' : '0'),
				E('div', { 'style': 'height:' + Math.max(1, high) + 'px;border-radius:2px 2px 0 0;background:' + (x.none ? 'rgba(128,128,128,.25)' : x.date === today ? '#1a7f37' : '#5b8def') }),
				E('div', { 'style': 'opacity:.75' }, String(parts(x.date)[2]))
			]);
		})));
	}
});
