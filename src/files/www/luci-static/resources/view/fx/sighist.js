// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require baseclass';
'require fs';
'require view.fx.dom as dom';

// The history of the cellular signal for the Cellular page: RSRP and SINR as two charts, over the last 3 hours or the
// last day (a reading a minute) or the last 31 days (an hour each: the average as a line, lowest to highest as a band
// behind it). /usr/sbin/fx-signal keeps the readings on the router. Used by view/fx/radio.js:
//   history.section()  the block, which keeps itself up to date
// Hours are named by the router's clock and drawn as if the browser were in the same time zone.

var E = dom.E;	// text stays text, lists may nest: see view/fx/dom.js
var SIGNAL = '/usr/sbin/fx-signal';
var EVERY = 60000;
var COLOR = { good: '#1a7f37', fair: '#9a6700', weak: '#c62828', line: '#5b8def' };
// From where a value counts as fair and as good (as on the meters above), and the least span a chart shows.
var SCALE = { rsrp: { name: 'RSRP', unit: 'dBm', fair: -105, good: -90, least: 12 }, sinr: { name: 'SINR', unit: 'dB', fair: 3, good: 13, least: 10 } };
var VIEWS = [ { arg: '180', name: '3 hours', span: 180 * 60, step: 60 }, { arg: '1440', name: '24 hours', span: 1440 * 60, step: 60 },
	{ arg: 'hours', name: '31 days', span: 744 * 3600, step: 3600, hours: true } ];
var W = 720, H = 130, LEFT = 36, RIGHT = 6, TOP = 18, BOTTOM = 18;	// TOP holds the chart's name
var REST = 'Move over a chart for a single reading.';

