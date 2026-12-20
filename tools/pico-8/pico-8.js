// A PICO-8 cart (.p8 text) compiler producing a flat node/data program read by the QuakeC interpreter
// (mod/quake/common/mutators/pico8/cl_pico8.qc) and the reference Node interpreter (tools/pico-8/pico-8.mjs).
//
// Format (p8prog 2, backwards-compatible with p8prog 1):
//   p8prog 2
//   gfx ROW HEX             128 rows x 128 hex nibbles (rows 64-127 shared with map rows 32-63)
//   map ROW HEX             32 rows x 256 hex chars (128 bytes/row)
//   gff HEX                 256 sprite flag bytes (512 hex chars)
//   sfx ID HEX              up to 64 sound effects, 168 hex chars each (mode, speed, loop0, loop1, 32*5 note nibbles)
//   music ID HEX            up to 64 music patterns: "FF AABBCCDD" (flags + 4 channel sfx bytes)
//   s TEXT                  constant string table, escaped with \\, \n, \ddd
//   n op num s x a b c d next
//   main i
//   end

export const OP = {
	// expressions
	NIL: 1, TRUE: 2, FALSE: 3, NUM: 4, STR: 5, VARARG: 6, LOCAL: 7, UPVAL: 8, GLOBAL: 9, INDEX: 10, CALL: 11,
	METHOD: 12, FUNC: 13, TABLE: 14, ITEM: 15, KEYITEM: 16, PAREN: 17, AND: 18, OR: 19,
	BIN: 20,   // num: the operator, BINOP
	UN: 21,    // num: the operator, UNOP
	// statements
	LOCALS: 30, ASSIGN: 31, CALLST: 32, DO: 33, WHILE: 34, REPEAT: 35, IF: 36, NUMFOR: 37, GENFOR: 38, RETURN: 39,
	BREAK: 40, OPSET: 41, GOTO: 42, LABEL: 43,
	// parts
	SLOT: 50,  // a local's slot: num the slot, x 1 if it is a cell
	PROTO: 51, // a function: num params, x slots, s 1 if it takes ..., a body, b upvalues (UPV), c the params kept in cells (SLOT)
	UPV: 52,   // an upvalue of a closure: num the index in the outer function, x 0 its slot (a cell), 1 its upvalue
};
export const BINOP = { '+': 1, '-': 2, '*': 3, '/': 4, '\\': 5, '%': 6, '^': 7, '..': 8, '==': 9, '~=': 10, '<': 11, '<=': 12, '>': 13, '>=': 14,
	'&': 15, '|': 16, '^^': 17, '~': 17, '<<': 18, '>>': 19, '>>>': 20, '<<>': 21, '>><': 22 };
export const UNOP = { '-': 1, not: 2, '#': 3, '~': 4, '@': 5, '%': 6, '$': 7 };
export const MAX_SLOTS = 200;

// ---- PICO-8's characters: a .p8 file is UTF-8, its characters 16-31, 127 and 128-255 written as these
const GLYPHS_LOW = '▮■□⁙⁘‖◀▶「」¥•、。゛゜';
const GLYPHS_HIGH = ['█', '▒', '🐱', '⬇️', '░', '✽', '●', '♥', '☉', '웃', '⌂', '⬅️', '😐', '♪', '🅾️', '◆', '…', '➡️', '★', '⧗', '⬆️', 'ˇ', '∧', '❎', '▤', '▥',
	...'あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんっゃゅょアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲンッャュョ◜◝'];
const GLYPH_CODE = new Map();
[...GLYPHS_LOW].forEach((g, k) => GLYPH_CODE.set(g, 16 + k));
GLYPH_CODE.set('○', 127);
GLYPHS_HIGH.forEach((g, k) => { GLYPH_CODE.set(g, 128 + k); if (g.endsWith('\uFE0F')) GLYPH_CODE.set(g.slice(0, -1), 128 + k); });

export function toP8scii(text) {
	let o = '';
	for (let i = 0; i < text.length;) {
		const c = text.charCodeAt(i);
		if (c < 128) { o += text[i++]; continue; }
		let hit = 0;
		for (const len of [3, 2, 1]) {
			const g = text.substr(i, len);
			if (GLYPH_CODE.has(g)) { o += String.fromCharCode(GLYPH_CODE.get(g)); i += len; hit = 1; break; }
		}
		if (hit) continue;
		const cp = text.codePointAt(i); i += cp > 0xffff ? 2 : 1;
		if (cp === 0xfe0f) continue;
		o += '?';
	}
	return o;
}

// the button and fill-pattern glyphs are predefined globals in PICO-8 _ENV
export const GLYPH_GLOBALS = {
	128: 0.5, 129: 23130.5, 130: 20767.5, 131: 3, 132: 32125.5, 133: -18402.5,
	134: -1632.5, 135: 20927.5, 136: -19008.5, 137: -26208.5, 138: -20192.5, 139: 0,
	140: -24351.5, 141: -25792.5, 142: 4, 143: -20032.5, 144: -2560.5, 145: 1,
	146: -20128.5, 147: 6943.5, 148: 2, 149: -2624.5, 150: 31455.5, 151: 5,
	152: 3855.5, 153: 21845.5,
};

// ---- the cart file
export function splitCart(text) {
	const parts = {}; let cur = null;
	for (const line of text.replace(/\r/g, '').split('\n')) {
		const m = /^__(\w+)__\s*$/.exec(line);
		if (m) { cur = m[1]; parts[cur] = []; continue; }
		if (cur) parts[cur].push(line);
	}
	if (!parts.lua) parts.lua = Object.keys(parts).length ? [] : text.replace(/\r/g, '').split('\n');
	return parts;
}

