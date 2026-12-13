import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { bench, PALETTE, png } from './pico-8.mjs';
import { compile } from './pico-8.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const carts = path.resolve(here, '../../assets/gameboy/data/p8');
const { values: args } = parseArgs({
	options: {
		native: { type: 'string' },
		education: { type: 'string' },
		canvas: { type: 'boolean' },
		celeste: { type: 'string' },
		terra: { type: 'string' },
		cart: { type: 'string' },
		frames: { type: 'string' },
		keys: { type: 'string' },
		'init-flips': { type: 'string' },
		'target-cart': { type: 'string' },
		'extra-cart': { type: 'string', multiple: true },
		darkplaces: { type: 'string' },
		basedir: { type: 'string' },
		baseline: { type: 'string' },
		patched: { type: 'string' },
		assets: { type: 'string' },
		out: { type: 'string' },
		case: { type: 'string', multiple: true },
		map: { type: 'string', default: 'dance' },
		'startup-seconds': { type: 'string', default: '15' },
		'js-reference': { type: 'boolean' },
		help: { type: 'boolean' },
	},
});

const repeat = (value, count) => Array(count).fill(value);
const firstStar = 'tostr(stars[1].x,1)..","..tostr(stars[1].y,1)..","..tostr(stars[1].s,1)';
const starfall = 'mode..","..tick..","..flr(p.x*16)..","..score..","..lives..","..#things..","..' + firstStar;
const smb = 'c..","..x..","..d..","..flr(a.x*16)..","..flr(a.y*16)..","..ni..","..nz';
const cases = [
	{ name: 'graphics', file: path.join(here, 'carts/differential-graphics.p8'), frames: 1, keys: [0] },
	{ name: 'video-bank', file: path.join(here, 'carts/video-bank.p8'), frames: 1, keys: [0] },
	{ name: 'starfall-title', file: path.join(carts, 'starfall.p8'), frames: 2, keys: [0], state: 'mode..","..' + firstStar },
	{ name: 'starfall-play', file: path.join(carts, 'starfall.p8'), frames: 54,
		keys: [0, 16, ...repeat(2, 19), ...repeat(1, 12), 0], state: starfall, checkpoints: [2, 21, 33] },
	{ name: 'smb-title', file: path.join(carts, 'smb.p8'), frames: 10, keys: [0], state: smb },
	{ name: 'smb-play', file: path.join(carts, 'smb.p8'), frames: 285,
		keys: [0, 0, 16, ...repeat(0, 147), ...repeat(2, 65), ...repeat(18, 15), 2],
		state: smb, checkpoints: [3, 150, 215, 230] },
	{ name: 'goat-title', file: path.join(carts, 'goat.p8'), frames: 60, keys: [0] },
	{ name: 'elephant-title', file: path.join(carts, 'elephant.p8'), frames: 30, keys: [0] },
	{ name: 'frog-play', file: path.join(carts, 'frog.p8'), frames: 60,
		keys: [0, ...repeat(2, 18), ...repeat(18, 8), 0], state: 'frog.r..","..frog.x..","..frog.y' },
];
if (args.celeste) {
	cases.push({ name: 'celeste-title', file: args.celeste, frames: 30, keys: [0] });
	cases.push({ name: 'celeste-play', file: args.celeste, frames: 120,
		keys: [...repeat(0, 29), ...repeat(16, 4), 0], state: 'room.x..","..room.y' });
}
if (args.terra) cases.push({ name: 'terra-title', file: args.terra, frames: 60, keys: [0] });
if (args.cart) {
	const customFrames = args.frames ? Number(args.frames) : 30;
	if (!Number.isInteger(customFrames) || customFrames < 1) throw new Error('--frames must be a positive integer');
	const customKeys = args.keys
		? args.keys.trim().split(/[\s,]+/).filter(Boolean).map((v) => Number(v))
		: [0];
	if (!customKeys.length || customKeys[0] !== 0 || customKeys.some((k) => !Number.isInteger(k) || k < 0 || k > 63)) {
		throw new Error('--keys must be decimal masks 0-63 starting with 0');
	}
	const customInitFlips = args['init-flips'] ? Number(args['init-flips']) : 0;
	if (!Number.isInteger(customInitFlips) || customInitFlips < 0) throw new Error('--init-flips must be a non-negative integer');
	cases.push({
		name: 'custom', file: args.cart, frames: customFrames, keys: customKeys,
		initFlips: customInitFlips,
		...(args['target-cart'] ? { targetCart: args['target-cart'] } : {}),
	});
}
if (args.canvas) {
	const elephant = repeat(0, 140);
	for (const i of [64, 75, 83, 91, 99, 107]) elephant[i] = 32;
	elephant.fill(2, 120);
	cases.push({ name: 'elephant-play', file: path.join(carts, 'elephant.p8'), frames: 140, keys: elephant });
	cases.push({ name: 'goat-play', file: path.join(carts, 'goat.p8'), frames: 210,
		keys: [...repeat(0, 64), 32, ...repeat(0, 125), ...repeat(2, 20)] });
	if (args.terra) {
		const replay = JSON.parse(await fs.readFile(path.join(here, 'replays/terra-1.4.4b.json'), 'utf8'));
		cases.push({ name: 'terra-play', file: args.terra, frames: replay.frames, keys: replay.keys });
		for (const test of cases.filter(test => test.file === args.terra)) test.initFlips = 3;
	}
}

