// Tests for the PICO-8 Cart Converter (tools/pico-8/converter-gui).
// run: node --test tools/pico-8/converter-gui/converter-gui.test.cjs

const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const zlib = require('node:zlib');

const lib = () => import('./convert-lib.mjs');

// ------------------------------------------------------------------ fixtures

function pngChunk(type, data) {
	const head = Buffer.alloc(8);
	head.writeUInt32BE(data.length, 0);
	head.write(type, 4, 'latin1');
	const crc = Buffer.alloc(4);
	crc.writeUInt32BE(zlib.crc32(Buffer.concat([head.subarray(4), data])) >>> 0, 0);
	return Buffer.concat([head, data, crc]);
}

// Encodes an 8-bit RGBA PNG (filter 0 on every row).
function makePng(width, height, rgba) {
	const ihdr = Buffer.alloc(13);
	ihdr.writeUInt32BE(width, 0);
	ihdr.writeUInt32BE(height, 4);
	ihdr[8] = 8; ihdr[9] = 6;
	const raw = Buffer.alloc((width * 4 + 1) * height);
	for (let y = 0; y < height; y++) rgba.copy(raw, y * (width * 4 + 1) + 1, y * width * 4, (y + 1) * width * 4);
	return Buffer.concat([
		Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
		pngChunk('IHDR', ihdr), pngChunk('IDAT', zlib.deflateSync(raw)), pngChunk('IEND', Buffer.alloc(0)),
	]);
}

// Builds a 160x205 .p8.png whose code section holds `lua` as plain (uncompressed) text. Each ROM byte
// hides in the low two bits of A, R, G and B, the way PICO-8 stores carts.
function makeCartPng(lua) {
	const rom = Buffer.alloc(160 * 205);
	rom[0] = 0x21; // one gfx pixel pair, so the __gfx__ output is not all zeros
	Buffer.from(lua, 'latin1').copy(rom, 0x4300);
	const rgba = Buffer.alloc(rom.length * 4);
	for (let i = 0; i < rom.length; i++) {
		const v = rom[i];
		rgba[i * 4] = 0x80 | ((v >> 4) & 3);
		rgba[i * 4 + 1] = 0x80 | ((v >> 2) & 3);
		rgba[i * 4 + 2] = 0x80 | (v & 3);
		rgba[i * 4 + 3] = 0xfc | ((v >> 6) & 3);
	}
	return makePng(160, 205, rgba);
}

const CART_LUA = '-- star test\n-- by tester\nfunction _draw()\n cls(1)\n print("hi",8,8,7)\nend\n';
const p8Text = (lua) => `pico-8 cartridge // http://www.pico-8.com\nversion 42\n__lua__\n${lua}\n`;

function tempDir() {
	return fs.mkdtempSync(path.join(os.tmpdir(), 'p8conv-test-'));
}

// ------------------------------------------------------------------ naming and categories

test('outputNameFor keeps the cart name and makes it console-safe', async () => {
	const { outputNameFor } = await lib();
	assert.equal(outputNameFor('celeste.p8.png'), 'celeste.p8');
	assert.equal(outputNameFor('C:\\carts\\My Game (v2).P8.PNG'), 'My_Game_v2.p8');
	assert.equal(outputNameFor('dir/cart.png'), 'cart.p8');
	assert.equal(outputNameFor('plain.p8'), 'plain.p8');
	assert.equal(outputNameFor('..hidden.p8'), 'hidden.p8');
	assert.equal(outputNameFor(''), 'cart.p8');
});

test('cleanCategory strips traversal and enforces the Game Boy folder depth', async () => {
	const { cleanCategory, MAX_CATEGORY_DEPTH } = await lib();
	assert.equal(cleanCategory('../../evil'), 'evil');
	assert.equal(cleanCategory('Platformers\\Hard Ones'), 'platformers/hard_ones');
	assert.equal(cleanCategory('  '), '');
	assert.equal(cleanCategory('a/./b'), 'a/b');
	assert.equal(cleanCategory(Array(MAX_CATEGORY_DEPTH - 1).fill('x').join('/')), 'x/x/x/x');
	assert.throws(() => cleanCategory(Array(MAX_CATEGORY_DEPTH).fill('x').join('/')), /at most 4 folders deep/);
});

test('requireAbsoluteDir rejects empty and relative destinations', async () => {
	const { requireAbsoluteDir } = await lib();
	assert.throws(() => requireAbsoluteDir(''), /Choose a destination/);
	assert.throws(() => requireAbsoluteDir('relative/p8'), /full folder path/);
	assert.equal(requireAbsoluteDir(os.tmpdir()), path.resolve(os.tmpdir()));
});

// ------------------------------------------------------------------ analysis

