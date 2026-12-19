// PICO-8 .p8.png cartridge decoder -> standard .p8 text format.
// Supports PNG unfiltering, PICO-8 2-bit-per-channel RGBA LSB steganography,
// legacy :c: compression, modern \0pxa compression, and uncompressed ROMs.

import zlib from 'zlib';

const GLYPHS_LOW = '▮■□⁙⁘‖◀▶「」¥•、。゛゜';
const GLYPHS_HIGH = [
	'█', '▒', '🐱', '⬇️', '░', '✽', '●', '♥', '☉', '웃', '⌂', '⬅️', '😐', '♪', '🅾️', '◆', '…', '➡️', '★', '⧗', '⬆️', 'ˇ', '∧', '❎', '▤', '▥',
	...'あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんっゃゅょアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲンッャュョ◜◝'
];

function matchLongBracketBytes(bytes, pos) {
	if (pos >= bytes.length || bytes[pos] !== 91) return -1;
	let j = pos + 1;
	while (j < bytes.length && bytes[j] === 61) j++;
	return (j < bytes.length && bytes[j] === 91) ? (j - pos - 1) : -1;
}

function matchCloseBracketBytes(bytes, pos, eq) {
	if (pos >= bytes.length || bytes[pos] !== 93) return false;
	for (let k = 0; k < eq; k++) if (bytes[pos + 1 + k] !== 61) return false;
	return bytes[pos + 1 + eq] === 93;
}

function p8sciiByteToStr(b) {
	if (b < 16 || (b >= 32 && b < 127)) return String.fromCharCode(b);
	if (b >= 16 && b <= 31) return GLYPHS_LOW[b - 16];
	if (b === 127) return '○';
	return GLYPHS_HIGH[b - 128] || '?';
}

export function p8sciiToUtf8(bytes) {
	let out = '';
	let quote = 0;       // 34 (") or 39 (') when inside quoted string
	let longEq = -1;     // >= 0 when inside [=[...]=] string or comment
	let lineComment = false;
	for (let i = 0; i < bytes.length; i++) {
		const b = bytes[i];
		if (lineComment) {
			if (b === 13) {
				if (i + 1 < bytes.length && bytes[i + 1] === 10) i++;
				out += '\n';
				lineComment = false;
			} else if (b === 10) {
				out += '\n';
				lineComment = false;
			} else if (b === 0) {
				// C-string NUL terminates PICO-8 legacy/pxa source buffers outside quoted strings.
				break;
			} else {
				out += p8sciiByteToStr(b);
			}
			continue;
		}
		if (longEq >= 0) {
			if (b === 93 && matchCloseBracketBytes(bytes, i, longEq)) {
				out += ']' + '='.repeat(longEq) + ']';
				i += longEq + 1;
				longEq = -1;
			} else if (b === 13) {
				if (i + 1 < bytes.length && bytes[i + 1] === 10) i++;
				out += '\n';
			} else if (b === 0) {
				// C-string NUL terminates PICO-8 legacy/pxa source buffers outside quoted strings.
				break;
			} else {
				out += p8sciiByteToStr(b);
			}
			continue;
		}
		if (quote) {
			if (b === 92 && i + 1 < bytes.length) {
				const nb = bytes[i + 1];
				if (nb === 13) {
					out += '\\\n';
					i += (i + 2 < bytes.length && bytes[i + 2] === 10) ? 2 : 1;
					continue;
				}
				if (nb === 0) {
					const nextIsDigit = i + 2 < bytes.length && bytes[i + 2] >= 48 && bytes[i + 2] <= 57;
					out += nextIsDigit ? '\\\\\\000' : '\\\\\\0';
					i++;
					continue;
				}
				out += '\\' + p8sciiByteToStr(nb);
				i++;
				continue;
			}
			if (b === quote) {
				quote = 0;
				out += String.fromCharCode(b);
			} else if (b === 13) {
				// Never turn raw CR inside a quoted string into a literal newline; DarkPlaces VM_buf_loadfile breaks lines on CR.
				out += '\\r';
			} else if (b === 0) {
				const nextIsDigit = i + 1 < bytes.length && bytes[i + 1] >= 48 && bytes[i + 1] <= 57;
				out += nextIsDigit ? '\\000' : '\\0';
			} else {
				out += p8sciiByteToStr(b);
			}
			continue;
		}
		// Normal Lua code state
		if (b === 13) {
			if (i + 1 < bytes.length && bytes[i + 1] === 10) i++;
			out += '\n';
		} else if (b === 0) {
			// Legacy :c: carts (e.g. Nanoman) store a trailing NUL terminator after Lua code;
			// escaping it as `\0` outside a string creates invalid `end \ 0` integer division.
			break;
		} else if ((b === 45 && i + 1 < bytes.length && bytes[i + 1] === 45) || (b === 47 && i + 1 < bytes.length && bytes[i + 1] === 47)) {
			out += b === 45 ? '--' : '//';
			i++;
			if (b === 45) {
				const eq = matchLongBracketBytes(bytes, i + 1);
				if (eq >= 0) {
					out += '[' + '='.repeat(eq) + '[';
					i += eq + 2;
					longEq = eq;
					continue;
				}
			}
			lineComment = true;
		} else if (b === 34 || b === 39) {
			quote = b;
			out += String.fromCharCode(b);
		} else if (b === 91) {
			const eq = matchLongBracketBytes(bytes, i);
			if (eq >= 0) {
				out += '[' + '='.repeat(eq) + '[';
				i += eq + 1;
				longEq = eq;
			} else {
				out += '[';
			}
		} else {
			out += p8sciiByteToStr(b);
		}
	}
	return out;
}

