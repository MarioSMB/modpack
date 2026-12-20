// Local integration test. Only replay inputs and checksums belong in the repository.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { extractP8Png } from './p8png.mjs';

const { POOM_ARCHIVE, P8_BUILD, P8_DARKPLACES, P8_BASEDIR } = process.env;
const skip = !POOM_ARCHIVE && 'Set POOM_ARCHIVE to run the local Poom replays (see DIFFERENTIAL.md)';
const sha256 = bytes => createHash('sha256').update(bytes).digest('hex');
const carts = [
	['carts/poom_0-9', '60024978027960b2233b452516da292d0a7acf1a18407b0d0a05628c42d03567'],
	['multicart_deps/poom_1', '6edebaddf4c10324680e9f2d8ca7f2b39da1147981c074ed8aa3f72adfa55aff'],
	['multicart_deps/poom_e1', '60d29a4afbe7e1c9586731394f5d0ed63a44163de54a84ae90ae4da925af97aa'],
];

// Each pair holds a button mask for N frames. The engine repeats the last mask.
const start = [[0, 10], [32, 2], [0, 15], [32, 2], [0, 15], [32, 2], [0, 60]];
const cases = [
	{
		name: 'move, turn and fire', frames: 296, screen: 35674,
		input: [[4, 60], [1, 30], [36, 60], [0, 1]],
		lcd: '73294ac22425b6b66aa5c3b6292859e6c34c9160824408814b0f1f894e5b4307',
	},
	{
		name: 'forced game over and versioned restart', frames: 474, screen: 20889,
		input: [[4, 44], [0, 100], [32, 4], [0, 1]], forceGameOver: true,
		lcd: 'fef89c917bbc96756fdb95e6a99e722cc161b193a1f3d2d637ceb338ead2ff67',
	},
];

for (const replay of cases) test(`Poom – ${replay.name}`, { skip }, t => {
	assert.ok(P8_BUILD && P8_DARKPLACES && P8_BASEDIR, 'Set P8_BUILD, P8_DARKPLACES and P8_BASEDIR');
	const delay = Number(process.env.P8_STARTUP_SECONDS ?? 25);
	assert.ok(Number.isFinite(delay) && delay > 0, 'Invalid P8_STARTUP_SECONDS');
	const home = fs.mkdtempSync(path.join(os.tmpdir(), 'p8-poom-'));
	t.after(() => fs.rmSync(home, { recursive: true, force: true, maxRetries: 3 }));
	const data = path.join(home, 'data');
	fs.mkdirSync(path.join(data, 'p8'), { recursive: true });
	for (const file of ['csprogs.dat', 'menu.dat', 'progs.dat', 'zzz-gameboy-pico8.pk3'])
		fs.copyFileSync(path.join(P8_BUILD, file), path.join(data, file));
	for (const [cart, hash] of carts) {
		const bytes = fs.readFileSync(path.join(POOM_ARCHIVE, cart + '.p8.png'));
		assert.equal(sha256(bytes), hash, `Unexpected local cart version for ${cart}`);
		let source = extractP8Png(bytes);
		if (replay.forceGameOver && cart.endsWith('/poom_e1')) {
			// Trigger the game's own retry menu at a predictable time in the temporary copy.
			const flag = '_plyr.dead';
			assert.equal(source.split(flag).length, 2, 'Expected one player death check');
			source = source.replace(flag, '$& or time()>4');
		}
		fs.writeFileSync(path.join(data, 'p8', path.basename(cart) + '.p8'), source);
	}
	const keys = [...start, ...replay.input].flatMap(([mask, count]) => Array(count).fill(mask.toString(16)));
	const bench = `cl_cmd p8_load poom_0-9; cl_cmd p8_bench ${replay.frames} "${keys.join(' ')}"`;
	fs.writeFileSync(path.join(data, 'poom.cfg'), [
		'log_file poom.log', 'sv_public 0', 'sv_cheats 1', 'cl_p8_muted 1', 'cl_allow_uid2name 0',
		'vid_fullscreen 0', 'vid_width 640', 'vid_height 480', 'vid_vsync 0', 'cl_maxfps 0',
		'set _p8_bench_done "cl_cmd p8_screen lcd; quit"', 'map dance',
		`defer ${delay} ${JSON.stringify(bench)}`, `defer ${delay + 180} "quit"`, '',
	].join('\n'));
	execFileSync(path.resolve(P8_DARKPLACES), [
		'-xonotic', '-basedir', path.resolve(P8_BASEDIR), '-userdir', home, '-nosound', '+exec', 'poom.cfg',
	], { cwd: home, stdio: 'ignore', timeout: (delay + 210) * 1000 });
	const log = fs.readFileSync(path.join(data, 'poom.log'), 'utf8').replace(/\^[0-9]/g, '');
	const result = log.match(/^p8 bench \d+:.*$/m)?.[0]?.trim();
	assert.equal(result, `p8 bench ${replay.frames}: frame ${replay.frames} screen ${replay.screen} out 0 0`,
		result ?? 'No benchmark result. Check the map and increase P8_STARTUP_SECONDS for slow startup.');
	const rows = [...log.matchAll(/p8lcd\| ([0-9a-v]{128})\r?$/gim)].map(m => m[1]);
	assert.equal(rows.length, 128);
	assert.equal(sha256(rows.join('')), replay.lcd, 'Game Boy LCD pixels changed');
	for (const line of log.match(/^p8 bench window .*$/gm) ?? []) t.diagnostic(line);
});
