// PICO-8 reference interpreter & CLI for testing parity with QuakeC (mod/quake/common/mutators/pico8/cl_pico8.qc).
//
// usage: node tools/pico-8/pico-8.mjs extract <cart.p8.png> [out.p8]
//        node tools/pico-8/pico-8.mjs compile <cart.p8> <out.txt>
//        node tools/pico-8/pico-8.mjs run <cart.p8> [frames] [keys]    (SHOT=out.png writes last frame)
//        node tools/pico-8/pico-8.mjs bench <cart.p8> [frames] [keys]  prints "p8 bench ..." line matching cl_cmd p8_bench
//        node tools/pico-8/pico-8.mjs qc <cl_pico8.qc>                 writes P8_FONT into QC
import { pathToFileURL } from 'node:url';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { compile, readFixed, unescapeText, OP, GLYPH_GLOBALS } from './pico-8.js';
import { extractP8Png } from './p8png.mjs';
import { FONT } from './pico-8-font.js';

const f = Math.fround;
export function fix(x) {
	if (!(x >= -32768 && x < 32768)) { if (x !== x) return 0; x = x - 65536 * Math.floor((x + 32768) / 65536); }
	return Math.floor(x * 65536) / 65536;
}
const FIXMAX = 32767 + 65535 / 65536;
// Exact 16.16 split into 16-bit unsigned integer hi (0..65535) and 16-bit fractional lo (0..65535), matching QC
function toHiLo(x) {
	x = fix(x);
	let hi = Math.floor(x);
	const lo = Math.floor((x - hi) * 65536) & 0xffff;
	if (hi < 0) hi += 65536;
	return [hi & 0xffff, lo];
}
function fromHiLo(hi, lo) {
	hi &= 0xffff; lo &= 0xffff;
	if (hi >= 32768) hi -= 65536;
	return fix(hi + lo / 65536);
}
function toU32(x) { const [hi, lo] = toHiLo(x); return ((hi << 16) | lo) >>> 0; }
function fromU32(u) { u = u >>> 0; return fromHiLo((u >>> 16) & 0xffff, u & 0xffff); }

function div(a, b) {
	if (b === 1) return a;
	if (b === 0) return a < 0 ? -FIXMAX : FIXMAX;
	// The scaled numerator takes at most 48 bits, so rounding the IEEE double
	// quotient cannot cross an integer before truncation.
	const quotient = Math.trunc(a * 65536 / b) / 65536;
	return Math.max(-FIXMAX, Math.min(FIXMAX, quotient));
}

export const num = {
	add: (a, b) => fix(a + b), sub: (a, b) => fix(a - b),
	mul: (a, b) => {
		const x = a * 65536, y = b * 65536, product = x * y;
		const bits = Number.isSafeInteger(product) ? Math.floor(product / 65536) : Number((BigInt(x) * BigInt(y)) >> 16n);
		return (bits | 0) / 65536;
	},
	div,
	idiv: (a, b) => Math.floor(div(a, b)),
	mod: (a, b) => {
		if (b === 0) return 0;
		const remainder = a % Math.abs(b);
		return remainder < 0 ? remainder + Math.abs(b) : remainder;
	},
	pow: (a, b) => fix(f(Math.pow(a, b))),
	neg: (a) => fix(-a),
	band: (a, b) => { const [ah, al] = toHiLo(a), [bh, bl] = toHiLo(b); return fromHiLo(ah & bh, al & bl); },
	bor: (a, b) => { const [ah, al] = toHiLo(a), [bh, bl] = toHiLo(b); return fromHiLo(ah | bh, al | bl); },
	bxor: (a, b) => { const [ah, al] = toHiLo(a), [bh, bl] = toHiLo(b); return fromHiLo(ah ^ bh, al ^ bl); },
	bnot: (a) => { const [ah, al] = toHiLo(a); return fromHiLo((~ah) & 0xffff, (~al) & 0xffff); },
	shl: (a, n) => { n = Math.floor(n); if (n < 0) return num.shr(a, -n); if (n >= 32) return 0; return fromU32((toU32(a) << n) >>> 0); },
	shr: (a, n) => { n = Math.floor(n); if (n < 0) return num.shl(a, -n); if (n >= 32) n = 31; return fromU32(((toU32(a) | 0) >> n) >>> 0); },
	lshr: (a, n) => { n = Math.floor(n); if (n < 0) return num.shl(a, -n); if (n >= 32) return 0; return fromU32(toU32(a) >>> n); },
	rotl: (a, n) => { n = Math.floor(n) & 31; const u = toU32(a); return n === 0 ? fromU32(u) : fromU32(((u << n) | (u >>> (32 - n))) >>> 0); },
	rotr: (a, n) => num.rotl(a, 32 - (Math.floor(n) & 31)),
};

export function numText(x) {
	if (x === Math.floor(x)) return String(x);
	const neg = x < 0, ax = Math.abs(x); let ip = Math.floor(ax), f4 = Math.floor(f(f(f(ax - ip) * 10000) + 0.5));
	if (f4 >= 10000) { ip += 1; f4 = 0; }
	let fr = String(f4).padStart(4, '0').replace(/0+$/, '');
	const s = fr ? `${ip}.${fr}` : String(ip);
	return neg && (ip || f4) ? '-' + s : s;
}
const RNG_BASE = 0x5f44;
const RNG_BYTES = 8;

// ---- values
class Table { constructor() { this.m = new Map(); this.len = 0; this.meta = null; this.dead = false; } }
class Closure { constructor(proto, ups) { this.proto = proto; this.ups = ups; } }
class Builtin { constructor(name, fn) { this.name = name; this.fn = fn; } }
class LuaError extends Error {}
const typeOf = (v) => v === undefined ? 'nil' : typeof v === 'boolean' ? 'boolean' : typeof v === 'number' ? 'number' : typeof v === 'string' ? 'string' : v instanceof Table ? 'table' : 'function';
const truthy = (v) => v !== undefined && v !== false;
const normKey = (k) => (k === 0 ? 0 : k);

function tget(t, k) { return t.m.get(normKey(k)); }
function tset(t, k, v, st) {
	k = normKey(k);
	if (k === undefined) throw new LuaError('table index is nil');
	if (v === undefined) {
		if (!t.m.has(k) || t.m.get(k) === undefined) return;
		t.m.set(k, undefined); st.tomb.add(t);
		if (typeof k === 'number' && k === t.len) { t.len--; while (t.len > 0 && t.m.get(t.len) === undefined) t.len--; }
		return;
	}
	t.m.set(k, v);
	if (typeof k === 'number' && k === t.len + 1) { t.len++; while (t.m.get(t.len + 1) !== undefined) t.len++; }
}

// ---- program loader
export function load(text) {
	const nodes = [], strings = [], gfx = new Uint8Array(16384), map = new Uint8Array(128 * 32), gff = new Uint8Array(256);
	const sfx = new Array(64).fill(null), music = new Array(64).fill(null);
	let main = -1;
	for (const line of text.split('\n')) {
		const sp = line.indexOf(' '), w = sp < 0 ? line : line.slice(0, sp), rest = sp < 0 ? '' : line.slice(sp + 1);
		if (w === 'n') { const v = rest.split(' ').map(Number); nodes.push({ op: v[0], num: v[1], s: v[2], x: v[3], a: v[4], b: v[5], c: v[6], d: v[7], next: v[8] }); }
		else if (w === 's') strings.push(unescapeText(rest));
		else if (w === 'gfx') { const [r, h] = rest.split(' '); for (let x = 0; x < 128; x++) gfx[+r * 128 + x] = parseInt(h[x], 16) || 0; }
		else if (w === 'map') { const [r, h] = rest.split(' '); for (let x = 0; x < 128; x++) map[+r * 128 + x] = parseInt(h.substr(x * 2, 2), 16) || 0; }
		else if (w === 'gff') { for (let k = 0; k < 256; k++) gff[k] = parseInt(rest.substr(k * 2, 2), 16) || 0; }
		else if (w === 'sfx') { const [id, h] = rest.split(' '); sfx[+id] = h; }
		else if (w === 'music') { const v = rest.split(' ').map(Number); music[v[0]] = { flags: v[1], ch: [v[2], v[3], v[4], v[5]] }; }
		else if (w === 'main') main = +rest;
	}
	return { nodes, strings, gfx, map, gff, sfx, music, main };
}

