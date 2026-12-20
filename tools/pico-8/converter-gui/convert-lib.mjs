// Cart analysis and destination helpers for the PICO-8 Cart Converter (server.mjs).
// Kept free of HTTP and process state so tests can import it directly
// (tools/pico-8/converter-gui/converter-gui.test.cjs).

import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import { extractP8Png } from '../p8png.mjs';
import { compile } from '../pico-8.js';

export const MAX_CATEGORY_DEPTH = 5; // the Game Boy menu scans up to 5 folder levels inside data/p8/

export function isPng(buf) {
	return buf.length >= 8 && buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47;
}

// Keep the user's file name (multi-cart games load companions by name), but drop characters that
// are awkward in console commands and pk3 paths.
export function outputNameFor(inputName) {
	let base = path.basename(String(inputName || 'cart').replace(/\\/g, '/'));
	base = base.replace(/\.p8\.png$/i, '').replace(/\.png$/i, '').replace(/\.p8$/i, '');
	base = base.replace(/[^A-Za-z0-9._-]+/g, '_').replace(/^[._]+/, '').replace(/_+$/, '') || 'cart';
	return base + '.p8';
}

function sectionsOf(text) {
	const found = new Set();
	for (const m of text.matchAll(/^__(\w+)__\s*$/gm)) found.add(m[1]);
	return [...found];
}

export function luaOf(text) {
	const m = /^__lua__\s*$/m.exec(text);
	if (!m) return '';
	const rest = text.slice(m.index + m[0].length).replace(/^\r?\n/, '');
	const end = /^__\w+__\s*$/m.exec(rest);
	return end ? rest.slice(0, end.index) : rest;
}

