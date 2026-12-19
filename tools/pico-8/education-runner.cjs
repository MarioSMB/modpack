// Run a local Lexaloffle Education Edition bundle with an in-memory cartridge.
// Each fixture gets a fresh process, filesystem and copy of the browser globals.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { createHash } = require('node:crypto');

// --replay and --presents take a JSON plan with one-based checkpoints, decimal player-zero
// button masks (hold the final mask), optional seed: 1 or runtimeSeed: 1, and optional targetCart
// (wait for load() to launch that mounted companion cart before counting replay frames).
// Repeatable --extra-cart [MOUNT_REL=]FILE mounts companion carts/includes under /user_data/carts/.
const argv = process.argv.slice(2);
const positional = [];
const extraCarts = [];
let mode;
let planPath;
for (let i = 0; i < argv.length; i++) {
	const arg = argv[i];
	if (arg === '--extra-cart') {
		const spec = argv[++i];
		if (!spec) throw new Error('--extra-cart requires [MOUNT_REL=]FILE');
		const eq = spec.indexOf('=');
		const rawRel = eq > 0 && !/^[a-zA-Z]:[\\/]/.test(spec) ? spec.slice(0, eq) : path.basename(spec);
		const filePath = eq > 0 && !/^[a-zA-Z]:[\\/]/.test(spec) ? spec.slice(eq + 1) : spec;
		const rel = rawRel.replace(/\\/g, '/').replace(/^\/+/, '');
		if (!rel || rel.includes('..') || rel.startsWith('/') || rel.endsWith('/')) {
			throw new Error(`Invalid --extra-cart mount path: ${rawRel}`);
		}
		extraCarts.push({ rel, filePath });
	} else if (['--replay', '--presents', '--audio'].includes(arg)) {
		if (mode) throw new Error(`Duplicate mode flag: ${arg}`);
		mode = arg;
		planPath = argv[++i];
		if (!planPath) throw new Error(`${arg} requires an argument`);
	} else if (arg.startsWith('--')) {
		throw new Error(`Unknown flag: ${arg}`);
	} else {
		positional.push(arg);
	}
}
const [bundle, cartPath] = positional;
if (!bundle || !cartPath || positional.length !== 2) {
	throw new Error('Usage: node education-runner.cjs BUNDLE CART [--extra-cart [REL=]FILE ...] [--replay PLAN.json | --presents PLAN.json | --audio OUTPUT.wav]');
}
const audioPath = mode === '--audio' ? planPath : null;
const replay = mode && !audioPath ? readPlan(planPath) : null;
const drivenClock = replay || audioPath;
const countPresents = mode === '--presents';
function prepareP8Buffer(buf, normalizeLf) {
	if (normalizeLf) return Buffer.from(buf.toString('utf8').replace(/\r/g, '') + '\n');
	if (!/^__(?:gfx|gff|label|map|sfx|music)__\r?$/m.test(buf.toString('latin1'))) {
		// Education's text importer removes the final character of a Lua-only
		// section with a single trailing newline. Terminate the section explicitly.
		return Buffer.concat([buf, Buffer.from('\n\n')]);
	}
	return buf;
}
let cart = prepareP8Buffer(fs.readFileSync(cartPath), !replay || countPresents);
const mountedExtras = extraCarts.map(({ rel, filePath }) => {
	const raw = fs.readFileSync(filePath);
	const data = /\.p8$/i.test(rel) ? prepareP8Buffer(raw, false) : raw;
	return { rel, data };
});
if (replay?.seed === 1) {
	const luaHeader = cart.indexOf('\n__lua__');
	const lua = luaHeader !== -1 ? cart.indexOf(10, luaHeader + 1) + 1 : 0;
	if (!lua) throw new Error('Seeding requires a .p8 text cartridge with a __lua__ section');
	cart = Buffer.concat([cart.subarray(0, lua), Buffer.from('srand(1)\n'), cart.subarray(lua)]);
}

