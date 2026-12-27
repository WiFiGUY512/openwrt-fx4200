// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require view';
'require fs';
'require ui';
'require view.fx.radio as radio';
'require view.fx.usage as usage';
'require view.fx.bands as bands';
'require view.fx.speed as speed';
'require view.fx.dom as dom';

// The Cellular page: how the connection does, why it does not, and the few
// things a person can do about it with nobody else to ask. All of it comes
// from /usr/sbin/fx-control on the router: it needs no internet.

var E = dom.E, fill = dom.fill;	// text stays text, lists may nest: see view/fx/dom.js
var CTL = '/usr/sbin/fx-control';
var LOOK = 3000, RADIO = 15000, SILENT = 30000;
var COLOR = { ok: '#1a7f37', bad: '#c62828', wait: '#9a6700' };

var SIM = { ready: 'ready', pin: 'asks for its PIN', puk: 'locked, needs its PUK', refused: 'refused by the carrier',
	locked: 'the modem is locked to another carrier', starting: 'being read', none: 'no SIM found' };
var REG = { 'registered': 'on the carrier’s network', 'registration-denied': 'the carrier says no',
	'not-registered-searching': 'looking for a carrier', 'not-registered': 'not on a network' };

function ago(s) {
	if (s < 60) return 'just now';
	if (s < 5400) return Math.round(s / 60) + ' min ago';
	return Math.round(s / 3600) + ' h ago';
}

function upper(s) { return s ? s.charAt(0).toUpperCase() + s.slice(1) : s; }

function call(word) {
	var limit = word === 'radio' ? 28 : 10;
	// A request cut off by a restart may never end, and the next one waits for it: so each has its limit here.
	return Promise.race([
		fs.exec(CTL, [ word ]).then(function(r) {
			if (r.code !== 0) throw new Error(r.stderr || r.stdout || 'it ended with ' + r.code);
			return r.stdout || '';
		}),
		// LuCI sends with the next drawn frame, and draws none out of sight: the time counts from there.
		new Promise(function(ok, no) {
			window.requestAnimationFrame(function() {
				window.setTimeout(function() { no(new Error('no answer in ' + limit + ' s')); }, limit * 1000);
			});
		})
	]);
}

// A restart of the router ends every login: that is not a router that does not answer.
function loggedOut(e) { return /session is expired|access denied|permission denied/i.test(e); }

// headline is the one line that matters, and its colour. The traffic check
// comes before "connected": a session can be up and carry nothing.
function headline(d) {
	var jobs = d.jobs || {};
	if (jobs.modem && jobs.modem.running) return [ 'wait', 'Restarting the modem', 'About a minute. Wi-Fi and the LAN ports carry on.' ];
	if (!d.there) return [ 'bad', 'No cellular connection is set up', 'The router has no interface "' + d.interface + '".' ];
	if (d.up && jobs.check && jobs.check.running) return [ 'wait', 'Connected, testing the internet', 'Up to a minute and a half.' ];
	if (d.up && d.verdict) return d.verdict.works === 'yes'
		? [ 'ok', 'Internet works over cellular', 'Tested ' + ago(d.verdict.ago) + ': ' + d.verdict.says ]
		: [ 'bad', 'Connected, but the internet does not work', d.verdict.says + ' (tested ' + ago(d.verdict.ago) + ')' ];
	if (d.up) return [ 'wait', 'Connected, not tested yet', 'The router tests it by itself within a minute.' ];
	if (d.pending) return [ 'wait', 'Connecting', d.doing || 'The router is starting the connection.' ];
	if (d.why) return [ 'bad', 'Not connected', d.why.says || d.why.code ];
	return [ 'wait', 'Not connected', d.doing || 'The router has not said why yet.' ];
}

