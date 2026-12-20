const assert = require('node:assert/strict');
const test = require('node:test');

async function loadModules() {
	const [p8png, parser, vm] = await Promise.all([
		import('./p8png.mjs'),
		import('./pico-8.js'),
		import('./pico-8.mjs'),
	]);
	return { ...p8png, ...parser, ...vm };
}

function runCart(mods, lua, opt = {}) {
	const text = `pico-8 cartridge // http://www.pico-8.com\nversion 42\n__lua__\n${lua}\n`;
	const prog = mods.load(mods.compile(text).text);
	const m = mods.machine(prog, opt);
	m.frame(0);
	assert.equal(m.error, null, `Cart error: ${m.error}`);
	return { m, out: m.out };
}

test('p8sciiToUtf8 escapes raw CR inside quoted strings and NUL before digits', async () => {
	const mods = await loadModules();
	// s = "a<CR>b<NUL>1"  and  t = "x\<CR><LF>y"
	const raw = 's="a\rb\x001"\nt="x\\\r\ny"\nprinth(ord(s,1)..","..ord(s,2)..","..ord(s,3)..","..ord(s,4)..","..ord(s,5))\nprinth(#t..","..ord(t,2))';
	const bytes = Uint8Array.from(raw, (c) => c.charCodeAt(0));
	const lua = mods.p8sciiToUtf8(bytes);
	const { out } = runCart(mods, lua);
	assert.deepEqual(out, ['97,13,98,0,49', '3,10']);
});

test('wrapLongLuaLines wraps overlong quoted strings, long brackets, and leading whitespace losslessly', async () => {
	const mods = await loadModules();
	// Include spaces, tabs, multibyte P8SCII glyphs, and escapes across wrap boundaries.
	const piece = '  \tabc█▒\\"\\n\t  0123456789';
	const rawQuoted = piece.repeat(800); // > 16 KB UTF-8
	const rawLong = ('   hello world\t0123456789').repeat(700); // > 16 KB UTF-8
	const src = [
		`local q = "${rawQuoted.replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`,
		`local l = [[${rawLong}]]`,
		`-- ${'c'.repeat(20000)}`,
		'printh(#q..","..ord(q,1)..","..ord(q,3)..","..ord(q,#q))',
		'printh(#l..","..ord(l,1)..","..ord(l,4)..","..ord(l,#l))',
	].join('\n');

	const wrapped = mods.wrapLongLuaLines(src, 4000);
	for (const line of wrapped.split('\n')) {
		assert.ok(Buffer.byteLength(line, 'utf8') <= 4096, `line exceeded budget: ${Buffer.byteLength(line, 'utf8')}`);
	}

	const { out } = runCart(mods, wrapped);
	assert.deepEqual(out, [
		`${rawQuoted.length},32,9,57`,
		`${rawLong.length},32,104,57`,
	]);
});

test('parser handles multiline ? print, short-form if with multiline string + else, and parenthesized comparisons', async () => {
	const mods = await loadModules();
	const lua = [
		'cls(0)',
		'local qx = ?[[hi',
		'yo]], 0, 0, 7',
		'local a, b = 0, 0',
		'if (true) s=[[one',
		'two]] a=1 else a=2',
		'if (false) s2=[[one',
		'two]] b=1 else b=2',
		'local function f(v, fl)',
		' local r = 0',
		' if (v) < 0 r = 10',
		' if (v == 1) and fl r = 20',
		' return r',
		'end',
		'printh(qx..","..a..","..b..","..s..","..f(-2,false)..","..f(1,true)..","..f(1,false))',
	].join('\n');
	const { out } = runCart(mods, lua);
	assert.deepEqual(out, ['8,1,2,one\ntwo,10,20,0']);
});

test('JS VM supports Player 2 btn/btnp/0x5f4d and nil-argument parity', async () => {
	const mods = await loadModules();
	const lua = [
		'function _init()',
		' fset(10, 5)',
		' printh(tostr(fget(10, nil))..","..tostr(btn(nil))..","..tostr(btnp(nil)))',
		'end',
		'function _update()',
		' printh(btn()..","..tostr(btn(0,1))..","..tostr(btn(5,1))..","..tostr(btnp(0,1))..","..peek(0x5f4d))',
		'end',
		'function _draw() end',
	].join('\n');
	const prog = mods.load(mods.compile(`pico-8 cartridge // http://www.pico-8.com\nversion 42\n__lua__\n${lua}\n`).text);
	const m = mods.machine(prog);
	// Frame 1: P1 right (2), P2 left+X (1 + 32 = 33) -> 16-bit btn() = 2 + (33 << 8) = 8450
	m.frame(2, 33);
	// Frame 2: same buttons held -> btnp(0, 1) becomes false
	m.frame(2, 33);
	// Frame 3: P2 released
	m.frame(0, 0);
	assert.equal(m.error, null, `Cart error: ${m.error}`);
	assert.deepEqual(m.out, [
		'true,false,false',
		'8450,true,true,true,33',
		'8450,true,true,false,33',
		'0,false,false,false,0',
	]);
});