if (args.help) {
	console.log(`node tools/pico-8/differential.mjs --out NEW_DIRECTORY
  [--native PICO8_EXE] [--education PICO8_EDU_JS] [--canvas] [--celeste P8_FILE] [--terra P8_FILE]
  [--cart P8_FILE [--frames N] [--keys "0 16 ..."] [--init-flips N] [--target-cart NAME]]
  [--extra-cart [MOUNT_REL=]FILE ...]
  [--darkplaces DP_EXE --basedir XONOTIC_ROOT --assets GAMEBOY_PK3
   --baseline DAT_DIRECTORY] [--patched DAT_DIRECTORY]
  [--case CASE_NAME] [--map dance] [--startup-seconds 15] [--js-reference]

Cases: ${cases.map(({ name }) => name).join(', ')}`);
	process.exit(0);
}

const variants = ['baseline', 'patched'].filter((name) => args[name]);
if (args.canvas && (!args.education || args.native || args['js-reference'])) {
	throw new Error('--canvas compares Education 0.2.7 with Game Boy LCD output. Supply --education and omit --native and --js-reference.');
}
if (!args.out || (!args.native && !args.education && !variants.length && !args['js-reference'])) {
	throw new Error('Supply --out and at least one runtime. See --help.');
}
if (variants.length && !(args.darkplaces && args.basedir && args.assets)) {
	throw new Error('DarkPlaces builds require --darkplaces, --basedir and --assets.');
}
const startupSeconds = Number(args['startup-seconds']);
if (!Number.isInteger(startupSeconds) || startupSeconds < 1 || !/^[a-z0-9_-]+$/i.test(args.map)) {
	throw new Error('Supply a positive integer startup delay and a valid map name.');
}
for (const name of args.case ?? []) {
	if (!cases.some((test) => test.name === name)) throw new Error(`Unknown case: ${name}`);
}
const selected = cases.filter((test) => !args.case || args.case.includes(test.name));

const extraCarts = (args['extra-cart'] ?? []).map((spec) => {
	const eq = spec.indexOf('=');
	const hasAlias = eq > 0 && !/^[a-zA-Z]:[\\/]/.test(spec);
	const rawRel = hasAlias ? spec.slice(0, eq) : path.basename(spec);
	const filePath = path.resolve(hasAlias ? spec.slice(eq + 1) : spec);
	const rel = rawRel.replace(/\\/g, '/').replace(/^\/+/, '');
	if (!rel || rel.includes('..') || rel.startsWith('/') || rel.endsWith('/')) {
		throw new Error(`Invalid --extra-cart mount path: ${rawRel}`);
	}
	return { rel, filePath };
});
const datFiles = ['csprogs.dat', 'progs.dat', 'menu.dat'];
const sha256 = (bytes) => createHash('sha256').update(bytes).digest('hex');
const out = path.resolve(args.out);
for (const file of [
	args.native, args.education, args.darkplaces, args.assets, args.cart,
	...extraCarts.map((entry) => entry.filePath),
	...variants.flatMap((variant) => datFiles.map((name) => path.join(args[variant], name))),
].filter(Boolean)) {
	if (!(await fs.stat(file)).isFile()) throw new Error(`Expected a file: ${file}`);
}
await fs.mkdir(out);