function paeth(a, b, c) {
	const p = a + b - c;
	const pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c);
	return (pa <= pb && pa <= pc) ? a : (pb <= pc ? b : c);
}

function decodePngRgba(buf) {
	const sig = [137, 80, 78, 71, 13, 10, 26, 10];
	for (let i = 0; i < 8; i++) if (buf[i] !== sig[i]) throw new Error('Not a valid PNG file');
	let pos = 8, width = 0, height = 0, bitDepth = 0, colorType = 0;
	const idats = [];
	while (pos < buf.length) {
		const len = buf.readUInt32BE(pos);
		const type = buf.toString('ascii', pos + 4, pos + 8);
		const data = buf.subarray(pos + 8, pos + 8 + len);
		pos += 12 + len;
		if (type === 'IHDR') {
			width = data.readUInt32BE(0);
			height = data.readUInt32BE(4);
			bitDepth = data[8];
			colorType = data[9];
		} else if (type === 'IDAT') {
			idats.push(data);
		} else if (type === 'IEND') {
			break;
		}
	}
	if (bitDepth !== 8 || (colorType !== 6 && colorType !== 2)) {
		throw new Error(`Unsupported PNG format (bitDepth=${bitDepth}, colorType=${colorType})`);
	}
	const bpp = colorType === 6 ? 4 : 3;
	const stride = width * bpp;
	const raw = zlib.inflateSync(Buffer.concat(idats));
	const pixels = new Uint8Array(height * stride);
	let src = 0;
	for (let y = 0; y < height; y++) {
		const filter = raw[src++];
		const rowOff = y * stride;
		const prevOff = (y - 1) * stride;
		for (let x = 0; x < stride; x++) {
			const v = raw[src++];
			const a = x >= bpp ? pixels[rowOff + x - bpp] : 0;
			const b = y > 0 ? pixels[prevOff + x] : 0;
			const c = (x >= bpp && y > 0) ? pixels[prevOff + x - bpp] : 0;
			let u = v;
			if (filter === 1) u = (v + a) & 255;
			else if (filter === 2) u = (v + b) & 255;
			else if (filter === 3) u = (v + ((a + b) >> 1)) & 255;
			else if (filter === 4) u = (v + paeth(a, b, c)) & 255;
			pixels[rowOff + x] = u;
		}
	}
	return { width, height, bpp, pixels };
}