function readPlan(file) {
	const { frames, keys = [0], checkpoints = [], seed, runtimeSeed, targetCart } = JSON.parse(fs.readFileSync(file, 'utf8'));
	if (!Number.isSafeInteger(frames) || frames < 1 ||
		!Array.isArray(keys) || keys[0] !== 0 || keys.some((key) => !Number.isInteger(key) || key < 0 || key > 63) ||
		!Array.isArray(checkpoints) || checkpoints.some((frame) => !Number.isSafeInteger(frame) || frame < 1 || frame > frames) ||
		(seed !== undefined && seed !== 1) || (runtimeSeed !== undefined && runtimeSeed !== 1) ||
		(seed !== undefined && runtimeSeed !== undefined) ||
		(targetCart !== undefined && (typeof targetCart !== 'string' || !targetCart || targetCart.includes('..')))) {
		throw new Error('Invalid replay plan: supply positive frames, optional checkpoints, keys 0–63 starting with 0, optional targetCart, and optionally seed: 1 or runtimeSeed: 1');
	}
	return { frames, keys, checkpoints: new Set([...checkpoints, frames]), seed, runtimeSeed, targetCart };
}

const noop = () => {};
const element = {
	style: { removeProperty: noop, setProperty: noop }, tagName: 'DIV',
	appendChild: noop, removeChild: noop, setAttribute: noop, removeAttribute: noop,
	addEventListener: noop, removeEventListener: noop, focus: noop, select: noop,
};
const canvas = {
	...element, tagName: 'CANVAS', width: 128, height: 128,
	getBoundingClientRect: () => ({ left: 0, top: 0, width: 128, height: 128 }),
};
const imageData = (width, height) => ({ width, height, data: new Uint8ClampedArray(width * height * 4) });
const context2d = new Proxy({
	canvas, createImageData: imageData, getImageData: (x, y, w, h) => imageData(w, h),
	getContextAttributes: () => ({}), putImageData: captureCanvas,
}, { get: (object, key) => object[key] ?? noop });
canvas.getContext = (type) => type === '2d' ? context2d : null;

const state = {};
const buttons = new Uint8Array(8);
const captures = [];
const skippedDraws = [];
let tick = 0;
let running = false;
let finished = false;
let frame = 1;
let stride = 0;
let educationFrame = 0;
let frameStartTick = 0;
let canvasPixels;
const audioRate = 22050;
const audioChunks = [];
let audioSamples = 0;
let audioNode;

class CaptureAudioContext {
	sampleRate = audioRate;
	createScriptProcessor() {
		audioNode = { connect: noop };
		return audioNode;
	}
}

function captureAudio() {
	if (!audioNode?.onaudioprocess) return;
	const length = Math.floor(tick * audioRate / 60) - Math.floor((tick - 1) * audioRate / 60);
	const data = new Float32Array(length);
	audioNode.onaudioprocess({ outputBuffer: { getChannelData: () => data } });
	const pcm = Buffer.alloc(length * 2);
	for (let i = 0; i < length; i++) pcm.writeInt16LE(Math.round(data[i] * 32768), i * 2);
	audioChunks.push(pcm);
	audioSamples += length;
}

function writeAudio() {
	if (!audioSamples) throw new Error('Education did not produce audio');
	const header = Buffer.alloc(44);
	header.write('RIFF');
	header.writeUInt32LE(36 + audioSamples * 2, 4);
	header.write('WAVEfmt ', 8);
	header.writeUInt32LE(16, 16);
	header.writeUInt16LE(1, 20);
	header.writeUInt16LE(1, 22);
	header.writeUInt32LE(audioRate, 24);
	header.writeUInt32LE(audioRate * 2, 28);
	header.writeUInt16LE(2, 32);
	header.writeUInt16LE(16, 34);
	header.write('data', 36);
	header.writeUInt32LE(audioSamples * 2, 40);
	fs.writeFileSync(audioPath, Buffer.concat([header, ...audioChunks]));
}

// The bundle drives SDL's elapsed time with Date.now(). Advance the browser
// clock independently of host speed so one iteration cannot combine updates.
const epoch = 1700000000000;
class ReplayDate extends Date {
	static now() { return epoch + Math.round(tick * 1000 / 60); }
}

function animationFrame(callback) {
	return setImmediate(() => {
		if (finished) return;
		tick++;
		if (tick === 1) dropCart();
		if (tick === 15) runCart();
		callback(tick * 1000 / 60);
		if (audioPath) captureAudio();
		const messages = state.system_messages ?? [];
		if (running && !finished && messages.some((message) => /^(program too large|syntax error|runtime error)/i.test(message))) {
			stopReplay(messages.join('\n'));
		} else if (countPresents && captures.at(-1)?.frame === replay.frames) {
			finished = true;
			const result = { width: 128, height: 128, format: 'rgb24-base64', captures };
			process.stdout.write(JSON.stringify(result) + '\n', () => process.exit(0));
		}
	});
}

