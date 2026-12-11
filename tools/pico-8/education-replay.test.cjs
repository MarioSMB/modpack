const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { createHash } = require('node:crypto');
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