function decompressPxa(rom, start) {
	const rawLen = (rom[start + 4] << 8) | rom[start + 5];
	let bitPos = (start + 8) * 8;
	const readBit = () => {
		const byteIdx = bitPos >> 3;
		const bitIdx = bitPos & 7;
		bitPos++;
		return (rom[byteIdx] >> bitIdx) & 1;
	};
	const readBits = (n) => {
		let v = 0;
		for (let i = 0; i < n; i++) v |= readBit() << i;
		return v;
	};

	const mtf = new Array(256);
	for (let i = 0; i < 256; i++) mtf[i] = i;

	const out = [];
	while (out.length < rawLen && (bitPos >> 3) < rom.length) {
		const header = readBit();
		if (header === 1) {
			let unary = 0;
			while (readBit() === 1) unary++;
			const bits = 4 + unary;
			const idx = readBits(bits) + ((1 << bits) - 16);
			const ch = mtf[idx];
			mtf.splice(idx, 1);
			mtf.unshift(ch);
			out.push(ch);
		} else {
			let obits;
			if (readBit() === 1) {
				obits = readBit() === 1 ? 5 : 10;
			} else {
				obits = 15;
			}
			const rawOff = readBits(obits);
			if (obits === 10 && rawOff === 0) {
				while (out.length < rawLen) {
					const b = readBits(8);
					if (b === 0) break;
					out.push(b);
				}
			} else {
				const offset = rawOff + 1;
				let len = 3;
				while (true) {
					const part = readBits(3);
					len += part;
					if (part < 7) break;
				}
				for (let k = 0; k < len && out.length < rawLen; k++) {
					out.push(out[out.length - offset]);
				}
			}
		}
	}
	return out;
}

function decompressLegacy(rom, start) {
	const LUT = '\n 0123456789abcdefghijklmnopqrstuvwxyz!#%(){}[]<>+=/*:;.,~_';
	const rawLen = (rom[start + 4] << 8) | rom[start + 5];
	const out = [];
	let i = start + 8;
	while (out.length < rawLen && i < rom.length) {
		const b = rom[i++];
		if (b === 0) {
			if (i < rom.length) out.push(rom[i++]);
		} else if (b < 0x3c) {
			out.push(LUT.charCodeAt(b - 1));
		} else {
			const b2 = rom[i++];
			const offset = (b - 0x3c) * 16 + (b2 & 0x0f);
			const len = (b2 >> 4) + 2;
			for (let k = 0; k < len && out.length < rawLen; k++) {
				out.push(out[out.length - offset]);
			}
		}
	}
	return out;
}

function hex2(v) { return (v & 255).toString(16).padStart(2, '0'); }
function hex1(v) { return (v & 15).toString(16); }

function matchLongBracketStr(s, pos) {
	if (pos >= s.length || s[pos] !== '[') return -1;
	let j = pos + 1;
	while (j < s.length && s[j] === '=') j++;
	return (j < s.length && s[j] === '[') ? (j - pos - 1) : -1;
}

function nextGraphemeEnd(s, i) {
	const cp = s.codePointAt(i);
	let end = i + (cp > 0xffff ? 2 : 1);
	if (end < s.length && s.charCodeAt(end) === 0xfe0f) end++;
	return end;
}

function nextQuotedUnitEnd(s, i) {
	if (s[i] !== '\\') return nextGraphemeEnd(s, i);
	if (i + 1 >= s.length) return i + 1;
	const c = s[i + 1];
	if (c === 'x') return Math.min(s.length, i + 4);
	if (c >= '0' && c <= '9') {
		let j = i + 2;
		while (j < s.length && j < i + 4 && s[j] >= '0' && s[j] <= '9') j++;
		return j;
	}
	return nextGraphemeEnd(s, i + 1);
}

function escapeLeadingWsAfterZ(unit) {
	if (unit === ' ') return '\\032';
	if (unit === '\t') return '\\t';
	if (unit === '\r') return '\\r';
	if (unit === '\n') return '\\n';
	if (unit === '\v') return '\\v';
	if (unit === '\f') return '\\f';
	return unit;
}

function escapeLongToQuoted(content) {
	let out = '"';
	for (let i = 0; i < content.length; ) {
		const end = nextGraphemeEnd(content, i);
		const g = content.slice(i, end);
		if (g === '\\') out += '\\\\';
		else if (g === '"') out += '\\"';
		else if (g === '\r') out += '\\r';
		else if (g === '\n') out += '\\n';
		else if (g === '\0') out += (end < content.length && content[end] >= '0' && content[end] <= '9') ? '\\000' : '\\0';
		else out += g;
		i = end;
	}
	return out + '"';
}