return view.extend({
	handleSave: null, handleSaveApply: null, handleReset: null,

	load: function() { return call('look').catch(function(e) { return { failed: e.message }; }); },

	render: function(first) {
		var self = this;
		this.head = E('div', { 'style': 'font-size:1.6em;font-weight:600;line-height:1.3' });
		this.sub = E('div', { 'style': 'margin:.3em 0 1em' });
		this.facts = E('table', { 'class': 'table' });
		this.radio = E('table', { 'class': 'table' }, this.rows([ [ 'SIM', 'asking the modem' ] ]));
		this.hist = E('pre', { 'style': 'max-height:24em;overflow:auto;white-space:pre-wrap;display:none' });
		this.buttons = {
			retry: this.button('retry', 'Try again now', 'Starts the connection again without waiting for the next try'),
			check: this.button('check', 'Test the internet', 'Sends real traffic over cellular alone'),
			modem: this.button('modem', 'Restart the modem', 'Restarts the modem, not the router')
		};
		this.heard = this.drawn = Date.now();
		this.take(first);
		this.lookLater(); this.askRadio();
		// LuCI sends nothing from a page out of sight, so what stands there is old when a person
		// comes back: say so and ask at once, and never leave old news standing as if it were new.
		window.setInterval(function() {
			var quiet = Date.now() - self.heard, seen = Date.now() - self.drawn < 5000 && !document.hidden;
			window.requestAnimationFrame(function() { self.drawn = Date.now(); });
			if (self.out) return;
			if (!seen) { self.asleep = true; return; }
			if (self.asleep) {
				self.asleep = false; self.heard = Date.now() - SILENT + 12000;
				if (quiet > 2 * LOOK) { self.say([ 'wait', 'Asking the router', 'One moment.' ]); self.look(); }
			}
			else if (quiet > SILENT) self.take({ failed: 'nothing heard for ' + Math.round(quiet / 1000) + ' s' });
		}, 1000);
		return E('div', {}, [
			E('h2', {}, 'Cellular'),
			this.head, this.sub,
			E('div', { 'style': 'margin-bottom:1em' }, [ this.buttons.retry, ' ', this.buttons.check, ' ', this.buttons.modem ]),
			this.facts,
			E('h3', {}, 'SIM and signal'), this.radio,
			E('h3', {}, 'Carriers and cell'), radio.section(),
			E('h3', {}, 'Bands'), bands.section(), this.speeds(),
			E('h3', {}, 'Data used'), usage.section(),
			E('h3', {}, 'History'),
			E('p', {}, 'Kept on the router, also through a restart.'),
			E('div', { 'style': 'margin-bottom:.5em' }, [
				E('button', { 'class': 'btn cbi-button', 'click': function() { return self.history(false); } }, 'Show history'), ' ',
				E('button', { 'class': 'btn cbi-button', 'click': function() { return self.history(true); } }, 'Save it as a file')
			]),
			this.hist
		]);
	},

	// the speed readings, tied to the band choice: neither starts while the other is at work
	speeds: function() {
		var block = speed.section(bands);
		bands.wait = function() { return speed.busy(); };
		bands.changed = function() { speed.draw(); };
		return block;
	},

	rows: function(list) {
		return list.filter(function(r) { return r[1] != null && r[1] !== ''; }).map(function(r) {
			return E('tr', { 'class': 'tr' }, [ E('td', { 'class': 'td left', 'style': 'width:30%' }, r[0]), E('td', { 'class': 'td left' }, r[1]) ]);
		});
	},

	button: function(word, name, says) {
		var self = this;
		return E('button', { 'class': 'btn cbi-button cbi-button-action', 'title': says, 'click': function() { return self.act(word, name); } }, name);
	},

	act: function(word, name) {
		var self = this;
		if ((word === 'modem' || word === 'retry') && bands.busy()) { alert('A band change is being tried right now. Restarting the modem or the connection would spoil the trial: wait until the Bands section says how it ended.'); return; }
		if (word === 'modem' && !confirm('Restart the modem? The cellular connection drops for about a minute. Wi-Fi and the LAN ports carry on.')) return;
		if (word === 'retry' && this.last && this.last.up && !confirm('It is connected. Drop the connection and start it again?')) return;
		this.say([ 'wait', name + ': asked', 'The router is on it.' ]);
		return call(word).then(function() { return self.look(); }, function(e) {
			if (loggedOut(e.message)) return self.take({ failed: e.message });
			ui.addNotification(null, E('p', {}, name + ' did not start: ' + e.message), 'error');
		});
	},

	// Each look follows the one before it, so that a slow router is not asked twice at once.
	look: function() {
		var self = this;
		return call('look').catch(function(e) { return { failed: e.message }; }).then(function(t) { self.take(t); });
	},
	lookLater: function() {
		var self = this;
		if (this.out) return;
		window.setTimeout(function() { self.look().then(function() { self.lookLater(); }); }, LOOK);
	},
	askRadio: function() {
		var self = this;
		call('radio').then(function(t) {
			var r = JSON.parse(t), sig = [];
			[ [ 'lte', 'LTE' ], [ '5g', '5G' ] ].forEach(function(b) {
				if (r[b[0]] && r[b[0]].rsrp) sig.push(b[1] + ' ' + r[b[0]].rsrp + ' dBm');
			});
			fill(self.radio, self.rows([ [ 'SIM', SIM[r.sim] || r.sim ], [ 'Network', REG[r.registration] || r.registration ],
				[ 'Carrier', r.carrier ], [ 'Signal', sig.join(', ') || 'none heard' ], [ 'Path to the modem', r.data_path ] ]));
		}).catch(function(e) {
			// The modem is blamed only when the router itself answers.
			var well = !self.out && !self.failed && !/XHR|expired|denied|no answer/i.test(e.message);
			fill(self.radio, self.rows([ [ 'SIM', well ? 'the modem does not answer' : 'not known now' ] ]));
		}).then(function() { if (!self.out) window.setTimeout(function() { self.askRadio(); }, RADIO); });
	},

	take: function(t) {
		var d = null, h;
		if (typeof t === 'string') { try { d = JSON.parse(t); } catch (e) { t = { failed: 'its answer could not be read' }; } }
		if (!d) {
			// What was known is no longer, so it goes.
			var why = String(t.failed).split('\n')[0];
			this.failed = true; this.out = this.out || loggedOut(why);
			h = this.out ? [ 'wait', 'You are logged out', 'The router restarted, or the login ran out. Reload this page and log in again.' ]
				: [ 'bad', 'The router does not answer', 'It may be restarting, which takes a minute or two. This page keeps trying. (' + why + ')' ];
			fill(this.facts, []);
			fill(this.radio, this.rows([ [ 'SIM', 'not known now' ] ]));
			for (var b in this.buttons) this.buttons[b].disabled = true;
		} else {
			h = headline(d); this.last = d; this.failed = false; this.heard = Date.now();
			var jobs = d.jobs || {}, self = this;
			fill(this.facts, this.rows([
				[ 'Connection', d.up ? d.connection : null ],
				[ 'Up for', d.up ? (d.seconds < 90 ? d.seconds + ' s' : Math.round(d.seconds / 60) + ' min') : null ],
				[ 'Last try', d.up || d.tried == null ? null : (d.tried < 60 ? d.tried + ' s ago' : ago(d.tried)) + ', failed' ],
				// The reason in brackets is the headline's already.
				[ 'Next', d.up ? null : upper((d.retry || '').replace(/ \([A-Z_]+: .*\)/, '')) ],
				[ 'Modem restart', jobs.modem && !jobs.modem.running ? jobs.modem.says + ' (' + ago(jobs.modem.ago || 0) + ')' : null ],
				[ 'Error word', d.why ? d.why.code : null ],
				[ 'Router', 'running for ' + Math.round(d.uptime / 60) + ' min, clock ' + d.clock ]
			]));
			var busy = Object.keys(jobs).some(function(k) { return jobs[k].running; });
			Object.keys(this.buttons).forEach(function(k) { self.buttons[k].disabled = busy; });
			this.buttons.retry.disabled = busy || !!d.pending || !d.there;
			this.buttons.check.disabled = busy || !d.up;
		}
		this.say(h);
	},

	say: function(h) {
		this.head.style.color = COLOR[h[0]];
		fill(this.head, h[1]); fill(this.sub, upper(h[2]));
	},

	history: function(save) {
		var pre = this.hist;
		return call('history').then(function(t) {
			t = t || 'Nothing recorded yet.\n';
			if (!save) { pre.style.display = ''; pre.textContent = t; pre.scrollTop = pre.scrollHeight; return; }
			var a = E('a', { 'href': URL.createObjectURL(new Blob([ t ], { 'type': 'text/plain' })), 'download': 'fx4200-cellular-history.txt' });
			document.body.appendChild(a); a.click(); a.remove(); URL.revokeObjectURL(a.href);
		}, function(e) { ui.addNotification(null, E('p', {}, 'The history could not be read: ' + e.message), 'error'); });
	}
});