test('game-fixes-regression.p8 compiles cleanly and passes all non-coroutine checks on JS VM', async () => {
	const fs = require('node:fs');
	const path = require('node:path');
	const mods = await loadModules();
	const src = fs.readFileSync(path.join(__dirname, 'carts/game-fixes-regression.p8'), 'utf8');
	const compiled = mods.compile(src);
	assert.ok(compiled.nodes > 100);
	// JS reference VM does not implement coroutines; stub cocreate/coresume check out and run the rest.
	const noCo = src.replace(/local cr = cocreate[\s\S]*?ok\("co_deep_yield"[^\n]*\n/, '');
	const m = mods.machine(mods.load(mods.compile(noCo).text));
	m.frame(0);
	assert.equal(m.error, null, `Cart error: ${m.error}`);
	assert.ok(m.out.includes('game-fixes-regression passed=30 failed=0'), `Unexpected output:\n${m.out.join('\n')}`);
});

test('p8sciiToUtf8 stops at NUL outside strings and parser strips legacy EOF end\\0 artifact', async () => {
	const mods = await loadModules();
	// Raw code ending with NUL padding bytes (like PICO-8 .p8.png carts such as Nanoman)
	const raw = 'local x = 1\nlocal function f()\n return x + 2\nend\x00\x00garbage()';
	const lua = mods.p8sciiToUtf8(Uint8Array.from(raw, (c) => c.charCodeAt(0)));
	assert.equal(lua, 'local x = 1\nlocal function f()\n return x + 2\nend');
	assert.deepEqual(runCart(mods, lua + '\nprinth(f())').out, ['3']);

	// Already-extracted legacy .p8 file containing literal `end\0` at EOF
	const legacy = 'local function g() return 42 end\\0\n';
	assert.deepEqual(runCart(mods, 'printh(1)\n' + legacy).out, ['1']);
	// Exact Nanoman pattern: `function _draw() ... end\0` right at EOF
	const nanomanLike = 'local v = 0\nfunction _init() v = 7 end\nfunction _draw() printh(v) end\\0';
	assert.deepEqual(runCart(mods, nanomanLike).out, ['7']);
});

test('JS VM ipairs(nil) returns empty iterator and non-table throws, plus deep tail calls', async () => {
	const mods = await loadModules();
	const lua = [
		'local n = 0',
		'for k, v in ipairs(nil) do n += 1 end',
		'local function down(k, acc) if k == 0 then return acc end return down(k - 1, acc + 1) end',
		'printh(n .. "," .. down(2000, 0))',
	].join('\n');
	assert.deepEqual(runCart(mods, lua).out, ['0,2000']);

	const badText = 'pico-8 cartridge // http://www.pico-8.com\nversion 42\n__lua__\nfor k, v in ipairs(123) do end\n';
	const m = mods.machine(mods.load(mods.compile(badText).text));
	m.frame(0);
	assert.ok(m.error && /table expected/i.test(m.error), `Expected table error for ipairs(123), got: ${m.error}`);
});

test('compound assignment may be followed by extra expressions, as in treasure_hunt', async () => {
	const mods = await loadModules();
	const { out } = runCart(mods, 'x=5\nif (x>0) x-=1, printh("beep"), 9\ny=1 y+=2, printh("two")\nprinth(x..","..y)');
	assert.deepEqual(out, ['beep', 'two', '4,3']);
});

test('_set_fps changes the rate for the current frame, like cl_pico8.qc', async () => {
	const mods = await loadModules();
	const { out } = runCart(mods, 'printh(stat(7)) _set_fps(60) printh(stat(7)) holdframe() _mark_cpu() set_draw_slice()');
	assert.deepEqual(out, ['30', '60']);
});

test('devkit and serial flag stats are booleans, so while stat(30) ends', async () => {
	const mods = await loadModules();
	const { out } = runCart(mods, 'poke(0x5f2d,1)\nn=0 while stat(30) do n+=1 end\nprinth(tostr(stat(30))..","..tostr(stat(28,4))..","..tostr(stat(120))..",["..stat(31).."],"..n)');
	assert.deepEqual(out, ['false,false,false,[],0']);
});

test('0x5f56/0x5f57 move the map into upper RAM for a 256-wide big map', async () => {
	const mods = await loadModules();
	const { out } = runCart(mods, [
		'mset(1,1,5)',
		'poke(0x5f56,0x80,0)',
		'mset(200,100,7)',
		'printh(mget(200,100)..","..@(0x8000+100*256+200)..","..mget(1,1)..","..mget(256,0)..","..@0x5f56..","..@0x5f57)',
		'poke(0x5f56,0x20,128)',
		'printh(mget(1,1)..","..mget(200,100))',
	].join('\n'));
	assert.deepEqual(out, ['7,7,0,0,128,0', '5,0']);
});

test('unpack of a non-table is a cart error, as in cl_pico8.qc, not an interpreter crash', async () => {
	const mods = await loadModules();
	for (const arg of ['nil', '5', '"abc"']) {
		const text = `pico-8 cartridge // http://www.pico-8.com\nversion 42\n__lua__\nunpack(${arg})\n`;
		const m = mods.machine(mods.load(mods.compile(text).text));
		m.frame(0);
		assert.equal(m.error, 'bad argument to unpack', `unpack(${arg})`);
	}
	const { out } = runCart(mods, 'a,b,c=unpack({1,2,3}) printh(a..b..c) printh(select("#",unpack({},1,2)))');
	assert.deepEqual(out, ['123', '2']);
});
