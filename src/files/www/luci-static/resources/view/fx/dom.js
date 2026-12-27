// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Christopher Griffin
'use strict';
'require baseclass';

// How this port's pages put together what they show.
// LuCI's own E() adds a list of children as they are: an element is added, anything else becomes text, so a list
// inside the list prints as "[object ...]" and an empty place as "null". A lone child that is not a list it sets as
// HTML. Much of what these pages show comes from outside: a text message and its sender, a name the network gives,
// what a tool says when it fails. None of that may ever be read as HTML. So every page here builds with:
//   dom.E(tag, attrs, children)   as E(), the children first made one flat list: text stays text, lists may nest,
//                                 empty places are left out
//   dom.fill(node, children)      as L.dom.content(), the same way
// A page takes them with:  var E = dom.E, fill = dom.fill;

function flat(c, out) {
	out = out || [];
	if (Array.isArray(c)) c.forEach(function(x) { flat(x, out); });
	else if (c != null && c !== '') out.push(L.dom.elem(c) ? c : String(c));
	return out;
}

return baseclass.extend({
	flat: flat,
	E: function(tag, attrs, children) {
		// E('p', 'text') and E('p', [ ... ]): the attributes may be left out
		if (attrs != null && (typeof attrs !== 'object' || Array.isArray(attrs) || L.dom.elem(attrs))) { children = attrs; attrs = null; }
		return L.dom.create(tag, attrs, flat(children));
	},
	fill: function(node, children) { return L.dom.content(node, flat(children)); }
});
