// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require view';
'require fs';
'require view.fx.dom as dom';

// The Support file page: one file about the router's state for someone who helps, made by /usr/sbin/fx-report.
// Making it only reads. The file is plain text in a .tar.gz, so its owner can read every line before sending it,
// and what identifies the router, its SIM, its place and the devices on its network is hidden unless the owner
// asks for the full kind. A password, if one is given, is the owner's own: the file is then sealed with plain
// AES-256 that the openssl command opens anywhere.

var E = dom.E, fill = dom.fill;	// text stays text, lists may nest: see view/fx/dom.js
var REP = '/usr/sbin/fx-report';
var PASS = '/var/run/fx-report/pass';	// where the command looks for a password (root only, removed when read)

function state() {
	return fs.exec(REP, [ 'state' ]).then(function(r) {
		try { return JSON.parse(r.stdout); } catch (e) { return { state: 'failed', why: (r.stderr || 'the answer could not be read').split('\n')[0] }; }
	}).catch(function(e) { return { state: 'failed', why: e.message }; });
}

function size(n) { return n >= 1048576 ? (n / 1048576).toFixed(1) + ' MB' : Math.max(1, Math.round(n / 1024)) + ' kB'; }

return view.extend({
	handleSaveApply: null, handleSave: null, handleReset: null,

	load: function() { return state(); },

	render: function(d) {
		var self = this;
		this.said = E('p', {});
		this.made = E('div', {});
		this.hide = E('input', { 'type': 'checkbox', 'checked': 'checked', 'id': 'fxr-hide' });
		this.pass = E('input', { 'type': 'password', 'class': 'cbi-input-password', 'style': 'width:17em', 'autocomplete': 'new-password', 'placeholder': 'none: the file stays open' });
		this.again = E('input', { 'type': 'password', 'class': 'cbi-input-password', 'style': 'width:17em;margin-left:.5em', 'autocomplete': 'new-password', 'placeholder': 'once more' });
		this.go = E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': function() { return self.start(); } }, 'Make the file');
		this.take(d);
		if (d.state === 'working') this.wait();
		return E('div', {}, [
			E('h2', {}, 'Support file'),
			E('p', {}, 'One file that tells someone who helps you what state this router is in: its logs, its network and Wi-Fi state, the cellular connection and its history, and all settings. Making it changes nothing and sends nothing. It is plain text in a .tar.gz: open it and read it before you pass it on.'),
			E('div', { 'style': 'margin:.6em 0' }, [ this.hide, E('label', { 'for': 'fxr-hide', 'style': 'margin-left:.4em' },
				'Hide what identifies this router, its SIM, its place and the devices on the network') ]),
			E('p', { 'style': 'opacity:.8;margin:.2em 0 .8em 1.7em' }, 'Hidden then: hardware addresses, public IP addresses, Wi-Fi network names, IMEI, IMSI and SIM number, phone numbers, the position, the cell and tower, the serial number, the names of DHCP clients, the local domain and the name of the router, key fingerprints. Keys and passwords are hidden either way; text messages and key files are never read.'),
			E('div', { 'style': 'margin:.6em 0' }, [ E('span', { 'style': 'margin-right:.6em' }, 'Password (your own choice, optional):'), this.pass, this.again ]),
			E('div', { 'style': 'margin:.8em 0' }, [ this.go ]),
			this.said,
			this.made
		]);
	},

	start: function() {
		var self = this, p = this.pass.value, args = [ 'start' ];
		this.said.style.color = '#c62828';
		if (p !== this.again.value) { fill(this.said, 'The two passwords are not the same.'); return; }
		if (!this.hide.checked) {
			if (!confirm('The full kind names this router, its SIM, where it stands and every device on its network. Make it?')) return;
			args.push('full');
		}
		this.said.style.color = ''; fill(this.said, 'Starting…'); this.go.disabled = true;
		// The password never goes among the arguments, where the process list would show it, and rpcd lets a page
		// give a command no environment: it goes into a file only root reads, which the command reads and removes.
		if (p) args.push('sealed');
		return (p ? fs.write(PASS, p + '\n', 384) : Promise.resolve()).then(function() { return fs.exec(REP, args); }).then(function(r) {
			if (r.code !== 0) { self.go.disabled = false; self.said.style.color = '#c62828'; fill(self.said, 'Not started: ' + ((r.stdout || r.stderr || 'it ended with ' + r.code).split('\n')[0])); return; }
			self.pass.value = ''; self.again.value = '';
			self.wait();
		}).catch(function(e) { self.go.disabled = false; self.said.style.color = '#c62828'; fill(self.said, 'Not started: ' + e.message); });
	},

	wait: function() {
		var self = this;
		this.go.disabled = true;
		window.setTimeout(function() {
			state().then(function(d) { self.take(d); if (d.state === 'working') self.wait(); });
		}, 1000);
	},

	fetch: function(d) {
		var self = this;
		return fs.read_direct(d.file, 'blob').then(function(b) {
			var u = URL.createObjectURL(b), a = E('a', { 'href': u, 'download': d.name, 'style': 'display:none' });
			document.body.appendChild(a); a.click(); document.body.removeChild(a);
			window.setTimeout(function() { URL.revokeObjectURL(u); }, 10000);
		}).catch(function(e) { self.said.style.color = '#c62828'; fill(self.said, 'The file could not be fetched: ' + e.message); });
	},

	take: function(d) {
		var self = this;
		this.said.style.color = '';
		if (d.can_seal === false) { this.pass.disabled = this.again.disabled = true; this.pass.placeholder = 'needs the package openssl-util'; }
		if (d.state === 'working') { fill(this.said, 'Working: ' + (d.step || '')); fill(this.made, []); return; }
		this.go.disabled = false;
		if (d.state === 'failed') { this.said.style.color = '#c62828'; fill(this.said, 'It failed: ' + (d.why || 'no reason was given')); fill(this.made, []); return; }
		if (d.state !== 'done' || d.gone) { fill(this.said, d.gone ? 'The last file is no longer on the router (it is kept in memory and goes at a restart).' : 'No file has been made since the router started.'); fill(this.made, []); return; }
		var sealed = d.sealed === 'yes';
		fill(this.said, []);
		fill(this.made, [
			E('p', {}, [ E('strong', {}, d.name), ' (' + size(d.bytes) + ', ' + d.files + ' files), made ' + d.made + '. ',
				d.kind === 'full' ? E('strong', { 'style': 'color:#c62828' }, 'Full kind: it names this router, its SIM, its place and its clients. ') : 'Identities are hidden. ',
				sealed ? 'Sealed with your password.' : 'Not sealed: anyone who has the file can read it.' ]),
			E('div', { 'style': 'margin:.6em 0' }, [
				E('button', { 'class': 'btn cbi-button cbi-button-action', 'click': function() { return self.fetch(d); } }, 'Download'),
				E('button', { 'class': 'btn cbi-button cbi-button-remove', 'style': 'margin-left:.6em', 'click': function() {
					return fs.exec(REP, [ 'clean' ]).then(function() { return state(); }).then(function(n) { self.take(n); });
				} }, 'Remove it from the router')
			]),
			sealed ? [ E('p', {}, 'To open it, on any computer with the openssl command (Linux, macOS, Git Bash or WSL on Windows); it asks for your password:'),
				E('pre', { 'style': 'white-space:pre-wrap;word-break:break-all' },
					'openssl enc -d -aes-256-cbc -pbkdf2 -iter ' + d.rounds + ' -md sha256 -in ' + d.name + ' -out ' + d.name.replace(/\.enc$/, '')) ] : []
		]);
	}
});
