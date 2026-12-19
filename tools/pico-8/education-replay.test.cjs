const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');

const bundle = process.env.P8_EDUCATION_027;

test('Education replay follows Super Mario Bros. through World 1-1', { skip: !bundle }, () => {
	const replay = JSON.parse(execFileSync(process.execPath, [
		path.join(__dirname, 'education-runner.cjs'),
		path.resolve(bundle),
		path.join(__dirname, '../../assets/gameboy/data/p8/smb.p8'),
		'--replay', path.join(__dirname, 'replays/smb-world-1-1.json'),
	], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }));

	assert.equal(replay.fps, 60);
	assert.ok(Array.isArray(replay.skippedDraws) && replay.skippedDraws.length > 0);
	// The production DarkPlaces LCD matched these RGB24 hashes.
	const expected = [
		[215, 235, 2, '38c17b38e916d709f51a0b3d9f2c5a1f8d3599debd658921007650fe2cef68fd'],
		[230, 250, 18, '9c493b679b4e34335e46538126125351238b5131adb4c69f46efe0cde9bf4822'],
		[285, 305, 2, '16a954ea39112308630a34872c5eece826215ebcf880ba87377254546da957f3'],
	];
	for (const [frame, educationFrame, buttons, hash] of expected) {
		const capture = replay.captures.find((entry) => entry.frame === frame);
		assert.ok(capture, `Missing replay frame ${frame}`);
		assert.equal(capture.educationFrame, educationFrame, `Education counter at frame ${frame}`);
		assert.equal(capture.buttons, buttons, `Input mask at frame ${frame}`);
		const rgb = Buffer.from(capture.rgb, 'base64');
		assert.equal(createHash('sha256').update(rgb).digest('hex'), hash, `LCD at frame ${frame}`);
	}
});

test('Education replay handles 30 Hz combined-update CPU stalls and records skippedDraws', { skip: !bundle }, () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'p8-edu-30hz-stall-'));
	try {
		const cartPath = path.join(dir, 'stall30.p8');
		const planPath = path.join(dir, 'plan.json');
		// Frame 5 triggers a >100% CPU loop at 30 Hz so Education combines updates,
		// skipping at least one _draw() before settling back to normal 30 Hz cadence.
		fs.writeFileSync(cartPath, [
			'pico-8 cartridge // http://www.pico-8.com',
			'version 42',
			'__lua__',
			'u = 0',
			'd = 0',
			'function _update()',
			' u += 1',
			' if u == 5 then',
			'  local s = 0',
			'  for i = 1, 600 do for j = 1, 300 do s = (s + j) % 97 end end',
			' end',
			'end',
			'function _draw()',
			' d += 1',
			' cls(u == 12 and d < u and 11 or 8)',
			'end',
			'',
		].join('\n'));
		fs.writeFileSync(planPath, JSON.stringify({
			frames: 12,
			keys: [0],
			checkpoints: [3, 12],
		}));
		const replay = JSON.parse(execFileSync(process.execPath, [
			path.join(__dirname, 'education-runner.cjs'),
			path.resolve(bundle),
			cartPath,
			'--replay', planPath,
		], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }));

		assert.equal(replay.fps, 30);
		assert.ok(Array.isArray(replay.skippedDraws) && replay.skippedDraws.length >= 1,
			`Expected at least one skipped 30 Hz draw, got ${JSON.stringify(replay.skippedDraws)}`);
		const last = replay.captures.find((entry) => entry.frame === 12);
		assert.ok(last, 'Missing final capture at frame 12');
		const rgb = Buffer.from(last.rgb, 'base64');
		// Color 11 (green = 0, 228, 54) proves u == 12 and d < u!
		assert.deepEqual([rgb[0], rgb[1], rgb[2]], [0, 228, 54]);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});

test('Education runner mounts --extra-cart companions for #include fixtures', { skip: !bundle }, () => {
	const cartsDir = path.join(__dirname, 'carts');
	const stdout = execFileSync(process.execPath, [
		path.join(__dirname, 'education-runner.cjs'),
		path.resolve(bundle),
		path.join(cartsDir, 'include-main.p8'),
		'--extra-cart', path.join(cartsDir, 'include-lib.lua'),
		'--extra-cart', path.join(cartsDir, 'include-tabs.p8'),
		'--extra-cart', `include-sub/nested.lua=${path.join(cartsDir, 'include-sub', 'nested.lua')}`,
	], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
	assert.match(stdout, /^INCLUDE_TEST pass=5 fail=0\r?$/m);
});

test('Education replay supports multi-cart --extra-cart load() handoff with targetCart', { skip: !bundle }, () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'p8-edu-multicart-'));
	try {
		const cartA = path.join(dir, 'cart-a.p8');
		const cartB = path.join(dir, 'cart-b.p8');
		const planPath = path.join(dir, 'plan.json');
		fs.writeFileSync(cartA, [
			'pico-8 cartridge // http://www.pico-8.com',
			'version 43',
			'__lua__',
			'function _init()',
			' cls(1)',
			' flip()',
			' poke(0x4300, 42)',
			' poke(0x8000, 99)',
			' load("cart-b.p8")',
			'end',
			'',
		].join('\n'));
		fs.writeFileSync(cartB, [
			'pico-8 cartridge // http://www.pico-8.com',
			'version 43',
			'__lua__',
			'local ok = peek(0x4300) == 42 and peek(0x8000) == 99',
			'local f = 0',
			'function _update() f += 1 end',
			'function _draw() cls((ok and f == 3 and btn(4)) and 11 or 8) end',
			'',
		].join('\n'));
		fs.writeFileSync(planPath, JSON.stringify({
			frames: 3,
			keys: [0, 0, 16],
			targetCart: 'cart-b.p8',
			runtimeSeed: 1,
		}));
		const replay = JSON.parse(execFileSync(process.execPath, [
			path.join(__dirname, 'education-runner.cjs'),
			path.resolve(bundle),
			cartA,
			'--extra-cart', `cart-b.p8=${cartB}`,
			'--replay', planPath,
		], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }));
		assert.equal(replay.captures.length, 1);
		assert.equal(replay.captures[0].frame, 3);
		const rgb = Buffer.from(replay.captures[0].rgb, 'base64');
		// Color 11 (green = 0, 228, 54) proves warm RAM 0x4300/0x8000 persisted and input hit frame 3!
		assert.deepEqual([rgb[0], rgb[1], rgb[2]], [0, 228, 54]);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});