// Native PICO-8 has no command-line button injection. The test cart gives the
// game a player-zero replay via lexical btn/btnp overrides on that runtime.
// DarkPlaces consumes the same masks through the production p8_bench command.
function nativeInput(test) {
	return `
local p8d_masks={${test.keys.join(',')}}
local p8d_held={0,0,0,0,0,0}
local p8d_buttons,p8d_pressed=0,0
local function p8d_input(frame)
 p8d_buttons=p8d_masks[min(frame,#p8d_masks)]
 p8d_pressed=0
 for i=0,5 do
  local bit=1<<i
  local held=0
  if (p8d_buttons&bit!=0) held=p8d_held[i+1]+1
  p8d_held[i+1]=held
  local delay=peek(0x5f5c)
  local rate=peek(0x5f5d)
  if (delay==0) delay=15
  if (rate==0) rate=4
  local repeats=delay!=255
  if (p8d_rate60) delay*=2 rate*=2
  if held==1 or (repeats and held>delay and (held-1-delay)%rate==0) then
   p8d_pressed=p8d_pressed|bit
  end
 end
end
local function p8d_button(mask,b,player)
 if (b==nil) return mask
 if (player and player!=0) return false
 b=tonum(b)
 return b!=nil and b>=0 and b<=5 and mask&(1<<b)!=0
end
local function btn(b,player)
 return p8d_button(p8d_buttons,b,player)
end
local function btnp(b,player)
 return p8d_button(p8d_pressed,b,player)
end
`;
}

function nativeFramebuffer() {
	return `
  local hex="0123456789abcdef"
  local function rows(prefix)
   for y=0,127 do
   local row=""
   for x=0,63 do
    local byte=peek(0x6000+y*64+x)
    local lo,hi=byte%16+1,flr(byte/16)+1
    row=row..sub(hex,lo,lo)..sub(hex,hi,hi)
   end
    p8d_emit(prefix..row)
   end
  end
  rows("p8d row ")
  local page,display=peek(0x5f55),stat(3)
  if page!=0x60 or display!=0 then
   _map_display(0)
   poke(0x5f55,0x60)
   rows("p8d front ")
  end
  p8d_emit("p8d done")
  extcmd("shutdown")
  stop()
`;
}

function instrument(source, test, native) {
	const begin = source.indexOf('\n__lua__\n') + '\n__lua__\n'.length;
	if (begin < '\n__lua__\n'.length) throw new Error(`Missing Lua section: ${test.file}`);
	const next = /^__(?:gfx|gff|map|sfx|music|label|meta)__$/m.exec(source.slice(begin));
	const end = next ? begin + next.index : source.length;
	const lua = source.slice(begin, end);
	const checkpoints = [...(test.checkpoints ?? []), test.frames];
	const capture = checkpoints.map((frame) => `p8d_frame==${frame}`).join(' or ');
	const protocol = `
local p8d_frame=0
local p8d_rate60
srand(1)
${native ? nativeInput(test) : ''}
${lua}
local p8d_init,p8d_update,p8d_draw=_init,_update60 or _update,_draw
local p8d_setrate,p8d_capture
local function p8d_emit(line)
 printh(line${native ? ',"capture.txt"' : ''})
end
function _init()
 ${native ? 'p8d_input(1)' : ''}
 if (p8d_init) p8d_init()
 p8d_setrate()
end
local function p8d_step()
 p8d_frame+=1
 ${native ? 'if (p8d_frame>1) p8d_input(p8d_frame)' : ''}
 if (p8d_update) p8d_update()
 p8d_setrate()
${native ? ' p8d_capture()' : ''}
end
p8d_setrate=function()
 p8d_rate60=_update60!=nil
 local callback=_update60 or _update
 if (callback!=p8d_step) p8d_update=callback
 if (_draw!=${native ? 'nil' : 'p8d_capture'}) p8d_draw=_draw
 if p8d_rate60 then
  _update60=p8d_step
 else
  _update=p8d_step
 end
 _draw=${native ? 'nil' : 'p8d_capture'}
end
p8d_capture=function()
 if (p8d_draw) p8d_draw()
 if ${capture} then
  p8d_emit("p8d state "..p8d_frame.." "..btn()..","..btnp()..","..(${test.state ?? '"-"'}))
 end
 if p8d_frame==${test.frames} then
  local palette=""
  for i=0,15 do
   palette=palette..","..peek(0x5f10+i)
  end
  p8d_emit("p8d palette"..palette)
  ${native ? nativeFramebuffer() : ''}
 end
end
p8d_setrate()
`;
	// Native may skip its normal draw callback when catching up. Draw once
	// inside the same update that consumed the corresponding input mask.
	return source.slice(0, begin) + protocol + source.slice(end);
}