test('analyzeCart converts a .p8.png exactly like the build extractor', async () => {
	const { analyzeCart } = await lib();
	const { extractP8Png } = await import('../p8png.mjs');
	const png = makeCartPng(CART_LUA);
	const { result, text } = analyzeCart('star.p8.png', png);
	assert.equal(result.ok, true, result.error);
	assert.equal(result.kind, 'p8png');
	assert.equal(result.name, 'star.p8');
	assert.equal(text, extractP8Png(png));
	assert.match(text, /^pico-8 cartridge/);
	assert.equal(result.meta.title, 'star test');
	assert.equal(result.meta.author, 'by tester');
	assert.equal(result.meta.fps, 30);
	assert.ok(result.meta.sections.includes('gfx'));
	assert.equal(result.check.ok, true, result.check.error);
	assert.deepEqual(result.warnings, []);
});

test('analyzeCart explains files that are not carts', async () => {
	const { analyzeCart } = await lib();
	const tiny = analyzeCart('photo.png', makePng(2, 3, Buffer.alloc(2 * 3 * 4)));
	assert.equal(tiny.text, null);
	assert.match(tiny.result.error, /This PNG is 2x3 pixels/);

	const noLua = analyzeCart('empty.p8', Buffer.from('pico-8 cartridge // http://www.pico-8.com\nversion 42\n__gfx__\n00\n'));
	assert.match(noLua.result.error, /no __lua__ section/);

	assert.match(analyzeCart('lib.lua', Buffer.from('x=1')).result.error, /bare \.lua file/);
	assert.match(analyzeCart('notes.txt', Buffer.from('hello')).result.error, /Not a PICO-8 cartridge/);
});

test('analyzeCart reports multi-cart loads, #include and compile errors as warnings', async () => {
	const { analyzeCart } = await lib();
	const multi = analyzeCart('hub.p8', Buffer.from(p8Text('function _update60() end\nload("level2.p8")\nload("#breadcrumb")\n#include util.lua\n')));
	assert.equal(multi.result.ok, true);
	assert.equal(multi.result.meta.fps, 60);
	assert.deepEqual(multi.result.meta.companions, { carts: ['level2.p8'], includes: ['util.lua'] });
	assert.ok(multi.result.warnings.some((w) => /Multi-cart game: it loads level2\.p8/.test(w)));
	assert.ok(multi.result.warnings.some((w) => /Uses #include \(util\.lua\)/.test(w)));

	const broken = analyzeCart('broken.p8', Buffer.from(p8Text('x = = 1')));
	assert.equal(broken.result.ok, true, 'a cart that does not compile can still be saved');
	assert.equal(broken.result.check.ok, false);
	assert.ok(broken.result.warnings.some((w) => /compiler rejected/.test(w)));
});

// ------------------------------------------------------------------ saving and the library

test('saveCarts applies the skip, rename and overwrite policies inside the destination', async () => {
	const { saveCarts, listLibrary } = await lib();
	const dest = tempDir();
	try {
		const carts = { a: { name: 'game.p8', bytes: Buffer.from('one') }, b: { name: 'game.p8', bytes: Buffer.from('two') } };
		const lookup = (id) => carts[id] || null;

		const first = await saveCarts({ dest, items: [{ id: 'a', category: 'Arcade' }], policy: 'skip' }, lookup);
		assert.equal(first.results[0].status, 'saved');
		assert.equal(first.results[0].loadName, 'arcade/game');
		assert.equal(fs.readFileSync(path.join(dest, 'arcade', 'game.p8'), 'utf8'), 'one');

		const skipped = await saveCarts({ dest, items: [{ id: 'b', category: 'arcade' }], policy: 'skip' }, lookup);
		assert.equal(skipped.results[0].status, 'skipped');

		const renamed = await saveCarts({ dest, items: [{ id: 'b', category: 'arcade' }, { id: 'b', category: 'arcade' }], policy: 'rename' }, lookup);
		assert.deepEqual(renamed.results.map((r) => r.relPath), ['arcade/game_2.p8', 'arcade/game_3.p8']);

		const over = await saveCarts({ dest, items: [{ id: 'b', category: 'arcade' }], policy: 'overwrite' }, lookup);
		assert.equal(over.results[0].status, 'overwritten');
		assert.equal(fs.readFileSync(path.join(dest, 'arcade', 'game.p8'), 'utf8'), 'two');

		const escape = await saveCarts({ dest, items: [{ id: 'a', category: '../..', name: '../../x.p8' }], policy: 'skip' }, lookup);
		assert.equal(escape.results[0].status, 'saved');
		assert.equal(path.dirname(escape.results[0].path), path.resolve(dest), 'traversal collapses to the destination root');

		const gone = await saveCarts({ dest, items: [{ id: 'missing' }], policy: 'skip' }, lookup);
		assert.equal(gone.results[0].status, 'error');

		fs.writeFileSync(path.join(dest, 'arcade', 'raw.p8.png'), '');
		const libRes = await listLibrary(dest);
		assert.equal(libRes.exists, true);
		assert.deepEqual(libRes.carts.map((c) => c.path).sort(), ['arcade/game.p8', 'arcade/game_2.p8', 'arcade/game_3.p8', 'x.p8']);
		assert.deepEqual(libRes.categories, [{ name: 'arcade', count: 3 }]);
		assert.deepEqual(libRes.pending, ['arcade/raw.p8.png']);
	} finally {
		fs.rmSync(dest, { recursive: true, force: true });
	}
});

test('listLibrary reports a missing folder without creating it', async () => {
	const { listLibrary } = await lib();
	const dest = path.join(tempDir(), 'not-yet');
	const res = await listLibrary(dest);
	assert.equal(res.exists, false);
	assert.equal(fs.existsSync(dest), false);
	fs.rmSync(path.dirname(dest), { recursive: true, force: true });
});

// ------------------------------------------------------------------ HTTP server

function request(port, { method = 'GET', url, headers = {}, body }) {
	return new Promise((resolve, reject) => {
		const req = http.request({ host: '127.0.0.1', port, method, path: url, headers }, (res) => {
			const chunks = [];
			res.on('data', (c) => chunks.push(c));
			res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks) }));
		});
		req.on('error', reject);
		req.end(body);
	});
}

