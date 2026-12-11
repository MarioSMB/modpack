// PICO-8 .p8.png cartridge decoder -> standard .p8 text format.
// Supports PNG unfiltering, PICO-8 2-bit-per-channel RGBA LSB steganography,
// legacy :c: compression, modern \0pxa compression, and uncompressed ROMs.

import zlib from 'zlib';

const GLYPHS_LOW = '▮■□⁙⁘‖◀▶「」¥•、。゛゜';
const GLYPHS_HIGH = [
	'█', '▒', '🐱', '⬇️', '░', '✽', '●', '♥', '☉', '웃', '⌂', '⬅️', '😐', '♪', '🅾️', '◆', '…', '➡️', '★', '⧗', '⬆️', 'ˇ', '∧', '❎', '▤', '▥',
	...'あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんっゃゅょアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲンッャュョ◜◝'
];

function p8sciiToUtf8(bytes) {
	let out = '';
	for (let i = 0; i < bytes.length; i++) {
		const b = bytes[i];
		if (b === 0) out += '\\0';
		else if (b === 13) out += '\n';
		else if (b < 16 || (b >= 32 && b < 127)) out += String.fromCharCode(b);
		else if (b >= 16 && b <= 31) out += GLYPHS_LOW[b - 16];
		else if (b === 127) out += '○';
		else if (b >= 128) out += GLYPHS_HIGH[b - 128] || '?';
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

// DarkPlaces VM_buf_loadfile/VM_fgets cap each line at VM_TEMPSTRING_MAXSIZE - 1 (16383 bytes).
// Wrap minified single-line Lua at semantically safe boundaries so lines stay well under 16KB
// without changing Lua semantics, string contents, or PICO-8 token count.
export function wrapLongLuaLines(lua, maxBytes = 12000) {
	const outLines = [];
	for (const line of lua.split('\n')) {
		if (Buffer.byteLength(line, 'utf8') <= maxBytes) {
			outLines.push(line);
			continue;
		}
		let start = 0;
		let quote = null;
		let braceDepth = 0;
		let lastSafe = -1;
		let bytesSinceStart = 0;
		for (let i = 0; i < line.length; i++) {
			const ch = line[i];
			const chBytes = Buffer.byteLength(ch, 'utf8');
			if (quote) {
				if (ch === '\\' && i + 1 < line.length) {
					bytesSinceStart += chBytes + Buffer.byteLength(line[i + 1], 'utf8');
					i++;
					continue;
				}
				if (ch === quote) quote = null;
				bytesSinceStart += chBytes;
				continue;
			}
			if (ch === '"' || ch === "'") {
				quote = ch;
				bytesSinceStart += chBytes;
				continue;
			}
			if (ch === '{') braceDepth++;
			else if (ch === '}' && braceDepth > 0) braceDepth--;
			// Safe break points:
			// 1. After comma inside table literal {...}
			if (ch === ',' && braceDepth > 0) {
				lastSafe = i + 1;
			}
			// 2. Between 'end ' and 'function ' at statement boundary
			if (braceDepth === 0 && line.startsWith('function ', i) && i >= 4 && line.slice(i - 4, i) === 'end ') {
				lastSafe = i;
			}
			bytesSinceStart += chBytes;
			if (bytesSinceStart >= maxBytes && lastSafe > start) {
				outLines.push(line.slice(start, lastSafe));
				start = lastSafe;
				bytesSinceStart = Buffer.byteLength(line.slice(start, i + 1), 'utf8');
				lastSafe = -1;
			}
		}
		if (start < line.length) outLines.push(line.slice(start));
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