function launch(exe, cmd, cwd, timeoutSeconds, logName, separateStdout = false) {
	return new Promise((resolve, reject) => {
		const child = spawn(path.resolve(exe), cmd, { cwd, windowsHide: true });
		const output = [];
		const stdout = [];
		child.stdout.on('data', (data) => (separateStdout ? stdout : output).push(data));
		child.stderr.on('data', (data) => output.push(data));
		const timer = setTimeout(() => child.kill(), timeoutSeconds * 1000);
		child.on('error', (error) => { clearTimeout(timer); reject(error); });
		child.on('close', async (code, signal) => {
			clearTimeout(timer);
			try {
				await fs.writeFile(path.join(cwd, logName), Buffer.concat(output));
				if (separateStdout) await fs.writeFile(path.join(cwd, 'canvas.json'), Buffer.concat(stdout));
				resolve({ code, signal });
			} catch (error) {
				reject(error);
			}
		});
	});
}

function screenData(text, pattern) {
	const rows = [...text.matchAll(pattern)].map((match) => match[1].toLowerCase());
	if (rows.length !== 128) throw new Error(`Expected 128 framebuffer rows, got ${rows.length}`);
	return rows.join('');
}

function capture(test, log, screen) {
	const states = Object.fromEntries([...log.matchAll(/p8d state (\d+) ([^\r\n]+)/g)]
		.map((match) => [Number(match[1]), match[2]]));
	for (const frame of [...(test.checkpoints ?? []), test.frames]) {
		if (!(frame in states)) throw new Error(`Missing state checkpoint at frame ${frame}`);
		const buttons = Number(states[frame].split(',')[0]);
		if (buttons !== test.keys[Math.min(frame - 1, test.keys.length - 1)]) {
			throw new Error(`Unexpected input mask at frame ${frame}: ${buttons}`);
		}
	}
	const palette = log.match(/p8d palette((?:,\d+){16})/)?.[1].slice(1).split(',').map(Number);
	if (!palette || palette.some((color) => color > 255)) {
		throw new Error('Missing or invalid display palette');
	}
	return { states, palette, screen };
}