function ask(arg) {
	return fs.exec(SIGNAL, [ 'show', arg ]).then(function(r) {
		if (r.code !== 0) throw new Error((r.stderr || r.stdout || 'it ended with ' + r.code).split('\n')[0]);
		return JSON.parse(r.stdout);
	});
}
function esc(s) { return String(s).replace(/[&<>"]/g, function(c) { return '&#' + c.charCodeAt(0) + ';'; }); }
function plain(s) { return /^[A-Za-z0-9]{1,8}$/.test(s || '') ? s : null; }
function clock(t) { return new Date(t * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }); }
function day(t) { return new Date(t * 1000).toLocaleDateString([], { month: 'short', day: 'numeric' }); }

// The readings as points: the time in seconds, how many readings the point stands for and how many of them found no
// carrier, and for RSRP and SINR the value with its lowest and highest (all three the same for a single reading).
function points(d, hours) {
	if (hours) return (d.hours || []).map(function(h) {
		var m = /^(\d{4})-(\d\d)-(\d\d)-(\d\d)$/.exec(h[0]);
		return !m ? null : { t: new Date(+m[1], +m[2] - 1, +m[3], +m[4]).getTime() / 1000 + 1800, n: +h[1] || 0, gaps: +h[2] || 0,
			rsrp: h[3], rsrp_lo: h[4], rsrp_hi: h[5], sinr: h[6], sinr_lo: h[7], sinr_hi: h[8], band: plain(h[9]) };
	}).filter(function(p) { return p; });
	return (d.minutes || []).map(function(r) {
		var heard = r[3] != null && r[5] != null;
		return { t: r[0], n: heard ? 1 : 0, gaps: heard ? 0 : 1, band: plain(r[1]), width: r[2], more: r[6],
			rsrp: heard ? r[3] : null, rsrp_lo: r[3], rsrp_hi: r[3], sinr: heard ? r[5] : null, sinr_lo: r[5], sinr_hi: r[5] };
	});
}

// Marks along the time: every half hour, every three hours, or every midnight (every fifth when more than 8 days show).
function ticks(from, to, v) {
	var out = [], d = new Date(to * 1000), k, t;
	d.setHours(0, 0, 0, 0);
	if (v.hours) {
		var each = to - from > 8 * 86400 ? 5 : 1;
		for (k = 0; k < 8; k++) { t = new Date(d.getFullYear(), d.getMonth(), d.getDate() - each * k).getTime() / 1000; if (t >= from) out.push({ t: t, name: day(t) }); }
		return out;
	}
	var step = v.span <= 4 * 3600 ? 1800 : 3 * 3600, base = d.getTime() / 1000 - 2 * 86400;
	for (t = base; t <= to; t += step) if (t >= from) out.push({ t: t, name: clock(t) });
	return out;
}

function chart(kind, pts, from, to, v) {
	var s = SCALE[kind], lo = Infinity, hi = -Infinity, out = [];
	pts.forEach(function(p) { if (p[kind] != null && p.t >= from && p.t <= to) { lo = Math.min(lo, p[kind + '_lo']); hi = Math.max(hi, p[kind + '_hi']); } });
	if (lo === Infinity) { lo = s.fair - 3; hi = s.good + 8; }
	lo = Math.floor(lo - 2); hi = Math.ceil(hi + 2);
	if (hi - lo < s.least) { var add = (s.least - (hi - lo)) / 2; lo = Math.floor(lo - add); hi = Math.ceil(hi + add); }
	function x(t) { return (LEFT + (t - from) / (to - from) * (W - LEFT - RIGHT)).toFixed(1); }
	function yy(val) { return TOP + (hi - val) / (hi - lo) * (H - TOP - BOTTOM); }
	function y(val) { return yy(val).toFixed(1); }

	// what counts as good, fair and weak, as faint zones behind the line
	[ [ s.good, hi, COLOR.good ], [ s.fair, s.good, COLOR.fair ], [ lo, s.fair, COLOR.weak ] ].forEach(function(z) {
		var a = Math.max(lo, z[0]), b = Math.min(hi, z[1]);
		if (b > a) out.push('<rect x="' + LEFT + '" y="' + y(b) + '" width="' + (W - LEFT - RIGHT) + '" height="' + (yy(a) - yy(b)).toFixed(1) + '" fill="' + z[2] + '" opacity=".09"/>');
	});
	[ lo, hi, s.fair, s.good ].filter(function(val, k) { return k < 2 || (val > lo + (hi - lo) * 0.14 && val < hi - (hi - lo) * 0.14); }).forEach(function(val) {
		out.push('<text x="' + (LEFT - 4) + '" y="' + (yy(val) + 3.5).toFixed(1) + '" text-anchor="end" font-size="10" fill="currentColor" opacity=".7">' + val + '</text>');
		out.push('<line x1="' + LEFT + '" x2="' + (W - RIGHT) + '" y1="' + y(val) + '" y2="' + y(val) + '" stroke="currentColor" opacity=".15"/>');
	});
	ticks(from, to, v).forEach(function(k) {
		out.push('<line x1="' + x(k.t) + '" x2="' + x(k.t) + '" y1="' + TOP + '" y2="' + (H - BOTTOM) + '" stroke="currentColor" opacity=".1"/>');
		out.push('<text x="' + x(k.t) + '" y="' + (H - 5) + '" text-anchor="' + (+x(k.t) > W - RIGHT - 24 ? 'end' : +x(k.t) < LEFT + 24 ? 'start' : 'middle') +
			'" font-size="10" fill="currentColor" opacity=".7">' + esc(k.name) + '</text>');
	});

	// the line, broken where readings are missing; a reading that found no carrier is a red mark on the floor
	var runs = [], run = null, before = null;
	pts.forEach(function(p) {
		if (p.t < from || p.t > to) return;
		if (p[kind] == null) {
			out.push('<rect x="' + (+x(p.t) - 1).toFixed(1) + '" y="' + (H - BOTTOM - 4) + '" width="2" height="4" fill="' + COLOR.weak + '"/>');
			run = null; before = p.t; return;
		}
		if (!run || p.t - before > v.step * 2.5) runs.push(run = []);
		run.push(p); before = p.t;
	});
	runs.forEach(function(r) {
		if (v.hours) out.push(r.length > 1
			? '<polygon fill="' + COLOR.line + '" opacity=".22" points="' + r.map(function(p) { return x(p.t) + ',' + y(p[kind + '_hi']); })
				.concat(r.slice().reverse().map(function(p) { return x(p.t) + ',' + y(p[kind + '_lo']); })).join(' ') + '"/>'
			: '<line x1="' + x(r[0].t) + '" x2="' + x(r[0].t) + '" y1="' + y(r[0][kind + '_hi']) + '" y2="' + y(r[0][kind + '_lo']) + '" stroke="' + COLOR.line + '" opacity=".4" stroke-width="2"/>');
		out.push(r.length > 1
			? '<polyline fill="none" stroke="' + COLOR.line + '" stroke-width="1.5" stroke-linejoin="round" points="' + r.map(function(p) { return x(p.t) + ',' + y(p[kind]); }).join(' ') + '"/>'
			: '<circle cx="' + x(r[0].t) + '" cy="' + y(r[0][kind]) + '" r="1.8" fill="' + COLOR.line + '"/>');
	});
	out.push('<text x="' + LEFT + '" y="' + (TOP - 6) + '" font-size="11" fill="currentColor" opacity=".85">' + s.name + ', ' + s.unit + '</text>');
	out.push('<line class="fx-cursor" x1="0" x2="0" y1="' + TOP + '" y2="' + (H - BOTTOM) + '" stroke="currentColor" opacity="0"/>');
	return '<svg viewBox="0 0 ' + W + ' ' + H + '" style="width:100%;height:auto;display:block;margin:.2em 0" role="img" aria-label="' + s.name + ' over the last ' + v.name + '">' + out.join('') + '</svg>';
}

// One sentence for all that is shown.
function summary(pts, from, to, v) {
	var n = 0, gaps = 0, p = 0, s = 0, plo = Infinity, phi = -Infinity, slo = Infinity, shi = -Infinity, bands = {};
	pts.forEach(function(q) {
		if (q.t < from || q.t > to) return;
		gaps += q.gaps;
		if (q.rsrp == null || q.sinr == null || !q.n) return;
		n += q.n; p += q.rsrp * q.n; s += q.sinr * q.n;
		plo = Math.min(plo, q.rsrp_lo); phi = Math.max(phi, q.rsrp_hi); slo = Math.min(slo, q.sinr_lo); shi = Math.max(shi, q.sinr_hi);
		if (q.band) bands[q.band] = (bands[q.band] || 0) + q.n;
	});
	if (!n) return gaps ? 'No carrier in any of the ' + gaps + ' readings.' : null;
	var list = Object.keys(bands).sort(function(a, b) { return bands[b] - bands[a]; });
	return 'RSRP ' + (p / n).toFixed(0) + ' dBm on average (' + plo.toFixed(0) + ' to ' + phi.toFixed(0) + '), SINR ' + (s / n).toFixed(0) + ' dB (' + slo.toFixed(0) + ' to ' + shi.toFixed(0) + '). ' +
		(!list.length ? '' : list.length === 1 ? (v.hours ? 'Mostly on ' + list[0] + ' in every hour. ' : 'On ' + list[0] + ' the whole time. ')
			: list.map(function(b) { return b + ' ' + Math.round(bands[b] / n * 100) + ' %'; }).join(', ') + (v.hours ? ' of the time, by each hour’s most used band. ' : ' of the time. ')) +
		(gaps ? gaps + (gaps === 1 ? ' minute' : ' minutes') + ' without a carrier.' : 'No minute without a carrier.');
}

// One reading, or one hour, in words.
function tell(p, v) {
	if (v.hours) return day(p.t) + ', the hour from ' + clock(p.t - 1800) + ': ' + (p.rsrp == null ? 'no carrier in ' + p.gaps + ' readings'
		: 'RSRP ' + p.rsrp.toFixed(1) + ' dBm on average (' + p.rsrp_lo.toFixed(1) + ' to ' + p.rsrp_hi.toFixed(1) + '), SINR ' + p.sinr.toFixed(1) + ' dB (' + p.sinr_lo.toFixed(1) + ' to ' + p.sinr_hi.toFixed(1) + ')' +
		  (p.band ? ', mostly ' + p.band : '') + ', ' + p.n + ' readings' + (p.gaps ? ' and ' + p.gaps + ' without a carrier' : ''));
	return clock(p.t) + ': ' + (p.rsrp == null ? 'no carrier' : 'RSRP ' + p.rsrp.toFixed(1) + ' dBm, SINR ' + p.sinr.toFixed(1) + ' dB' +
		(p.band ? ', ' + p.band + (p.width != null ? ' ' + p.width + ' MHz' : '') : '') + (p.more ? ', ' + p.more + ' more ' + (p.more === 1 ? 'carrier' : 'carriers') + ' listed' : ''));
}

return baseclass.extend({
	section: function() {
		var self = this;
		this.view = VIEWS[0]; this.gone = false; this.pts = [];
		this.said = E('div', { 'style': 'margin:.3em 0' }, 'Asking the router');
		this.charts = E('div', { 'style': 'max-width:62em' });
		this.read = E('div', { 'style': 'min-height:1.5em;font-size:.9em;opacity:.8' });
		this.buttons = VIEWS.map(function(v) { return E('button', { 'class': 'btn cbi-button', 'style': 'margin-right:.3em', 'click': function() { self.pick(v); } }, v.name); });
		this.mark();
		this.look();
		window.setInterval(function() { if (!document.hidden && !self.gone) self.look(); }, EVERY);
		return E('div', {}, [ E('div', { 'style': 'margin:.3em 0' }, this.buttons), this.said, this.charts, this.read ]);
	},

	mark: function() {
		var self = this;
		this.buttons.forEach(function(b, k) { b.className = 'btn cbi-button' + (VIEWS[k] === self.view ? ' cbi-button-action' : ''); });
	},

	pick: function(v) { this.view = v; this.mark(); return this.look(); },

	look: function() {
		var self = this, v = this.view;
		return ask(v.arg).then(function(d) { if (self.view === v) self.draw(d, v); }).catch(function(e) {
			// A restart of the router ends every login; the page above says so. Nothing more is asked then.
			if (/expired|denied/i.test(e.message)) self.gone = true;
			if (self.view !== v) return;
			self.said.textContent = self.gone ? 'Not known now.' : 'The history is not known now (' + e.message + ').';
			self.charts.innerHTML = ''; self.read.textContent = '';
		});
	},

	draw: function(d, v) {
		var self = this, to = v.hours ? Date.now() / 1000 : (d.now || Date.now() / 1000), from = to - v.span, pts = points(d, v.hours);
		// the month begins where the hours kept begin, and shows two days at the least
		if (v.hours && pts.length) from = Math.max(from, Math.min(pts[0].t - 3600, to - 2 * 86400));
		var text = summary(pts, from, to, v);
		this.pts = pts.filter(function(p) { return p.t >= from && p.t <= to; });
		if (!this.pts.length) {
			this.said.textContent = v.hours ? 'No hour is kept yet: an hour is written down when it ends.'
				: d.keeper ? 'The first reading comes within a minute.' : 'No readings: the keeper (fx-signal) is not running.';
			this.charts.innerHTML = ''; this.read.textContent = '';
			return;
		}
		this.said.textContent = text + (!v.hours && !d.keeper ? ' The keeper (fx-signal) is not running now: nothing newer is coming.' : '');
		this.charts.innerHTML = chart('rsrp', pts, from, to, v) + chart('sinr', pts, from, to, v);
		this.read.textContent = REST;
		var svgs = [].slice.call(this.charts.querySelectorAll('svg'));
		function cursor(at) { svgs.forEach(function(o) { var c = o.querySelector('.fx-cursor'); if (at != null) { c.setAttribute('x1', at); c.setAttribute('x2', at); } c.setAttribute('opacity', at != null ? '.5' : '0'); }); }
		svgs.forEach(function(svg) {
			svg.addEventListener('mousemove', function(ev) {
				var box = svg.getBoundingClientRect(), t = from + ((ev.clientX - box.left) / box.width * W - LEFT) / (W - LEFT - RIGHT) * (to - from), best = null;
				self.pts.forEach(function(p) { if (!best || Math.abs(p.t - t) < Math.abs(best.t - t)) best = p; });
				if (!best) return;
				cursor((LEFT + (best.t - from) / (to - from) * (W - LEFT - RIGHT)).toFixed(1));
				self.read.textContent = tell(best, v);
			});
			svg.addEventListener('mouseleave', function() { cursor(null); self.read.textContent = REST; });
		});
	}
});