function isIdentChar(ch) {
	if (!ch) return false;
	const c = ch.charCodeAt(0);
	return (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 95 || c >= 128;
}

// Pre-pass: convert any multi-line long string [=[...]=] that contains a line exceeding
// maxBytes into an equivalent double-quoted string so the line wrapper can safely split it
// with \z\n, and wrap any >maxBytes line inside a multi-line --[=[...]=] comment.
function preprocessOverlongLongBrackets(lua, maxBytes) {
	// Fast path: if no line exceeds maxBytes, skip scanning altogether.
	let anyOver = false;
	for (const ln of lua.split('\n')) {
		if (Buffer.byteLength(ln, 'utf8') > maxBytes) { anyOver = true; break; }
	}
	if (!anyOver) return lua;

	let out = '';
	let i = 0;
	const n = lua.length;
	while (i < n) {
		const ch = lua[i];
		if ((ch === '-' && lua[i + 1] === '-') || (ch === '/' && lua[i + 1] === '/')) {
			if (ch === '-') {
				const eq = matchLongBracketStr(lua, i + 2);
				if (eq >= 0) {
					const openLen = 4 + eq;
					const close = ']' + '='.repeat(eq) + ']';
					const endIdx = lua.indexOf(close, i + openLen);
					const body = endIdx < 0 ? lua.slice(i + openLen) : lua.slice(i + openLen, endIdx);
					const wrappedBody = body.split('\n').map((ln) => {
						if (Buffer.byteLength(ln, 'utf8') <= maxBytes) return ln;
						let res = '', curB = 0;
						for (let k = 0; k < ln.length; ) {
							const gEnd = nextGraphemeEnd(ln, k);
							const g = ln.slice(k, gEnd);
							const gb = Buffer.byteLength(g, 'utf8');
							if (curB + gb > maxBytes - 64 && curB > 0) { res += '\n'; curB = 0; }
							res += g; curB += gb; k = gEnd;
						}
						return res;
					}).join('\n');
					out += lua.slice(i, i + openLen) + wrappedBody + (endIdx < 0 ? '' : close);
					i = endIdx < 0 ? n : endIdx + close.length;
					continue;
				}
			}
			const nl = lua.indexOf('\n', i);
			const end = nl < 0 ? n : nl + 1;
			out += lua.slice(i, end);
			i = end;
			continue;
		}
		if (ch === '"' || ch === "'") {
			let j = i + 1;
			while (j < n) {
				if (lua[j] === '\\') { j += 2; continue; }
				if (lua[j] === ch) { j++; break; }
				if (lua[j] === '\n') break;
				j++;
			}
			out += lua.slice(i, j);
			i = j;
			continue;
		}
		if (ch === '[') {
			const eq = matchLongBracketStr(lua, i);
			if (eq >= 0) {
				const openLen = 2 + eq;
				const close = ']' + '='.repeat(eq) + ']';
				const endIdx = lua.indexOf(close, i + openLen);
				if (endIdx >= 0) {
					const rawContent = lua.slice(i + openLen, endIdx);
					let needConvert = false;
					for (const ln of rawContent.split('\n')) {
						if (Buffer.byteLength(ln, 'utf8') > maxBytes - 64) { needConvert = true; break; }
					}
					if (needConvert) {
						// Lua strips a single immediate newline after opening [=[
						const content = rawContent.startsWith('\n') ? rawContent.slice(1) : rawContent;
						out += escapeLongToQuoted(content);
					} else {
						out += lua.slice(i, endIdx + close.length);
					}
					i = endIdx + close.length;
					continue;
				}
			}
		}
		out += ch;
		i++;
	}
	return out;
}

// DarkPlaces VM_buf_loadfile/VM_fgets cap each line at VM_TEMPSTRING_MAXSIZE - 1 (16383 bytes).
// Wrap long Lua lines (including >10KB quoted strings via \z\n, single/multi-line long strings,
// comments, and minified code) so every line stays well under 16KB without changing Lua
// semantics, string contents, or PICO-8 behavior.
export function wrapLongLuaLines(lua, maxBytes = 10000) {
	lua = preprocessOverlongLongBrackets(lua, maxBytes);
	const SAFE_BREAK_KEYWORDS = new Set(['local', 'function', 'if', 'for', 'while', 'repeat', 'end', 'else', 'elseif', 'until', 'do']);
	const SAFE_AFTER_KEYWORDS = new Set(['then', 'do', 'else', 'repeat']);
	const outLines = [];
	let inLongEq = -1;
	let inLongComment = false;

	for (const rawLine of lua.split('\n')) {
		// If currently inside a multi-line long string or long comment, scan for its closing bracket.
		if (inLongEq >= 0) {
			const close = ']' + '='.repeat(inLongEq) + ']';
			const closeIdx = rawLine.indexOf(close);
			if (closeIdx < 0) {
				outLines.push(rawLine);
				continue;
			}
			// Closing bracket is on this line; if line is short, emit verbatim and exit long mode.
			inLongEq = -1;
			inLongComment = false;
			if (Buffer.byteLength(rawLine, 'utf8') <= maxBytes) {
				outLines.push(rawLine);
				continue;
			}
		}

		// Track whether this line opens an unclosed multi-line long bracket (for subsequent lines).
		const updateLongState = (line) => {
			let q = null;
			for (let i = 0; i < line.length; i++) {
				const ch = line[i];
				if (q) {
					if (ch === '\\') { i++; continue; }
					if (ch === q) q = null;
					continue;
				}
				if ((ch === '-' && line[i + 1] === '-') || (ch === '/' && line[i + 1] === '/')) {
					if (ch === '-') {
						const eq = matchLongBracketStr(line, i + 2);
						if (eq >= 0) {
							const close = ']' + '='.repeat(eq) + ']';
							const endIdx = line.indexOf(close, i + 4 + eq);
							if (endIdx < 0) { inLongEq = eq; inLongComment = true; return; }
							i = endIdx + close.length - 1;
							continue;
						}
					}
					return;
				}
				if (ch === '"' || ch === "'") { q = ch; continue; }
				if (ch === '[') {
					const eq = matchLongBracketStr(line, i);
					if (eq >= 0) {
						const close = ']' + '='.repeat(eq) + ']';
						const endIdx = line.indexOf(close, i + 2 + eq);
						if (endIdx < 0) { inLongEq = eq; inLongComment = false; return; }
						i = endIdx + close.length - 1;
					}
				}
			}
		};

		if (Buffer.byteLength(rawLine, 'utf8') <= maxBytes) {
			updateLongState(rawLine);
			outLines.push(rawLine);
			continue;
		}

		// Detect whether this line uses PICO-8 single-line shorthand (?, short if/while) where bare
		// newlines outside strings/tables must not be inserted.
		let hasShorthand = false;
		{
			let q = null, pDepth = 0, bDepth = 0;
			for (let i = 0; i < rawLine.length; i++) {
				const ch = rawLine[i];
				if (q) { if (ch === '\\') i++; else if (ch === q) q = null; continue; }
				if ((ch === '-' && rawLine[i + 1] === '-') || (ch === '/' && rawLine[i + 1] === '/')) {
					if (ch === '-') {
						const eq = matchLongBracketStr(rawLine, i + 2);
						if (eq >= 0) {
							const close = ']' + '='.repeat(eq) + ']';
							const endIdx = rawLine.indexOf(close, i + 4 + eq);
							if (endIdx < 0) break;
							i = endIdx + close.length - 1;
							continue;
						}
					}
					break;
				}
				if (ch === '"' || ch === "'") { q = ch; continue; }
				if (ch === '[') {
					const eq = matchLongBracketStr(rawLine, i);
					if (eq >= 0) {
						const close = ']' + '='.repeat(eq) + ']';
						const endIdx = rawLine.indexOf(close, i + 2 + eq);
						if (endIdx < 0) break;
						i = endIdx + close.length - 1;
						continue;
					}
				}
				if (ch === '(') pDepth++;
				else if (ch === ')' && pDepth > 0) pDepth--;
				else if (ch === '{') bDepth++;
				else if (ch === '}' && bDepth > 0) bDepth--;
				else if (ch === '?' && pDepth === 0 && bDepth === 0) { hasShorthand = true; break; }
				else if (pDepth === 0 && bDepth === 0 && isIdentChar(ch) && (i === 0 || !isIdentChar(rawLine[i - 1]))) {
					let j = i;
					while (j < rawLine.length && isIdentChar(rawLine[j])) j++;
					const w = rawLine.slice(i, j);
					if (w === 'if' || w === 'while') {
						let k = j;
						while (k < rawLine.length && (rawLine[k] === ' ' || rawLine[k] === '\t')) k++;
						if (rawLine[k] === '(' || rawLine.slice(k, k + 3) === 'not') {
							// Conservatively treat lines with parenthesized if/while without matching then/do on same line as shorthand.
							const expectKw = w === 'if' ? /\bthen\b/ : /\bdo\b/;
							if (!expectKw.test(rawLine.slice(k))) { hasShorthand = true; break; }
						}
					}
					i = j - 1;
				}
			}
		}

		// Rebuild the overlong line into chunks <= maxBytes.
		const strLimit = maxBytes - 512;
		let cur = '';
		let curBytes = 0;
		let safeBreakLen = -1; // index in `cur` where a bare '\n' is semantically safe
		let braceDepth = 0;
		let parenDepth = 0;
		let prevWord = '';
		let prevNonSpace = '';

		const flushLine = () => {
			outLines.push(cur);
			cur = '';
			curBytes = 0;
			safeBreakLen = -1;
		};

		const maybeBreakAtSafe = () => {
			if (curBytes >= maxBytes && safeBreakLen > 0) {
				outLines.push(cur.slice(0, safeBreakLen));
				cur = cur.slice(safeBreakLen);
				curBytes = Buffer.byteLength(cur, 'utf8');
				safeBreakLen = -1;
			}
		};

		const appendWrappedQuoted = (strTok, isClosed = true) => {
			const quoteChar = strTok[0];
			cur += quoteChar;
			curBytes += 1;
			let j = 1;
			const endPos = isClosed ? strTok.length - 1 : strTok.length;
			let inOrigZ = false;
			while (j < endPos) {
				const uEnd = Math.min(endPos, nextQuotedUnitEnd(strTok, j));
				const rawUnit = strTok.slice(j, uEnd);
				const isWs = rawUnit === ' ' || rawUnit === '\t' || rawUnit === '\r' || rawUnit === '\n' || rawUnit === '\v' || rawUnit === '\f';
				if (rawUnit === '\\z') inOrigZ = true;
				else if (!isWs) inOrigZ = false;
				const uBytes = Buffer.byteLength(rawUnit, 'utf8');
				if (curBytes + uBytes > strLimit && curBytes > 1) {
					cur += '\\z';
					flushLine();
					const wrappedUnit = inOrigZ ? rawUnit : escapeLeadingWsAfterZ(rawUnit);
					cur += wrappedUnit;
					curBytes += Buffer.byteLength(wrappedUnit, 'utf8');
				} else {
					cur += rawUnit;
					curBytes += uBytes;
				}
				j = uEnd;
			}
			if (isClosed) {
				cur += quoteChar;
				curBytes += 1;
			}
		};

		for (let i = 0; i < rawLine.length; ) {
			const ch = rawLine[i];

			// Line or long comment
			if ((ch === '-' && rawLine[i + 1] === '-') || (ch === '/' && rawLine[i + 1] === '/')) {
				if (ch === '-') {
					const eq = matchLongBracketStr(rawLine, i + 2);
					if (eq >= 0) {
						const close = ']' + '='.repeat(eq) + ']';
						const endIdx = rawLine.indexOf(close, i + 4 + eq);
						if (endIdx < 0) {
							inLongEq = eq;
							inLongComment = true;
							const tail = rawLine.slice(i);
							if (curBytes > 0 && curBytes + Buffer.byteLength(tail, 'utf8') > maxBytes) {
								if (!hasShorthand) flushLine();
							}
							cur += tail;
							curBytes += Buffer.byteLength(tail, 'utf8');
							break;
						}
						const tok = rawLine.slice(i, endIdx + close.length);
						const tBytes = Buffer.byteLength(tok, 'utf8');
						if (!hasShorthand && curBytes > 0 && curBytes + tBytes > maxBytes) flushLine();
						cur += tok;
						curBytes += tBytes;
						i = endIdx + close.length;
						continue;
					}
				}
				// Line comment to end of line: split with \n-- if it pushes over maxBytes
				const prefix = ch === '-' ? '--' : '//';
				const rest = rawLine.slice(i);
				if (curBytes + Buffer.byteLength(rest, 'utf8') <= maxBytes) {
					cur += rest;
					curBytes += Buffer.byteLength(rest, 'utf8');
				} else {
					if (curBytes > 0) flushLine();
					let cPos = 2;
					cur = prefix;
					curBytes = 2;
					while (cPos < rest.length) {
						const gEnd = nextGraphemeEnd(rest, cPos);
						const g = rest.slice(cPos, gEnd);
						const gBytes = Buffer.byteLength(g, 'utf8');
						if (curBytes + gBytes > maxBytes - 64) {
							flushLine();
							cur = prefix;
							curBytes = 2;
						}
						cur += g;
						curBytes += gBytes;
						cPos = gEnd;
					}
				}
				break;
			}

			// Quoted string literal
			if (ch === '"' || ch === "'") {
				let j = i + 1;
				let closed = false;
				while (j < rawLine.length) {
					if (rawLine[j] === '\\') { j += 2; continue; }
					if (rawLine[j] === ch) { closed = true; j++; break; }
					j++;
				}
				const tok = rawLine.slice(i, Math.min(j, rawLine.length));
				const tBytes = Buffer.byteLength(tok, 'utf8');
				if (curBytes + tBytes <= maxBytes) {
					cur += tok;
					curBytes += tBytes;
				} else {
					if (safeBreakLen > 0 && curBytes >= maxBytes / 2) maybeBreakAtSafe();
					if (curBytes + tBytes <= maxBytes) {
						cur += tok;
						curBytes += tBytes;
					} else {
						appendWrappedQuoted(tok, closed);
					}
				}
				prevWord = '';
				prevNonSpace = ch;
				i = Math.min(j, rawLine.length);
				maybeBreakAtSafe();
				continue;
			}

			// Long string literal [=[...]=]
			if (ch === '[') {
				const eq = matchLongBracketStr(rawLine, i);
				if (eq >= 0) {
					const close = ']' + '='.repeat(eq) + ']';
					const openLen = eq + 2;
					const endIdx = rawLine.indexOf(close, i + openLen);
					if (endIdx < 0) {
						inLongEq = eq;
						inLongComment = false;
						const tail = rawLine.slice(i);
						cur += tail;
						curBytes += Buffer.byteLength(tail, 'utf8');
						break;
					}
					const tok = rawLine.slice(i, endIdx + close.length);
					const tBytes = Buffer.byteLength(tok, 'utf8');
					if (curBytes + tBytes <= maxBytes) {
						cur += tok;
						curBytes += tBytes;
					} else {
						const quoted = escapeLongToQuoted(rawLine.slice(i + openLen, endIdx));
						appendWrappedQuoted(quoted);
					}
					prevWord = '';
					prevNonSpace = ']';
					i = endIdx + close.length;
					maybeBreakAtSafe();
					continue;
				}
			}

			// Identifier / keyword
			if (isIdentChar(ch)) {
				let j = i;
				while (j < rawLine.length && isIdentChar(rawLine[j])) j = nextGraphemeEnd(rawLine, j);
				const word = rawLine.slice(i, j);
				if (!hasShorthand && prevWord !== 'return' && SAFE_BREAK_KEYWORDS.has(word) && curBytes > 0) {
					safeBreakLen = cur.length;
					maybeBreakAtSafe();
				}
				cur += word;
				curBytes += Buffer.byteLength(word, 'utf8');
				if (!hasShorthand && SAFE_AFTER_KEYWORDS.has(word)) {
					safeBreakLen = cur.length;
				}
				prevWord = word;
				prevNonSpace = word[word.length - 1];
				i = j;
				maybeBreakAtSafe();
				continue;
			}

			// Other single grapheme / punctuation
			const gEnd = nextGraphemeEnd(rawLine, i);
			const g = rawLine.slice(i, gEnd);
			if (g === '{') braceDepth++;
			else if (g === '}' && braceDepth > 0) braceDepth--;
			else if (g === '(') parenDepth++;
			else if (g === ')' && parenDepth > 0) parenDepth--;

			cur += g;
			curBytes += Buffer.byteLength(g, 'utf8');

			if (g === ',' && (braceDepth > 0 || !hasShorthand)) {
				safeBreakLen = cur.length;
			} else if (g === ';' && !hasShorthand) {
				safeBreakLen = cur.length;
			} else if (g === '{' && !hasShorthand) {
				safeBreakLen = cur.length;
			}

			if (g !== ' ' && g !== '\t') {
				prevWord = '';
				prevNonSpace = g;
			}
			i = gEnd;
			maybeBreakAtSafe();
		}

		if (cur.length > 0 || rawLine.length === 0) outLines.push(cur);
	}
	return outLines.join('\n');
}

export function extractP8Png(pngBuffer) {
	const { width, height, bpp, pixels } = decodePngRgba(pngBuffer);
	if (width !== 160 || height !== 205 || bpp !== 4) {
		throw new Error(`Expected 160x205 RGBA .p8.png cart, got ${width}x${height} (${bpp}bpp)`);
	}
	const rom = new Uint8Array(width * height);
	for (let i = 0; i < rom.length; i++) {
		const p = i * 4;
		const r = pixels[p], g = pixels[p + 1], b = pixels[p + 2], a = pixels[p + 3];
		rom[i] = ((a & 3) << 6) | ((r & 3) << 4) | ((g & 3) << 2) | (b & 3);
	}

	// Code section (0x4300..0x7fff)
	let codeBytes;
	if (rom[0x4300] === 0x00 && rom[0x4301] === 0x70 && rom[0x4302] === 0x78 && rom[0x4303] === 0x61) {
		codeBytes = decompressPxa(rom, 0x4300);
	} else if (rom[0x4300] === 0x3a && rom[0x4301] === 0x63 && rom[0x4302] === 0x3a && rom[0x4303] === 0x00) {
		codeBytes = decompressLegacy(rom, 0x4300);
	} else {
		codeBytes = [];
		for (let i = 0x4300; i < 0x8000 && rom[i] !== 0; i++) codeBytes.push(rom[i]);
	}
	const lua = p8sciiToUtf8(codeBytes);

	// __gfx__ (0x0000..0x1fff, 128 rows x 64 bytes -> 128 hex nibbles/row)
	const gfx = [];
	for (let r = 0; r < 128; r++) {
		let line = '';
		for (let c = 0; c < 64; c++) {
			const v = rom[r * 64 + c];
			line += hex1(v & 15) + hex1(v >> 4);
		}
		gfx.push(line);
	}

	// __gff__ (0x3000..0x30ff, 2 rows x 128 bytes -> 256 hex chars/row)
	const gff = [];
	for (let r = 0; r < 2; r++) {
		let line = '';
		for (let c = 0; c < 128; c++) line += hex2(rom[0x3000 + r * 128 + c]);
		gff.push(line);
	}

	// __map__ (0x2000..0x2fff, 32 rows x 128 bytes -> 256 hex chars/row)
	const map = [];
	for (let r = 0; r < 32; r++) {
		let line = '';
		for (let c = 0; c < 128; c++) line += hex2(rom[0x2000 + r * 128 + c]);
		map.push(line);
	}

	// __sfx__ (0x3200..0x42ff, 64 sounds x 68 bytes -> 168 hex chars/line)
	const sfx = [];
	for (let id = 0; id < 64; id++) {
		const base = 0x3200 + id * 68;
		const mode = rom[base + 64];
		const spd = rom[base + 65];
		const lp0 = rom[base + 66];
		const lp1 = rom[base + 67];
		let line = hex2(mode) + hex2(spd) + hex2(lp0) + hex2(lp1);
		for (let n = 0; n < 32; n++) {
			const lo = rom[base + n * 2];
			const hi = rom[base + n * 2 + 1];
			const w = lo | (hi << 8);
			const pitch = w & 0x3f;
			const custom = (w >> 15) & 1;
			const wave = ((w >> 6) & 7) + (custom ? 8 : 0);
			const vol = (w >> 9) & 7;
			const eff = (w >> 12) & 7;
			line += hex2(pitch) + hex1(wave) + hex1(vol) + hex1(eff);
		}
		sfx.push(line);
	}

	// __music__ (0x3100..0x31ff, 64 patterns x 4 bytes -> "FF AABBCCDD")
	// Preserve bit 7 of b3 in flags bit 3 so binary ROM data stored in __music__ survives round-trip.
	const music = [];
	for (let id = 0; id < 64; id++) {
		const base = 0x3100 + id * 4;
		const b0 = rom[base], b1 = rom[base + 1], b2 = rom[base + 2], b3 = rom[base + 3];
		const flags = ((b0 >> 7) & 1) | (((b1 >> 7) & 1) << 1) | (((b2 >> 7) & 1) << 2) | (((b3 >> 7) & 1) << 3);
		music.push(`${hex2(flags)} ${hex2(b0 & 0x7f)}${hex2(b1 & 0x7f)}${hex2(b2 & 0x7f)}${hex2(b3 & 0x7f)}`);
	}

	const version = rom[0x8000] || 42;
	return [
		'pico-8 cartridge // http://www.pico-8.com',
		`version ${version}`,
		'__lua__',
		wrapLongLuaLines(lua.replace(/\n+$/, '')),
		'__gfx__',
		...gfx,
		'__gff__',
		...gff,
		'__map__',
		...map,
		'__sfx__',
		...sfx,
		'__music__',
		...music,
		''
	].join('\n');
}