if (replay && !countPresents) Object.defineProperty(state, 'frame_number', {
	get: () => educationFrame,
	set(next) {
		const prev = educationFrame;
		educationFrame = next;
		if (finished || !running || next === prev) return;
		const advance = next - prev;
		// Large _init calls can span multiple Education ticks at 30 Hz.
		// The first callback frame adds two extra ticks. The following host
		// iteration publishes the counter before polling buttons again.
		if (!stride && advance === 2) {
			canvasPixels = undefined;
			return;
		}
		if (!stride && (advance === 3 || advance === 4)) stride = advance - 2;
		else if (stride && advance > stride && advance % stride === 0 && (tick - frameStartTick >= advance || stride === 1)) {
			// After a CPU stall at either 60 Hz (stride 1) or 30 Hz (stride 2),
			// Education can run multiple updates and present only the final one.
			// Every combined update consumed the pending input mask.
			const skipped = advance / stride - 1;
			for (let k = 0; k < skipped; k++) {
				if (replay.checkpoints.has(frame + k)) {
					stopReplay(`Education skipped the canvas draw for replay frame ${frame + k}`);
					return;
				}
				if (replayKey(frame + k + 1) !== buttons[0]) {
					stopReplay(`Education combined updates across an input change at replay frame ${frame + k + 1}`);
					return;
				}
				skippedDraws.push(frame + k);
			}
			frame += skipped;
		}
		else if (advance !== stride) {
			stopReplay(`Unexpected Education frame ${next} after replay frame ${frame}`);
			return;
		}
		if (replay.checkpoints.has(frame)) {
			if (!canvasPixels) {
				stopReplay(`No canvas draw for replay frame ${frame}`);
				return;
			}
			captures.push({ frame, educationFrame: next, buttons: buttons[0], rgb: canvasRgb() });
		}
		if (frame === replay.frames) {
			finished = true;
			const result = { width: 128, height: 128, fps: 60 / stride, format: 'rgb24-base64', captures, skippedDraws };
			process.stdout.write(JSON.stringify(result) + '\n', () => process.exit(0));
			return;
		}
		frame++;
		frameStartTick = tick;
		canvasPixels = undefined;
		buttons[0] = replayKey(frame);
	},
});

function replayKey(frame) {
	return replay.keys[Math.min(frame - 1, replay.keys.length - 1)];
}

function stopReplay(message) {
	finished = true;
	process.stderr.write(`${message}\nReplay stopped at frame ${frame} (Education frame ${educationFrame})\n`, () => process.exit(1));
}

function captureCanvas(image) {
	if (!running || finished || image.width !== 128 || image.height !== 128) return;
	canvasPixels = image.data;
	if (!countPresents) return;
	if (captures.at(-1)?.frame === replay.frames) return;
	// The cart's frame counter can stay still inside _update/_draw while Lua
	// waits inside print(). Count the canvas submissions in that case.
	if (replay.checkpoints.has(frame)) {
		captures.push({ frame, tick, educationFrame: state.frame_number, buttons: buttons[0], rgb: canvasRgb() });
	}
	if (frame < replay.frames) buttons[0] = replayKey(++frame);
}

function canvasRgb() {
	const bytes = Buffer.alloc(128 * 128 * 3);
	for (let src = 0, dst = 0; dst < bytes.length; src += 4, dst += 3) {
		bytes[dst] = canvasPixels[src];
		bytes[dst + 1] = canvasPixels[src + 1];
		bytes[dst + 2] = canvasPixels[src + 2];
	}
	return bytes.toString('base64');
}