function captureDarkPlaces(test, log) {
	const frames = test.frames + (test.initFlips ?? 0);
	const match = log.match(/p8 bench (\d+): frame (\d+) screen (\d+) out (\d+) (\d+)([^\r\n]*)/);
	if (!match || Number(match[1]) !== frames || Number(match[2]) !== frames || match[6].trim()) {
		throw new Error(`Benchmark did not finish cleanly: ${match?.[0] ?? 'no benchmark result'}`);
	}
	const [raw, lcd] = log.split('p8d_lcd');
	const screen = screenData(raw, /p8\| ([0-9a-f]{128})\r?$/gim);
	const hash = [...screen].reduce((value, pixel) => (value * 31 + parseInt(pixel, 16)) % 65521, 0);
	if (hash !== Number(match[3])) throw new Error('Framebuffer changed after the benchmark');
	const result = args.canvas ? { screen, bench: match[0] } : { ...capture(test, raw, screen), bench: match[0] };
	if (log.includes('p8front|')) result.front = screenData(log, /p8front\| ([0-9a-f]{128})\r?$/gim);
	if (lcd?.includes('p8 lcd:')) {
		result.lcd = screenData(lcd, /p8lcd\| ([0-9a-v]{128})\r?$/gim);
	}
	if (args.canvas) {
		if (!result.lcd) throw new Error('This DarkPlaces build cannot dump the Game Boy LCD.');
		result.rgb = Buffer.alloc(128 * 128 * 3);
		for (let i = 0; i < result.lcd.length; i++) result.rgb.writeUIntBE(PALETTE[parseInt(result.lcd[i], 32)], i * 3, 3);
	}
	return result;
}

async function runDarkPlaces(variant, source) {
	const home = path.join(out, variant);
	const data = path.join(home, 'data');
	await fs.mkdir(path.join(data, 'p8'), { recursive: true });
	const hashes = {};
	for (const name of datFiles) {
		const bytes = await fs.readFile(path.join(args[variant], name));
		hashes[name] = sha256(bytes);
		await fs.writeFile(path.join(data, name), bytes);
	}
	await fs.copyFile(args.assets, path.join(data, 'zzz-gameboy-pico8.pk3'));
	for (const { rel, filePath } of extraCarts) {
		const dest = path.join(data, 'p8', rel);
		await fs.mkdir(path.dirname(dest), { recursive: true });
		await fs.copyFile(filePath, dest);
	}
	const config = [
		'log_file p8-differential.log', 'sv_public 0', 'sv_cheats 1', 'cl_p8_muted 1',
		'cl_allow_uid2name 0', 'vid_fullscreen 0', 'vid_width 640', 'vid_height 480',
		`map ${args.map}`,
	];
	let due = startupSeconds;
	for (const test of selected) {
		const name = `p8d_${test.name}`;
		await fs.writeFile(path.join(data, 'p8', `${name}.p8`), source.get(test.name).darkplaces);
		const keys = [...repeat(0, test.initFlips ?? 0), ...test.keys].map((mask) => mask.toString(16)).join(' ');
		const frames = test.frames + (test.initFlips ?? 0);
		config.push(`defer ${due} ${JSON.stringify(
			`echo p8d_begin_${test.name}; cl_cmd p8_load ${name}; cl_cmd p8_bench ${frames} "${keys}"`,
		)}`);
		due += 6 + Math.ceil(frames / 18) + (test.initFlips ? 45 : 0);
		config.push(`defer ${due} "cl_cmd p8_screen; echo p8d_lcd; cl_cmd p8_screen lcd${args.canvas ? '' : '; cl_cmd p8_screen front'}"`);
		due++;
	}
	config.push(`defer ${due} "quit"`);
	await fs.writeFile(path.join(data, 'p8-differential.cfg'), config.join('\n') + '\n');
	console.log(`Running ${variant} DarkPlaces build (${hashes['csprogs.dat']})`);
	const process = await launch(args.darkplaces, [
		'-xonotic', '-basedir', path.resolve(args.basedir), '-userdir', home, '-nosound',
		'+exec', 'p8-differential.cfg',
	], home, due + 20, 'process.log');
	const rawLog = await fs.readFile(path.join(data, 'p8-differential.log'), 'utf8');
	const log = rawLog.replace(/\^[0-9]/g, '');
	const results = {};
	for (const test of selected) {
		const segment = log.split(/p8d_begin_([\w-]+)/g);
		const marker = segment.findIndex((value, i) => i % 2 && value === test.name);
		try {
			results[test.name] = captureDarkPlaces(test, marker >= 0 ? segment[marker + 1] : '');
		} catch (error) {
			results[test.name] = { error: error.message };
		}
	}
	return { hashes, process, results };
}