function scanLongBracket(line, lb) {
	let i = 0;
	const n = line.length;
	while (i < n) {
		if (lb >= 0) {
			if (line[i] === ']') {
				let k = i + 1;
				while (k < n && line[k] === '=') k++;
				if (k < n && line[k] === ']' && k - i - 1 === lb) { lb = -1; i = k + 1; continue; }
			}
			i++;
			continue;
		}
		const c = line[i], c1 = line[i + 1];
		if (c === '"' || c === "'") {
			i++;
			while (i < n) {
				if (line[i] === '\\') { i += 2; continue; }
				if (line[i++] === c) break;
			}
			continue;
		}
		if (c === '-' && c1 === '-') {
			const m = /^\[(=*)\[/.exec(line.slice(i + 2));
			if (m) { lb = m[1].length; i += 2 + m[0].length; continue; }
			break;
		}
		if (c === '/' && c1 === '/') break;
		if (c === '[') {
			const m = /^\[(=*)\[/.exec(line.slice(i));
			if (m) { lb = m[1].length; i += m[0].length; continue; }
		}
		i++;
	}
	return lb;
}

function expandIncludes(luaLines, resolveInclude) {
	if (!resolveInclude) return luaLines;
	const out = [];
	let lb = -1;
	for (const line of luaLines) {
		const m = lb < 0 ? /^\s*#include (.+?)\s*$/.exec(line) : null;
		if (m) {
			const spec = m[1].trim();
			const tabMatch = /^(.+):(\d+)$/.exec(spec);
			const incPath = tabMatch ? tabMatch[1] : spec;
			const wantTab = tabMatch ? Number(tabMatch[2]) : -1;
			const inc = resolveInclude(incPath);
			if (inc == null) throw new CartError(`could not #include ${spec}`, out.length + 1);
			const incText = typeof inc === 'string' ? toP8scii(inc) : cartText(inc);
			const incParts = splitCart(incText);
			let incLines = incParts.lua;
			if (wantTab >= 0) {
				let tab = 0;
				const filtered = [];
				for (const il of incLines) {
					if (il.startsWith('-->8')) { tab++; continue; }
					if (tab === wantTab) filtered.push(il);
				}
				incLines = filtered;
			}
			for (const il of incLines) {
				out.push(il);
				lb = scanLongBracket(il, lb);
			}
		} else {
			out.push(line);
			lb = scanLongBracket(line, lb);
		}
	}
	return out;
}

// ---- lexer
const KEYWORDS = new Set(['and', 'break', 'do', 'else', 'elseif', 'end', 'false', 'for', 'function', 'goto', 'if', 'in', 'local', 'nil', 'not', 'or', 'repeat', 'return', 'then', 'true', 'until', 'while']);
const SYMBOLS = ['>>>=', '<<>=', '>><=', '...', '>>>', '<<>', '>><', '^^=', '<<=', '>>=', '..=', '==', '~=', '!=', '<=', '>=', '+=', '-=', '*=', '/=', '\\=', '%=', '^=', '|=', '&=',
	'..', '::', '<<', '>>', '^^', '+', '-', '*', '/', '\\', '%', '^', '#', '&', '~', '|', '<', '>', '=', '(', ')', '{', '}', '[', ']', ';', ':', ',', '.', '@', '$', '?'];
export class CartError extends Error { constructor(msg, line) { super(`line ${line}: ${msg}`); this.line = line; } }

export function lex(src) {
	const toks = []; let i = 0, line = 1;
	const n = src.length;
	const longBracket = (at) => { const m = /^\[(=*)\[/.exec(src.slice(at, at + 64)); return m ? m[1].length : -1; };
	while (i < n) {
		const c = src[i];
		if (c === '\n') { line++; i++; continue; }
		if (c === ' ' || c === '\t' || c === '\r') { i++; continue; }
		if ((c === '-' && src[i + 1] === '-') || (c === '/' && src[i + 1] === '/')) {
			i += 2;
			const lb = c === '-' ? longBracket(i) : -1;
			if (lb >= 0) {
				const close = ']' + '='.repeat(lb) + ']', e = src.indexOf(close, i);
				const end = e < 0 ? n : e + close.length;
				line += (src.slice(i, end).match(/\n/g) || []).length; i = end;
			} else while (i < n && src[i] !== '\n') i++;
			continue;
		}
		const start = line;
		if (/[A-Za-z_\x10-\x1f\x80-\xff]/.test(c)) {
			let j = i + 1; while (j < n && /[A-Za-z0-9_\x10-\x1f\x80-\xff]/.test(src[j])) j++;
			const w = src.slice(i, j); i = j;
			toks.push(KEYWORDS.has(w) ? { t: w, line: start } : { t: 'name', v: w, line: start }); continue;
		}
		if (/[0-9]/.test(c) || (c === '.' && /[0-9]/.test(src[i + 1]))) {
			let j = i;
			if (c === '0' && /[xX]/.test(src[i + 1])) {
				j = i + 2;
				while (j < n && /[0-9a-fA-F]/.test(src[j])) j++;
				if (src[j] === '.' && src[j + 1] !== '.') { j++; while (j < n && /[0-9a-fA-F]/.test(src[j])) j++; }
			} else if (c === '0' && /[bB]/.test(src[i + 1])) {
				j = i + 2;
				while (j < n && /[01]/.test(src[j])) j++;
				if (src[j] === '.' && src[j + 1] !== '.') { j++; while (j < n && /[01]/.test(src[j])) j++; }
			} else {
				while (j < n && /[0-9]/.test(src[j])) j++;
				if (src[j] === '.' && src[j + 1] !== '.') { j++; while (j < n && /[0-9]/.test(src[j])) j++; }
			}
			toks.push({ t: 'num', v: src.slice(i, j), line: start }); i = j; continue;
		}
		if (c === '"' || c === '\'') {
			let j = i + 1, s = '';
			while (j < n && src[j] !== c) {
				if (src[j] === '\n') throw new CartError('a string not closed', line);
				if (src[j] === '\\') {
					const e = src[++j];
					// PICO-8 P8SCII control code escapes + standard Lua escapes
					const simple = {
						'*': '\x01', '#': '\x02', '-': '\x03', '|': '\x04', '+': '\x05', '^': '\x06',
						a: '\x07', b: '\x08', t: '\x09', n: '\x0a', v: '\x0b', f: '\x0c', r: '\x0d',
						'\\': '\\', '"': '"', '\'': '\'', '\n': '\n',
					};
					if (e in simple) { s += simple[e]; j++; if (e === '\n') line++; }
					else if (/[0-9]/.test(e)) { let d = ''; while (d.length < 3 && /[0-9]/.test(src[j])) d += src[j++]; s += String.fromCharCode(+d & 255); }
					else if (e === 'x') { s += String.fromCharCode(parseInt(src.slice(j + 1, j + 3), 16) || 0); j += 3; }
					else if (e === 'z') { j++; while (/\s/.test(src[j])) { if (src[j] === '\n') line++; j++; } }
					else { s += e; j++; }
				} else s += src[j++];
			}
			i = j + 1; toks.push({ t: 'str', v: s, line: start, endLine: line }); continue;
		}
		if (c === '[') {
			const lb = longBracket(i);
			if (lb >= 0) {
				const close = ']' + '='.repeat(lb) + ']', from = i + lb + 2, e = src.indexOf(close, from);
				if (e < 0) throw new CartError('a long string not closed', line);
				let s = src.slice(from, e); if (s[0] === '\n') s = s.slice(1);
				line += (src.slice(i, e).match(/\n/g) || []).length; i = e + close.length;
				toks.push({ t: 'str', v: s, line: start, endLine: line }); continue;
			}
		}
		const sym = SYMBOLS.find((s) => src.startsWith(s, i));
		if (!sym) throw new CartError(`the character ${JSON.stringify(c)}`, line);
		i += sym.length; toks.push({ t: sym === '!=' ? '~=' : sym, line: start });
	}
	// Strip a trailing `end\0` artifact produced by older .p8.png extractors that escaped a C-string NUL at EOF.
	if (toks.length >= 3
		&& toks[toks.length - 3].t === 'end'
		&& toks[toks.length - 2].t === '\\'
		&& toks[toks.length - 1].t === 'num' && toks[toks.length - 1].v === '0'
		&& toks[toks.length - 3].line === toks[toks.length - 2].line
		&& toks[toks.length - 2].line === toks[toks.length - 1].line) {
		toks.length -= 2;
	}
	toks.push({ t: 'eof', line });
	return toks;
}

// ---- parser
const PRIORITY = {
	or: [1, 1], and: [2, 2],
	'<': [3, 3], '>': [3, 3], '<=': [3, 3], '>=': [3, 3], '~=': [3, 3], '==': [3, 3],
	'|': [4, 4], '^^': [5, 5], '~': [5, 5], '&': [6, 6],
	'<<': [7, 7], '>>': [7, 7], '>>>': [7, 7], '<<>': [7, 7], '>><': [7, 7],
	'..': [9, 8],
	'+': [10, 10], '-': [10, 10],
	'*': [11, 11], '/': [11, 11], '\\': [11, 11], '%': [11, 11],
	'^': [14, 13],
};
const UNARY_PRIORITY = 12;
const COMPOUND = { '+=': '+', '-=': '-', '*=': '*', '/=': '/', '\\=': '\\', '%=': '%', '^=': '^', '..=': '..', '|=': '|', '&=': '&', '^^=': '^^', '<<=': '<<', '>>=': '>>', '>>>=': '>>>', '<<>=': '<<>', '>><=': '>><' };

export function parse(src) {
	const toks = lex(src); let p = 0;
	const peek = (k = 0) => toks[p + k], next = () => toks[p++];
	const check = (t) => toks[p].t === t;
	const accept = (t) => { if (toks[p].t === t) { p++; return true; } return false; };
	const expect = (t, what) => { if (toks[p].t !== t) throw new CartError(`${t} expected ${what || ''} near ${toks[p].t === 'name' ? toks[p].v : toks[p].t}`.trim(), toks[p].line); return toks[p++]; };
	const name = () => expect('name').v;
	const blockEnd = () => ['end', 'else', 'elseif', 'until', 'eof'].includes(toks[p].t);

	const prevEndLine = () => { const t = toks[p - 1]; return t ? (t.endLine ?? t.line) : 0; };

	let shortLine = 0;
	let lastShortEndLine = 0;
	function block(stopLine = 0) {
		const prevShort = shortLine;
		let activeLine = stopLine;
		shortLine = activeLine;
		const body = [];
		try {
			while (!blockEnd()) {
				if (activeLine && toks[p].line !== activeLine) break;
				if (accept(';')) continue;
				if (check('return')) {
					const line = next().line; const exprs = [];
					if (!blockEnd() && !check(';') && !(activeLine && toks[p].line !== activeLine)) exprs.push(...exprList());
					accept(';'); body.push({ k: 'return', exprs, line });
					if (activeLine) activeLine = Math.max(activeLine, prevEndLine());
					break;
				}
				body.push(statement(activeLine));
				if (activeLine) {
					activeLine = Math.max(activeLine, prevEndLine());
					shortLine = activeLine;
				}
			}
		} finally {
			lastShortEndLine = activeLine;
			shortLine = prevShort;
		}
		return body;
	}
	function exprList() { const l = [expr()]; while (accept(',')) l.push(expr()); return l; }

	function statement(stopLine) {
		const t = toks[p], line = t.line;
		switch (t.t) {
			case 'if': {
				next();
				const startsParen = check('(') || (check('not') && peek(1).t === '(');
				const cond = expr();
				const condEnd = prevEndLine();
				if (!accept('then') && !accept('do')) {
					if (startsParen && condEnd === line && toks[p].line === line && !blockEnd()) {
						const then = block(line); let els = null;
						const afterThen = lastShortEndLine;
						if (check('else') && toks[p].line === afterThen) { next(); els = block(afterThen); }
						return { k: 'if', cond, then, els, line };
					}
					expect('then', 'after if');
				}
				const then = block(); let els = null;
				if (check('elseif')) { toks[p].t = 'if'; els = [statement()]; return { k: 'if', cond, then, els, line }; }
				if (accept('else')) els = block();
				expect('end', 'to close if'); return { k: 'if', cond, then, els, line };
			}
			case 'while': {
				next();
				const startsParen = check('(') || (check('not') && peek(1).t === '(');
				const cond = expr();
				const condEnd = prevEndLine();
				if (!accept('do')) {
					if (startsParen && condEnd === line && toks[p].line === line && !blockEnd()) {
						const body = block(line);
						return { k: 'while', cond, body, line };
					}
					expect('do');
				}
				const body = block(); expect('end', 'to close while'); return { k: 'while', cond, body, line };
			}
			case 'do': { next(); const body = block(); expect('end', 'to close do'); return { k: 'do', body, line }; }
			case 'repeat': { next(); const body = block(); expect('until'); const cond = expr(); return { k: 'repeat', body, cond, line }; }
			case 'for': {
				next(); const v1 = name();
				if (accept('=')) {
					const from = expr(); expect(','); const to = expr(); const step = accept(',') ? expr() : null;
					expect('do'); const body = block(); expect('end', 'to close for');
					return { k: 'numfor', v: v1, from, to, step, body, line };
				}
				const vars = [v1]; while (accept(',')) vars.push(name());
				expect('in'); const exprs = exprList(); expect('do'); const body = block(); expect('end', 'to close for');
				return { k: 'genfor', vars, exprs, body, line };
			}
			case 'function': {
				next(); let target = { k: 'name', v: name(), line }, method = false;
				while (check('.') || check(':')) {
					const colon = next().t === ':', key = name();
					target = { k: 'index', obj: target, key: { k: 'str', v: key }, line };
					if (colon) { method = true; break; }
				}
				const fn = funcBody(method, line);
				return { k: 'assign', targets: [target], exprs: [fn], line };
			}
			case 'local': {
				next();
				if (accept('function')) { const v = name(); const fn = funcBody(false, line); return { k: 'localfunc', v, fn, line }; }
				const vars = [name()]; while (accept(',')) vars.push(name());
				const exprs = accept('=') ? exprList() : [];
				return { k: 'local', vars, exprs, line };
			}
			case 'return': throw new CartError('return must end its block', line);
			case 'break': next(); return { k: 'break', line };
			case 'goto': next(); return { k: 'goto', label: name(), line };
			case '::': { next(); const l = name(); expect('::'); return { k: 'label', label: l, line }; }
			case '?': {
				const cl = questCall();
				return { k: 'call', call: cl, line };
			}
			default: {
				const e = suffixed();
				if (check('=') || check(',')) {
					const targets = [e]; while (accept(',')) targets.push(suffixed());
					expect('='); const exprs = exprList();
					for (const tg of targets) if (tg.k !== 'name' && tg.k !== 'index') throw new CartError('cannot assign to this', line);
					return { k: 'assign', targets, exprs, line };
				}
				if (toks[p].t in COMPOUND) {
					const op = COMPOUND[next().t]; const val = expr();
					if (e.k !== 'name' && e.k !== 'index') throw new CartError('cannot assign to this', line);
					const set = { k: 'opset', target: e, op, val, line };
					// PICO-8 accepts trailing expressions after a compound assignment, as in
					// `if (btnp(0)) x-=1, sfx(2)`: like `x = x-1, sfx(2)`, the extras run and their values
					// are dropped. Calls are kept as statements; other extras have no side effects.
					if (!check(',')) return set;
					const body = [set];
					while (accept(',')) { const x = expr(); if (x.k === 'call' || x.k === 'method') body.push({ k: 'call', call: x, line }); }
					return { k: 'do', body, line };
				}
				if (e.k !== 'call' && e.k !== 'method') throw new CartError(`a statement expected near ${t.t === 'name' ? t.v : t.t}`, line);
				return { k: 'call', call: e, line };
			}
		}
	}
	function funcBody(method, line) {
		expect('('); const params = method ? ['self'] : []; let vararg = false;
		if (!check(')')) do { if (accept('...')) { vararg = true; break; } params.push(name()); } while (accept(','));
		expect(')'); const body = block(); expect('end', 'to close function');
		return { k: 'function', params, vararg, body, line };
	}
	function primary() {
		const t = toks[p];
		if (t.t === 'name') { next(); return { k: 'name', v: t.v, line: t.line }; }
		if (accept('(')) { const e = expr(); expect(')'); return { k: 'paren', e, line: t.line }; }
		throw new CartError(`an expression expected near ${t.t === 'name' ? t.v : t.t}`, t.line);
	}
	function suffixed() {
		let e = primary();
		for (;;) {
			const t = toks[p];
			if (t.t === '.') { next(); e = { k: 'index', obj: e, key: { k: 'str', v: name() }, line: t.line }; }
			else if (t.t === '[') { next(); const key = expr(); expect(']'); e = { k: 'index', obj: e, key, line: t.line }; }
			else if (t.t === ':') { next(); const m = name(); e = { k: 'method', obj: e, name: m, args: callArgs(), line: t.line }; }
			else if (t.t === '(' || t.t === 'str' || t.t === '{') {
				if (t.t === '(' && shortLine && t.line !== shortLine) break;
				e = { k: 'call', fn: e, args: callArgs(), line: t.line };
			} else break;
		}
		return e;
	}
	function callArgs() {
		const t = toks[p];
		if (t.t === 'str') { next(); return [{ k: 'str', v: t.v }]; }
		if (t.t === '{') return [table()];
		expect('('); const args = check(')') ? [] : exprList(); expect(')'); return args;
	}
	function table() {
		const line = expect('{').line; const items = [];
		while (!check('}')) {
			if (check('[')) { next(); const key = expr(); expect(']'); expect('='); items.push({ key, val: expr() }); }
			else if (check('name') && peek(1).t === '=') { const key = { k: 'str', v: next().v }; next(); items.push({ key, val: expr() }); }
			else items.push({ val: expr() });
			if (!accept(',') && !accept(';')) break;
		}
		expect('}', 'to close a table'); return { k: 'table', items, line };
	}
	function questCall() {
		const line = next().line; const args = [];
		let activeLine = line;
		if (!check('eof') && toks[p].line === activeLine) {
			args.push(expr());
			activeLine = prevEndLine();
			while (check(',') && toks[p].line === activeLine) { next(); args.push(expr()); activeLine = prevEndLine(); }
		}
		return { k: 'call', fn: { k: 'name', v: 'print', line }, args, line };
	}
	function simple() {
		const t = toks[p];
		switch (t.t) {
			case 'num': next(); return { k: 'num', v: t.v };
			case 'str': next(); return { k: 'str', v: t.v };
			case 'nil': next(); return { k: 'nil' };
			case 'true': next(); return { k: 'true' };
			case 'false': next(); return { k: 'false' };
			case '...': next(); return { k: 'vararg', line: t.line };
			case '{': return table();
			case 'function': next(); return funcBody(false, t.line);
			case '?': return questCall();
			default: return suffixed();
		}
	}
	function expr(limit = 0) {
		let e;
		const t = toks[p];
		if (t.t === 'not' || t.t === '-' || t.t === '#' || t.t === '~' || t.t === '@' || t.t === '%' || t.t === '$') {
		next(); const literal = check('num'), a = expr(UNARY_PRIORITY);
		e = (t.t === '-' && literal && a.k === 'num') ? { ...a, neg: true } : { k: 'un', op: t.t, a, line: t.line };
		} else e = simple();
		for (;;) {
			const op = toks[p].t, pr = PRIORITY[op];
			if (!pr || pr[0] <= limit) break;
			const line = next().line; const b = expr(pr[1]);
			e = op === 'and' || op === 'or' ? { k: op, a: e, b, line } : { k: 'bin', op, a: e, b, line };
		}
		return e;
	}
	const body = block();
	if (!check('eof')) throw new CartError(`unexpected ${toks[p].t}`, toks[p].line);
	return { k: 'function', params: [], vararg: true, body, line: 1 };
}

export function cartText(bytes) {
	try { return toP8scii(new TextDecoder('utf-8', { fatal: true }).decode(bytes)); }
	catch { let o = ''; for (const b of bytes) o += String.fromCharCode(b); return o; }
}

export function readFixed(raw, neg = false) {
	if (raw.startsWith('-')) { raw = raw.slice(1); neg = !neg; }
	const base = /^0x/i.test(raw) ? 16 : /^0b/i.test(raw) ? 2 : 10;
	const [integer, fraction = ''] = (base === 10 ? raw : raw.slice(2)).split('.');
	let hi = 0, lo = 0;
	for (const digit of integer) hi = (hi * base + parseInt(digit, base)) & 0xffff;
	for (let i = fraction.length - 1; i >= 0; i--) lo = Math.floor((parseInt(fraction[i], base) * 65536 + lo) / base);
	const bits = hi * 65536 + lo;
	return ((neg ? -bits : bits) | 0) / 65536;
}

export function compile(cart, opt = {}) {
	const parts = splitCart(typeof cart === 'string' ? toP8scii(cart) : cartText(cart));
	const luaLines = expandIncludes(parts.lua, opt.resolveInclude);
	const lua = luaLines.join('\n');
	const ast = parse(lua);
	const nodes = [], strings = [], strIndex = new Map();
	const str = (s) => { if (!strIndex.has(s)) { strIndex.set(s, strings.length); strings.push(s); } return strIndex.get(s); };
	const node = (op, o = {}) => {
		const n = { op, num: o.num ?? 0, s: o.s ?? -1, x: o.x ?? 0, a: o.a ?? -1, b: o.b ?? -1, c: o.c ?? -1, d: o.d ?? -1, next: -1 };
		nodes.push(n); return nodes.length - 1;
	};
	const chain = (ids) => { for (let k = 0; k < ids.length - 1; k++) nodes[ids[k]].next = ids[k + 1]; return ids.length ? ids[0] : -1; };

	function markCaptures(fn) {
		function walkFn(f, outer) {
			const fs = { outer, blocks: [], f };
			const decl = (v) => { const d = { name: v, fs, captured: false }; fs.blocks[fs.blocks.length - 1].set(v, d); return d; };
			fs.blocks.push(new Map());
			f.paramDecls = f.params.map(decl);
			walkBlock(f.body, fs, decl);
			fs.blocks.pop();
		}
		function find(fs, v) {
			for (let f = fs; f; f = f.outer) for (let b = f.blocks.length - 1; b >= 0; b--) if (f.blocks[b].has(v)) { const d = f.blocks[b].get(v); if (f !== fs) d.captured = true; return d; }
			return null;
		}
		function walkBlock(stmts, fs, decl) {
			fs.blocks.push(new Map());
			for (const s of stmts) walkStmt(s, fs, decl);
			fs.blocks.pop();
		}
		function walkExpr(e, fs) {
			if (!e) return;
			switch (e.k) {
				case 'name':
					e.decl = find(fs, e.v);
					if (!e.decl && e.v !== '_ENV') e.env = find(fs, '_ENV');
					break;
				case 'index': walkExpr(e.obj, fs); walkExpr(e.key, fs); break;
				case 'call': walkExpr(e.fn, fs); e.args.forEach((a) => walkExpr(a, fs)); break;
				case 'method': walkExpr(e.obj, fs); e.args.forEach((a) => walkExpr(a, fs)); break;
				case 'function': walkFn(e, fs); break;
				case 'table': e.items.forEach((it) => { walkExpr(it.key, fs); walkExpr(it.val, fs); }); break;
				case 'paren': walkExpr(e.e, fs); break;
				case 'and': case 'or': case 'bin': walkExpr(e.a, fs); walkExpr(e.b, fs); break;
				case 'un': walkExpr(e.a, fs); break;
				default: break;
			}
		}
		function walkStmt(s, fs, decl) {
			switch (s.k) {
				case 'local': s.exprs.forEach((e) => walkExpr(e, fs)); s.decls = s.vars.map(decl); break;
				case 'localfunc': s.decl = decl(s.v); walkExpr(s.fn, fs); break;
				case 'assign': s.exprs.forEach((e) => walkExpr(e, fs)); s.targets.forEach((t) => walkExpr(t, fs)); break;
				case 'opset': walkExpr(s.target, fs); walkExpr(s.val, fs); break;
				case 'call': walkExpr(s.call, fs); break;
				case 'do': walkBlock(s.body, fs, decl); break;
				case 'while': walkExpr(s.cond, fs); walkBlock(s.body, fs, decl); break;
				case 'repeat': fs.blocks.push(new Map()); s.body.forEach((x) => walkStmt(x, fs, decl)); walkExpr(s.cond, fs); fs.blocks.pop(); break;
				case 'if': walkExpr(s.cond, fs); walkBlock(s.then, fs, decl); if (s.els) walkBlock(s.els, fs, decl); break;
				case 'numfor': walkExpr(s.from, fs); walkExpr(s.to, fs); walkExpr(s.step, fs); fs.blocks.push(new Map()); s.decl = decl(s.v); s.body.forEach((x) => walkStmt(x, fs, decl)); fs.blocks.pop(); break;
				case 'genfor': s.exprs.forEach((e) => walkExpr(e, fs)); fs.blocks.push(new Map()); s.decls = s.vars.map(decl); s.body.forEach((x) => walkStmt(x, fs, decl)); fs.blocks.pop(); break;
				case 'return': s.exprs.forEach((e) => walkExpr(e, fs)); break;
				default: break;
			}
		}
		walkFn(fn, null);
	}
	markCaptures(ast);

	function emitFn(f, outerFs) {
		const fs = { outer: outerFs, f, free: 0, max: 0, slotOf: new Map(), upvals: [], upIndex: new Map() };
		const slot = (d) => { const k = fs.free++; fs.max = Math.max(fs.max, fs.free); if (k >= MAX_SLOTS) throw new CartError(`more than ${MAX_SLOTS} locals in one function`, f.line); fs.slotOf.set(d, k); return k; };
		const params = f.paramDecls.map((d) => slot(d));
		const cellParams = f.paramDecls.filter((d) => d.captured).map((d) => node(OP.SLOT, { num: fs.slotOf.get(d), x: 1 }));
		const body = emitBlock(f.body, fs);
		const ups = fs.upvals.map((u) => node(OP.UPV, { num: u.index, x: u.fromUp ? 1 : 0 }));
		return node(OP.PROTO, { num: params.length, x: fs.max, s: f.vararg ? 1 : 0, a: body, b: chain(ups), c: chain(cellParams) });
	}
	function upvalOf(fs, d) {
		if (fs.upIndex.has(d)) return fs.upIndex.get(d);
		if (fs.upvals.length >= 255) throw new CartError('more than 255 upvalues in one function', fs.f.line || 0);
		const outer = fs.outer;
		let entry;
		if (outer.slotOf.has(d) && d.fs.f === outer.f) entry = { index: outer.slotOf.get(d), fromUp: false };
		else entry = { index: upvalOf(outer, d), fromUp: true };
		fs.upvals.push(entry); fs.upIndex.set(d, fs.upvals.length - 1); return fs.upvals.length - 1;
	}
	function emitBlock(stmts, fs) {
		const was = fs.free, ids = stmts.map((s) => emitStmt(s, fs));
		fs.free = was;
		return chain(ids.filter((i) => i >= 0));
	}
	function nameRef(e, fs) {
		if (e.env) {
			const environment = nameRef({ decl: e.env }, fs);
			return node(OP.INDEX, { a: environment, b: node(OP.STR, { s: str(e.v) }) });
		}
		if (!e.decl) return node(OP.GLOBAL, { s: str(e.v) });
		if (fs.slotOf.has(e.decl) && e.decl.fs.f === fs.f) return node(OP.LOCAL, { num: fs.slotOf.get(e.decl), x: e.decl.captured ? 1 : 0 });
		return node(OP.UPVAL, { num: upvalOf(fs, e.decl) });
	}
	function emitExpr(e, fs) {
		switch (e.k) {
			case 'nil': return node(OP.NIL);
			case 'true': return node(OP.TRUE);
			case 'false': return node(OP.FALSE);
			case 'num': return node(OP.NUM, { num: readFixed(e.v, e.neg) });
			case 'str': return node(OP.STR, { s: str(e.v) });
			case 'vararg': return node(OP.VARARG);
			case 'name': return nameRef(e, fs);
			case 'index': { const a = emitExpr(e.obj, fs), b = emitExpr(e.key, fs); return node(OP.INDEX, { a, b }); }
			case 'call': { const a = emitExpr(e.fn, fs), b = chain(e.args.map((x) => emitExpr(x, fs))); return node(OP.CALL, { a, b }); }
			case 'method': { const a = emitExpr(e.obj, fs), b = chain(e.args.map((x) => emitExpr(x, fs))); return node(OP.METHOD, { a, b, s: str(e.name) }); }
			case 'function': return node(OP.FUNC, { a: emitFn(e, fs) });
			case 'table': {
				const items = e.items.map((it) => it.key ? node(OP.KEYITEM, { a: emitExpr(it.key, fs), b: emitExpr(it.val, fs) }) : node(OP.ITEM, { a: emitExpr(it.val, fs) }));
				return node(OP.TABLE, { a: chain(items) });
			}
			case 'paren': return node(OP.PAREN, { a: emitExpr(e.e, fs) });
			case 'and': case 'or': { const a = emitExpr(e.a, fs), b = emitExpr(e.b, fs); return node(e.k === 'and' ? OP.AND : OP.OR, { a, b }); }
			case 'bin': { const a = emitExpr(e.a, fs), b = emitExpr(e.b, fs); return node(OP.BIN, { num: BINOP[e.op], a, b }); }
			case 'un': return node(OP.UN, { num: UNOP[e.op], a: emitExpr(e.a, fs) });
			default: throw new CartError('unknown expression ' + e.k, e.line || 0);
		}
	}
	function slotNode(fs, d) { return node(OP.SLOT, { num: slot(fs, d), x: d.captured ? 1 : 0 }); }
	function slot(fs, d) { const k = fs.free++; fs.max = Math.max(fs.max, fs.free); if (k >= MAX_SLOTS) throw new CartError(`more than ${MAX_SLOTS} locals in one function`, d.line || 0); fs.slotOf.set(d, k); return k; }
	function emitStmt(s, fs) {
		switch (s.k) {
			case 'local': {
				const b = chain(s.exprs.map((e) => emitExpr(e, fs)));
				const a = chain(s.decls.map((d) => slotNode(fs, d)));
				return node(OP.LOCALS, { a, b, x: s.decls.length });
			}
			case 'localfunc': {
				const a = slotNode(fs, s.decl), b = emitExpr(s.fn, fs);
				return node(OP.LOCALS, { a, b, x: 1, num: 1 });
			}
			case 'assign': {
				const a = chain(s.targets.map((t) => emitExpr(t, fs))), b = chain(s.exprs.map((e) => emitExpr(e, fs)));
				return node(OP.ASSIGN, { a, b, x: s.targets.length });
			}
			case 'opset': return node(OP.OPSET, { num: BINOP[s.op], a: emitExpr(s.target, fs), b: emitExpr(s.val, fs) });
			case 'call': return node(OP.CALLST, { a: emitExpr(s.call, fs) });
			case 'do': return node(OP.DO, { a: emitBlock(s.body, fs) });
			case 'while': { const a = emitExpr(s.cond, fs); return node(OP.WHILE, { a, b: emitBlock(s.body, fs) }); }
			case 'repeat': {
				const was = fs.free; const body = chain(s.body.map((x) => emitStmt(x, fs)).filter((i) => i >= 0)); const cond = emitExpr(s.cond, fs); fs.free = was;
				return node(OP.REPEAT, { a: body, b: cond });
			}
			case 'if': {
				const a = emitExpr(s.cond, fs), b = emitBlock(s.then, fs), c = s.els ? emitBlock(s.els, fs) : -1;
				return node(OP.IF, { a, b, c, x: s.els ? 1 : 0 });
			}
			case 'numfor': {
				const a = emitExpr(s.from, fs), b = emitExpr(s.to, fs), c = s.step ? emitExpr(s.step, fs) : -1;
				const was = fs.free; const v = slotNode(fs, s.decl); const d = chain(s.body.map((x) => emitStmt(x, fs)).filter((i) => i >= 0)); fs.free = was;
				return node(OP.NUMFOR, { a, b, c, d, num: v });
			}
			case 'genfor': {
				const b = chain(s.exprs.map((e) => emitExpr(e, fs)));
				const was = fs.free;
				const a = chain(s.decls.map((dd) => slotNode(fs, dd)));
				const d = chain(s.body.map((x) => emitStmt(x, fs)).filter((i) => i >= 0)); fs.free = was;
				return node(OP.GENFOR, { a, b, d, x: s.decls.length });
			}
			case 'return': return node(OP.RETURN, { a: chain(s.exprs.map((e) => emitExpr(e, fs))) });
			case 'break': return node(OP.BREAK);
			case 'goto': return node(OP.GOTO, { s: str(s.label) });
			case 'label': return node(OP.LABEL, { s: str(s.label) });
			default: throw new CartError('unknown statement ' + s.k, s.line || 0);
		}
	}
	let main = emitFn(ast, null);

	// Deduplicate immutable unpinned AST nodes (not part of any linked list or p8_resolve_lists position chain)
	// so large carts like smb.p8 stay well within DarkPlaces' 32,768 CSQC edict limit.
	let curNodes = nodes;
	for (let pass = 0; pass < 4; pass++) {
		const pinned = new Uint8Array(curNodes.length);
		const pinChain = (idx) => {
			while (idx >= 0) { pinned[idx] = 1; idx = curNodes[idx].next; }
		};
		for (let i = 0; i < curNodes.length; i++) {
			const n = curNodes[i];
			if (n.next >= 0) pinned[i] = 1;
			if (n.op === OP.CALL || n.op === OP.METHOD || n.op === OP.LOCALS || n.op === OP.ASSIGN || n.op === OP.GENFOR || n.op === OP.PROTO) pinChain(n.b);
			else if (n.op === OP.RETURN) pinChain(n.a);
		}
		const remap = new Int32Array(curNodes.length);
		const seen = new Map();
		const nextNodes = [];
		for (let i = 0; i < curNodes.length; i++) {
			const n = curNodes[i];
			if (!pinned[i]) {
				const key = `${n.op}|${Object.is(n.num, -0) ? 0 : n.num}|${n.s}|${n.x}|${n.a}|${n.b}|${n.c}|${n.d}`;
				if (seen.has(key)) { remap[i] = seen.get(key); continue; }
				const id = nextNodes.length;
				seen.set(key, id);
				remap[i] = id;
				nextNodes.push({ ...n });
			} else {
				remap[i] = nextNodes.length;
				nextNodes.push({ ...n });
			}
		}
		const mapIdx = (idx) => (idx >= 0 ? remap[idx] : -1);
		for (const n of nextNodes) {
			n.a = mapIdx(n.a); n.b = mapIdx(n.b); n.c = mapIdx(n.c); n.d = mapIdx(n.d); n.next = mapIdx(n.next);
			if (n.op === OP.NUMFOR) n.num = mapIdx(n.num);
		}
		main = mapIdx(main);
		const shrunk = nextNodes.length < curNodes.length;
		curNodes = nextNodes;
		if (!shrunk) break;
	}

	// emit program + cart asset sections
	const out = ['p8prog 2'];
	const gfx = (parts.gfx || []).filter((l) => l.trim()).slice(0, 128);
	for (let r = 0; r < 128; r++) out.push(`gfx ${r} ${(gfx[r] || '').trim().padEnd(128, '0').slice(0, 128)}`);
	const map = (parts.map || []).filter((l) => l.trim()).slice(0, 32);
	for (let r = 0; r < 32; r++) out.push(`map ${r} ${(map[r] || '').trim().padEnd(256, '0').slice(0, 256)}`);
	out.push(`gff ${(parts.gff || []).join('').replace(/\s/g, '').padEnd(512, '0').slice(0, 512)}`);

	// __sfx__: up to 64 lines of 168 hex chars
	const sfxLines = (parts.sfx || []).map((l) => l.trim()).filter(Boolean).slice(0, 64);
	for (let id = 0; id < sfxLines.length; id++) {
		const h = sfxLines[id].padEnd(168, '0').slice(0, 168);
		if (!/^0+$/.test(h)) out.push(`sfx ${id} ${h}`);
	}
	// __music__: up to 64 lines of "FF AABBCCDD"
	const musLines = (parts.music || []).map((l) => l.trim()).filter(Boolean).slice(0, 64);
	for (let id = 0; id < musLines.length; id++) {
		const m = /^([0-9a-fA-F]{2})\s+([0-9a-fA-F]{8})/.exec(musLines[id]);
		if (m) {
			const fl = parseInt(m[1], 16);
			const c0 = parseInt(m[2].slice(0, 2), 16);
			const c1 = parseInt(m[2].slice(2, 4), 16);
			const c2 = parseInt(m[2].slice(4, 6), 16);
			const c3 = parseInt(m[2].slice(6, 8), 16);
			if (fl !== 0 || c0 !== 0 || c1 !== 0 || c2 !== 0 || c3 !== 0) {
				out.push(`music ${id} ${fl} ${c0} ${c1} ${c2} ${c3}`);
			}
		}
	}

	for (const s of strings) out.push('s ' + escapeText(s));
	for (const n of curNodes) out.push(`n ${n.op} ${numText(n.num)} ${n.s} ${n.x} ${n.a} ${n.b} ${n.c} ${n.d} ${n.next}`);
	out.push(`main ${main}`, 'end');
	return { text: out.join('\n') + '\n', nodes: curNodes.length, strings: strings.length, sfx: sfxLines.length, music: musLines.length };
}

export function escapeText(s) {
	let o = '';
	for (const ch of s) { const c = ch.charCodeAt(0); o += c === 92 ? '\\\\' : c === 10 ? '\\n' : c < 32 || c > 126 ? '\\' + String(c & 255).padStart(3, '0') : ch; }
	return o;
}
export function unescapeText(s) {
	return s.replace(/\\(\\|n|\d{3})/g, (_, e) => e === '\\' ? '\\' : e === 'n' ? '\n' : String.fromCharCode(+e));
}
function numText(v) { return Object.is(v, -0) ? '0' : String(v); }