// ---- the machine
export function machine(prog, opt = {}) {
	const N = prog.nodes, S = prog.strings;
	const scr = new Uint8Array(16384), gfx = new Uint8Array(prog.gfx), map = new Uint8Array(prog.map), gff = new Uint8Array(prog.gff);
	const musicRam = new Uint8Array(256), sfxRam = new Uint8Array(4352), extRam = new Uint8Array(32768);
	const user = new Uint8Array(0x5e00 - 0x4300);
	const dmem = new Float64Array(64);
	// Initialize 0x3100..0x31ff (music) and 0x3200..0x42ff (sfx) from cart ROM
	for (let id = 0; id < 64; id++) {
		const m = prog.music[id];
		if (m) {
			const base = id * 4;
			musicRam[base] = (m.ch[0] & 0x7f) | ((m.flags & 1) << 7);
			musicRam[base + 1] = (m.ch[1] & 0x7f) | (((m.flags >> 1) & 1) << 7);
			musicRam[base + 2] = (m.ch[2] & 0x7f) | (((m.flags >> 2) & 1) << 7);
			musicRam[base + 3] = (m.ch[3] & 0x7f) | (((m.flags >> 3) & 1) << 7);
		}
		const h = prog.sfx[id];
		if (h && h.length >= 168) {
			const base = id * 68;
			sfxRam[base + 64] = parseInt(h.slice(0, 2), 16) || 0;
			sfxRam[base + 65] = parseInt(h.slice(2, 4), 16) || 0;
			sfxRam[base + 66] = parseInt(h.slice(4, 6), 16) || 0;
			sfxRam[base + 67] = parseInt(h.slice(6, 8), 16) || 0;
			for (let n = 0; n < 32; n++) {
				const off = 8 + n * 5;
				const pitch = parseInt(h.slice(off, off + 2), 16) || 0;
				const wave = parseInt(h[off + 2], 16) || 0;
				const vol = parseInt(h[off + 3], 16) || 0;
				const eff = parseInt(h[off + 4], 16) || 0;
				const w = (pitch & 63) | ((wave & 7) << 6) | ((vol & 7) << 9) | ((eff & 7) << 12) | (((wave >> 3) & 1) << 15);
				sfxRam[base + n * 2] = w & 255;
				sfxRam[base + n * 2 + 1] = (w >> 8) & 255;
			}
		}
	}
	const st = { tomb: new Set() };
	const out = [];
	const sfxLog = [];
	let dpal, palt, spal, camx = 0, camy = 0, clip, pen = 6, curx = 0, cury = 0, frame = 0, buttons = 0, buttons1 = 0, held = new Array(6).fill(0), held1 = new Array(6).fill(0), steps = 0, pcmQueued = 0, pcmFrac = 0;
	const rngRam = new DataView(new ArrayBuffer(RNG_BYTES));
	let fillpMask = 0, fillpTrans = false, lineValid = false, lineX = 0, lineY = 0;
	let fillpFlags = 0, colorFlags = 0, rpal;
	const defaultRpal = [0, 1, 18, 19, 36, 21, 214, 103, 72, 73, 154, 59, 220, 93, 142, 239];
	let mapPage = 0x20, mapWidth = 128;
	let gfxPage = 0x00, scrPage = 0x60, printAttr = 0, btnpDelay = 15, btnpInterval = 4;
	let stopped = false, targetFps = 30, timeTicks = 2;
	let musicPat = -1, chSfx = [-1, -1, -1, -1];
	const STEP_LIMIT = opt.stepLimit || 4000000;
	function resetDraw() {
		dpal = Array.from({ length: 16 }, (_, k) => k); spal = Array.from({ length: 16 }, (_, k) => k);
		palt = Array.from({ length: 16 }, (_, k) => k === 0); camx = camy = 0; clip = [0, 0, 128, 128]; pen = 6;
		fillpMask = 0; fillpTrans = false; lineValid = false; gfxPage = 0x00; scrPage = 0x60;
		fillpFlags = colorFlags = 0; rpal = defaultRpal.slice();
	}
	resetDraw();
	seedRng(opt.seed === undefined ? Math.floor(Math.random() * 0x80000000) : toU32(opt.seed));
	const G = new Table();

	const flr = Math.floor;
	const drawBuf = () => (scrPage === 0x00 ? gfx : scr);
	const gfxBuf = () => (gfxPage === 0x60 ? scr : gfx);
	function fillBit(sx, sy) {
		const bx = sx & 3, by = sy & 3;
		const bit = 15 - (by * 4 + bx);
		return (fillpMask & (1 << bit)) !== 0;
	}
	function setFillPattern(mask, flags) {
		fillpMask = mask;
		fillpFlags = flags;
		fillpTrans = (flags & 1) !== 0;
	}
	function setShapePen(color) {
		const [hi, lo] = toHiLo(color);
		pen = hi & 255;
		if (!(hi & 0x1000)) return false;
		if (colorFlags & 1) setFillPattern(lo, (hi >> 8) & 7);
		return (colorFlags & 2) !== 0 && (hi & 0x800) !== 0;
	}
	function psetRaw(sx, sy, c) {
		if (sx < clip[0] || sy < clip[1] || sx >= clip[2] || sy >= clip[3]) return;
		drawBuf()[sy * 128 + sx] = dpal[c & 15] & 15;
	}
	function psetFill(x, y, c) {
		const sx = flr(x) - camx, sy = flr(y) - camy;
		if (sx < clip[0] || sy < clip[1] || sx >= clip[2] || sy >= clip[3]) return;
		const ci = flr(c), dst = drawBuf();
		if (fillpMask !== 0 && fillBit(sx, sy)) {
			if (fillpTrans) return;
			dst[sy * 128 + sx] = dpal[(ci >> 4) & 15] & 15;
		} else {
			dst[sy * 128 + sx] = dpal[ci & 15] & 15;
		}
	}
	function pset(x, y, c) {
		const sx = flr(x) - camx, sy = flr(y) - camy;
		if (sx < clip[0] || sy < clip[1] || sx >= clip[2] || sy >= clip[3]) return;
		drawBuf()[sy * 128 + sx] = dpal[flr(c) & 15] & 15;
	}
	function hspan(x0, x1, y, c) {
		if (x0 > x1) [x0, x1] = [x1, x0];
		for (let x = x0; x <= x1; x++) psetFill(x, y, c);
	}
	function rectfill(x0, y0, x1, y1, c) {
		x0 = flr(x0); y0 = flr(y0); x1 = flr(x1); y1 = flr(y1);
		if (x0 > x1) [x0, x1] = [x1, x0]; if (y0 > y1) [y0, y1] = [y1, y0];
		const a = Math.max(x0 - camx, clip[0]), b = Math.min(x1 - camx, clip[2] - 1), t = Math.max(y0 - camy, clip[1]), u = Math.min(y1 - camy, clip[3] - 1);
		const dst = drawBuf();
		if (fillpMask === 0) {
			const cc = dpal[flr(c) & 15] & 15;
			for (let y = t; y <= u; y++) for (let x = a; x <= b; x++) dst[y * 128 + x] = cc;
		} else {
			const ci = flr(c), c0 = dpal[ci & 15] & 15, c1 = dpal[(ci >> 4) & 15] & 15;
			for (let y = t; y <= u; y++) for (let x = a; x <= b; x++) {
				if (fillBit(x, y)) { if (!fillpTrans) dst[y * 128 + x] = c1; }
				else dst[y * 128 + x] = c0;
			}
		}
	}
	function roundRect(x, y, w, h, radius, fill, invert) {
		const left = (flr(x) - camx) << 16 >> 16, top = (flr(y) - camy) << 16 >> 16;
		const right = left + w - 1, bottom = top + h - 1;
		const primary = dpal[pen & 15];
		const colors = (fillpFlags & 4) ? rpal[primary] : primary | (dpal[(pen >> 4) & 15] << 4);
		const dst = drawBuf();
		const span = (lo, hi, row) => {
			if (row < clip[1] || row >= clip[3]) return;
			lo = Math.max(lo, clip[0]); hi = Math.min(hi, clip[2] - 1);
			for (let col = lo; col <= hi; col++) {
				if (fillpMask && fillBit(col, row)) {
					if (!fillpTrans) dst[row * 128 + col] = colors >> 4;
				} else dst[row * 128 + col] = colors & 15;
			}
		};
		if (w <= 0 || h <= 0) {
			if (invert) for (let row = clip[1]; row < clip[3]; row++) span(clip[0], clip[2] - 1, row);
			return;
		}
		radius = Math.max(0, Math.min(radius, flr((Math.min(w, h) - 2) / 2)));
		// Rounded corners use a circle of radius r+1, sampled along both axes.
		const r = radius ? radius + 1 : 0;
		const first = invert ? clip[1] : Math.max(top, clip[1]);
		const last = invert ? clip[3] - 1 : Math.min(bottom, clip[3] - 1);
		for (let row = first; row <= last; row++) {
			if (row < top || row > bottom) {
				span(clip[0], clip[2] - 1, row);
				continue;
			}
			const d = Math.min(r, row - top, bottom - row);
			const chord = d * (2 * r - d);
			let extent = flr(Math.sqrt(chord) + 0.5);
			if (fill) {
				// Include the pixels contributed by the column pass.
				extent = Math.max(extent, flr(Math.sqrt(Math.max(0, chord + r - d - 0.25))));
				const lx = left + r - extent, rx = right - r + extent;
				if (invert) {
					span(clip[0], lx - 1, row);
					span(rx + 1, clip[2] - 1, row);
				} else span(lx, rx, row);
			} else {
				const lx = left + r - extent, rx = right - r + extent;
				span(lx, lx, row);
				span(rx, rx, row);
			}
		}
		if (fill) return;
		for (let col = Math.max(left, clip[0]); col <= Math.min(right, clip[2] - 1); col++) {
			const d = Math.min(r, col - left, right - col);
			const inset = r - flr(Math.sqrt(d * (2 * r - d)) + 0.5);
			span(col, col, top + inset);
			span(col, col, bottom - inset);
		}
	}
	function line(x0, y0, x1, y1, c) {
		x0 = flr(x0); y0 = flr(y0); x1 = flr(x1); y1 = flr(y1);
		const dx = Math.abs(x1 - x0), dy = -Math.abs(y1 - y0), sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1; let err = dx + dy;
		for (let k = 0; k < 512; k++) {
			psetFill(x0, y0, c); if (x0 === x1 && y0 === y1) break;
			const e2 = 2 * err; if (e2 >= dy) { err += dy; x0 += sx; } if (e2 <= dx) { err += dx; y0 += sy; }
		}
		lineX = x1; lineY = y1; lineValid = true;
	}
	function circle(cx, cy, r, c, fill) {
		cx = flr(cx); cy = flr(cy); r = flr(r); if (r < 0) return;
		let x = r, y = 0, err = 1 - r;
		while (x >= y) {
			if (fill) { hspan(cx - x, cx + x, cy + y, c); hspan(cx - x, cx + x, cy - y, c); hspan(cx - y, cx + y, cy + x, c); hspan(cx - y, cx + y, cy - x, c); }
			else { psetFill(cx + x, cy + y, c); psetFill(cx - x, cy + y, c); psetFill(cx + x, cy - y, c); psetFill(cx - x, cy - y, c); psetFill(cx + y, cy + x, c); psetFill(cx - y, cy + x, c); psetFill(cx + y, cy - x, c); psetFill(cx - y, cy - x, c); }
			y++;
			if (err < 0) err += 2 * y + 1; else { x--; err += 2 * (y - x) + 1; }
		}
	}
	function oval(x0, y0, x1, y1, c, fill) {
		x0 = flr(x0); y0 = flr(y0); x1 = flr(x1); y1 = flr(y1);
		if (x0 > x1) [x0, x1] = [x1, x0]; if (y0 > y1) [y0, y1] = [y1, y0];
		const cx = (x0 + x1) * 0.5, cy = (y0 + y1) * 0.5;
		const rx = (x1 - x0) * 0.5, ry = (y1 - y0) * 0.5;
		if (rx <= 0 && ry <= 0) { psetFill(x0, y0, c); return; }
		if (ry <= 0) { hspan(x0, x1, y0, c); return; }
		for (let y = y0; y <= y1; y++) {
			const dy = (y - cy) / (ry + 0.25);
			const t = 1 - dy * dy;
			if (t < 0) continue;
			const dx = Math.floor(rx * Math.sqrt(t) + 0.5);
			const lx = Math.max(x0, Math.round(cx - dx)), hx = Math.min(x1, Math.round(cx + dx));
			if (fill) hspan(lx, hx, y, c);
			else { psetFill(lx, y, c); psetFill(hx, y, c); }
		}
	}
	function blit(sx, sy, sw, sh, dx, dy, dw, dh, fx, fy) {
		sx = flr(sx); sy = flr(sy); sw = flr(sw); sh = flr(sh); dx = flr(dx); dy = flr(dy); dw = flr(dw); dh = flr(dh);
		if (dw <= 0 || dh <= 0 || sw <= 0 || sh <= 0) return;
		const src = gfxBuf();
		for (let j = 0; j < dh; j++) for (let i = 0; i < dw; i++) {
			let u = flr((i * sw) / dw), v = flr((j * sh) / dh); if (fx) u = sw - 1 - u; if (fy) v = sh - 1 - v;
			const px = sx + u, py = sy + v; if (px < 0 || py < 0 || px >= 128 || py >= 128) continue;
			const c = src[py * 128 + px]; if (palt[c]) continue;
			pset(dx + i, dy + j, c);
		}
	}
	function spr(n, x, y, w = 1, h = 1, fx, fy) { n = flr(n); if (n < 0 || n > 255) return; blit((n % 16) * 8, flr(n / 16) * 8, w * 8, h * 8, x, y, w * 8, h * 8, fx, fy); }
	// 0x5f56 / 0x5f57 move the map (for example into upper RAM at 0x8000 for a 256-wide "big map").
	// Same addressing as p8_map_address() in cl_pico8.qc; 0x20 / 128 is the standard map.
	function mapAddress(x, y) {
		const width = mapWidth || 256, base = (mapPage < 0x20 ? mapPage + 0x20 : mapPage) * 256;
		const height = flr(((base >= 0x8000 ? 0x10000 : 0x4000) - base) / width);
		return x < 0 || y < 0 || x >= width || y >= height ? -1 : base + y * width + x;
	}
	function mget(x, y) {
		x = flr(x); y = flr(y);
		if (mapPage !== 0x20 || mapWidth !== 128) {
			const addr = mapAddress(x, y);
			if (addr < 0) return 0;
			return addr >= 0x3000 && addr < 0x4000 ? peek(addr - 0x2000) : peek(addr);
		}
		if (x < 0 || y < 0 || x >= 128 || y >= 64) return 0;
		if (y < 32) return map[y * 128 + x];
		const i = (y - 32) * 128 + x, px = (i % 64) * 2, py = 64 + flr(i / 64);
		return gfx[py * 128 + px] + 16 * gfx[py * 128 + px + 1];
	}
	function mset(x, y, v) {
		x = flr(x); y = flr(y); v = flr(v) & 255;
		if (mapPage !== 0x20 || mapWidth !== 128) {
			const addr = mapAddress(x, y);
			if (addr >= 0) poke(addr >= 0x3000 && addr < 0x4000 ? addr - 0x2000 : addr, v);
			return;
		}
		if (x < 0 || y < 0 || x >= 128 || y >= 64) return;
		if (y < 32) { map[y * 128 + x] = v; return; }
		const i = (y - 32) * 128 + x, px = (i % 64) * 2, py = 64 + flr(i / 64);
		gfx[py * 128 + px] = v & 15; gfx[py * 128 + px + 1] = v >> 4;
	}
	function drawMap(cx = 0, cy = 0, sx = 0, sy = 0, cw = 128, ch = 32, layers = 0) {
		cx = flr(cx); cy = flr(cy); cw = flr(cw); ch = flr(ch); layers = flr(layers);
		for (let j = 0; j < ch; j++) for (let i = 0; i < cw; i++) {
			const t = mget(cx + i, cy + j); if (!t) continue;
			if (layers && (gff[t] & layers) !== layers) continue;
			spr(t, sx + i * 8, sy + j * 8);
		}
	}
	function glyph(ch, x, y, c, sx = 1, sy = 1, bg = -1) {
		const useCustom = (printAttr & 0x81) === 0x81 && ch >= 16;
		const cw = useCustom ? ((ch < 128 ? user[0x1300] : user[0x1301]) || (ch < 128 ? 4 : 8)) : (ch < 128 ? 4 : 8);
		const chH = useCustom ? (user[0x1302] || 6) : 6;
		const w = cw * sx;
		if (bg >= 0) rectfill(x, y, x + w - 1, y + chH * sy - 1, bg);
		if (useCustom) {
			const ox = user[0x1303] >= 128 ? user[0x1303] - 256 : user[0x1303];
			const oy = user[0x1304] >= 128 ? user[0x1304] - 256 : user[0x1304];
			const base = 0x1300 + ch * 8;
			for (let r = 0; r < 8; r++) {
				const bits = user[base + r];
				if (!bits) continue;
				for (let k = 0; k < 8; k++) {
					if (bits & (1 << k)) {
						for (let dy = 0; dy < sy; dy++)
							for (let dx = 0; dx < sx; dx++)
								pset(x + ox + k * sx + dx, y + oy + r * sy + dy, c);
					}
				}
			}
			return w;
		}
		for (let r = 0; r < 5; r++) {
			const bits = parseInt(FONT.substr((ch * 5 + r) * 2, 2), 16);
			for (let k = 0; k < 8; k++) {
				if (bits & (1 << k)) {
					for (let dy = 0; dy < sy; dy++)
						for (let dx = 0; dx < sx; dx++)
							pset(x + k * sx + dx, y + r * sy + dy, c);
				}
			}
		}
		return w;
	}
	function hexParam(ch) {
		if (ch >= 48 && ch <= 57) return ch - 48;
		if (ch >= 97 && ch <= 102) return ch - 87;
		if (ch >= 65 && ch <= 70) return ch - 55;
		return -1;
	}
	function p8Param(ch) {
		if (ch >= 48 && ch <= 57) return ch - 48;
		if (ch >= 97 && ch <= 122) return ch - 87;
		if (ch >= 65 && ch <= 90) return ch - 55;
		return 0;
	}
	function print(s, x, y, c) {
		let xx = flr(x), yy = flr(y), fg = c, bg = -1, sx = 1, sy = 1;
		const lineH = ((printAttr & 0x81) === 0x81 && user[0x1302]) ? user[0x1302] : 6;
		for (let k = 0; k < s.length; k++) {
			const ch = s.charCodeAt(k);
			if (ch === 0) break;
			if (ch === 1 && k + 2 < s.length) {
				const cnt = p8Param(s.charCodeAt(++k)), rep = s.charCodeAt(++k);
				for (let r = 0; r < cnt; r++) {
					if (rep >= 16) xx += glyph(rep, xx, yy, fg, sx, sy, bg);
				}
				continue;
			}
			if (ch === 10) { xx = flr(x); yy += lineH * sy; continue; }
			if (ch === 8) { xx -= 4 * sx; continue; }
			if (ch === 12 && k + 1 < s.length) { const h = hexParam(s.charCodeAt(++k)); if (h >= 0) { fg = h; pen = h; } continue; }
			if (ch === 2 && k + 1 < s.length) { const h = hexParam(s.charCodeAt(++k)); if (h >= 0) bg = h; continue; }
			if (ch === 3 && k + 1 < s.length) { xx += p8Param(s.charCodeAt(++k)) - 16; continue; }
			if (ch === 4 && k + 1 < s.length) { yy += p8Param(s.charCodeAt(++k)) - 16; continue; }
			if (ch === 5 && k + 2 < s.length) { xx += p8Param(s.charCodeAt(++k)) - 16; yy += p8Param(s.charCodeAt(++k)) - 16; continue; }
			if (ch === 6 && k + 1 < s.length) {
				let cmd = s.charCodeAt(++k), off = false;
				if (cmd === 33 && k + 4 < s.length) {
					let addr = parseInt(s.slice(k + 1, k + 5), 16) || 0;
					k += 4;
					while (++k < s.length) poke(addr++, s.charCodeAt(k));
					return xx;
				}
				if (cmd === 106 && k + 2 < s.length) { xx = p8Param(s.charCodeAt(++k)) * 4; yy = p8Param(s.charCodeAt(++k)) * 4; continue; }
				if (cmd === 46 && k + 8 < s.length) {
					for (let r = 0; r < 8; r++) {
						const bits = s.charCodeAt(++k);
						for (let b = 0; b < 8; b++) {
							if (bits & (1 << b)) {
								for (let dy = 0; dy < sy; dy++)
									for (let dx = 0; dx < sx; dx++)
										pset(xx + b * sx + dx, yy + r * sy + dy, fg);
							}
						}
					}
					xx += 8 * sx;
					continue;
				}
				if (cmd === 45 && k + 1 < s.length) { off = true; cmd = s.charCodeAt(++k); }
				if (cmd === 119) sx = off ? 1 : 2;       // \^w
				else if (cmd === 116) sy = off ? 1 : 2;  // \^t
				else if (cmd === 112) { sx = off ? 1 : 2; sy = off ? 1 : 2; } // \^p
				else if (cmd === 105) { const tmp = fg; fg = bg >= 0 ? bg : 0; bg = tmp; } // \^i
				continue;
			}
			if (ch < 16) continue;
			xx += glyph(ch, xx, yy, fg, sx, sy, bg);
		}
		return xx;
	}
	function advanceRng() {
		const a = rngRam.getUint32(0, true), b = rngRam.getUint32(4, true);
		const next = (((a >>> 16) | (a << 16)) + b) >>> 0;
		rngRam.setUint32(0, next, true);
		rngRam.setUint32(4, b + next, true);
		return next;
	}
	function seedRng(bits) {
		const b = (bits & 0x7fffffff) || 0xdeadbeef;
		rngRam.setUint32(0, b ^ 0xbead29ba, true);
		rngRam.setUint32(4, b, true);
		for (let i = 0; i < 32; i++) advanceRng();
	}
	function rnd(limit) {
		const range = toU32(limit);
		return range ? fromU32(advanceRng() % range) : 0;
	}

	function tostr(v, flags) {
		if (v === undefined) return '[nil]';
		if (typeof v === 'boolean') return v ? 'true' : 'false';
		if (typeof v === 'number') {
			const fl = typeof flags === 'boolean' ? (flags ? 1 : 0) : typeof flags === 'number' ? flr(flags) : 0;
			if (fl & 1) {
				const u = toU32(v);
				const h = u.toString(16).padStart(8, '0');
				return (fl & 2) ? '0x' + h : '0x' + h.slice(0, 4) + '.' + h.slice(4);
			}
			if (fl & 2) return String(toU32(v) | 0);
			return numText(v);
		}
		if (typeof v === 'string') return v;
		if (v instanceof Table) return '[table]';
		return '[function]';
	}
	function tonum(s, flags) {
		const fl = typeof flags === 'number' ? flr(flags) : 0;
		if (typeof s === 'number') return s;
		if (typeof s === 'boolean') return s ? 1 : 0;
		if (typeof s !== 'string') return (fl & 4) ? 0 : undefined;
		const t = s.replace(/^[\t-\r ]+|[\t-\r ]+$/g, '');
		if (fl & 1) {
			const b = t.replace(/^-?0x/i, '');
			if (!/^[0-9a-f]+$/i.test(b)) return (fl & 4) ? 0 : undefined;
			const u = parseInt(b.slice(-8), 16) >>> 0;
			return (fl & 2) ? fromU32(u) : fix(u);
		}
		if (fl & 2) {
			if (!/^-?\d+$/.test(t)) return (fl & 4) ? 0 : undefined;
			return fromU32(Number(BigInt.asUintN(32, BigInt(t))));
		}
		if (/^-?(?:\d+(?:\.\d*)?|\.\d+|0x(?:[0-9a-f]+(?:\.[0-9a-f]*)?|\.[0-9a-f]+)|0b(?:[01]+(?:\.[01]*)?|\.[01]+))$/i.test(t)) return readFixed(t);
		return (fl & 4) ? 0 : undefined;
	}
	const arith = (v) => (typeof v === 'number' ? v : typeof v === 'string' ? tonum(v) : undefined);

	const meta = (v, name) => (v instanceof Table && v.meta ? tget(v.meta, name) : undefined);
	function index(o, k) {
		for (let depth = 0; depth < 100; depth++) {
			if (o instanceof Table) {
				const v = tget(o, k); if (v !== undefined) return v;
				const h = meta(o, '__index'); if (h === undefined) return undefined;
				if (h instanceof Table) { o = h; continue; }
				return first(call(h, [o, k]));
			}
			if (typeof o === 'string') {
				if (typeof k === 'number') {
					let i = flr(k);
					if (i < 0) i = o.length + i + 1;
					return (i >= 1 && i <= o.length) ? o[i - 1] : undefined;
				}
				return undefined;
			}
			throw new LuaError(`attempt to index a ${typeOf(o)} value`);
		}
		return undefined;
	}
	function setindex(o, k, v) {
		if (!(o instanceof Table)) throw new LuaError(`attempt to index a ${typeOf(o)} value`);
		if (o.meta && tget(o, k) === undefined) { const h = meta(o, '__newindex'); if (h instanceof Table) return setindex(h, k, v); if (h !== undefined) { call(h, [o, k, v]); return; } }
		tset(o, k, v, st);
	}
	const first = (r) => (r.length ? r[0] : undefined);
	const BINNAME = { 1: '__add', 2: '__sub', 3: '__mul', 4: '__div', 5: '__idiv', 6: '__mod', 7: '__pow', 8: '__concat', 9: '__eq', 11: '__lt', 12: '__le', 13: '__lt', 14: '__le' };
	function binop(op, a, b) {
		if (op >= 9 && op <= 10) {
			let eq = a === b;
			if (!eq && a instanceof Table && b instanceof Table) { const h = meta(a, '__eq') ?? meta(b, '__eq'); if (h !== undefined) eq = truthy(first(call(h, [a, b]))); }
			return op === 9 ? eq : !eq;
		}
		if (op >= 11 && op <= 14) {
			if (op === 13 || op === 14) [a, b] = [b, a];
			if (typeof a === 'number' && typeof b === 'number') return op === 11 || op === 13 ? a < b : a <= b;
			if (typeof a === 'string' && typeof b === 'string') return op === 11 || op === 13 ? a < b : a <= b;
			const h = meta(a, BINNAME[op]) ?? meta(b, BINNAME[op]); if (h !== undefined) return truthy(first(call(h, [a, b])));
			throw new LuaError(`attempt to compare ${typeOf(a)} with ${typeOf(b)}`);
		}
		if (op === 8) {
			if ((typeof a === 'string' || typeof a === 'number') && (typeof b === 'string' || typeof b === 'number')) return tostr(a) + tostr(b);
			const h = meta(a, '__concat') ?? meta(b, '__concat'); if (h !== undefined) return first(call(h, [a, b]));
			throw new LuaError(`attempt to concatenate a ${typeOf(typeof a === 'string' || typeof a === 'number' ? b : a)} value`);
		}
		const x = arith(a), y = arith(b);
		if (x === undefined || y === undefined) {
			const h = BINNAME[op] && (meta(a, BINNAME[op]) ?? meta(b, BINNAME[op])); if (h !== undefined) return first(call(h, [a, b]));
			throw new LuaError(`attempt to perform arithmetic on a ${typeOf(x === undefined ? a : b)} value`);
		}
		switch (op) {
			case 1: return num.add(x, y); case 2: return num.sub(x, y); case 3: return num.mul(x, y); case 4: return num.div(x, y);
			case 5: return num.idiv(x, y); case 6: return num.mod(x, y); case 7: return num.pow(x, y);
			case 15: return num.band(x, y); case 16: return num.bor(x, y); case 17: return num.bxor(x, y);
			case 18: return num.shl(x, y); case 19: return num.shr(x, y); case 20: return num.lshr(x, y); case 21: return num.rotl(x, y); case 22: return num.rotr(x, y);
			default: throw new LuaError('operator ' + op);
		}
	}
	function unop(op, a) {
		switch (op) {
			case 1: { const x = arith(a); if (x === undefined) { const h = meta(a, '__unm'); if (h !== undefined) return first(call(h, [a, a])); throw new LuaError(`attempt to perform arithmetic on a ${typeOf(a)} value`); } return num.neg(x); }
			case 2: return !truthy(a);
			case 3: if (typeof a === 'string') return a.length; if (a instanceof Table) { const h = meta(a, '__len'); if (h !== undefined) return first(call(h, [a])); return a.len; } throw new LuaError(`attempt to get length of a ${typeOf(a)} value`);
			case 4: return num.bnot(arith(a) ?? 0);
			case 5: return peek(a); case 6: return peek(a) + peek(a + 1) * 256;
			case 7: return fromHiLo(peek(a + 2) + peek(a + 3) * 256, peek(a) + peek(a + 1) * 256);
			default: throw new LuaError('operator ' + op);
		}
	}
	function peek(a) {
		a = flr(a) & 0xffff;
		if (a < 0x2000) return gfx[flr(a / 64) * 128 + (a % 64) * 2] + 16 * gfx[flr(a / 64) * 128 + (a % 64) * 2 + 1];
		if (a < 0x3000) { const i = a - 0x2000; return i < 4096 ? map[i] : peek(i - 4096 + 0x1000); }
		if (a < 0x3100) return gff[a - 0x3000];
		if (a < 0x3200) return musicRam[a - 0x3100];
		if (a < 0x4300) return sfxRam[a - 0x3200];
		if (a >= 0x4300 && a < 0x5e00) return user[a - 0x4300];
		if (a >= 0x5f00 && a < 0x5f10) return (dpal[a - 0x5f00] & 15) | (palt[a - 0x5f00] ? 16 : 0);
		if (a >= 0x5f10 && a < 0x5f20) { const s = spal[a - 0x5f10]; return s >= 16 ? (128 | (s - 16)) : s; }
		if (a >= 0x5f20 && a < 0x5f24) return clip[a - 0x5f20];
		if (a === 0x5f25) return pen & 255;
		if (a === 0x5f26) return curx & 255;
		if (a === 0x5f27) return cury & 255;
		if (a === 0x5f28) return camx & 255;
		if (a === 0x5f29) return (camx >> 8) & 255;
		if (a === 0x5f2a) return camy & 255;
		if (a === 0x5f2b) return (camy >> 8) & 255;
		if (a === 0x5f31) return fillpMask & 255;
		if (a === 0x5f32) return fillpMask >> 8;
		if (a === 0x5f33) return fillpFlags;
		if (a === 0x5f34) return colorFlags;
		if (a === 0x5f4c) return buttons & 255;
		if (a === 0x5f4d) return buttons1 & 255;
		if (a >= RNG_BASE && a < RNG_BASE + RNG_BYTES) return rngRam.getUint8(a - RNG_BASE);
		if (a === 0x5f54) return gfxPage;
		if (a === 0x5f55) return scrPage;
		if (a === 0x5f56) return mapPage;
		if (a === 0x5f57) return mapWidth;
		if (a === 0x5f58) return printAttr;
		if (a === 0x5f5c) return btnpDelay;
		if (a === 0x5f5d) return btnpInterval;
		if (a >= 0x5f60 && a < 0x5f70) return rpal[a - 0x5f60];
		if (a >= 0x6000 && a < 0x8000) { const i = a - 0x6000; return scr[flr(i / 64) * 128 + (i % 64) * 2] + 16 * scr[flr(i / 64) * 128 + (i % 64) * 2 + 1]; }
		if (a >= 0x8000) return extRam[a - 0x8000];
		return 0;
	}
	function poke(a, v) {
		a = flr(a) & 0xffff; v = flr(v) & 255;
		if (a < 0x2000) { gfx[flr(a / 64) * 128 + (a % 64) * 2] = v & 15; gfx[flr(a / 64) * 128 + (a % 64) * 2 + 1] = v >> 4; }
		else if (a < 0x3000) { const i = a - 0x2000; if (i < 4096) map[i] = v; else poke(i - 4096 + 0x1000, v); }
		else if (a < 0x3100) gff[a - 0x3000] = v;
		else if (a < 0x3200) musicRam[a - 0x3100] = v;
		else if (a < 0x4300) sfxRam[a - 0x3200] = v;
		else if (a >= 0x4300 && a < 0x5e00) user[a - 0x4300] = v;
		else if (a >= 0x5f00 && a < 0x5f10) { dpal[a - 0x5f00] = v & 15; palt[a - 0x5f00] = (v & 16) !== 0; }
		else if (a >= 0x5f10 && a < 0x5f20) spal[a - 0x5f10] = (v & 128) ? (16 + (v & 15)) : (v & 15);
		else if (a >= 0x5f20 && a < 0x5f24) clip[a - 0x5f20] = Math.min(128, v);
		else if (a === 0x5f25) pen = v;
		else if (a === 0x5f26) curx = v;
		else if (a === 0x5f27) cury = v;
		else if (a === 0x5f28) { const hi = (camx >> 8) & 255; const u = (hi << 8) | v; camx = u >= 32768 ? u - 65536 : u; }
		else if (a === 0x5f29) { const lo = camx & 255; const u = (v << 8) | lo; camx = u >= 32768 ? u - 65536 : u; }
		else if (a === 0x5f2a) { const hi = (camy >> 8) & 255; const u = (hi << 8) | v; camy = u >= 32768 ? u - 65536 : u; }
		else if (a === 0x5f2b) { const lo = camy & 255; const u = (v << 8) | lo; camy = u >= 32768 ? u - 65536 : u; }
		else if (a === 0x5f31) fillpMask = (fillpMask & 0xff00) | v;
		else if (a === 0x5f32) fillpMask = (fillpMask & 255) | (v << 8);
		else if (a === 0x5f33) setFillPattern(fillpMask, v);
		else if (a === 0x5f34) colorFlags = v;
		else if (a === 0x5f4c) buttons = v & 255;
		else if (a === 0x5f4d) buttons1 = v & 255;
		else if (a >= RNG_BASE && a < RNG_BASE + RNG_BYTES) rngRam.setUint8(a - RNG_BASE, v);
		else if (a === 0x5f54) gfxPage = v;
		else if (a === 0x5f55) scrPage = v;
		else if (a === 0x5f56) mapPage = (v >= 0x10 && v <= 0x3f) || v >= 0x80 ? v : 0x20;
		else if (a === 0x5f57) mapWidth = v;
		else if (a === 0x5f58) printAttr = v;
		else if (a === 0x5f5c) btnpDelay = v;
		else if (a === 0x5f5d) btnpInterval = v;
		else if (a >= 0x5f60 && a < 0x5f70) rpal[a - 0x5f60] = v;
		else if (a >= 0x6000 && a < 0x8000) { const i = a - 0x6000; scr[flr(i / 64) * 128 + (i % 64) * 2] = v & 15; scr[flr(i / 64) * 128 + (i % 64) * 2 + 1] = v >> 4; }
		else if (a >= 0x8000) extRam[a - 0x8000] = v;
	}

	let depth = 0;
	function call(fn, args) {
		while (true) {
			if (fn instanceof Builtin) return fn.fn(args);
			if (fn instanceof Closure) {
				if (++depth > 200) { depth = 0; throw new LuaError('stack overflow'); }
				while (true) {
					const P = N[fn.proto], slots = new Array(Math.max(P.x, 1));
					for (let k = 0; k < P.num; k++) slots[k] = args[k];
					for (let c = P.c; c >= 0; c = N[c].next) slots[N[c].num] = { v: slots[N[c].num] };
					const fr = { slots, cl: fn, varargs: P.s === 1 ? args.slice(P.num) : [] };
					const r = execBlock(P.a, fr);
					if (r && r.tail) {
						fn = r.fn; args = r.args;
						if (fn instanceof Closure) {
							if (++steps > STEP_LIMIT) { depth--; throw new LuaError('the frame ran too long'); }
							continue;
						}
						depth--;
						break;
					}
					depth--;
					return r && r.ret ? r.vals : [];
				}
				continue;
			}
			const h = meta(fn, '__call'); if (h !== undefined) { args = [fn, ...args]; fn = h; continue; }
			throw new LuaError(`attempt to call a ${typeOf(fn)} value`);
		}
	}
	function evalList(id, fr) {
		const vals = [];
		for (let e = id; e >= 0; e = N[e].next) {
			const n = N[e];
			if (n.next < 0 && (n.op === OP.CALL || n.op === OP.METHOD || n.op === OP.VARARG)) vals.push(...evalMulti(e, fr));
			else vals.push(evalE(e, fr));
		}
		return vals;
	}
	function evalMulti(id, fr) {
		const n = N[id];
		if (n.op === OP.VARARG) return fr.varargs.slice();
		if (n.op === OP.CALL) { const fn = evalE(n.a, fr), args = evalList(n.b, fr); return callNamed(fn, args, n.a); }
		const o = evalE(n.a, fr), fn = index(o, S[n.s]), args = [o, ...evalList(n.b, fr)];
		return callNamed(fn, args, -1, S[n.s]);
	}
	function callNamed(fn, args, at, mname) {
		if (fn === undefined) { const nn = at >= 0 ? N[at] : null; throw new LuaError(`attempt to call a nil value${nn && nn.op === OP.GLOBAL ? ` (global '${S[nn.s]}')` : mname ? ` (method '${mname}')` : ''}`); }
		return call(fn, args);
	}
	function slotGet(fr, n) { const v = fr.slots[n.num]; return n.x ? v.v : v; }
	function evalE(id, fr) {
		if (++steps > STEP_LIMIT) throw new LuaError('the frame ran too long');
		const n = N[id];
		switch (n.op) {
			case OP.NIL: return undefined;
			case OP.TRUE: return true;
			case OP.FALSE: return false;
			case OP.NUM: return n.num;
			case OP.STR: return S[n.s];
			case OP.VARARG: return fr.varargs[0];
			case OP.LOCAL: return slotGet(fr, n);
			case OP.UPVAL: return fr.cl.ups[n.num].v;
			case OP.GLOBAL: return tget(G, S[n.s]);
			case OP.INDEX: { const o = evalE(n.a, fr), k = evalE(n.b, fr); return index(o, k); }
			case OP.CALL: case OP.METHOD: return first(evalMulti(id, fr));
			case OP.FUNC: {
				const P = N[n.a], ups = [];
				for (let u = P.b; u >= 0; u = N[u].next) ups.push(N[u].x ? fr.cl.ups[N[u].num] : fr.slots[N[u].num]);
				return new Closure(n.a, ups);
			}
			case OP.TABLE: {
				const t = new Table(); let k = 1, lastSeq = 0;
				for (let it = n.a; it >= 0; it = N[it].next) {
					const I = N[it];
					if (I.op === OP.KEYITEM) { const key = evalE(I.a, fr), v = evalE(I.b, fr); tset(t, key, v, st); }
					else if (I.next < 0 && [OP.CALL, OP.METHOD, OP.VARARG].includes(N[I.a].op)) {
						for (const v of evalMulti(I.a, fr)) { if (v !== undefined) lastSeq = k; tset(t, k++, v, st); }
					} else {
						const v = evalE(I.a, fr); if (v !== undefined) lastSeq = k; tset(t, k++, v, st);
					}
				}
				if (lastSeq > t.len) t.len = lastSeq;
				return t;
			}
			case OP.PAREN: return evalE(n.a, fr);
			case OP.AND: { const a = evalE(n.a, fr); return truthy(a) ? evalE(n.b, fr) : a; }
			case OP.OR: { const a = evalE(n.a, fr); return truthy(a) ? a : evalE(n.b, fr); }
			case OP.BIN: { const a = evalE(n.a, fr), b = evalE(n.b, fr); return binop(n.num, a, b); }
			case OP.UN: return unop(n.num, evalE(n.a, fr));
			default: throw new LuaError('node ' + n.op);
		}
	}
	function assignTo(id, v, fr) {
		const n = N[id];
		if (n.op === OP.LOCAL) { if (n.x) fr.slots[n.num].v = v; else fr.slots[n.num] = v; }
		else if (n.op === OP.UPVAL) fr.cl.ups[n.num].v = v;
		else if (n.op === OP.GLOBAL) tset(G, S[n.s], v, st);
		else throw new LuaError('cannot assign');
	}
	function declare(fr, slotId, v) { const s = N[slotId]; fr.slots[s.num] = s.x ? { v } : v; }
	function execBlock(id, fr) {
		for (let s = id; s >= 0;) {
			const r = exec(s, fr);
			if (r) {
				if (r.go === undefined) return r;
				let at = id; while (at >= 0 && !(N[at].op === OP.LABEL && N[at].s === r.go)) at = N[at].next;
				if (at < 0) return r;
				s = at; continue;
			}
			s = N[s].next;
		}
		return undefined;
	}
	function exec(id, fr) {
		if (++steps > STEP_LIMIT) throw new LuaError('the frame ran too long');
		const n = N[id];
		switch (n.op) {
			case OP.LOCALS: {
				if (n.num === 1) { declare(fr, n.a, undefined); const v = evalE(n.b, fr), sl = N[n.a]; if (sl.x) fr.slots[sl.num].v = v; else fr.slots[sl.num] = v; return; }
				const vals = evalList(n.b, fr); let k = 0;
				for (let s = n.a; s >= 0; s = N[s].next) declare(fr, s, vals[k++]);
				return;
			}
			case OP.ASSIGN: {
				if (n.x === 1 && N[n.b].next < 0 && ![OP.CALL, OP.METHOD, OP.VARARG].includes(N[n.b].op)) {
					const T = N[n.a];
					if (T.op === OP.INDEX) { const o = evalE(T.a, fr), k = evalE(T.b, fr), v = evalE(n.b, fr); setindex(o, k, v); }
					else assignTo(n.a, evalE(n.b, fr), fr);
					return;
				}
				const targets = [];
				for (let t = n.a; t >= 0; t = N[t].next) { const T = N[t]; targets.push(T.op === OP.INDEX ? { o: evalE(T.a, fr), k: evalE(T.b, fr) } : { id: t }); }
				const vals = evalList(n.b, fr);
				targets.forEach((t, k) => { if (t.id !== undefined) assignTo(t.id, vals[k], fr); else setindex(t.o, t.k, vals[k]); });
				return;
			}
			case OP.OPSET: {
				const T = N[n.a];
				if (T.op === OP.INDEX) { const o = evalE(T.a, fr), k = evalE(T.b, fr), v = binop(n.num, index(o, k), evalE(n.b, fr)); setindex(o, k, v); }
				else assignTo(n.a, binop(n.num, evalE(n.a, fr), evalE(n.b, fr)), fr);
				return;
			}
			case OP.CALLST: evalMulti(n.a, fr); return;
			case OP.DO: return execBlock(n.a, fr);
			case OP.WHILE:
				while (truthy(evalE(n.a, fr))) { const r = execBlock(n.b, fr); if (r) { if (r.brk) break; return r; } }
				return;
			case OP.REPEAT:
				for (;;) { const r = execBlock(n.a, fr); if (r) { if (r.brk) break; return r; } if (truthy(evalE(n.b, fr))) break; }
				return;
			case OP.IF: return truthy(evalE(n.a, fr)) ? execBlock(n.b, fr) : n.x ? execBlock(n.c, fr) : undefined;
			case OP.NUMFOR: {
				const a = arith(evalE(n.a, fr)), b = arith(evalE(n.b, fr)), c = n.c >= 0 ? arith(evalE(n.c, fr)) : 1;
				if (a === undefined || b === undefined || c === undefined) throw new LuaError("'for' values must be numbers");
				if (c === 0) throw new LuaError("'for' step is zero");
				for (let i = a; c > 0 ? i <= b : i >= b; i = num.add(i, c)) {
					declare(fr, n.num, i);
					const r = execBlock(n.d, fr); if (r) { if (r.brk) break; return r; }
					if (i + c >= FIXMAX && c > 0) break;
					if (i + c < -32768 && c < 0) break;
				}
				return;
			}
			case OP.GENFOR: {
				const vals = evalList(n.b, fr); const fn = vals[0], state = vals[1]; let ctl = vals[2];
				for (;;) {
					const r = call(fn, [state, ctl]);
					if (r[0] === undefined) break;
					ctl = r[0]; let k = 0;
					for (let s = n.a; s >= 0; s = N[s].next) declare(fr, s, r[k++]);
					const rr = execBlock(n.d, fr); if (rr) { if (rr.brk) break; return rr; }
				}
				return;
			}
			case OP.RETURN: {
				const e = n.a;
				if (e >= 0 && N[e].next < 0 && (N[e].op === OP.CALL || N[e].op === OP.METHOD)) {
					const cn = N[e];
					if (cn.op === OP.CALL) return { ret: true, tail: true, fn: evalE(cn.a, fr), args: evalList(cn.b, fr) };
					const o = evalE(cn.a, fr);
					return { ret: true, tail: true, fn: index(o, S[cn.s]), args: [o, ...evalList(cn.b, fr)] };
				}
				return { ret: true, vals: e >= 0 ? evalList(e, fr) : [] };
			}
			case OP.BREAK: return { brk: true };
			case OP.GOTO: return { go: n.s };
			case OP.LABEL: return;
			default: throw new LuaError('statement ' + n.op);
		}
	}

	const A = (args, k, d) => (args[k] === undefined ? d : args[k]);
	const N0 = (v) => (typeof v === 'number' ? v : typeof v === 'string' ? tonum(v) ?? 0 : typeof v === 'boolean' ? (v ? 1 : 0) : 0);
	const def = (name, fn) => tset(G, name, new Builtin(name, fn), st);
	const one = (v) => [v];
	tset(G, '_ENV', G, st);
	tset(G, '_G', G, st);

	def('cls', (a) => { drawBuf().fill(flr(N0(A(a, 0, 0))) & 15); curx = cury = 0; return []; });
	def('pset', (a) => { pset(N0(a[0]), N0(a[1]), a.length < 3 ? pen : (pen = N0(a[2]))); return []; });
	def('pget', (a) => { const x = flr(N0(a[0])) - camx, y = flr(N0(a[1])) - camy; return one(x < 0 || y < 0 || x > 127 || y > 127 ? 0 : scr[y * 128 + x]); });
	def('rectfill', (a) => { if (a.length >= 5) pen = N0(a[4]); rectfill(N0(a[0]), N0(a[1]), N0(a[2]), N0(a[3]), pen); return []; });
	def('rect', (a) => {
		if (a.length >= 5) pen = N0(a[4]);
		const x0 = N0(a[0]), y0 = N0(a[1]), x1 = N0(a[2]), y1 = N0(a[3]);
		rectfill(x0, y0, x1, y0, pen); rectfill(x0, y1, x1, y1, pen); rectfill(x0, y0, x0, y1, pen); rectfill(x1, y0, x1, y1, pen); return [];
	});
	for (const [name, filled] of [['rrect', false], ['rrectfill', true]]) def(name, (a) => {
		const invert = a.length >= 6 && setShapePen(N0(a[5]));
		roundRect(N0(a[0]), N0(a[1]), flr(N0(a[2])), flr(N0(a[3])), flr(N0(a[4])), filled, filled && invert);
		return [];
	});
	def('line', (a) => {
		if (a.length === 0) { lineValid = false; return []; }
		if (a.length === 1) { pen = N0(a[0]); lineValid = false; return []; }
		if (a.length <= 3) {
			if (a.length >= 3) pen = N0(a[2]);
			const nx = N0(a[0]), ny = N0(a[1]);
			if (lineValid) line(lineX, lineY, nx, ny, pen);
			else { lineX = flr(nx); lineY = flr(ny); lineValid = true; }
			return [];
		}
		if (a.length >= 5) pen = N0(a[4]);
		line(N0(a[0]), N0(a[1]), N0(a[2]), N0(a[3]), pen);
		return [];
	});
	def('circ', (a) => { if (a.length >= 4) pen = N0(a[3]); circle(N0(a[0]), N0(a[1]), N0(A(a, 2, 4)), pen, false); return []; });
	def('circfill', (a) => { if (a.length >= 4) pen = N0(a[3]); circle(N0(a[0]), N0(a[1]), N0(A(a, 2, 4)), pen, true); return []; });
	def('oval', (a) => { if (a.length >= 5) pen = N0(a[4]); oval(N0(a[0]), N0(a[1]), N0(a[2]), N0(a[3]), pen, false); return []; });
	def('ovalfill', (a) => { if (a.length >= 5) pen = N0(a[4]); oval(N0(a[0]), N0(a[1]), N0(a[2]), N0(a[3]), pen, true); return []; });
	def('spr', (a) => { spr(N0(a[0]), N0(a[1]), N0(a[2]), N0(A(a, 3, 1)), N0(A(a, 4, 1)), truthy(a[5]), truthy(a[6])); return []; });
	def('sspr', (a) => { const sw = N0(a[2]), sh = N0(a[3]); blit(N0(a[0]), N0(a[1]), sw, sh, N0(a[4]), N0(a[5]), N0(A(a, 6, sw)), N0(A(a, 7, sh)), truthy(a[8]), truthy(a[9])); return []; });
	def('map', (a) => { drawMap(N0(A(a, 0, 0)), N0(A(a, 1, 0)), N0(A(a, 2, 0)), N0(A(a, 3, 0)), N0(A(a, 4, 128)), N0(A(a, 5, 32)), N0(A(a, 6, 0))); return []; });
	tset(G, 'mapdraw', tget(G, 'map'), st);
	def('mget', (a) => one(mget(N0(a[0]), N0(a[1]))));
	def('mset', (a) => { mset(N0(a[0]), N0(a[1]), N0(a[2])); return []; });
	def('fget', (a) => { if (a.length === 0) return one(undefined); const v = gff[flr(N0(a[0])) & 255]; return one(a.length < 2 ? v : (v & (1 << (flr(N0(a[1])) & 7))) !== 0); });
	def('fset', (a) => { const n = flr(N0(a[0])) & 255; if (a.length < 3) gff[n] = flr(N0(a[1])) & 255; else { const b = 1 << (flr(N0(a[1])) & 7); gff[n] = truthy(a[2]) ? gff[n] | b : gff[n] & ~b; } return []; });
	def('sget', (a) => { const x = flr(N0(a[0])), y = flr(N0(a[1])); return one(x < 0 || y < 0 || x > 127 || y > 127 ? 0 : gfx[y * 128 + x]); });
	def('sset', (a) => { const x = flr(N0(a[0])), y = flr(N0(a[1])); if (x >= 0 && y >= 0 && x < 128 && y < 128) gfx[y * 128 + x] = flr(a.length < 3 ? pen : N0(a[2])) & 15; return []; });
	def('print', (a) => {
		if (a.length === 0) return [];
		const s = tostr(a[0]);
		if (a.length >= 3) { curx = flr(N0(a[1])); cury = flr(N0(a[2])); if (a.length >= 4) pen = N0(a[3]); const e = print(s, curx, cury, pen); return one(e); }
		if (a.length >= 2) pen = N0(a[1]);
		const e = print(s, curx, cury, pen); cury += 6 * (1 + (s.match(/\n/g) || []).length); return one(e);
	});
	def('color', (a) => { const old = pen; setShapePen(a.length === 0 ? 6 : N0(a[0])); return one(old); });
	def('cursor', (a) => { const ox = curx, oy = cury; curx = flr(N0(A(a, 0, 0))); cury = flr(N0(A(a, 1, 0))); if (a.length >= 3) pen = N0(a[2]); return [ox, oy]; });
	def('camera', (a) => { const ox = camx, oy = camy; camx = flr(N0(A(a, 0, 0))); camy = flr(N0(A(a, 1, 0))); return [ox, oy]; });
	def('clip', (a) => {
		if (a[0] === undefined) clip = [0, 0, 128, 128];
		else { const x = flr(N0(a[0])), y = flr(N0(a[1])), w = flr(N0(a[2])), h = flr(N0(a[3])); clip = [Math.max(0, x), Math.max(0, y), Math.min(128, x + w), Math.min(128, y + h)]; }
		return [];
	});
	def('pal', (a) => {
		if (a.length === 0) { dpal = Array.from({ length: 16 }, (_, k) => k); spal = Array.from({ length: 16 }, (_, k) => k); palt = Array.from({ length: 16 }, (_, k) => k === 0); rpal = defaultRpal.slice(); return []; }
		if (a[0] instanceof Table) {
			const palette = N0(A(a, 1, 0));
			for (const [k, v] of a[0].m) if (typeof k === 'number' && v !== undefined) {
				const val = flr(N0(v));
				if (palette === 1) spal[flr(k) & 15] = (val & 128) ? (16 + (val & 15)) : (val & 15);
				else if (palette === 2) rpal[flr(k) & 15] = val & 255;
				else dpal[flr(k) & 15] = val & 15;
			}
			return [];
		}
		if (a.length === 1) {
			if (N0(a[0]) === 1) spal = Array.from({ length: 16 }, (_, k) => k);
			else if (N0(a[0]) === 2) rpal = defaultRpal.slice();
			else { dpal = Array.from({ length: 16 }, (_, k) => k); palt = Array.from({ length: 16 }, (_, k) => k === 0); }
			return [];
		}
		const c0 = flr(N0(a[0])) & 15, val = flr(N0(a[1]));
		if (N0(A(a, 2, 0)) === 1) spal[c0] = (val & 128) ? (16 + (val & 15)) : (val & 15);
		else if (N0(A(a, 2, 0)) === 2) rpal[c0] = val & 255;
		else dpal[c0] = val & 15;
		return [];
	});
	def('palt', (a) => {
		if (a.length === 0) { palt = Array.from({ length: 16 }, (_, k) => k === 0); return []; }
		if (a.length === 1) { const m = flr(N0(a[0])); for (let k = 0; k < 16; k++) palt[k] = (m & (1 << (15 - k))) !== 0; return []; }
		palt[flr(N0(a[0])) & 15] = truthy(a[1]); return [];
	});
	def('fillp', (a) => {
		const p = N0(A(a, 0, 0));
		const [hi, lo] = toHiLo(p);
		setFillPattern(hi, ((lo & 0x8000) ? 1 : 0) | ((lo & 0x4000) ? 2 : 0) | ((lo & 0x2000) ? 4 : 0));
		return [];
	});
	def('btn', (a) => {
		if (a.length === 0) return one(buttons + buttons1 * 256);
		const i = flr(N0(a[0])), pl = flr(N0(A(a, 1, 0)));
		const mask = pl === 0 ? buttons : pl === 1 ? buttons1 : 0;
		return one(i >= 0 && i < 6 ? (mask & (1 << i)) !== 0 : false);
	});
	def('btnp', (a) => {
		const press = (arr, i) => arr[i] === 1 || (btnpDelay !== 255 && arr[i] > (btnpDelay || 15) && (arr[i] - (btnpDelay || 15)) % (btnpInterval || 4) === 1);
		if (a.length === 0) {
			let m = 0;
			for (let i = 0; i < 6; i++) { if (press(held, i)) m |= 1 << i; if (press(held1, i)) m |= 1 << (i + 8); }
			return one(m);
		}
		const i = flr(N0(a[0])), pl = flr(N0(A(a, 1, 0)));
		return one(i >= 0 && i < 6 && (pl === 0 || pl === 1) ? press(pl === 0 ? held : held1, i) : false);
	});
	def('rnd', (a) => {
		const value = a[0];
		if (value instanceof Table) {
			return one(value.len ? tget(value, 1 + (advanceRng() >>> 8) % value.len) : undefined);
		}
		return one(rnd(a.length ? arith(value) ?? 0 : 1));
	});
	def('srand', (a) => { seedRng(toU32(arith(a[0]) ?? 0)); return []; });
	const mathArg = (v) => arith(v) ?? 0;
	def('flr', (a) => one(flr(mathArg(a[0]))));
	def('ceil', (a) => one(fix(Math.ceil(mathArg(a[0])))));
	def('abs', (a) => one(Math.min(Math.abs(mathArg(a[0])), FIXMAX)));
	def('sgn', (a) => one(N0(a[0]) < 0 ? -1 : 1));
	def('sqrt', (a) => one(fix(Math.sqrt(Math.max(0, mathArg(a[0]))))));
	const trig = (angle, shift) => {
		const sample = (Math.floor((Math.floor(angle * 65536) + 2) / 4) + shift) & 16383;
		return Math.round(-65536 * Math.sin(sample * Math.PI / 8192)) / 65536;
	};
	def('sin', (a) => one(trig(N0(a[0]), 0)));
	def('cos', (a) => one(trig(N0(a[0]), -4096)));
	def('atan2', (a) => {
		const dx = mathArg(a[0]), dy = mathArg(a[1]);
		if (dx === 0) return one(dy > 0 ? 0.75 : 0.25);
		const x = Math.abs(dx), y = Math.min(Math.abs(dy), FIXMAX);
		const steep = x < y;
		// The steep octant quantizes y/x before taking its reciprocal.
		const index = steep ? Math.floor(134217728 / Math.floor(65536 * y / x)) : Math.floor(2048 * y / x);
		let angle = Math.round(Math.atan(index / 2048) * 65536 / (2 * Math.PI));
		if (steep) angle = 16384 - angle;
		if (dx < 0) angle = 32768 - angle;
		if (dy > 0) angle = (-angle) & 65535;
		return one(angle / 65536);
	});
	def('min', (a) => one(Math.min(mathArg(a[0]), mathArg(a[1]))));
	def('max', (a) => one(Math.max(mathArg(a[0]), mathArg(a[1]))));
	def('mid', (a) => {
		const x = mathArg(a[0]), y = mathArg(a[1]), z = mathArg(a[2]);
		return one(Math.max(Math.min(x, y), Math.min(Math.max(x, y), z)));
	});
	def('band', (a) => one(num.band(N0(a[0]), N0(a[1]))));
	def('bor', (a) => one(num.bor(N0(a[0]), N0(a[1]))));
	def('bxor', (a) => one(num.bxor(N0(a[0]), N0(a[1]))));
	def('bnot', (a) => one(num.bnot(N0(a[0]))));
	def('shl', (a) => one(num.shl(N0(a[0]), N0(a[1]))));
	def('shr', (a) => one(num.shr(N0(a[0]), N0(a[1]))));
	def('lshr', (a) => one(num.lshr(N0(a[0]), N0(a[1]))));
	def('rotl', (a) => one(num.rotl(N0(a[0]), N0(a[1]))));
	def('rotr', (a) => one(num.rotr(N0(a[0]), N0(a[1]))));
	def('tostr', (a) => one(tostr(a[0], a[1])));
	def('tonum', (a) => one(tonum(a[0], a[1])));
	def('chr', (a) => one(a.map((v) => String.fromCharCode(flr(N0(v)) & 255)).join('')));
	def('ord', (a) => {
		if (a[0] === undefined) return one(undefined);
		const s = tostr(a[0]), i = flr(a.length < 2 ? 1 : N0(a[1])), cnt = a.length < 3 ? 1 : Math.max(0, flr(N0(a[2])));
		if (cnt === 0) return [];
		const r = [];
		for (let k = 0; k < cnt; k++) { const p = i + k; if (p >= 1 && p <= s.length) r.push(s.charCodeAt(p - 1)); }
		return r.length ? r : one(undefined);
	});
	def('sub', (a) => {
		const s = tostr(a[0]), L = s.length; let i = flr(N0(A(a, 1, 1))), j = a[2] === undefined ? L : flr(N0(a[2]));
		if (i < 0) i = L + i + 1; if (j < 0) j = L + j + 1; if (i < 1) i = 1; if (j > L) j = L;
		return one(i > j ? '' : s.slice(i - 1, j));
	});
	def('split', (a) => {
		if (a[0] === undefined) return one(undefined);
		const s = tostr(a[0]), sep = a[1] === undefined ? ',' : a[1], conv = a.length < 3 ? true : truthy(a[2]), t = new Table();
		let parts;
		if (typeof sep === 'number') { parts = []; for (let k = 0; k < s.length; k += Math.max(1, flr(sep))) parts.push(s.slice(k, k + Math.max(1, flr(sep)))); }
		else parts = sep === '' ? [...s] : s.split(sep);
		parts.forEach((p, k) => { const v = conv ? tonum(p) : undefined; tset(t, k + 1, v !== undefined ? v : p, st); });
		return one(t);
	});
	def('add', (a) => {
		const t = a[0]; if (!(t instanceof Table)) return one(undefined);
		if (a[2] !== undefined) { const at = flr(N0(a[2])); for (let k = t.len; k >= at; k--) tset(t, k + 1, tget(t, k), st); tset(t, at, a[1], st); }
		else tset(t, t.len + 1, a[1], st);
		return one(a[1]);
	});
	const removeAt = (t, at) => { const v = tget(t, at), n = t.len; for (let k = at; k < n; k++) tset(t, k, tget(t, k + 1), st); tset(t, n, undefined, st); return v; };
	def('del', (a) => { const t = a[0]; if (!(t instanceof Table)) return []; for (let k = 1; k <= t.len; k++) if (tget(t, k) === a[1]) return one(removeAt(t, k)); return []; });
	def('deli', (a) => { const t = a[0]; if (!(t instanceof Table) || !t.len) return []; const at = a.length < 2 ? t.len : flr(N0(a[1])); if (at < 1 || at > t.len) return []; return one(removeAt(t, at)); });
	def('count', (a) => { const t = a[0]; if (!(t instanceof Table)) return one(0); if (a.length < 2) return one(t.len); let c = 0; for (let k = 1; k <= t.len; k++) if (tget(t, k) === a[1]) c++; return one(c); });
	def('all', (a) => {
		const t = a[0]; if (!(t instanceof Table)) return one(new Builtin('all', () => []));
		let i = 0, n = t.len;
		return one(new Builtin('all', () => { if (t.len < n) i -= n - t.len; n = t.len; i++; while (i <= n && tget(t, i) === undefined) i++; return i <= n ? one(tget(t, i)) : []; }));
	});
	def('foreach', (a) => { const it = first(call(tget(G, 'all'), [a[0]])); for (;;) { const r = call(it, []); if (!r.length || r[0] === undefined) break; call(a[1], [r[0]]); } return []; });
	const nextOf = (t, k) => {
		let go = k === undefined; for (const [kk, v] of t.m) { if (go && v !== undefined) return [kk, v]; if (!go && kk === normKey(k)) go = true; }
		return [undefined];
	};
	const nextB = new Builtin('next', (a) => { if (!(a[0] instanceof Table)) throw new LuaError('bad argument to next'); return nextOf(a[0], a[1]); });
	const emptyIt = new Builtin('next', () => []);
	tset(G, 'next', nextB, st);
	def('pairs', (a) => { if (a[0] === undefined) return [emptyIt, undefined, undefined]; if (!(a[0] instanceof Table)) throw new LuaError(`bad argument to pairs (table expected, got ${typeOf(a[0])})`); return [nextB, a[0], undefined]; });
	const ipairsIt = new Builtin('ipairs', (a) => { if (!(a[0] instanceof Table)) throw new LuaError(`bad argument to ipairs (table expected, got ${typeOf(a[0])})`); const i = a[1] + 1, v = index(a[0], i); return v === undefined ? [undefined] : [i, v]; });
	def('ipairs', (a) => {
		const mm = a[0] instanceof Table ? meta(a[0], '__ipairs') : undefined;
		if (mm !== undefined) return call(mm, [a[0]]);
		if (a[0] === undefined) return [emptyIt, undefined, undefined];
		if (!(a[0] instanceof Table)) throw new LuaError(`bad argument to ipairs (table expected, got ${typeOf(a[0])})`);
		return [ipairsIt, a[0], 0];
	});
	def('type', (a) => one(typeOf(a[0])));
	def('time', () => one(fix(timeTicks / 60)));
	tset(G, 't', tget(G, 'time'), st);
	def('stat', (a) => {
		const s = flr(N0(a[0]));
		if (s === 4 || s === 6) return one('');
		// Flags are booleans, as in cl_pico8.qc: 0 would be truthy in Lua and spin `while stat(30) do`.
		if (s === 28 || s === 30 || s === 120 || s === 121) return one(false); // key held, key waiting, serial/GPIO data
		if (s === 31) return one(''); // no typed key
		if (s === 7 || s === 8) return one(targetFps);
		if (s >= 46 && s <= 49) return one(chSfx[s - 46]);
		if (s === 54) return one(musicPat);
		if (s === 57) return one(musicPat >= 0);
		if (s === 108) return one(pcmQueued);
		if (s === 109) return one(256);
		return one(0);
	});
	def('serial', (a) => {
		const chan = flr(N0(a[0])), slen = Math.max(0, flr(N0(a[2])));
		if (chan === 0x808) {
			const wrote = Math.min(slen, Math.max(0, 8192 - pcmQueued));
			pcmQueued += wrote;
			return one(wrote);
		}
		return one(0);
	});
	def('sfx', (a) => {
		const n = flr(N0(A(a, 0, -1))), ch = flr(N0(A(a, 1, -1)));
		if (n === -1) { if (ch >= 0 && ch < 4) chSfx[ch] = -1; else chSfx = [-1, -1, -1, -1]; }
		else if (n >= 0 && n < 64) { const c = (ch >= 0 && ch < 4) ? ch : 0; chSfx[c] = n; sfxLog.push({ frame, n, ch: c }); }
		return [];
	});
	def('music', (a) => {
		const n = flr(N0(A(a, 0, -1)));
		musicPat = (n >= 0 && n < 64) ? n : -1;
		return [];
	});
	def('flip', () => []);
	// Undocumented PICO-8 call. Like cl_pico8.qc (B_SET_FPS), it only changes the rate until the next
	// frame picks 30 or 60 again from whether _update60 exists.
	def('_set_fps', (a) => { const fps = flr(N0(a[0])); if (fps >= 60) targetFps = 60; else if (fps > 0) targetFps = 30; return []; });
	for (const name of ['holdframe', 'set_draw_slice', '_mark_cpu']) def(name, () => []); // no-ops, as in cl_pico8.qc
	def('menuitem', () => []);
	def('extcmd', () => []);
	def('cstore', () => []);
	def('stop', (a) => { if (a[0] !== undefined) print(tostr(a[0]), a[1] !== undefined ? N0(a[1]) : curx, a[2] !== undefined ? N0(a[2]) : cury, a[3] !== undefined ? N0(a[3]) : pen); stopped = true; return []; });
	def('reload', () => { gfx.set(prog.gfx); map.set(prog.map); gff.set(prog.gff); return []; });
	def('printh', (a) => { out.push(tostr(a[0])); return []; });
	def('setmetatable', (a) => { if (a[0] instanceof Table) a[0].meta = a[1] instanceof Table ? a[1] : null; return one(a[0]); });
	def('getmetatable', (a) => one(a[0] instanceof Table && a[0].meta ? a[0].meta : undefined));
	def('rawget', (a) => one(tget(a[0], a[1])));
	def('rawset', (a) => { tset(a[0], a[1], a[2], st); return one(a[0]); });
	def('rawequal', (a) => one(a[0] === a[1]));
	def('rawlen', (a) => one(a[0] instanceof Table ? a[0].len : tostr(a[0]).length));
	def('select', (a) => { if (a[0] === '#') return one(a.length - 1); const i = flr(N0(a[0])); return a.slice(i < 0 ? a.length + i : i); });
	def('unpack', (a) => { if (!(a[0] instanceof Table)) throw new LuaError('bad argument to unpack'); /* same text as cl_pico8.qc */ const t = a[0], i = flr(N0(A(a, 1, 1))), j = a[2] === undefined ? t.len : flr(N0(a[2])); const r = []; for (let k = i; k <= j; k++) r.push(tget(t, k)); return r; });
	def('pack', (a) => { const t = new Table(); a.forEach((v, k) => tset(t, k + 1, v, st)); tset(t, 'n', a.length, st); return one(t); });
	def('assert', (a) => { if (!truthy(a[0])) throw new LuaError(a[1] === undefined ? 'assertion failed!' : tostr(a[1])); return a; });
	def('error', (a) => { throw new LuaError(tostr(a[0])); });
	def('peek', (a) => {
		const at = N0(a[0]);
		if (a.length < 2) return one(peek(at));
		const n = Math.min(8192, Math.max(0, flr(N0(a[1]))));
		const r = []; for (let k = 0; k < n; k++) r.push(peek(at + k)); return r;
	});
	def('poke', (a) => { const at = N0(a[0]); for (let k = 1; k < a.length; k++) poke(at + k - 1, N0(a[k])); return []; });
	def('peek2', (a) => {
		const at = N0(a[0]);
		if (a.length < 2) return one(unop(6, at));
		const n = Math.min(8192, Math.max(0, flr(N0(a[1]))));
		const r = []; for (let k = 0; k < n; k++) r.push(unop(6, at + k * 2)); return r;
	});
	def('poke2', (a) => { const at = N0(a[0]), v = flr(N0(a[1])) & 0xffff; poke(at, v & 255); poke(at + 1, v >> 8); return []; });
	def('peek4', (a) => {
		const at = N0(a[0]);
		if (a.length < 2) return one(unop(7, at));
		const n = Math.min(8192, Math.max(0, flr(N0(a[1]))));
		const r = []; for (let k = 0; k < n; k++) r.push(unop(7, at + k * 4)); return r;
	});
	def('poke4', (a) => { const at = N0(a[0]), [hi, lo] = toHiLo(N0(a[1])); poke(at, lo & 255); poke(at + 1, lo >> 8); poke(at + 2, hi & 255); poke(at + 3, hi >> 8); return []; });
	def('memcpy', (a) => { const d = flr(N0(a[0])), s = flr(N0(a[1])), n = flr(N0(a[2])); const tmp = []; for (let k = 0; k < n; k++) tmp.push(peek(s + k)); tmp.forEach((v, k) => poke(d + k, v)); return []; });
	def('memset', (a) => { const d = flr(N0(a[0])), v = N0(a[1]), n = flr(N0(a[2])); for (let k = 0; k < n; k++) poke(d + k, v); return []; });
	for (const [code, v] of Object.entries(GLYPH_GLOBALS)) tset(G, String.fromCharCode(+code), v, st);
	def('cartdata', () => one(true));
	def('dget', (a) => { const i = flr(N0(a[0])); return one(i >= 0 && i < 64 ? dmem[i] : 0); });
	def('dset', (a) => { const i = flr(N0(a[0])); if (i >= 0 && i < 64) dmem[i] = fix(N0(a[1])); return []; });

	let error = null, started = false;
	function guarded(fn) {
		try { steps = 0; fn(); } catch (e) {
			if (!(e instanceof LuaError) && !(e instanceof RangeError)) throw e;
			error = e instanceof RangeError ? 'stack overflow' : e.message; depth = 0; out.push('error: ' + error);
		}
		for (const t of st.tomb) for (const [k, v] of t.m) if (v === undefined) t.m.delete(k);
		st.tomb.clear();
	}
	function frameStep(mask, mask1 = 0) {
		if (error || stopped) return;
		buttons = mask & 63;
		buttons1 = mask1 & 63;
		for (let i = 0; i < 6; i++) {
			held[i] = buttons & (1 << i) ? held[i] + 1 : 0;
			held1[i] = buttons1 & (1 << i) ? held1[i] + 1 : 0;
		}
		if (!started) {
			started = true;
			guarded(() => {
				call(new Closure(prog.main, []), []);
				targetFps = tget(G, '_update60') !== undefined ? 60 : 30;
				const init = tget(G, '_init'); if (init !== undefined) call(init, []);
			});
		}
		if (error || stopped) return;
		const up60 = tget(G, '_update60');
		targetFps = up60 !== undefined ? 60 : 30;
		timeTicks = (timeTicks + 60 / targetFps) % 3932160;
		if (pcmQueued > 0) {
			pcmFrac += targetFps === 60 ? 91.875 : 183.75;
			const drain = Math.floor(pcmFrac);
			pcmFrac -= drain;
			pcmQueued = Math.max(0, pcmQueued - drain);
		}
		const up = up60 ?? tget(G, '_update'), dr = tget(G, '_draw');
		guarded(() => { if (up !== undefined) call(up, []); if (!error && !stopped && dr !== undefined) call(dr, []); });
		frame++;
	}
	return {
		frame: frameStep, out, sfxLog, scr, get error() { return error; }, get frameNo() { return frame; }, spal: () => spal,
		picture() { const rgb = new Uint8Array(128 * 128 * 3); for (let k = 0; k < 16384; k++) { const c = PALETTE[spal[scr[k]] & 31]; rgb[k * 3] = c >> 16; rgb[k * 3 + 1] = (c >> 8) & 255; rgb[k * 3 + 2] = c & 255; } return { w: 128, h: 128, rgb }; },
	};
}
// PICO-8's 16 standard + 16 secret extended colours (CC0)
export const PALETTE = [
	0x000000, 0x1d2b53, 0x7e2553, 0x008751, 0xab5236, 0x5f574f, 0xc2c3c7, 0xfff1e8,
	0xff004d, 0xffa300, 0xffec27, 0x00e436, 0x29adff, 0x83769c, 0xff77a8, 0xffccaa,
	0x291814, 0x111d35, 0x422136, 0x125359, 0x742f29, 0x49333b, 0xa28879, 0xf3ef7d,
	0xbe1250, 0xff6c24, 0xa8e72e, 0x00b543, 0x065ab5, 0x754665, 0xff6e59, 0xff9d81,
];

