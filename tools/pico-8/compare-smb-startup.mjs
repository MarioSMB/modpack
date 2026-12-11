import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { PALETTE } from './pico-8.mjs';

const width = 128;
const pixels = width * width;
const [educationPath, darkPlacesPath] = process.argv.slice(2);
assert.ok(educationPath && darkPlacesPath,
	'Usage: node compare-smb-startup.mjs EDUCATION_TRACE.json DARKPLACES_TRACE.json');

const education = JSON.parse(readFileSync(educationPath, 'utf8'));
const darkPlaces = JSON.parse(readFileSync(darkPlacesPath, 'utf8'));
assert.equal(education.width, width);
assert.equal(education.height, width);
const matched = education.captures.filter(({ frame }) => darkPlaces.frames[frame]);
const educationOnlyFrames = education.captures.filter(({ frame }) => !darkPlaces.frames[frame]).map(({ frame }) => frame);
assert.equal(matched.length, Object.keys(darkPlaces.frames).length);
assert.ok(matched.length, 'No matching checkpoints');

function sha256(bytes) {
	return createHash('sha256').update(bytes).digest('hex');
}

function decodeRows(rows, radix) {
	assert.equal(rows.length, width);
	for (const row of rows) assert.match(row, radix === 16 ? /^[0-9a-f]{128}$/ : /^[0-9a-v]{128}$/);
	return Uint8Array.from(rows.join(''), (character) => parseInt(character, radix));
}

function educationIndex(index) {
	return index < 16 ? index : index + 112;
}

function paletteRgb(index) {
	return PALETTE[(index & 15) + ((index & 128) ? 16 : 0)];
}

// Education 0.2.7 runs this effect on its indexed composition before SDL
// converts that surface to RGB. The first row wraps at the right edge.
// Subsequent even rows take their rightmost sample from the next row.
function effectIndex(indices, x, y, clockMs) {
	const offset = y * width + x;
	if (y % 2) return indices[offset];
	const index = x === width - 1 && y === 0 ? indices[0] : indices[offset + 1];
	const factor = Math.trunc(clockMs / 4000) * 101 + 10201;
	const pattern = Math.imul(Math.imul(y + 1001, factor), x + 1103);
	if (y % 4 || (x & 6) !== 0 || pattern % 19 === 0) return index;
	return (index & 15) === 0 ? 1 : index ^ 128;
}

function hex(rgb) {
	return rgb.toString(16).padStart(6, '0');
}

const checkpoints = matched.map(({ frame, educationFrame, buttons, rgb, presentation }) => {
	const { tick, now, effectExpires, raw, mapped, palette } = presentation;
	const capture = darkPlaces.frames[frame];
	const rawDarkPlaces = decodeRows(capture.raw, 16);
	const lcd = decodeRows(capture.lcd, 32).map(educationIndex);
	const rawEducation = Buffer.from(raw, 'base64');
	const mappedEducation = Buffer.from(mapped, 'base64');
	const educationPalette = Buffer.from(palette, 'base64');
	const canvas = Buffer.from(rgb, 'base64');
	assert.equal(rawEducation.length, pixels);
	assert.equal(mappedEducation.length, pixels);
	assert.equal(educationPalette.length, 256 * 3);
	assert.equal(canvas.length, pixels * 3);

	const effectActive = now < effectExpires && now > effectExpires - 150;
	const lcdRgb = Buffer.alloc(canvas.length);
	const changes = [];
	const colorPairs = {};
	let rawIndicesDifferent = 0;
	let mappedIndicesDifferent = 0;
	let mappedRgbPixelsDifferent = 0;
	let effectModelPixelsDifferent = 0;
	for (let i = 0; i < pixels; i++) {
		const x = i % width;
		const y = Math.floor(i / width);
		const gameBoy = paletteRgb(lcd[i]);
		const observed = canvas.readUIntBE(i * 3, 3);
		const expected = effectActive ? paletteRgb(effectIndex(lcd, x, y, now)) : gameBoy;
		lcdRgb.writeUIntBE(gameBoy, i * 3, 3);
		rawIndicesDifferent += Number(rawEducation[i] !== rawDarkPlaces[i]);
		mappedIndicesDifferent += Number(mappedEducation[i] !== lcd[i]);
		mappedRgbPixelsDifferent += Number(educationPalette.readUIntBE(mappedEducation[i] * 3, 3) !== gameBoy);
		effectModelPixelsDifferent += Number(expected !== observed);
		if (observed === gameBoy) continue;
		const pair = `${hex(gameBoy)} -> ${hex(observed)}`;
		colorPairs[pair] = (colorPairs[pair] ?? 0) + 1;
		changes.push([x, y, hex(gameBoy), hex(observed)]);
	}
	return {
		frame, educationFrame, buttons, submissionTick: tick, elapsedMs: now, effectExpiresMs: effectExpires,
		effectActive, rawDarkPlacesChecksum: capture.rawChecksum, rawIndicesDifferent, mappedIndicesDifferent,
		mappedRgbPixelsDifferent, canvasPixelsDifferent: changes.length, effectModelPixelsDifferent,
		darkPlacesLcdRgbSha256: sha256(lcdRgb), educationCanvasRgbSha256: sha256(canvas), colorPairs, changes,
	};
});

process.stdout.write(JSON.stringify({
	coordinates: 'Zero-based x and y from top left',
	changeColumns: ['x', 'y', 'darkPlacesLcdRgbHex', 'educationCanvasRgbHex'],
	educationOnlyFrames,
	checkpoints,
}) + '\n');
if (checkpoints.some((frame) =>
	frame.rawIndicesDifferent || frame.mappedIndicesDifferent || frame.mappedRgbPixelsDifferent || frame.effectModelPixelsDifferent)) {
	process.exitCode = 1;
}
