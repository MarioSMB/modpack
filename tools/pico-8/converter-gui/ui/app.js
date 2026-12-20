// PICO-8 Cart Converter: browser side. Talks to server.mjs on 127.0.0.1 with a per-launch token.

const $ = (id) => document.getElementById(id);
const el = (tag, props = {}, ...kids) => {
	const n = document.createElement(tag);
	for (const [k, v] of Object.entries(props)) {
		if (v == null || v === false) continue;
		if (k === 'class') n.className = v;
		else if (k === 'text') n.textContent = v;
		else if (k.startsWith('on')) n.addEventListener(k.slice(2), v);
		else if (k in n && typeof v !== 'string') n[k] = v;
		else n.setAttribute(k, v);
	}
	for (const kid of kids.flat()) if (kid != null && kid !== false) n.append(kid instanceof Node ? kid : document.createTextNode(String(kid)));
	return n;
};

// ---------------------------------------------------------------- session token & API

const fromHash = /(?:^|[#&])t=([0-9a-f]+)/.exec(location.hash);
if (fromHash) { sessionStorage.setItem('p8token', fromHash[1]); history.replaceState(null, '', location.pathname); }
const TOKEN = sessionStorage.getItem('p8token') || '';

async function api(path, { method = 'GET', json, body, raw = false } = {}) {
	const headers = { 'X-P8-Token': TOKEN };
	if (json !== undefined) { headers['Content-Type'] = 'application/json'; body = JSON.stringify(json); }
	let res;
	try { res = await fetch(path, { method, headers, body }); }
	catch { throw new Error('The converter has stopped. Start it again from its launcher.'); }
	if (raw) { if (!res.ok) throw new Error((await res.json().catch(() => ({}))).error || res.statusText); return res; }
	const data = await res.json().catch(() => ({ error: res.statusText }));
	if (!res.ok) throw new Error(data.error || res.statusText);
	return data;
}

// ---------------------------------------------------------------- state

const settings = Object.assign({ dest: '', category: '', policy: 'skip', foldersAsCats: false, preset: 'user' }, JSON.parse(localStorage.getItem('p8conv') || '{}'));
const saveSettings = () => localStorage.setItem('p8conv', JSON.stringify(settings));
let config = null;
let library = null;
const carts = []; // { key, file, inputName, relDir, status, res, stem, selected, saved, error, node }
let keySeq = 0;
let palette = [];

// ---------------------------------------------------------------- toasts

function toast(msg, kind = '') {
	const t = el('div', { class: `toast ${kind}`, text: msg });
	$('toasts').append(t);
	setTimeout(() => t.remove(), kind === 'error' ? 6000 : 3200);
}

// ---------------------------------------------------------------- helpers

const kb = (n) => n >= 1024 * 1024 ? `${(n / 1048576).toFixed(1)} MB` : n >= 1024 ? `${Math.round(n / 1024)} KB` : `${n} B`;
const plural = (n, w, p = w + 's') => `${n} ${n === 1 ? w : p}`;
const stemOf = (name) => name.replace(/\.p8$/i, '');
const cleanStem = (s) => s.replace(/\.p8(\.png)?$/i, '').replace(/[^A-Za-z0-9._-]+/g, '_').replace(/^[._]+/, '') || 'cart';
const cleanCat = (c) => String(c || '').split(/[\\/]+/).map((s) => s.trim().replace(/[^A-Za-z0-9 _.-]+/g, '_').replace(/^\.+/, '').replace(/\s+/g, '_').toLowerCase()).filter((s) => s && s !== '..').join('/');

function categoryFor(c) {
	const parts = [cleanCat(settings.category)];
	if (settings.foldersAsCats && c.relDir) parts.push(cleanCat(c.relDir));
	return parts.filter(Boolean).join('/');
}

function existingSet() {
	return new Set((library?.carts || []).map((c) => c.path.toLowerCase()));
}

function hexToPal(ch) {
	const v = parseInt(ch, 32); // 0-9a-v: 0..31, PICO-8's extended label palette
	return Number.isFinite(v) ? v & 31 : 0;
}

// ---------------------------------------------------------------- adding files

const QUEUE = [];
let active = 0;
const CONCURRENCY = 4;

function wanted(name, fromFolder) {
	const n = name.toLowerCase();
	if (n.endsWith('.p8.png') || n.endsWith('.p8')) return true;
	return !fromFolder && (n.endsWith('.png') || n.endsWith('.lua'));
}

function addFiles(list) {
	let added = 0, ignored = 0;
	for (const { file, relDir = '', fromFolder = false } of list) {
		if (!wanted(file.name, fromFolder)) { ignored++; continue; }
		const c = { key: ++keySeq, file, inputName: file.name, relDir, status: 'converting', res: null, stem: cleanStem(file.name), selected: true, saved: null, error: null, node: null };
		carts.push(c);
		QUEUE.push(c);
		added++;
	}
	if (ignored) toast(`Ignored ${plural(ignored, 'file')} that ${ignored === 1 ? 'is' : 'are'} not a cartridge.`);
	render();
	pump();
	return added;
}

function pump() {
	while (active < CONCURRENCY && QUEUE.length) {
		const c = QUEUE.shift();
		active++;
		convert(c).finally(() => { active--; pump(); if (!active && !QUEUE.length) render(); });
	}
}

async function convert(c) {
	try {
		const res = await api(`/api/convert?name=${encodeURIComponent(c.inputName)}`, { method: 'POST', body: c.file });
		c.res = res;
		if (!res.ok) { c.status = 'error'; c.error = res.error; c.selected = false; }
		else {
			c.stem = stemOf(res.name);
			c.status = res.warnings.length ? 'warn' : 'ready';
			if (res.check && !res.check.ok) c.selected = false; // the compiler rejected it, so it would not start in-game
		}
	} catch (e) {
		c.status = 'error'; c.error = e.message; c.selected = false;
	}
	updateCard(c);
	updateChrome();
}

async function entriesToFiles(items) {
	const out = [];
	const readAll = (reader) => new Promise((resolve) => {
		const acc = [];
		const step = () => reader.readEntries((batch) => { if (!batch.length) resolve(acc); else { acc.push(...batch); step(); } }, () => resolve(acc));
		step();
	});
	async function walk(entry, dir, depth, fromFolder) {
		if (entry.isFile) {
			const file = await new Promise((resolve) => entry.file(resolve, () => resolve(null)));
			if (file) out.push({ file, relDir: dir, fromFolder });
		} else if (entry.isDirectory && depth < 8) {
			const kids = await readAll(entry.createReader());
			const sub = dir ? `${dir}/${entry.name}` : entry.name;
			for (const k of kids) await walk(k, sub, depth + 1, true);
		}
	}
	for (const it of items) {
		const entry = it.webkitGetAsEntry?.();
		if (entry) await walk(entry, '', 0, false);
		else { const f = it.getAsFile?.(); if (f) out.push({ file: f }); }
	}
	return out;
}

// ---------------------------------------------------------------- rendering cards

function badgeFor(c) {
	switch (c.status) {
		case 'converting': return el('span', { class: 'badge busy' }, el('span', { class: 'spinner' }), ' Converting');
		case 'ready': return el('span', { class: 'badge ok', text: 'Ready' });
		case 'warn': return c.res?.check?.ok === false ? el('span', { class: 'badge error', text: 'Will not run' }) : el('span', { class: 'badge warn', text: 'Check notes' });
		case 'error': return el('span', { class: 'badge error', text: 'Failed' });
		case 'saved': return el('span', { class: 'badge saved', text: c.saved?.status === 'overwritten' ? 'Replaced' : 'Saved' });
		case 'skipped': return el('span', { class: 'badge skipped', text: 'Skipped' });
		default: return null;
	}
}

function thumbFor(c) {
	const wrap = el('div', { class: 'thumb' });
	const lower = c.inputName.toLowerCase();
	if (lower.endsWith('.png')) {
		const canvas = el('canvas', { width: 128, height: 128 });
		const url = URL.createObjectURL(c.file);
		const img = new Image();
		img.onload = () => {
			const g = canvas.getContext('2d');
			g.imageSmoothingEnabled = false;
			if (img.width === 160 && img.height === 205) g.drawImage(img, 16, 24, 128, 128, 0, 0, 128, 128);
			else { const s = Math.min(128 / img.width, 128 / img.height); g.drawImage(img, (128 - img.width * s) / 2, (128 - img.height * s) / 2, img.width * s, img.height * s); }
			URL.revokeObjectURL(url);
		};
		img.onerror = () => { URL.revokeObjectURL(url); wrap.replaceChildren(el('div', { class: 'noimg', text: 'unreadable image' })); };
		img.src = url;
		wrap.append(canvas);
	} else if (lower.endsWith('.p8')) {
		const canvas = el('canvas', { width: 128, height: 128 });
		wrap.append(canvas);
		c.file.text().then((t) => {
			const m = /^__label__\s*\r?\n([\s\S]*?)(?:^__\w+__\s*$|(?![\s\S]))/m.exec(t);
			if (!m || !palette.length) { wrap.replaceChildren(el('div', { class: 'noimg', text: 'no label' })); return; }
			const rows = m[1].split(/\r?\n/).filter(Boolean).slice(0, 128);
			const g = canvas.getContext('2d'), img = g.createImageData(128, 128);
			rows.forEach((row, y) => { for (let x = 0; x < 128; x++) { const col = palette[hexToPal(row[x] || '0')], p = (y * 128 + x) * 4; img.data[p] = col >> 16; img.data[p + 1] = (col >> 8) & 255; img.data[p + 2] = col & 255; img.data[p + 3] = 255; } });
			g.putImageData(img, 0, 0);
		});
	} else wrap.append(el('div', { class: 'noimg', text: 'not a cart' }));
	const sel = el('input', { type: 'checkbox', class: 'sel', title: 'Include when saving', checked: c.selected, onchange: (e) => { c.selected = e.target.checked; updateCard(c); updateChrome(); } });
	wrap.append(sel);
	return wrap;
}

function cardBody(c) {
	const r = c.res;
	const meta = r?.meta || {};
	const title = meta.title || c.inputName.replace(/\.p8(\.png)?$/i, '');
	const cat = categoryFor(c);
	const exists = existingSet().has(((cat ? cat + '/' : '') + c.stem + '.p8').toLowerCase()) && c.status !== 'saved';

	const nameInput = el('input', {
		type: 'text', value: c.stem, spellcheck: 'false', title: 'File name to save as (multi-cart games need their original names)',
		onchange: (e) => { c.stem = cleanStem(e.target.value); e.target.value = c.stem; if (c.status === 'saved' || c.status === 'skipped') c.status = c.res?.warnings?.length ? 'warn' : 'ready'; updateCard(c); updateChrome(); },
	});
	const nameField = el('div', { class: 'namefield' }, cat ? el('span', { class: 'cat', title: cat, text: cat + '/' }) : null, nameInput, el('span', { class: 'ext', text: '.p8' }));

	const chips = el('div', { class: 'chips' });
	if (r?.ok) {
		chips.append(...[
			el('span', { class: 'chip', text: r.kind === 'p8png' ? '.p8.png' : '.p8' }),
			meta.version != null ? el('span', { class: 'chip', text: `v${meta.version}` }) : null,
			el('span', { class: 'chip', title: 'Size of the saved .p8', text: kb(meta.outputBytes) }),
			el('span', { class: 'chip', text: plural(meta.codeLines, 'line') }),
			el('span', { class: 'chip', text: `${meta.fps} fps` }),
			r.check?.ok ? el('span', { class: 'chip', title: 'Game Boy VM nodes after compiling', text: `${r.check.nodes.toLocaleString()} nodes` }) : null,
			exists ? el('span', { class: 'chip', style: 'color:var(--orange)', title: 'A cart with this name is already in the destination folder', text: 'exists in folder' }) : null,
		].filter(Boolean));
	}

	const notes = el('div', { class: 'notes' });
	if (c.error) notes.append(el('div', { class: 'note error', text: c.error }));
	if (r?.check && !r.check.ok) notes.append(el('div', { class: 'note error', text: `Compiler: ${r.check.error}` }));
	for (const w of r?.warnings || []) if (!/compiler rejected/.test(w)) notes.append(el('div', { class: 'note warn', text: w }));
	if (c.status === 'saved' && c.saved) {
		const cmd = `cl_cmd p8_load ${c.saved.loadName}`;
		notes.append(el('div', { class: 'note saved' }, `${c.saved.status === 'renamed' ? 'Saved under a new name' : 'Saved'} — play it with `,
			el('code', { title: 'Click to copy', text: cmd, onclick: () => navigator.clipboard.writeText(cmd).then(() => toast('Copied the console command.', 'ok')) })));
	}
	if (c.status === 'skipped') notes.append(el('div', { class: 'note warn', text: 'Not saved: a cart with this name is already there. Rename it, or change "If a cart with the same name exists".' }));

	const can = r?.ok;
	const actions = el('div', { class: 'card-actions' },
		el('button', { class: 'small', disabled: !can || r.check?.ok === false, title: r?.check?.ok === false ? 'The compiler rejected this cart' : 'Play the first seconds in the reference interpreter', onclick: () => openPreview(c), text: '▶ Test run' }),
		el('button', { class: 'small', disabled: !can, onclick: () => openCode(c), text: '{ } Code' }),
		el('button', { class: 'small', disabled: !can, onclick: () => download(c), text: '⬇ Download .p8' }),
	);

	return el('div', { class: 'card-main' },
		el('div', { class: 'card-top' },
			el('div', { style: 'min-width:0' },
				el('div', { class: 'card-title', title: title, text: title }),
				el('div', { class: 'card-author', text: meta.author || (r?.ok ? '' : c.inputName) }),
			),
			badgeFor(c),
		),
		r?.ok ? nameField : null,
		chips, notes, actions,
		el('button', { class: 'ghost small remove', title: 'Remove from the list', onclick: () => removeCart(c), text: '✕' }),
	);
}

function stateClass(c) {
	const s = c.status === 'warn' ? 'warn' : c.status === 'error' ? 'error' : c.status === 'saved' ? 'saved' : '';
	return `card${s ? ' state-' + s : ''}${c.selected || c.status === 'error' ? '' : ' unselected'}`;
}

function updateCard(c) {
	if (!c.node) return;
	c.node.className = stateClass(c);
	c.node.lastChild?.replaceWith(cardBody(c));
	const sel = c.node.querySelector('.sel');
	if (sel) { sel.checked = c.selected; sel.disabled = c.status === "converting"; sel.hidden = c.status === "error"; }
}

function render() {
	const host = $('cards');
	const want = new Set(carts.map((c) => c.key));
	for (const n of [...host.children]) if (!want.has(Number(n.dataset.key))) n.remove();
	for (const c of carts) {
		if (!c.node) {
			c.node = el('div', { class: stateClass(c), 'data-key': String(c.key) }, thumbFor(c), cardBody(c));
			host.append(c.node);
		}
	}
	updateChrome();
}

function rerenderAll() { for (const c of carts) updateCard(c); updateChrome(); }

function removeCart(c) {
	const i = carts.indexOf(c);
	if (i >= 0) carts.splice(i, 1);
	const qi = QUEUE.indexOf(c); if (qi >= 0) QUEUE.splice(qi, 1);
	if (c.res?.id) api('/api/forget', { method: 'POST', json: { ids: [c.res.id] } }).catch(() => {});
	c.node?.remove();
	updateChrome();
}

function saveable() {
	return carts.filter((c) => c.selected && c.res?.ok && c.status !== 'saved' && c.status !== 'converting');
}

function updateChrome() {
	const n = { total: carts.length, busy: 0, ready: 0, warn: 0, error: 0, saved: 0 };
	for (const c of carts) {
		if (c.status === 'converting') n.busy++;
		else if (c.status === 'ready') n.ready++;
		else if (c.status === 'warn') n.warn++;
		else if (c.status === 'error') n.error++;
		else if (c.status === 'saved') n.saved++;
		else if (c.status === 'skipped') n.warn++;
	}
	$('listbar').hidden = !carts.length;
	$('empty').hidden = !!carts.length;
	const dot = (color) => el('span', { class: 'dot', style: `background:${color}` });
	$('counts').replaceChildren(...[
		el('span', {}, el('b', { text: n.total }), ` ${n.total === 1 ? 'cart' : 'carts'}`),
		n.busy ? el('span', {}, el('span', { class: 'spinner' }), ` converting ${n.busy}`) : null,
		n.ready ? el('span', {}, dot('var(--blue)'), `${n.ready} ready`) : null,
		n.warn ? el('span', {}, dot('var(--orange)'), `${n.warn} with notes`) : null,
		n.error ? el('span', {}, dot('var(--pink)'), `${n.error} failed`) : null,
		n.saved ? el('span', {}, dot('var(--green)'), `${n.saved} saved`) : null,
	].filter(Boolean));
	const selectable = carts.filter((c) => c.res?.ok);
	$('selectAll').checked = selectable.length > 0 && selectable.every((c) => c.selected);
	$('selectAll').indeterminate = selectable.some((c) => c.selected) && !$('selectAll').checked;

	const k = saveable().length;
	const btn = $('saveBtn');
	btn.disabled = !k || !settings.dest || n.busy > 0;
	btn.textContent = k ? `Save ${plural(k, 'cart')}` : 'Save carts';
	const where = settings.dest ? (config?.presets.find((p) => samePath(p.path, settings.dest))?.label || 'the chosen folder') : null;
	const cat = cleanCat(settings.category);
	$('saveHint').textContent = !settings.dest ? 'Choose a folder to save into.'
		: n.busy ? 'Waiting for conversions to finish…'
		: k ? `Into ${where}${cat ? ` › ${cat}` : ''}${settings.foldersAsCats ? ' (plus dropped folder names)' : ''}.`
		: carts.length ? 'Nothing new to save. Tick a cart to include it.' : 'Add some carts to get started.';
}

const samePath = (a, b) => a && b && a.replace(/[\\/]+$/, '').toLowerCase() === b.replace(/[\\/]+$/, '').toLowerCase();

// ---------------------------------------------------------------- destination & library

function renderPresets() {
	const host = $('presets');
	host.replaceChildren(...(config?.presets || []).map((p) => el('button', {
		class: `preset${samePath(p.path, settings.dest) ? ' active' : ''}`, title: p.path,
		onclick: () => setDest(p.path),
	}, el('b', { text: p.label }), el('span', { text: p.hint }), el('small', { text: p.path + (p.exists ? '' : '  (will be created)') }))));
}

let libTimer = 0;
function setDest(p, { fromInput = false } = {}) {
	settings.dest = (p || '').trim();
	saveSettings();
	if (!fromInput) $('destInput').value = settings.dest;
	renderPresets();
	updateChrome();
	clearTimeout(libTimer);
	libTimer = setTimeout(loadLibrary, fromInput ? 400 : 0);
}

async function loadLibrary(fresh = []) {
	const sum = $('libSummary'), list = $('libList');
	if (!settings.dest) { library = null; sum.textContent = 'No folder chosen.'; list.replaceChildren(); return; }
	try {
		library = await api('/api/library', { method: 'POST', json: { dest: settings.dest } });
	} catch (e) {
		library = null; sum.textContent = e.message; list.replaceChildren(); return;
	}
	$('categoryList').replaceChildren(...library.categories.map((c) => el('option', { value: c.name, text: `${c.count} carts` })));
	if (!library.exists) {
		sum.replaceChildren('This folder does not exist yet. It will be created when you save.');
		list.replaceChildren();
	} else {
		sum.replaceChildren(el('b', { text: library.carts.length }), ` ${library.carts.length === 1 ? 'cart' : 'carts'}`,
			library.categories.length ? ` in ${plural(library.categories.length, 'category', 'categories')}` : '',
			library.pending.length ? el('span', { style: 'color:var(--orange)' }, ` · ${library.pending.length} unconverted .p8.png`) : '');
		const freshSet = new Set(fresh.map((f) => f.toLowerCase()));
		const groups = new Map();
		for (const c of library.carts) { const g = c.category || ''; if (!groups.has(g)) groups.set(g, []); groups.get(g).push(c); }
		const items = [];
		let shown = 0;
		for (const g of [...groups.keys()].sort((a, b) => (a === '' ? -1 : b === '' ? 1 : a.localeCompare(b)))) {
			items.push(el('li', { class: 'cat' }, el('span', { text: g ? g.toUpperCase() : 'GENERAL' }), el('span', { text: groups.get(g).length })));
			for (const c of groups.get(g)) {
				if (shown++ > 400) break;
				items.push(el('li', { class: freshSet.has(c.path.toLowerCase()) ? 'fresh' : '', title: c.path }, el('span', { text: c.name.replace(/\.p8$/i, '') }), el('span', { text: kb(c.size) })));
			}
		}
		if (shown > 400) items.push(el('li', { class: 'muted', text: `…and ${library.carts.length - 400} more` }));
		for (const p of library.pending.slice(0, 50)) items.push(el('li', { class: 'pending', title: 'The Game Boy cannot read this until it is converted' }, el('span', { text: p }), el('span', { text: 'not converted' })));
		list.replaceChildren(...items);
	}
	rerenderAll();
}

// ---------------------------------------------------------------- saving

async function saveAll() {
	const list = saveable();
	if (!list.length || !settings.dest) return;
	const btn = $('saveBtn');
	btn.disabled = true; btn.textContent = 'Saving…';
	try {
		const r = await api('/api/save', {
			method: 'POST',
			json: { dest: settings.dest, policy: settings.policy, items: list.map((c) => ({ id: c.res.id, name: c.stem + '.p8', category: categoryFor(c) })) },
		});
		const byId = new Map(r.results.map((x) => [x.id, x]));
		let saved = 0, skipped = 0, failed = 0;
		const fresh = [];
		for (const c of list) {
			const x = byId.get(c.res.id);
			if (!x) continue;
			if (x.status === 'error') { failed++; c.error = x.message; }
			else if (x.status === 'skipped') { skipped++; c.status = 'skipped'; }
			else { saved++; c.status = 'saved'; c.saved = x; c.error = null; c.stem = stemOf(x.relPath.split('/').pop()); fresh.push(x.relPath); }
		}
		const parts = [saved && `Saved ${plural(saved, 'cart')}`, skipped && `skipped ${skipped} (already there)`, failed && `${failed} failed`].filter(Boolean);
		toast(parts.join(', ') + '.', failed ? 'error' : 'ok');
		await loadLibrary(fresh);
	} catch (e) {
		toast(e.message, 'error');
	}
	updateChrome();
}

async function download(c) {
	try {
		const res = await api(`/api/cart?id=${c.res.id}`, { raw: true });
		const url = URL.createObjectURL(await res.blob());
		el('a', { href: url, download: c.stem + '.p8' }).click();
		setTimeout(() => URL.revokeObjectURL(url), 5000);
	} catch (e) { toast(e.message, 'error'); }
}

// ---------------------------------------------------------------- code viewer

const LUA_KW = new Set('and break do else elseif end false for function goto if in local nil not or repeat return then true until while'.split(' '));
function highlight(line) {
	const frag = document.createDocumentFragment();
	const re = /(--.*$)|("(?:\\.|[^"\\])*"?|'(?:\\.|[^'\\])*'?)|(\b0x[0-9a-f.]+\b|\b0b[01.]+\b|\b\d+(?:\.\d+)?\b)|([A-Za-z_]\w*)/gi;
	let last = 0, m;
	while ((m = re.exec(line))) {
		if (m.index > last) frag.append(line.slice(last, m.index));
		const cls = m[1] ? 'cm' : m[2] ? 'st' : m[3] ? 'nu' : LUA_KW.has(m[4]) ? 'kw' : null;
		frag.append(cls ? el('span', { class: cls, text: m[0] }) : m[0]);
		last = re.lastIndex;
	}
	if (last < line.length) frag.append(line.slice(last));
	return frag;
}

let codeText = '';
async function openCode(c) {
	const dlg = $('codeDlg');
	$('codeTitle').textContent = c.res.meta.title || c.stem;
	$('codeSub').textContent = `${c.stem}.p8 · ${plural(c.res.meta.codeLines, 'line')} of Lua · ${kb(c.res.meta.outputBytes)} saved file`;
	$('codeView').textContent = 'Loading…';
	dlg.showModal();
	try {
		const text = await (await api(`/api/cart?id=${c.res.id}`, { raw: true })).text();
		const m = /^__lua__\s*$/m.exec(text);
		let lua = m ? text.slice(m.index + m[0].length).replace(/^\r?\n/, '') : text;
		const end = /^__\w+__\s*$/m.exec(lua);
		if (end) lua = lua.slice(0, end.index);
		codeText = lua;
		const lines = lua.replace(/\n$/, '').split('\n');
		const frag = document.createDocumentFragment();
		const limit = Math.min(lines.length, 6000);
		for (let i = 0; i < limit; i++) frag.append(el('span', { class: 'ln', text: i + 1 }), highlight(lines[i]), '\n');
		if (lines.length > limit) frag.append(`\n… ${lines.length - limit} more lines (use Copy or Download to see all)`);
		$('codeView').replaceChildren(frag);
	} catch (e) { $('codeView').textContent = e.message; }
}

// ---------------------------------------------------------------- preview player

const player = { frames: [], idx: 0, playing: true, timer: 0, fps: 30, cart: null, img: null };

function tapKeys(n) {
	// Bit 4 = 🅾️ (O / Z), bit 5 = ❎ (X). Tap one of them for 2 frames every 45 frames, starting at 1 s.
	const ks = [];
	for (let k = 0; k < n; k++) { const ph = k % 45; ks.push(k >= 30 && ph < 2 ? ((Math.floor(k / 45) % 2) ? '20' : '10') : '0'); }
	return ks.join(' ');
}

function drawFrame() {
	const f = player.frames[player.idx];
	if (!f) return;
	const g = $('screen').getContext('2d');
	if (!player.img) player.img = g.createImageData(128, 128);
	const d = player.img.data;
	for (let i = 0; i < 16384; i++) { const col = palette[f[i]] ?? 0; d[i * 4] = col >> 16; d[i * 4 + 1] = (col >> 8) & 255; d[i * 4 + 2] = col & 255; d[i * 4 + 3] = 255; }
	g.putImageData(player.img, 0, 0);
	$('scrub').value = player.idx;
	$('frameInfo').textContent = `Frame ${player.idx + 1} / ${player.frames.length} · ${(player.idx / player.fps).toFixed(1)} s at ${player.fps} fps`;
}

function setPlaying(on) {
	player.playing = on;
	$('playBtn').textContent = on ? 'Pause' : 'Play';
	clearInterval(player.timer);
	if (on && player.frames.length > 1) player.timer = setInterval(() => { player.idx = (player.idx + 1) % player.frames.length; drawFrame(); }, 1000 / player.fps);
}

async function runPreview() {
	const c = player.cart;
	setPlaying(false);
	player.frames = []; player.idx = 0;
	const ov = $('screenOverlay');
	ov.hidden = false; ov.className = 'screen-overlay'; ov.replaceChildren(el('span', { class: 'spinner' }), ' Running the cart…');
	$('previewLog').textContent = '';
	$('frameInfo').textContent = '';
	const frames = Number($('framesSelect').value);
	try {
		const r = await api('/api/preview', { method: 'POST', json: { id: c.res.id, frames, keys: $('tapButtons').checked ? tapKeys(frames) : '0' } });
		if (player.cart !== c) return;
		player.frames = r.frames.map((b64) => Uint8Array.from(atob(b64), (ch) => ch.charCodeAt(0)));
		$('scrub').max = Math.max(0, player.frames.length - 1);
		$('previewLog').textContent = r.log.length ? r.log.join('\n') : '(nothing printed)';
		if (r.error) {
			const heavy = /ran too long/.test(r.error);
			ov.className = 'screen-overlay error';
			ov.replaceChildren(el('div', {},
				el('div', { text: r.flipLoop ? `The preview cannot run this cart's flip() loop (stopped after ${r.frameCount} frames).` : heavy ? `The interpreter gave up on a heavy frame after ${r.frameCount} frames.` : `The cart stopped with an error after ${r.frameCount} frames:` }),
				el('div', { class: 'small', style: 'margin-top:8px;color:var(--text);font-weight:400', text: r.flipLoop ? 'The cart draws its own frames with flip() outside _update/_draw (often a title screen or the whole game). The in-game Game Boy pauses at each flip(), so it should play there. Try it in-game.' : heavy ? 'The in-game Game Boy spreads heavy frames over several ticks, so the cart may still play there. Try it in-game.' : r.error }),
				player.frames.length ? el('div', { class: 'small muted', style: 'margin-top:14px;font-weight:400', text: 'Click to see the frames that did run.' }) : null));
			ov.onclick = () => { ov.hidden = true; };
		} else ov.hidden = true;
		player.idx = 0; drawFrame(); setPlaying(true);
	} catch (e) {
		ov.className = 'screen-overlay error'; ov.textContent = e.message;
	}
}

function openPreview(c) {
	player.cart = c;
	player.fps = c.res.meta.fps || 30;
	$('previewTitle').textContent = `Test run — ${c.res.meta.title || c.stem}`;
	$('screen').getContext('2d').clearRect(0, 0, 128, 128);
	$('previewDlg').showModal();
	runPreview();
}

// ---------------------------------------------------------------- wiring

function wire() {
	const dz = $('dropzone');
	$('pickFilesBtn').onclick = () => $('fileInput').click();
	$('pickDirBtn').onclick = () => $('dirInput').click();
	dz.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); $('fileInput').click(); } });
	$('fileInput').onchange = (e) => { addFiles([...e.target.files].map((file) => ({ file }))); e.target.value = ''; };
	$('dirInput').onchange = (e) => {
		addFiles([...e.target.files].map((file) => {
			const parts = (file.webkitRelativePath || file.name).split('/');
			return { file, relDir: parts.slice(0, -1).join('/'), fromFolder: true };
		}));
		e.target.value = '';
	};

	let depth = 0;
	const hasFiles = (e) => [...(e.dataTransfer?.types || [])].includes('Files');
	window.addEventListener('dragenter', (e) => { if (!hasFiles(e)) return; e.preventDefault(); depth++; document.body.classList.add('dragging'); dz.classList.add('hot'); });
	window.addEventListener('dragover', (e) => { if (hasFiles(e)) { e.preventDefault(); e.dataTransfer.dropEffect = 'copy'; } });
	window.addEventListener('dragleave', () => { if (--depth <= 0) { depth = 0; document.body.classList.remove('dragging'); dz.classList.remove('hot'); } });
	window.addEventListener('drop', async (e) => {
		if (!hasFiles(e)) return;
		e.preventDefault(); depth = 0; document.body.classList.remove('dragging'); dz.classList.remove('hot');
		const files = await entriesToFiles([...e.dataTransfer.items]);
		if (!files.length) { toast('Nothing to add from that drop.'); return; }
		addFiles(files);
	});

	$('destInput').value = settings.dest;
	$('destInput').addEventListener('input', (e) => setDest(e.target.value, { fromInput: true }));
	$('categoryInput').value = settings.category;
	$('categoryInput').addEventListener('input', (e) => { settings.category = e.target.value; saveSettings(); rerenderAll(); });
	$('categoryInput').addEventListener('change', (e) => { const c = cleanCat(e.target.value); e.target.value = c; settings.category = c; saveSettings(); rerenderAll(); });
	$('policySelect').value = settings.policy;
	$('policySelect').onchange = (e) => { settings.policy = e.target.value; saveSettings(); };
	$('foldersAsCats').checked = settings.foldersAsCats;
	$('foldersAsCats').onchange = (e) => { settings.foldersAsCats = e.target.checked; saveSettings(); rerenderAll(); };

	$('browseBtn').onclick = async () => {
		$('browseBtn').disabled = true;
		try {
			const r = await api('/api/pick-folder', { method: 'POST', json: { initial: settings.dest } });
			if (r.path) setDest(r.path);
		} catch (e) { toast(e.message, 'error'); }
		$('browseBtn').disabled = false;
	};
	$('openFolderBtn').onclick = () => api('/api/open-folder', { method: 'POST', json: { dest: settings.dest } }).catch((e) => toast(e.message, 'error'));
	$('refreshLibBtn').onclick = () => loadLibrary();
	$('saveBtn').onclick = saveAll;
	$('selectAll').onchange = (e) => { for (const c of carts) if (c.res?.ok) c.selected = e.target.checked; rerenderAll(); };
	$('clearSavedBtn').onclick = () => { for (const c of carts.filter((x) => x.status === 'saved')) removeCart(c); };
	$('clearAllBtn').onclick = () => {
		const ids = carts.map((c) => c.res?.id).filter(Boolean);
		QUEUE.length = 0;
		for (const c of carts) c.node?.remove();
		carts.length = 0;
		if (ids.length) api('/api/forget', { method: 'POST', json: { ids } }).catch(() => {});
		updateChrome();
	};
	$('helpBtn').onclick = () => $('helpDlg').showModal();
	$('quitBtn').onclick = async () => {
		await api('/api/quit', { method: 'POST' }).catch(() => {});
		document.body.replaceChildren(el('div', { class: 'empty', style: 'margin-top:20vh' }, el('h1', { text: 'The converter has stopped.' }), el('p', { text: 'You can close this window.' })));
		setTimeout(() => window.close(), 300);
	};

	for (const dlg of document.querySelectorAll('dialog')) {
		dlg.addEventListener('click', (e) => { if (e.target === dlg || e.target.closest('[data-close]')) dlg.close(); });
	}
	$('previewDlg').addEventListener('close', () => { setPlaying(false); player.cart = null; });
	$('playBtn').onclick = () => setPlaying(!player.playing);
	$('rerunBtn').onclick = runPreview;
	$('framesSelect').onchange = runPreview;
	$('tapButtons').onchange = runPreview;
	$('scrub').oninput = (e) => { setPlaying(false); player.idx = Number(e.target.value); drawFrame(); };
	$('copyCodeBtn').onclick = () => navigator.clipboard.writeText(codeText).then(() => toast('Copied the Lua code.', 'ok'));

	window.addEventListener('keydown', (e) => {
		if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'o') { e.preventDefault(); $('fileInput').click(); }
		if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's') { e.preventDefault(); if (!$('saveBtn').disabled) saveAll(); }
	});

	// Keeps the server's idle timer fresh when it runs in a normal browser tab.
	setInterval(() => api('/api/ping').catch(() => {}), 60 * 1000);
}

async function init() {
	wire();
	if (!TOKEN) { toast('Open the converter from its launcher (the address includes a session token).', 'error'); return; }
	try { config = await api('/api/config'); }
	catch (e) { toast(e.message, 'error'); return; }
	palette = config.palette;
	if (!settings.dest && config.presets.length) settings.dest = config.presets[0].path;
	$('destInput').value = settings.dest;
	renderPresets();
	if (!config.picker) $('browseBtn').hidden = true;
	updateChrome();
	loadLibrary();
}

init();
