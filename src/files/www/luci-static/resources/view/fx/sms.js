// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require view';
'require fs';
'require ui';
'require view.fx.dom as dom';

// The Messages page: the text messages the SIM and the modem hold, as /usr/sbin/fx-sms reads them from the modem's
// message service. Reading changes nothing: a message that was not read stays so on the SIM. A long message comes
// in parts; they are put together here. Sending is the one thing here that is not reading: the text goes out under
// the SIM's number, and the carrier may charge for it.

var E = dom.E, fill = dom.fill;	// text stays text, lists may nest: see view/fx/dom.js
var SMS = '/usr/sbin/fx-sms';

function look() {
	return fs.exec(SMS, [ 'show' ]).then(function(r) {
		if (r.code !== 0) return { error: (r.stderr || 'it ended with ' + r.code).split('\n')[0] };
		try { return JSON.parse(r.stdout); } catch (e) { return { error: 'the answer could not be read' }; }
	}).catch(function(e) { return { error: e.message }; });
}

// Parts of one long message share sender and reference. Missing parts leave a mark, not a silent gap.
function join(list) {
	var out = [], long = {};
	list.forEach(function(e) {
		var m = e.message;
		if (!e.understood || !m) { out.push({ store: e.store, kind: e.kind, who: '', when: '', text: null, n: 1 }); return; }
		var who = m.from != null ? m.from : m.to, one = { store: e.store, kind: e.kind, who: who, sent: m.from == null, when: m.when || '', text: m.text, n: 1 };
		if (m.parts > 1) {
			var key = e.store + '|' + who + '|' + m.ref + '|' + m.parts, w = long[key];
			if (!w) { w = long[key] = { store: e.store, kind: e.kind, who: who, sent: one.sent, when: one.when, part: [], parts: m.parts, n: 0 }; out.push(w); }
			if (w.part[m.part] == null) { w.part[m.part] = m.text; w.n++; }
			if (one.when && (!w.when || one.when < w.when)) w.when = one.when;
			if (e.kind === 'received, not read') w.kind = e.kind;
			return;
		}
		out.push(one);
	});
	out.forEach(function(w) {
		if (!w.part) return;
		for (var t = '', i = 1; i <= w.parts; i++) t += w.part[i] != null ? w.part[i] : ' [part ' + i + ' of ' + w.parts + ' is not there] ';
		w.text = t;
	});
	return out.sort(function(a, b) { return a.when < b.when ? 1 : a.when > b.when ? -1 : 0; });
}

// How many messages a text will take: 160 plain characters or 70 others in one, 153 or 67 in each part of a long one.
var PLAIN = '@£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !"#¤%&\'()*+,-./0123456789:;<=>?¡ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà', TWO = '^{}\\[~]|€';
function size(text) {
	var n = 0, plain = true, i;
	for (i = 0; i < text.length && plain; i++) { if (TWO.indexOf(text[i]) >= 0) n += 2; else if (PLAIN.indexOf(text[i]) >= 0) n++; else plain = false; }
	if (!plain) n = text.length;
	var one = plain ? 160 : 70, each = plain ? 153 : 67;
	return { chars: n, parts: n <= one ? 1 : Math.ceil(n / each), left: n <= one ? one - n : Math.ceil(n / each) * each - n };
}

function when(s) {
	var d = s ? new Date(s) : null;
	return d && !isNaN(d) ? d.toLocaleString() : '';
}

