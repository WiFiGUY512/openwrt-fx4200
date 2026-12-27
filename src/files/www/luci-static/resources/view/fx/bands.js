// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require baseclass';
'require fs';
'require view.fx.dom as dom';

// The Cellular page's band choice: which 4G and 5G bands the modem may use. The stock firmware has no such choice.
// /usr/sbin/fx-band reads the lists from the modem and changes them; a change is tried first and taken back by the
// tool itself when no network comes on it, so this page only asks and shows how it goes.
//   bands.section()  the block, which keeps itself up to date
//   bands.wait       set by the page: a function that says whether something goes on that a change would spoil
//   bands.changed    set by the page: called whenever this block has drawn itself anew

var E = dom.E, fill = dom.fill;	// text stays text, lists may nest: see view/fx/dom.js
var BAND = '/usr/sbin/fx-band', RADIO = '/usr/sbin/fx-radio';
var EVERY = 10000, BUSY = 1000;	// between askings, ms: at rest, and while a change goes on
var BAD = { reverted: 1, failed: 1, refused: 1 };
var HELP = {
	lte: '4G (LTE) bands. A ticked band may be used; the modem picks among the ticked ones by itself.',
	nr: '5G bands, standalone and with a 4G anchor alike unless they stand apart below.',
	nsa: '5G bands the modem may add to a 4G connection (non-standalone). Shown apart because this list differs from the standalone one.',
	keep: 'Without this the choice holds until the modem or the router next restarts, which is the safe way to try one. With it the modem stores the choice.',
	use: 'The ticked bands become the only ones the modem may use. Tried first: with no network on them within 90 seconds, or no working internet over them a few minutes after, the choice from before comes back by itself.',
	found: 'The band lists this router had before they were first changed here.',
	all: 'Every band the modem says it can use, also those the stock list leaves out.'
};

function same(a, b) { return a.length === b.length && a.every(function(x, i) { return x === b[i]; }); }
function upper(s) { return s ? s.charAt(0).toUpperCase() + s.slice(1) : s; }
function ago(at) {
	var s = Math.round(Date.now() / 1000 - at);
	if (!at || s < 0) return '';
	return s < 90 ? s + ' s ago' : s < 5400 ? Math.round(s / 60) + ' min ago' : Math.round(s / 3600) + ' h ago';
}

function ask() {
	return fs.exec(BAND, [ 'show' ]).then(function(r) {
		if (r.code !== 0) throw new Error((r.stderr || r.stdout || 'it ended with ' + r.code).split('\n')[0]);
		var d = JSON.parse(r.stdout);
		if (d.error) throw new Error(d.error);
		return d;
	});
}

// Where a 5G band's downlink lies, in MHz: to say which band a further carrier the modem lists belongs to. Bands
// overlap (n2 lies inside n25, n38 inside n41), so a frequency can name more than one.
var NR_MHZ = { 1: [ 2110, 2170 ], 2: [ 1930, 1990 ], 3: [ 1805, 1880 ], 5: [ 869, 894 ], 7: [ 2620, 2690 ], 8: [ 925, 960 ], 12: [ 729, 746 ],
	13: [ 746, 756 ], 14: [ 758, 768 ], 20: [ 791, 821 ], 25: [ 1930, 1995 ], 26: [ 859, 894 ], 28: [ 758, 803 ], 29: [ 717, 728 ], 30: [ 2350, 2360 ],
	38: [ 2570, 2620 ], 40: [ 2300, 2400 ], 41: [ 2496, 2690 ], 48: [ 3550, 3700 ], 66: [ 2110, 2200 ], 70: [ 1995, 2020 ], 71: [ 617, 652 ],
	77: [ 3300, 4200 ], 78: [ 3300, 3800 ], 79: [ 4400, 5000 ] };
function nrBands(mhz) { return Object.keys(NR_MHZ).map(Number).filter(function(b) { return mhz >= NR_MHZ[b][0] && mhz <= NR_MHZ[b][1]; }); }
function names(l) { return l.map(function(b) { return 'n' + b; }).join(' or '); }

