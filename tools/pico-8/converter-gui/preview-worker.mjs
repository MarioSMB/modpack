// Runs a cart in the reference PICO-8 interpreter (tools/pico-8/pico-8.mjs) for the converter's
// test-run preview. It lives in a worker thread so a cart stuck in a loop can be terminated.
// Each frame comes back as 16384 palette indexes (0..31 into PALETTE), base64-encoded.
import { parentPort, workerData } from 'node:worker_threads';
import { compile } from '../pico-8.js';
import { load, machine, keysOf } from '../pico-8.mjs';

const { text, frames, keys } = workerData;
const t0 = Date.now();
try {
	const prog = load(compile(text, { resolveInclude: () => '' }).text);
	const pc = machine(prog, { seed: 1 });
	const ks = keysOf(keys);
	const out = [];
	const shot = Buffer.alloc(16384);
	for (let k = 0; k < frames; k++) {
		pc.frame(ks[Math.min(k, ks.length - 1)]);
		const spal = pc.spal();
		for (let i = 0; i < 16384; i++) shot[i] = spal[pc.scr[i]] & 31;
		out.push(shot.toString('base64'));
		if (pc.error) break;
	}
	parentPort.postMessage({ frames: out, error: pc.error, log: pc.out.slice(-200), ms: Date.now() - t0, frameCount: pc.frameNo });
} catch (e) {
	parentPort.postMessage({ error: e.message || String(e) });
}