async function runNative(source, education = false) {
	const results = {};
	const engine = path.resolve(education ? args.education : args.native);
	console.log(`Running reference PICO-8 at ${engine}`);
	for (const test of selected) {
		const home = path.join(out, education ? 'education' : 'native', test.name);
		await fs.mkdir(home, { recursive: true });
		const file = path.join(home, 'fixture.p8');
		const cart = source.get(test.name).native;
		await fs.writeFile(file, education && !args.canvas ? cart.replace('printh(line,"capture.txt")', 'printh(line)') : cart);
		const extraFlags = extraCarts.flatMap(({ rel, filePath }) => ['--extra-cart', `${rel}=${filePath}`]);
		if (!education) {
			for (const { rel, filePath } of extraCarts) {
				const dest = path.join(home, rel);
				await fs.mkdir(path.dirname(dest), { recursive: true });
				await fs.copyFile(filePath, dest);
			}
		}
		try {
			if (args.canvas) {
				const plan = path.join(home, 'replay.json');
				await fs.writeFile(plan, JSON.stringify({
					frames: test.frames, keys: test.keys, runtimeSeed: 1,
					...(test.targetCart ? { targetCart: test.targetCart } : {}),
				}));
				const runner = path.join(here, 'education-runner.cjs');
				const execution = await launch(process.execPath, [runner, engine, file, ...extraFlags, '--replay', plan], home, 90, 'process.log', true);
				if (execution.code !== 0 || execution.signal) throw new Error('Education replay failed. See process.log.');
				const frame = JSON.parse(await fs.readFile(path.join(home, 'canvas.json'), 'utf8')).captures.at(-1);
				const rgb = Buffer.from(frame.rgb, 'base64');
				if (frame.frame !== test.frames || rgb.length !== 128 * 128 * 3) throw new Error('Incomplete Education presentation');
				results[test.name] = { rgb, educationFrame: frame.educationFrame, process: execution };
				continue;
			}
			const execution = education
				? await launch(process.execPath, [path.join(here, 'education-runner.cjs'), engine, file, ...extraFlags], home, 50, 'process.log')
				: await launch(engine, [
				'-home', home, '-root_path', home, '-volume', '0', '-x', file,
			], home, 30, 'process.log');
			const log = await fs.readFile(path.join(home, education ? 'process.log' : 'capture.txt'), 'utf8');
			if (!/^p8d done\r?$/m.test(log)) throw new Error('Missing native completion marker');
			results[test.name] = { ...capture(test, log, screenData(log, /^p8d row ([0-9a-f]{128})\r?$/gim)), process: execution };
			if (/^p8d front /m.test(log)) results[test.name].front = screenData(log, /^p8d front ([0-9a-f]{128})\r?$/gim);
		} catch (error) {
			results[test.name] = { error: error.message };
		}
	}
	return { executable: engine, sha256: sha256(await fs.readFile(engine)), results };
}

function runJavaScript(source) {
	const results = {};
	for (const test of selected) {
		try {
			const program = compile(source.get(test.name).darkplaces).text;
			const result = bench(program, test.frames, test.keys.map((mask) => mask.toString(16)).join(' '));
			if (result.pc.error) throw new Error(result.pc.error);
			const screen = Array.from(result.pc.scr, (pixel) => pixel.toString(16)).join('');
			results[test.name] = { ...capture(test, result.pc.out.join('\n'), screen), bench: result.line };
		} catch (error) {
			results[test.name] = { error: error.message };
		}
	}
	return { results };
}

function paletteIndex(value) {
	return (value & 15) + ((value & 128) ? 16 : 0);
}

function mappedPixel(result, i) {
	return paletteIndex(result.palette[parseInt((result.front ?? result.screen)[i], 16)]);
}

function displayedPixel(result, i) {
	return result.lcd ? parseInt(result.lcd[i], 32) : mappedPixel(result, i);
}