export const BENCH_FRAMES = 120;
export function keysOf(s) { return (s || '0').trim().split(/\s+/).map((h) => parseInt(h, 16) || 0); }
export function bench(progText, n = BENCH_FRAMES, keys = '0') {
	return replay(progText, n, keys, { seed: 1 });
}
function replay(progText, n, keys, opt) {
	const pc = machine(load(progText), opt), ks = keysOf(keys);
	for (let k = 0; k < n; k++) pc.frame(ks[Math.min(k, ks.length - 1)]);
	let sum = 0; for (let k = 0; k < 16384; k++) sum = (sum * 31 + pc.scr[k]) % 65521;
	let o = 0; for (const line of pc.out) for (let k = 0; k < line.length; k++) o = (o * 31 + line.charCodeAt(k)) % 65521;
	return { pc, line: `p8 bench ${n}: frame ${pc.frameNo} screen ${sum} out ${pc.out.length} ${o}${pc.error ? ' error ' + pc.error : ''}` };
}

export function png({ w, h, rgb }, scale = 1) {
	const W = w * scale, H = h * scale, crc = (buf) => { let c = ~0; for (const b of buf) { c ^= b; for (let k = 0; k < 8; k++) c = c & 1 ? (c >>> 1) ^ 0xEDB88320 : c >>> 1; } return ~c >>> 0; };
	const chunk = (type, data) => { const t = Buffer.concat([Buffer.from(type), data]), len = Buffer.alloc(4), c = Buffer.alloc(4); len.writeUInt32BE(data.length); c.writeUInt32BE(crc(t)); return Buffer.concat([len, t, c]); };
	const raw = Buffer.alloc((W * 3 + 1) * H);
	for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) { const s = ((Math.floor(y / scale) * w) + Math.floor(x / scale)) * 3, d = y * (W * 3 + 1) + 1 + x * 3; raw[d] = rgb[s]; raw[d + 1] = rgb[s + 1]; raw[d + 2] = rgb[s + 2]; }
	const head = Buffer.alloc(13); head.writeUInt32BE(W, 0); head.writeUInt32BE(H, 4); head[8] = 8; head[9] = 2;
	return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}