return view.extend({
	handleSaveApply: null, handleSave: null, handleReset: null,

	load: function() { return look(); },

	render: function(d) {
		this.line = E('p', {});
		this.table = E('table', { 'class': 'table' });
		this.take(d);
		var self = this;
		var to = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 'number, with + and the country code', 'style': 'width:17em', 'maxlength': 16 }),
			text = E('textarea', { 'class': 'cbi-input-textarea', 'rows': 2, 'style': 'width:100%;max-width:46em', 'placeholder': 'text' }),
			counts = E('span', { 'style': 'opacity:.8;margin-left:.8em' }), said = E('span', { 'style': 'margin-left:.8em' });
		function count() {
			var z = size(text.value);
			counts.textContent = text.value ? z.parts + (z.parts === 1 ? ' message' : ' messages') + ', ' + z.left + ' characters left' + (z.parts > 6 ? ': too long, 6 is the most' : '') : '';
			return z;
		}
		text.addEventListener('input', count);
		var send = E('button', { 'class': 'btn cbi-button cbi-button-apply', 'title': 'It goes out under the SIM’s number. The carrier may charge for it.', 'click': function() {
			var n = to.value.replace(/[\s().-]/g, ''), z = count();
			said.style.color = '#c62828';
			if (!/^\+?[0-9]{3,15}$/.test(n)) { said.textContent = 'The number must be 3 to 15 digits, with + in front for another country.'; return; }
			if (!text.value) { said.textContent = 'There is no text.'; return; }
			if (z.parts > 6) { said.textContent = 'The text is too long.'; return; }
			said.textContent = '';
			if (!confirm('Send this text to ' + n + '?' + (z.parts > 1 ? ' It goes as ' + z.parts + ' messages.' : ''))) return;
			send.disabled = true; said.style.color = ''; said.textContent = 'Sending…';
			return fs.exec(SMS, [ 'send', n, text.value ]).then(function(r) {
				var a; try { a = JSON.parse(r.stdout); } catch (e) { a = { sent: false, why: (r.stderr || 'no answer').split('\n')[0] }; }
				if (a.sent) { said.style.color = '#1a7f37'; said.textContent = 'Sent to ' + n + (a.parts > 1 ? ' as ' + a.parts + ' messages' : '') + '.'; text.value = ''; count(); }
				else { said.style.color = '#c62828'; said.textContent = 'Not sent: ' + a.why + (a.parts_sent ? ' (' + a.parts_sent + ' of ' + a.parts + ' parts went out)' : '') +
					(a.qmi_error > 0 ? ' [modem error ' + a.qmi_error + (a.cause >= 0 ? ', cause ' + a.cause : '') + ']' : '') + '.'; }
			}).catch(function(e) { said.style.color = '#c62828'; said.textContent = 'Not sent: ' + e.message; }).then(function() { send.disabled = false; });
		} }, 'Send');
		return E('div', {}, [
			E('h2', {}, 'Messages'),
			E('div', { 'style': 'margin-bottom:1em' }, [ E('div', { 'style': 'margin-bottom:.3em' }, [ to, counts ]), text, E('div', { 'style': 'margin-top:.3em' }, [ send, said ]) ]),
			this.line,
			E('div', { 'style': 'margin-bottom:.8em' }, E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': function() {
				return look().then(function(d) { self.take(d); });
			} }, 'Read again')),
			this.table,
			E('p', { 'style': 'opacity:.8' }, 'Text messages on the SIM and in the modem. Looking at them here changes nothing: they stay where they are, and one that was not read stays so.')
		]);
	},

	take: function(d) {
		if (d.error) { this.line.style.color = '#c62828'; fill(this.line, 'The messages could not be read: ' + d.error); fill(this.table, []); return; }
		var all = join(d.messages || []), fresh = all.filter(function(m) { return m.kind === 'received, not read'; }).length;
		this.line.style.color = '';
		fill(this.line, all.length ? all.length + (all.length === 1 ? ' message' : ' messages') + (fresh ? ', ' + fresh + ' not read yet' : '') +
			(d.count > all.length ? ' (kept as ' + d.count + ' parts)' : '') : 'No messages.');
		var rows = all.map(function(m) {
			var b = m.kind === 'received, not read' ? 'font-weight:bold' : '';
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td', 'style': 'white-space:nowrap;' + b }, when(m.when)),
				E('td', { 'class': 'td', 'style': 'white-space:nowrap;' + b }, (m.sent ? 'to ' : '') + m.who),
				E('td', { 'class': 'td', 'style': 'white-space:pre-wrap;word-break:break-word;' + b }, m.text != null ? m.text : '(a kind of message this page does not understand)'),
				E('td', { 'class': 'td', 'style': 'white-space:nowrap;opacity:.8' }, m.kind.replace('received, ', '') + ', ' + m.store)
			]);
		});
		if (rows.length) rows.unshift(E('tr', { 'class': 'tr table-titles' }, [ 'When', 'From', 'Message', 'State' ].map(function(t) { return E('th', { 'class': 'th' }, t); })));
		fill(this.table, rows);
	}
});