async function saveImage(directory, name, colorAt) {
	const rgb = new Uint8Array(128 * 128 * 3);
	for (let i = 0; i < 128 * 128; i++) {
		const color = PALETTE[colorAt(i)];
		rgb[i * 3] = color >> 16;
		rgb[i * 3 + 1] = color >> 8;
		rgb[i * 3 + 2] = color;
	}
	await fs.writeFile(path.join(directory, `${name}.png`), png({ w: 128, h: 128, rgb }));
}

async function saveCapture(directory, name, result) {
	if (result.rgb) {
		await fs.writeFile(path.join(directory, `${name}.png`), png({ w: 128, h: 128, rgb: result.rgb }));
		result.rgbSha256 = sha256(result.rgb);
		if (result.screen) await fs.writeFile(path.join(directory, `${name}.hex`), result.screen.match(/.{128}/g).join('\n') + '\n');
		return;
	}
	await saveImage(directory, name, (i) => mappedPixel(result, i));
	await fs.writeFile(path.join(directory, `${name}.hex`), result.screen.match(/.{128}/g).join('\n') + '\n');
	if (result.front && result.front !== result.screen) await fs.writeFile(path.join(directory, `${name}-front.hex`), result.front.match(/.{128}/g).join('\n') + '\n');
	if (result.lcd) {
		const lcdPixel = (i) => displayedPixel(result, i);
		await saveImage(directory, `${name}-lcd`, lcdPixel);
		result.lcdDiffPixels = [...result.lcd].filter((_, i) => lcdPixel(i) !== mappedPixel(result, i)).length;
	}
}

function compare(left, right) {
	if (left.error || right.error) return { unavailable: [left.error, right.error] };
	if (left.rgb && right.rgb) {
		let displayPixels = 0, first = null;
		for (let i = 0; i < 128 * 128; i++) {
			if (left.rgb.readUIntBE(i * 3, 3) === right.rgb.readUIntBE(i * 3, 3)) continue;
			displayPixels++;
			first ??= { x: i % 128, y: Math.floor(i / 128) };
		}
		return { surface: 'display-rgb', displayPixels, first };
	}
	let pixels = 0;
	let mappedPixels = 0;
	let displayPixels = 0;
	let first = null;
	for (let i = 0; i < left.screen.length; i++) {
		const a = parseInt(left.screen[i], 16);
		const b = parseInt(right.screen[i], 16);
		if (a !== b) {
			pixels++;
			first ??= { x: i % 128, y: Math.floor(i / 128), left: a, right: b };
		}
		if (mappedPixel(left, i) !== mappedPixel(right, i)) mappedPixels++;
		if (displayedPixel(left, i) !== displayedPixel(right, i)) displayPixels++;
	}
	const states = Object.keys(left.states).filter((frame) => left.states[frame] !== right.states[frame])
		.map((frame) => ({ frame: Number(frame), left: left.states[frame], right: right.states[frame] }));
	const palette = left.palette.flatMap((value, index) => (
		value === right.palette[index] ? [] : [{ index, left: value, right: right.palette[index] }]
	));
	return { pixels, mappedPixels, displayPixels, first, states, palette };
}

const sources = new Map();
const manifest = {};
for (const test of selected) {
	const raw = await fs.readFile(test.file, 'utf8');
	const normalized = raw.replace(/\r\n/g, '\n');
	sources.set(test.name, {
		native: args.canvas ? raw : instrument(normalized, test, true),
		darkplaces: args.canvas ? raw : instrument(normalized, test, false),
	});
	manifest[test.name] = {
		cart: path.relative(path.resolve(here, '../..'), test.file),
		sha256: sha256(raw), frames: test.frames, keys: test.keys,
		...(args.canvas ? { surface: 'display-rgb', seed: 1, initFlips: test.initFlips ?? 0 } : {}),
	};
}
const runs = {};
const missing = {};
if (args.native) runs.native = await runNative(sources);
else if (!args.canvas) missing.native = 'Supply the official PICO-8 executable with --native.';
if (args.education) runs.education = await runNative(sources, true);
for (const variant of ['baseline', 'patched']) {
	if (args[variant]) {
		try {
			runs[variant] = await runDarkPlaces(variant, sources);
		} catch (error) {
			runs[variant] = { results: Object.fromEntries(selected.map(({ name }) => [name, { error: error.message }])) };
		}
	} else missing[variant] = `Supply the ${variant} DAT directory with --${variant}.`;
}
if (args['js-reference']) runs.javascript = runJavaScript(sources);