// PICO-8 convention: the first two comment lines of the code are the title and the author.
export function titleAuthorOf(lua) {
	const lines = lua.split(/\r?\n/).slice(0, 6);
	const comments = [];
	for (const line of lines) {
		const m = /^\s*--(?!\[\[)\s*(.*?)\s*$/.exec(line);
		if (!m) break;
		if (m[1]) comments.push(m[1]);
	}
	return { title: comments[0] || '', author: comments[1] || '' };
}

export function companionsOf(lua) {
	const carts = new Set(), includes = new Set();
	for (const m of lua.matchAll(/\b(?:load|reload)\s*\(([^)]*)\)/g)) {
		for (const s of m[1].matchAll(/["']#?([^"']+?)["']/g)) {
			const n = s[1].trim();
			if (n && !/^(?:breadcrumb|@clip)$/i.test(n) && /[a-z]/i.test(n) && n.length < 64) carts.add(n.replace(/\.p8(\.png)?$/i, '') + '.p8');
		}
	}
	for (const m of lua.matchAll(/^\s*#include\s+(.+?)\s*$/gm)) includes.add(m[1].replace(/:\d+$/, ''));
	return { carts: [...carts], includes: [...includes] };
}

// Converts one dropped file. Returns { result, text }: `result` is what the UI shows, `text` is the
// .p8 output (null when the file could not be used).
export function analyzeCart(inputName, buf) {
	const name = outputNameFor(inputName);
	const lower = String(inputName).toLowerCase();
	const result = { inputName, name, kind: null, ok: false, warnings: [], meta: {}, check: null, error: null };

	let text;
	if (isPng(buf)) {
		result.kind = 'p8png';
		try {
			text = extractP8Png(buf);
		} catch (e) {
			const size = /got (\d+x\d+)/.exec(e.message);
			result.error = size
				? `This PNG is ${size[1]} pixels, so it is not a PICO-8 cartridge image (those are 160x205 with the cart hidden in the pixels).`
				: `Could not decode the cartridge image: ${e.message}`;
			return { result, text: null };
		}
	} else {
		const head = buf.subarray(0, 64).toString('latin1');
		if (/^pico-8 cartridge/i.test(head) || lower.endsWith('.p8')) {
			result.kind = 'p8';
			text = buf.toString('utf8');
			if (!/^__lua__\s*$/m.test(text)) {
				result.error = 'This .p8 file has no __lua__ section, so there is nothing for the Game Boy to run.';
				return { result, text: null };
			}
		} else if (lower.endsWith('.lua')) {
			result.error = 'A bare .lua file is not a cartridge. Put it next to the .p8 cart that #includes it.';
			return { result, text: null };
		} else {
			result.error = 'Not a PICO-8 cartridge. Drop .p8.png image carts or .p8 text carts.';
			return { result, text: null };
		}
	}

	const lua = luaOf(text);
	const versionMatch = /^version\s+(\d+)/m.exec(text);
	const { title, author } = titleAuthorOf(lua);
	const companions = companionsOf(lua);
	result.meta = {
		title, author,
		version: versionMatch ? Number(versionMatch[1]) : null,
		sections: sectionsOf(text),
		inputBytes: buf.length,
		outputBytes: Buffer.byteLength(text, 'utf8'),
		codeChars: lua.length,
		codeLines: lua ? lua.split('\n').length : 0,
		fps: /\b_update60\b/.test(lua) ? 60 : 30,
		companions,
	};

	// Compile with the same front end the Game Boy VM uses. #include targets are unknown here, so they
	// compile as empty files and are reported as a warning instead.
	try {
		const r = compile(text, { resolveInclude: () => '' });
		result.check = { ok: true, nodes: r.nodes, strings: r.strings, sfx: r.sfx, music: r.music };
	} catch (e) {
		result.check = { ok: false, error: e.message };
	}

	if (!lua.trim()) result.warnings.push('The cart has no code.');
	if (companions.includes.length) result.warnings.push(`Uses #include (${companions.includes.join(', ')}). Copy those files into the same folder as this cart.`);
	if (companions.carts.length) result.warnings.push(`Multi-cart game: it loads ${companions.carts.join(', ')}. Convert those carts too and save them into the same folder.`);
	if (result.check && !result.check.ok) result.warnings.push('The Game Boy compiler rejected this cart, so it will not start in-game. The .p8 can still be saved.');

	result.ok = true;
	return { result, text };
}

// ---------------------------------------------------------------- destination helpers

function cleanSegment(seg) {
	return String(seg).trim().replace(/[^A-Za-z0-9 _.-]+/g, '_').replace(/^\.+/, '').replace(/\s+/g, '_').toLowerCase();
}

export function cleanCategory(cat) {
	const segs = String(cat || '').split(/[\\/]+/).map(cleanSegment).filter((s) => s && s !== '.' && s !== '..');
	if (segs.length > MAX_CATEGORY_DEPTH - 1) throw new Error(`Categories can be at most ${MAX_CATEGORY_DEPTH - 1} folders deep (the Game Boy scans ${MAX_CATEGORY_DEPTH} levels).`);
	return segs.join('/');
}

export function cleanFileName(name) {
	const n = outputNameFor(name);
	if (n.length > 96) throw new Error(`File name too long: ${n}`);
	return n;
}

export function requireAbsoluteDir(dest) {
	if (typeof dest !== 'string' || !dest.trim()) throw new Error('Choose a destination folder first.');
	if (!path.isAbsolute(dest.trim())) throw new Error('The destination must be a full folder path.');
	return path.resolve(dest.trim());
}

function isInside(root, target) {
	const rel = path.relative(root, target);
	return !!rel && !rel.startsWith('..') && !path.isAbsolute(rel);
}

export async function listLibrary(dest) {
	const root = requireAbsoluteDir(dest);
	const carts = [], pending = [];
	if (!fs.existsSync(root)) return { root, exists: false, carts, pending, categories: [] };
	async function walk(dir, rel, depth) {
		let entries;
		try { entries = await fsp.readdir(dir, { withFileTypes: true }); } catch { return; }
		for (const e of entries) {
			const relPath = rel ? `${rel}/${e.name}` : e.name;
			if (e.isDirectory()) { if (depth < MAX_CATEGORY_DEPTH) await walk(path.join(dir, e.name), relPath, depth + 1); continue; }
			if (/\.p8\.png$/i.test(e.name)) pending.push(relPath);
			else if (/\.p8$/i.test(e.name)) {
				let size = 0; try { size = (await fsp.stat(path.join(dir, e.name))).size; } catch {}
				carts.push({ path: relPath, category: rel, name: e.name, size });
			}
		}
	}
	await walk(root, '', 1);
	const counts = new Map();
	for (const c of carts) if (c.category) counts.set(c.category, (counts.get(c.category) || 0) + 1);
	const categories = [...counts].map(([name, count]) => ({ name, count })).sort((a, b) => a.name.localeCompare(b.name));
	carts.sort((a, b) => a.path.localeCompare(b.path));
	return { root, exists: true, carts, pending, categories };
}

// Writes converted carts. `lookup(id)` returns { name, bytes } for a loaded cart, or null.
// policy: 'skip' keeps an existing file, 'rename' saves as name_2.p8, 'overwrite' replaces it.
export async function saveCarts({ dest, items, policy }, lookup) {
	const root = requireAbsoluteDir(dest);
	if (!['skip', 'overwrite', 'rename'].includes(policy)) policy = 'skip';
	const results = [];
	const claimed = new Set();
	for (const item of Array.isArray(items) ? items : []) {
		const entry = lookup(item.id);
		if (!entry) { results.push({ id: item.id, status: 'error', message: 'This cart is no longer loaded; drop it again.' }); continue; }
		try {
			const category = cleanCategory(item.category);
			let fileName = cleanFileName(item.name || entry.name);
			const dir = category ? path.join(root, ...category.split('/')) : root;
			let target = path.join(dir, fileName);
			if (!isInside(root, target)) throw new Error('Refusing to write outside the destination folder.');
			const exists = (p) => fs.existsSync(p) || claimed.has(p.toLowerCase());
			let status = 'saved';
			if (exists(target)) {
				if (policy === 'skip') { results.push({ id: item.id, status: 'skipped', message: 'Already exists', path: target }); continue; }
				if (policy === 'rename') {
					const stem = fileName.replace(/\.p8$/i, '');
					let n = 2;
					while (exists(path.join(dir, `${stem}_${n}.p8`))) n++;
					fileName = `${stem}_${n}.p8`;
					target = path.join(dir, fileName);
					status = 'renamed';
				} else status = 'overwritten';
			}
			await fsp.mkdir(dir, { recursive: true });
			await fsp.writeFile(target, entry.bytes);
			claimed.add(target.toLowerCase());
			const relDir = category ? category + '/' : '';
			results.push({ id: item.id, status, path: target, relPath: relDir + fileName, loadName: relDir + fileName.replace(/\.p8$/i, '') });
		} catch (e) {
			results.push({ id: item.id, status: 'error', message: e.message });
		}
	}
	return { root, results };
}