function compileFile(file) {
	const dir = path.dirname(path.resolve(file));
	const resolveInclude = (rel) => {
		const target = path.resolve(dir, rel);
		return fs.existsSync(target) ? fs.readFileSync(target) : null;
	};
	const raw = fs.readFileSync(file);
	const isPng = raw.length >= 8 && raw[0] === 137 && raw[1] === 80 && raw[2] === 78 && raw[3] === 71;
	return compile(isPng ? extractP8Png(raw) : raw, { resolveInclude });
}

const isMain = process.argv[1] &&
	import.meta.url === pathToFileURL(fs.realpathSync(process.argv[1])).href;

if (isMain) {
	const [cmd, file, a, b] = process.argv.slice(2);
	const progOf = (p) => (p.endsWith('.txt') && fs.readFileSync(p, 'utf8').startsWith('p8prog') ? fs.readFileSync(p, 'utf8') : compileFile(p).text);
	if (cmd === 'extract') {
		if (!file) {
			console.error('usage: node tools/pico-8/pico-8.mjs extract <cart.p8.png> [out.p8]');
			process.exit(2);
		}
		const outPath = a || file.replace(/\.p8\.png$/i, '.p8').replace(/\.png$/i, '.p8');
		if (path.resolve(outPath) === path.resolve(file)) {
			console.error(`refusing to overwrite input file: ${file} (pass an explicit output .p8 path)`);
			process.exit(2);
		}
		const outText = extractP8Png(fs.readFileSync(file));
		fs.mkdirSync(path.dirname(path.resolve(outPath)), { recursive: true });
		fs.writeFileSync(outPath, outText, 'utf8');
		console.log(`${outPath}: extracted ${outText.length} chars from .p8.png`);
	} else if (cmd === 'compile') {
		const r = compileFile(file);
		fs.mkdirSync(path.dirname(path.resolve(a)), { recursive: true });
		fs.writeFileSync(a, r.text);
		console.log(`${a}: ${r.nodes} nodes, ${r.strings} strings, ${r.sfx} sfx, ${r.music} music, ${r.text.length} bytes`);
	} else if (cmd === 'run' || cmd === 'bench') {
		const t0 = Date.now(), replayCart = cmd === 'bench' ? bench : replay;
		const r = replayCart(progOf(file), +(a || BENCH_FRAMES), b);
		if (cmd === 'run') { for (const l of r.pc.out) console.log(l); console.log(`-- ${r.pc.frameNo} frames in ${Date.now() - t0} ms${r.pc.error ? ' ERROR: ' + r.pc.error : ''}`); }
		else console.log(r.line);
		if (process.env.SHOT) { fs.writeFileSync(process.env.SHOT, png(r.pc.picture(), 4)); console.log('-- the picture: ' + process.env.SHOT); }
	} else if (cmd === 'qc') {
		const t = fs.readFileSync(file, 'utf8'), m = /const string P8_FONT = "[0-9a-f]*";/;
		if (!m.test(t)) { console.error('no P8_FONT line in ' + file); process.exit(1); }
		fs.writeFileSync(file, t.replace(m, `const string P8_FONT = "${FONT}";`)); console.log(file + ': the font written in');
	} else {
		console.error('usage: node tools/pico-8/pico-8.mjs <extract|compile|run|bench|qc> ...');
		process.exit(2);
	}
}