const comparisons = {};
let failed = false;
for (const [name, run] of Object.entries(runs)) {
	const directory = path.join(out, name);
	await fs.mkdir(directory, { recursive: true });
	if (run.process && (run.process.code !== 0 || run.process.signal)) {
		failed = true;
		console.error(`${name}: DarkPlaces exited with code ${run.process.code}, signal ${run.process.signal}`);
	}
	for (const test of selected) {
		const result = run.results[test.name];
		if (result.error) {
			failed = true;
			console.error(`${name} ${test.name}: ${result.error}`);
		} else {
			await saveCapture(directory, test.name, result);
			if (test.name === 'video-bank' && !args.canvas) {
				const expected = '13' + '8'.repeat(16380) + '64';
				result.bankedDisplayMatches = result.screen === expected && result.palette[8] === 136
					&& result.front === '2'.repeat(16384);
				if (!result.bankedDisplayMatches && ['patched', 'native', 'education'].includes(name)) {
					console.error(`${name}: extended screen bank or display palette differs from the fixture`);
					failed = true;
				}
			}
			console.log(`${name} ${test.name}: ${result.bench ?? 'frame ' + test.frames}`);
			if (result.lcdDiffPixels !== undefined) {
				console.log(`${name} ${test.name}: LCD reconstruction differs at ${result.lcdDiffPixels}/16384 pixels`);
				if (result.lcdDiffPixels) failed = true;
			}
		}
	}
}
const findPairs = [
	['education', 'patched'], ['education', 'baseline'],
	['native', 'baseline'], ['native', 'patched'], ['baseline', 'patched'],
	['javascript', 'baseline'], ['javascript', 'patched'],
];
for (const [left, right] of findPairs) {
	if (!(runs[left] && runs[right])) continue;
	const pair = `${left}-vs-${right}`;
	comparisons[pair] = {};
	for (const { name } of selected) {
		const diff = compare(runs[left].results[name], runs[right].results[name]);
		comparisons[pair][name] = diff;
		if (diff.surface === 'display-rgb') {
			console.log(`${pair} ${name}: ${diff.displayPixels}/16384 displayed pixels differ`);
			if (right === 'patched' && diff.displayPixels) failed = true;
		} else if (!diff.unavailable) {
			console.log(`${pair} ${name}: ${diff.pixels}/16384 indices, ${diff.mappedPixels}/16384 palette-mapped pixels, ${diff.displayPixels}/16384 displayed pixels, ${diff.states.length} state checkpoints differ`);
			if (['native', 'education'].includes(left) && right === 'patched' && (diff.pixels || diff.displayPixels || diff.states.length || diff.palette.length)) failed = true;
		}
	}
}
for (const run of Object.values(runs)) {
	for (const result of Object.values(run.results)) {
		delete result.screen;
		delete result.lcd;
		delete result.front;
		delete result.rgb;
	}
}
const darkplaces = variants.length ? {
	executable: path.resolve(args.darkplaces),
	sha256: sha256(await fs.readFile(args.darkplaces)),
	basedir: path.resolve(args.basedir),
	assets: path.resolve(args.assets),
	assetsSha256: sha256(await fs.readFile(args.assets)),
	map: args.map,
} : undefined;
const extraCartManifest = extraCarts.length
	? Object.fromEntries(await Promise.all(extraCarts.map(async ({ rel, filePath }) => [rel, sha256(await fs.readFile(filePath))])))
	: undefined;
await fs.writeFile(path.join(out, 'report.json'), JSON.stringify({ manifest, ...(extraCartManifest ? { extraCarts: extraCartManifest } : {}), missing, darkplaces, runs, comparisons }, null, 2) + '\n');
for (const reason of Object.values(missing)) console.log(reason);
console.log(`Report: ${path.join(out, 'report.json')}`);
process.exitCode = failed ? 1 : 0;