const targetRunningName = replay?.targetCart ? path.posix.basename(replay.targetCart.replace(/\\/g, '/')) : 'fixture.p8';
function log(...args) {
	if (replay) {
		const line = args.join(' ');
		if (line.includes(`running_filename: ${targetRunningName} `)) {
			running = true;
			stride = 0;
			frame = 1;
			frameStartTick = tick;
			canvasPixels = undefined;
			buttons[0] = replayKey(1);
		}
		if (!line.startsWith('loading url_str: data:')) console.error(...args);
		return;
	}
	console.log(...(audioPath && !String(args[0]).startsWith('loading url_str: data:') ? [`[sample ${audioSamples}]`, ...args] : args));
	if (args.some((line) => String(line).trim() === 'p8d done')) {
		finished = true;
		setImmediate(() => {
			if (audioPath) writeAudio();
			process.exit(0);
		});
	}
}
const output = { ...console, log };
const runtime = {
	arguments: ['-run', '/user_data/carts/fixture.p8'], canvas, print: log,
	preRun: [() => {
		context.window = {
			...element, screen: {}, innerWidth: 128, innerHeight: 128, devicePixelRatio: 1,
			location: { pathname: '/', hostname: 'localhost', href: 'http://localhost/' },
			console: output, setTimeout, clearTimeout,
			...(drivenClock ? { requestAnimationFrame: animationFrame } : {}),
			...(audioPath ? { AudioContext: CaptureAudioContext } : {}),
		};
		context.FS.mkdirTree('/user_data/carts');
		context.FS.writeFile('/user_data/carts/fixture.p8', cart);
		for (const { rel, data } of mountedExtras) {
			const dest = `/user_data/carts/${rel}`;
			context.FS.mkdirTree(path.posix.dirname(dest));
			context.FS.writeFile(dest, data);
		}
	}],
};
const context = vm.createContext({
	Module: runtime, process, Buffer, setTimeout, clearTimeout, setInterval, clearInterval,
	setImmediate, clearImmediate, performance, TextEncoder, TextDecoder, console: output,
	...(drivenClock ? { Date: ReplayDate } : {}),
	__dirname: path.dirname(bundle), __filename: bundle, module: { exports: {} },
	require(name) {
		if (!['fs', 'path', 'crypto'].includes(name)) throw new Error('Unexpected runtime dependency ' + name);
		return require(name);
	},
	document: {
		...element, body: element, documentElement: element, hasFocus: () => true,
		createElement: (tag) => tag === 'canvas' ? canvas : { ...element, tagName: tag.toUpperCase() },
		getElementById: (id) => id === 'canvas' ? canvas : null, querySelector: () => canvas,
	},
	history: { pushState: noop }, addEventListener: noop, removeEventListener: noop,
	pico8_state: state, pico8_gpio: new Uint8Array(128), pico8_buttons: buttons,
	pico8_mouse: new Uint8Array(3), p8_dropped_cart: '', p8_dropped_cart_name: '',
});
// The browser uses IndexedDB for persistent storage. A test process uses
// Emscripten's default memory filesystem and has no browser database to sync.
let source = fs.readFileSync(bundle, 'utf8');
if (replay?.runtimeSeed === 1) {
	// Education 0.2.7 calls its cartridge RNG initializer with a seed derived
	// from the host clocks. Substitute the fixed-point representation of 1
	// at those call sites and leave Lua srand() and the cartridge bytes intact.
	const sha256 = createHash('sha256').update(source).digest('hex');
	if (sha256 !== 'e657e14c1cda226bf1c9875981170eb79551f141f428c6fc12d06b9b2a69442c') {
		throw new Error('runtimeSeed requires the supported Education Edition 0.2.7 bundle');
	}
	source = source.replace(/Xm\(\(_t\(\)\|0\)\+[aef]\|0\);/g, 'Xm(65536);');
}
function replaceOnce(text, original, replacement) {
	if (!text.includes(original)) throw new Error('Unsupported Education Edition storage setup');
	return text.replace(original, replacement);
}
const memoryFS = replaceOnce(source, 'FS.mount(IDBFS,{},"/user_data");', '');
const ready = replaceOnce(memoryFS, 'FS.syncfs(true,function(err){', '(function(cb){cb(null)})(function(err){');
vm.runInContext(ready, context, { filename: bundle, displayErrors: false });
function dropCart() {
	if (mountedExtras.length > 0) {
		// Launch fixture.p8 from /user_data/carts/ so #include, load(), and reload()
		// resolve companion files mounted alongside it.
		const boot = Buffer.from('pico-8 cartridge // http://www.pico-8.com\nversion 43\n__lua__\nload("fixture.p8")\n\n', 'utf8');
		context.p8_dropped_cart = 'data:application/octet-stream;base64,' + boot.toString('base64');
		context.p8_dropped_cart_name = 'loader.p8';
	} else {
		context.p8_dropped_cart = 'data:application/octet-stream;base64,' + cart.toString('base64');
		context.p8_dropped_cart_name = 'fixture.p8';
	}
	context.codo_command = 9;
}
function runCart() { context.codo_key_buffer = [114, 117, 110, 13]; }
if (!drivenClock) {
	setTimeout(dropCart, 150);
	setTimeout(runCart, 350);
}
setTimeout(() => {
	if (finished) return;
	if (replay) console.error(`Replay stopped at frame ${frame} (Education frame ${educationFrame})`);
	console.error('Cartridge timed out', context.pico8_state);
	process.exit(1);
}, 45000);