// The bands in use now, from the carriers the modem reports: { lte: [..], nr: [..], joined: [ { mhz, bands } ] }.
// "joined" are the further 5G carriers the modem lists beside the serving one: their bands are in use as well.
function inUse() {
	return fs.exec(RADIO, [ 'json' ]).then(function(r) {
		var u = { lte: [], nr: [], joined: [] }, j = JSON.parse(r.stdout);
		(j.carriers || []).forEach(function(c) {
			var m = /(\d+)\s*$/.exec(c.band || '');
			if (m) u[c.tech === '5G' ? 'nr' : 'lte'].push(+m[1]);
		});
		(j.also || []).forEach(function(c) {
			var mhz = +c.mhz, l = isFinite(mhz) ? nrBands(mhz) : [];
			// a carrier in the serving band's range is of that band
			var own = l.filter(function(b) { return u.nr.indexOf(b) >= 0; });
			if (l.length) u.joined.push({ mhz: mhz, bands: own.length ? own : l });
		});
		return u;
	}).catch(function() { return { lte: [], nr: [], joined: [] }; });
}

return baseclass.extend({
	// a change is being tried: the Cellular page then leaves the modem and the connection alone
	busy: function() { return !!this.going; },
	// for the speed readings beside this block: the lists as last read, a time in words, a carrier's band by its frequency
	lists: function() { return this.d || null; },
	ago: ago,
	carrier: function(mhz, used) {
		var l = nrBands(+mhz), own = l.filter(function(b) { return (used || []).indexOf(b) >= 0; });
		return l.length ? names(own.length ? own : l) : mhz + ' MHz';
	},

	section: function() {
		var self = this;
		this.box = { lte: {}, nr: {}, nsa: {} };
		this.rows = E('table', { 'class': 'table' });
		this.keep = E('input', { 'type': 'checkbox', 'id': 'fx-band-keep' });
		this.said = E('div', { 'style': 'margin:.5em 0' });
		this.use = E('button', { 'class': 'btn cbi-button cbi-button-action', 'title': HELP.use, 'click': function() { return self.apply(); } }, 'Use the ticked bands');
		this.found = E('button', { 'class': 'btn cbi-button', 'title': HELP.found, 'style': 'display:none', 'click': function() { return self.start([ 'first' ], 'the lists this router was found with'); } }, 'As this router was found');
		this.all = E('button', { 'class': 'btn cbi-button', 'title': HELP.all, 'click': function() { return self.start([ 'all' ], 'every band the modem can use'); } }, 'Everything the modem can use');
		this.undo = E('button', { 'class': 'btn cbi-button', 'style': 'display:none', 'click': function() { self.touched = false; self.draw(); } }, 'Forget my ticks');
		this.used = { lte: [], nr: [], joined: [] };
		this.also = E('p', { 'style': 'margin:.3em 0' });
		this.ask();
		return E('div', {}, [
			E('p', {}, 'The modem picks its band among those it is allowed. Untick a band to keep it off that one, or leave only one ticked to hold it there. Inseego’s own firmware gives no such choice.'),
			this.rows,
			this.also,
			E('div', { 'style': 'margin:.5em 0' }, [ this.keep, ' ', E('label', { 'for': 'fx-band-keep', 'title': HELP.keep }, 'Keep it over restarts (otherwise it holds until the modem or the router restarts)') ]),
			E('div', {}, [ this.use, ' ', this.found, ' ', this.all, ' ', this.undo ]),
			this.said,
			E('p', { 'style': 'opacity:.8' }, 'A change is tried first: if the modem finds no network on it within 90 seconds, or the internet does not work over it within a few minutes more, the choice from before comes back by itself. The connection drops for some seconds while the modem changes over, and for longer when the band in use is taken out. A choice that is not kept is gone when the modem restarts.')
		]);
	},

	later: function(ms) {
		var self = this;
		window.clearTimeout(this.timer);
		this.timer = window.setTimeout(function() { if (document.hidden) self.later(ms); else self.ask(); }, ms);
	},

	ask: function() {
		var self = this;
		return Promise.all([ ask(), inUse() ]).then(function(r) {
			self.d = r[0]; self.used = r[1]; self.failed = null;
			var working = r[0].job && r[0].job.state === 'working';
			// a change that has just ended: the ticks follow the modem again, unless it was refused before
			// anything was sent: then they stand, to be mended and tried again
			if (self.going && !working) { self.going = false; if (!(r[0].job && r[0].job.result === 'refused')) self.touched = false; }
			if (working) self.going = true;
			self.draw();
			self.later(working ? BUSY : EVERY);
		}).catch(function(e) {
			self.failed = e.message; self.draw();
			self.later(EVERY);
		});
	},

	// one row of tick boxes; what the person has ticked stands until it is used or forgotten
	row: function(kind, name, bands, now, used, joined) {
		var self = this, old = this.box[kind], box = this.box[kind] = {};
		// a joined carrier can only be of a band that is allowed now
		var with_ = {};
		(joined || []).forEach(function(c) {
			var l = c.bands.filter(function(b) { return now.indexOf(b) >= 0 && used.indexOf(b) < 0; });
			l.forEach(function(b) { with_[b] = l.length > 1 ? ' (joined?)' : ' (joined)'; });
		});
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left', 'style': 'width:12%;white-space:nowrap', 'title': HELP[kind] }, name),
			E('td', { 'class': 'td left' }, bands.map(function(b) {
				var on = self.touched && old[b] ? old[b].checked : now.indexOf(b) >= 0, live = used.indexOf(b) >= 0, also = with_[b];
				box[b] = E('input', { 'type': 'checkbox', 'checked': on ? '' : null, 'disabled': self.going ? '' : null,
					'change': function() { self.touched = true; self.undo.style.display = ''; } });
				return E('label', { 'style': 'display:inline-block;margin:0 .9em .3em 0;white-space:nowrap' + (live || also ? ';font-weight:700' : ''),
					'title': live ? 'In use now' : also ? 'A further carrier the modem joins to the connection lies in this band' + (also === ' (joined?)' ? ', or in another that shares its frequencies' : '') : now.indexOf(b) >= 0 ? 'Allowed, not in use now' : 'Not allowed now' },
					[ box[b], ' ' + (kind === 'lte' ? 'B' : 'n') + b, live ? ' (in use)' : also || '' ]);
			}))
		]);
	},

	draw: function() {
		var d = this.d, j, text;
		if (this.held && !(this.wait && this.wait())) { this.held = false; this.asked = null; }	// what held a change back is over
		if (this.failed && !d) { fill(this.rows, E('tr', { 'class': 'tr' }, E('td', { 'class': 'td left' }, 'The band lists could not be read: ' + this.failed))); return; }
		if (!d) return;
		var first = d.first || { lte: [], nr: [], nsa: [] };
		var every = function(a, b, c) { return a.concat(b, c).filter(function(x, i, l) { return l.indexOf(x) === i; }).sort(function(x, y) { return x - y; }); };
		this.apart = !same(d.now.nr, d.now.nsa);
		var rows = [ this.row('lte', '4G (LTE)', every(d.can.lte, d.now.lte, first.lte), d.now.lte, this.used.lte) ];
		rows.push(this.row('nr', this.apart ? '5G standalone' : '5G', every(d.can.nr, d.now.nr, first.nr), d.now.nr, this.used.nr, this.used.joined));
		if (this.apart) rows.push(this.row('nsa', '5G with a 4G anchor', every(d.can.nr, d.now.nsa, first.nsa), d.now.nsa, this.used.nr, this.used.joined));
		fill(this.rows, rows);
		var more = this.used.joined.filter(function(c) { return c.bands.some(function(b) { return d.now.nr.indexOf(b) >= 0 || d.now.nsa.indexOf(b) >= 0; }); });
		fill(this.also, more.length ? 'Joined to the connection as well: ' + more.map(function(c) { return 'a 5G carrier at ' + c.mhz + ' MHz (' + names(c.bands) + ')'; }).join(', ')
			+ '. A band whose carrier is joined is in use too: taking it away makes the connection smaller.' : '');
		this.found.style.display = d.first ? '' : 'none';
		this.undo.style.display = this.touched ? '' : 'none';
		this.use.disabled = this.found.disabled = this.all.disabled = this.keep.disabled = !!this.going;
		j = d.job;
		if (this.asked) { this.said.style.color = '#c62828'; text = this.asked; }
		else if (this.failed) { this.said.style.color = '#c62828'; text = 'Not read just now: ' + this.failed; }
		else if (j && j.state === 'working') { this.said.style.color = ''; text = 'Working: ' + j.says + '.'; }
		else if (j) { this.said.style.color = BAD[j.result] ? '#c62828' : ''; text = [ E('strong', {}, BAD[j.result] ? 'Not changed. ' : 'Last change: '), upper(j.says) + (ago(j.at) ? ' (' + ago(j.at) + ')' : '') ]; }
		else { this.said.style.color = ''; text = d.registered ? '' : 'The modem is not registered on a network now: a change cannot be tried, so it is made without the trial.'; }
		fill(this.said, text);
		if (this.changed) this.changed();	// the speed readings mark the choice in force
	},

	ticked: function(kind) {
		var box = this.box[kind];
		return Object.keys(box).filter(function(b) { return box[b].checked; }).map(Number).sort(function(x, y) { return x - y; });
	},

	apply: function() {
		var lte = this.ticked('lte'), nr = this.ticked('nr'), nsa = this.apart ? this.ticked('nsa') : nr, d = this.d, used = this.used;
		this.asked = null;
		if (!d) return;
		if (!lte.length || !nr.length || !nsa.length) { this.asked = 'Leave at least one band ticked in each row.'; this.draw(); return; }
		if (same(lte, d.now.lte) && same(nr, d.now.nr) && same(nsa, d.now.nsa) && !this.keep.checked) { this.asked = 'These are the bands allowed already.'; this.draw(); return; }
		var gone = used.lte.filter(function(b) { return lte.indexOf(b) < 0; }).map(function(b) { return 'B' + b; })
			.concat(used.nr.filter(function(b) { return nr.indexOf(b) < 0 && nsa.indexOf(b) < 0; }).map(function(b) { return 'n' + b; }));
		// a joined carrier none of whose bands would stay allowed
		var lost = used.joined.filter(function(c) {
			var here = c.bands.filter(function(b) { return d.now.nr.indexOf(b) >= 0 || d.now.nsa.indexOf(b) >= 0; });
			return here.length && !here.some(function(b) { return nr.indexOf(b) >= 0 || nsa.indexOf(b) >= 0; });
		});
		return this.start([ 'lte=' + lte.join(','), 'nr=' + nr.join(','), 'nsa=' + nsa.join(',') ],
			'4G ' + lte.join(', ') + ' and 5G ' + nr.join(', ') + (this.apart ? ' (with a 4G anchor: ' + nsa.join(', ') + ')' : ''), gone, lost);
	},

	start: function(words, what, gone, lost) {
		var self = this, keep = this.keep.checked;
		this.asked = null;
		if (this.wait && this.wait()) { this.held = true; this.asked = 'A speed reading is being taken right now: change the bands when it has ended.'; this.draw(); return; }
		if (!confirm('Allow the modem ' + what + '?\n\n'
			+ (gone && gone.length ? 'The band in use now (' + gone.join(', ') + ') is not among them: the connection drops until the modem has found another.\n' : 'The connection may drop for some seconds.\n')
			+ (lost && lost.length ? 'The modem joins ' + lost.map(function(c) { return 'a carrier at ' + c.mhz + ' MHz (' + names(c.bands) + ')'; }).join(' and ')
				+ ' to the connection now, and ' + (lost.length > 1 ? 'their bands' : 'its band') + ' would not stay allowed: the connection gets smaller, and likely slower.\n' : '')
			+ 'Whatever uses this cellular connection is offline while the modem changes over: some seconds when the choice works, up to about six minutes when it does not.\n'
			+ 'If no network comes within 90 seconds, or the internet does not work over it within two and a half minutes more, the choice from before returns by itself.\n'
			+ (keep ? 'The modem will store the choice once the internet has worked over it.' : 'It holds until the modem or the router restarts.'))) return;
		this.going = true; this.draw(); fill(this.said, 'Starting…'); this.said.style.color = '';
		return fs.exec(BAND, [ 'start' ].concat(keep ? [ 'keep' ] : [], words)).then(function(r) {
			var out = (r.stdout || r.stderr || '').split('\n')[0];
			if (r.code !== 0 || (out !== 'started' && out !== 'already going')) { self.going = false; self.asked = 'Not started: ' + (out || 'it ended with ' + r.code); self.draw(); return; }
			return self.ask();
		}).catch(function(e) { self.going = false; self.asked = 'Not started: ' + e.message; self.draw(); });
	}
});