function startServer() {
	return new Promise((resolve, reject) => {
		const child = spawn(process.execPath, [path.join(__dirname, 'server.mjs'), '--no-open', '--port', '0'], { stdio: ['ignore', 'pipe', 'pipe'] });
		let out = '';
		const timer = setTimeout(() => { child.kill(); reject(new Error(`server did not start:\n${out}`)); }, 10000);
		child.stdout.on('data', (d) => {
			out += d;
			const m = /http:\/\/127\.0\.0\.1:(\d+)\/#t=([0-9a-f]+)/.exec(out);
			if (m) { clearTimeout(timer); resolve({ child, port: Number(m[1]), token: m[2] }); }
		});
		child.stderr.on('data', (d) => { out += d; });
		child.on('exit', (code) => { clearTimeout(timer); reject(new Error(`server exited (${code}):\n${out}`)); });
	});
}

test('server guards its API and converts uploads byte-identically', async (t) => {
	const { extractP8Png } = await import('../p8png.mjs');
	const { child, port, token } = await startServer();
	t.after(() => child.kill());
	const host = `127.0.0.1:${port}`;
	const auth = { Host: host, 'X-P8-Token': token };

	assert.equal((await request(port, { url: '/api/ping', headers: { Host: host } })).status, 401, 'no token');
	assert.equal((await request(port, { url: '/api/ping', headers: { Host: host, 'X-P8-Token': 'wrong' } })).status, 401, 'wrong token');
	assert.equal((await request(port, { url: '/api/ping', headers: { ...auth, Host: `evil.example:${port}` } })).status, 403, 'DNS-rebinding Host');
	assert.equal((await request(port, { url: '/api/ping', headers: auth })).status, 200);

	const page = await request(port, { url: '/', headers: { Host: host } });
	assert.equal(page.status, 200);
	assert.match(String(page.headers['content-security-policy']), /default-src/);

	const png = makeCartPng(CART_LUA);
	const conv = await request(port, { method: 'POST', url: '/api/convert?name=star.p8.png', headers: auth, body: png });
	assert.equal(conv.status, 200);
	const result = JSON.parse(conv.body);
	assert.equal(result.ok, true, result.error);
	assert.match(result.id, /^[0-9a-f]{16}$/);

	const cart = await request(port, { url: `/api/cart?id=${result.id}`, headers: auth });
	assert.equal(cart.body.toString('utf8'), extractP8Png(png));

	const prev = await request(port, { method: 'POST', url: '/api/preview', headers: { ...auth, 'Content-Type': 'application/json' }, body: JSON.stringify({ id: result.id, frames: 3 }) });
	assert.equal(prev.status, 200);
	const shot = JSON.parse(prev.body);
	assert.equal(shot.frames.length, 3);
	assert.equal(Buffer.from(shot.frames[0], 'base64').length, 128 * 128);

	await request(port, { method: 'POST', url: '/api/forget', headers: { ...auth, 'Content-Type': 'application/json' }, body: JSON.stringify({ ids: [result.id] }) });
	assert.equal((await request(port, { url: `/api/cart?id=${result.id}`, headers: auth })).status, 404);
});
