#!/usr/bin/env node
// PICO-8 Cart Converter: a standalone GUI for turning .p8.png image cartridges into the plain-text
// .p8 files the SMB Game Boy loads. It runs a small web server on 127.0.0.1 and opens it as an app
// window (Edge or Chrome in --app mode, falling back to the default browser).
//
// usage: node tools/pico-8/converter-gui/server.mjs [--port N] [--browser] [--no-open] [--keep-alive]
//   --port N       listen on port N instead of a random free port
//   --browser      open a normal browser tab instead of an app window
//   --no-open      only print the address
//   --keep-alive   keep the server running after the app window is closed
//
// No dependencies beyond Node.js 20+. Conversion uses the same extractor as
// `node tools/pico-8/pico-8.mjs extract` and `build.sh -a`, so the output is byte-identical.

import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { Worker } from 'node:worker_threads';
import { analyzeCart, cleanFileName, listLibrary, requireAbsoluteDir, saveCarts } from './convert-lib.mjs';
import { PALETTE } from '../pico-8.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const UI_DIR = path.join(HERE, 'ui');
const REPO_ROOT = path.resolve(HERE, '..', '..', '..');
const REPO_CARTS = path.join(REPO_ROOT, 'assets', 'gameboy', 'data', 'p8');
const MAX_UPLOAD = 8 * 1024 * 1024;
const PREVIEW_TIMEOUT_MS = 20000;

// ---------------------------------------------------------------- arguments

const argv = process.argv.slice(2);
const flag = (name) => argv.includes(name);
const opt = (name, dflt) => { const i = argv.indexOf(name); return i >= 0 && argv[i + 1] ? argv[i + 1] : dflt; };
if (flag('--help') || flag('-h')) {
	console.log(fs.readFileSync(fileURLToPath(import.meta.url), 'utf8').split('\n').slice(1, 12).map((l) => l.replace(/^\/\/ ?/, '')).join('\n'));
	process.exit(0);
}
const PORT = Number(opt('--port', 0)) || 0;
const TOKEN = crypto.randomBytes(18).toString('hex');

// ---------------------------------------------------------------- cart analysis

const store = new Map(); // id -> { name, kind, bytes (Buffer of .p8 output), meta }

// Converts one upload and keeps the .p8 output in memory until it is saved or forgotten.
export function analyze(inputName, buf) {
	const id = crypto.randomBytes(8).toString('hex');
	const { result, text } = analyzeCart(inputName, buf);
	if (text != null) store.set(id, { name: result.name, kind: result.kind, bytes: Buffer.from(text, 'utf8'), meta: result.meta });
	return { id, ...result };
}


// ---------------------------------------------------------------- destination helpers

function xonoticUserDir() {
	const home = os.homedir();
	if (process.platform === 'win32') return path.join(home, 'Saved Games', 'xonotic');
	if (process.platform === 'darwin') return path.join(home, 'Library', 'Application Support', 'xonotic');
	return path.join(home, '.xonotic');
}

function presets() {
	const user = path.join(xonoticUserDir(), 'data', 'p8');
	const list = [
		{ id: 'user', label: 'Xonotic user folder', hint: 'Playable right away (data/p8 in your Xonotic user directory)', path: user },
	];
	if (fs.existsSync(path.join(REPO_ROOT, 'assets', 'gameboy'))) {
		list.push({ id: 'repo', label: 'Mod source', hint: 'Bundled into zzz-gameboy-pico8.pk3 by the next ./build.sh -a', path: REPO_CARTS });
	}
	return list.map((p) => ({ ...p, exists: fs.existsSync(p.path) }));
}


// ---------------------------------------------------------------- native folder picker / open folder

function run(cmd, args, { env, input } = {}) {
	return new Promise((resolve) => {
		let out = '', err = '';
		let child;
		try { child = spawn(cmd, args, { env: { ...process.env, ...env }, windowsHide: true }); }
		catch (e) { resolve({ code: -1, out, err: e.message }); return; }
		child.stdout.on('data', (d) => { out += d; });
		child.stderr.on('data', (d) => { err += d; });
		child.on('error', (e) => resolve({ code: -1, out, err: e.message }));
		child.on('close', (code) => resolve({ code, out, err }));
		if (input) child.stdin.end(input); else child.stdin.end();
	});
}

function findOnPath(exe) {
	const dirs = (process.env.PATH || '').split(path.delimiter);
	const exts = process.platform === 'win32' ? ['.exe', '.cmd', ''] : [''];
	for (const d of dirs) for (const e of exts) { const p = path.join(d, exe + e); if (d && fs.existsSync(p)) return p; }
	return null;
}

const WIN_PICKER = `
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$d = New-Object System.Windows.Forms.FolderBrowserDialog
$d.Description = 'Choose the folder to save .p8 cartridges into'
try { $d.UseDescriptionForTitle = $true } catch {}
$d.ShowNewFolderButton = $true
if ($env:P8_INITIAL -and (Test-Path -LiteralPath $env:P8_INITIAL)) { $d.SelectedPath = $env:P8_INITIAL }
$owner = New-Object System.Windows.Forms.Form
$owner.TopMost = $true; $owner.ShowInTaskbar = $false; $owner.Opacity = 0
$owner.StartPosition = 'CenterScreen'; $owner.Show(); $owner.Activate()
if ($d.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) { [Console]::Out.Write($d.SelectedPath) }
$owner.Close()
`;

function pickerCommand() {
	if (process.platform === 'win32') {
		const shell = findOnPath('pwsh') || findOnPath('powershell');
		return shell ? { kind: 'win', shell } : null;
	}
	if (process.platform === 'darwin') return { kind: 'mac' };
	if (findOnPath('zenity')) return { kind: 'zenity' };
	if (findOnPath('kdialog')) return { kind: 'kdialog' };
	return null;
}

async function pickFolder(initial) {
	const p = pickerCommand();
	if (!p) throw new Error('No native folder picker is available on this system; type the path instead.');
	const init = initial && fs.existsSync(initial) ? initial : os.homedir();
	let r;
	if (p.kind === 'win') {
		r = await run(p.shell, ['-NoProfile', '-NonInteractive', '-STA', '-ExecutionPolicy', 'Bypass', '-Command', '-'], { env: { P8_INITIAL: init }, input: WIN_PICKER });
	} else if (p.kind === 'mac') {
		r = await run('osascript', ['-e', 'on run argv', '-e', 'POSIX path of (choose folder with prompt "Choose the folder to save .p8 cartridges into" default location (POSIX file (item 1 of argv)))', '-e', 'end run', init]);
	} else if (p.kind === 'zenity') {
		r = await run('zenity', ['--file-selection', '--directory', '--title=Choose the folder to save .p8 cartridges into', `--filename=${init.replace(/\/?$/, '/')}`]);
	} else {
		r = await run('kdialog', ['--getexistingdirectory', init, '--title', 'Choose the folder to save .p8 cartridges into']);
	}
	const chosen = r.out.trim().replace(/[\\/]$/, '') || null;
	return { path: chosen && path.resolve(chosen) };
}

function openFolder(dir) {
	const target = requireAbsoluteDir(dir);
	if (!fs.existsSync(target)) throw new Error('That folder does not exist yet. Save a cart into it first.');
	const [cmd, args] = process.platform === 'win32' ? ['explorer.exe', [target]] : process.platform === 'darwin' ? ['open', [target]] : ['xdg-open', [target]];
	spawn(cmd, args, { detached: true, stdio: 'ignore', windowsHide: false }).unref();
}

// ---------------------------------------------------------------- preview (runs the cart in a worker)

function preview(id, frames, keys) {
	const entry = store.get(id);
	if (!entry) return Promise.reject(new Error('This cart is no longer loaded; drop it again.'));
	return new Promise((resolve, reject) => {
		const worker = new Worker(new URL('./preview-worker.mjs', import.meta.url), {
			workerData: { text: entry.bytes.toString('utf8'), frames, keys },
			resourceLimits: { maxOldGenerationSizeMb: 512 },
		});
		const timer = setTimeout(() => { worker.terminate(); reject(new Error(`The cart was still running after ${PREVIEW_TIMEOUT_MS / 1000} seconds, so the preview was stopped.`)); }, PREVIEW_TIMEOUT_MS);
		worker.once('message', (m) => { clearTimeout(timer); worker.terminate(); m.error && !m.frames ? reject(new Error(m.error)) : resolve(m); });
		worker.once('error', (e) => { clearTimeout(timer); reject(e); });
	});
}

// ---------------------------------------------------------------- HTTP

const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png', '.ico': 'image/x-icon' };

function send(res, code, body, type = 'application/json; charset=utf-8', extra = {}) {
	const data = typeof body === 'string' || Buffer.isBuffer(body) ? body : JSON.stringify(body);
	res.writeHead(code, { 'Content-Type': type, 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', ...extra });
	res.end(data);
}

function readBody(req, limit = MAX_UPLOAD) {
	return new Promise((resolve, reject) => {
		const chunks = []; let size = 0;
		req.on('data', (c) => { size += c.length; if (size > limit) { reject(new Error('File too large (cartridges are well under 1 MB).')); req.destroy(); } else chunks.push(c); });
		req.on('end', () => resolve(Buffer.concat(chunks)));
		req.on('error', reject);
	});
}

async function readJson(req) {
	const b = await readBody(req, 4 * 1024 * 1024);
	try { return JSON.parse(b.toString('utf8') || '{}'); } catch { throw new Error('Bad request body.'); }
}

let boundPort = 0;
let lastSeen = Date.now();

const server = http.createServer(async (req, res) => {
	// Only answer for our own address (blocks DNS-rebinding pages from talking to us).
	const host = String(req.headers.host || '');
	if (host !== `127.0.0.1:${boundPort}` && host !== `localhost:${boundPort}`) return send(res, 403, { error: 'Forbidden host' });
	const url = new URL(req.url, `http://${host}`);
	try {
		if (!url.pathname.startsWith('/api/')) {
			if (req.method !== 'GET') return send(res, 405, { error: 'Method not allowed' });
			const rel = url.pathname === '/' ? 'index.html' : url.pathname.slice(1);
			const file = path.join(UI_DIR, path.normalize(rel));
			if (!file.startsWith(UI_DIR) || !fs.existsSync(file) || !fs.statSync(file).isFile()) return send(res, 404, 'Not found', 'text/plain');
			return send(res, 200, fs.readFileSync(file), MIME[path.extname(file)] || 'application/octet-stream', {
				'Content-Security-Policy': "default-src 'self'; img-src 'self' blob: data:; style-src 'self' 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'",
			});
		}
		// Every API call carries the per-launch token, so other web pages cannot drive the tool.
		if (req.headers['x-p8-token'] !== TOKEN) return send(res, 401, { error: 'Missing or wrong session token. Reopen the converter from its launcher.' });
		lastSeen = Date.now();
		const route = `${req.method} ${url.pathname}`;
		switch (route) {
			case 'GET /api/ping':
				return send(res, 200, { ok: true });
			case 'GET /api/config':
				return send(res, 200, {
					presets: presets(), platform: process.platform, picker: !!pickerCommand(), repoRoot: REPO_ROOT,
					palette: PALETTE, version: 1,
				});
			case 'POST /api/convert': {
				const name = url.searchParams.get('name') || 'cart.p8.png';
				const buf = await readBody(req);
				return send(res, 200, analyze(name, buf));
			}
			case 'GET /api/cart': {
				const e = store.get(url.searchParams.get('id'));
				if (!e) return send(res, 404, { error: 'Cart not loaded' });
				const dl = url.searchParams.get('download');
				return send(res, 200, e.bytes, 'text/plain; charset=utf-8', dl ? { 'Content-Disposition': `attachment; filename="${cleanFileName(dl)}"` } : {});
			}
			case 'POST /api/forget': {
				const body = await readJson(req);
				for (const id of body.ids || []) store.delete(id);
				return send(res, 200, { ok: true, loaded: store.size });
			}
			case 'POST /api/preview': {
				const body = await readJson(req);
				const frames = Math.max(1, Math.min(600, Number(body.frames) || 150));
				const r = await preview(body.id, frames, String(body.keys || '0'));
				return send(res, 200, r);
			}
			case 'POST /api/library':
				return send(res, 200, await listLibrary((await readJson(req)).dest));
			case 'POST /api/save':
				return send(res, 200, await saveCarts(await readJson(req), (id) => store.get(id)));
			case 'POST /api/pick-folder':
				return send(res, 200, await pickFolder((await readJson(req)).initial));
			case 'POST /api/open-folder':
				openFolder((await readJson(req)).dest);
				return send(res, 200, { ok: true });
			case 'POST /api/quit':
				send(res, 200, { ok: true });
				setTimeout(() => shutdown('Closed from the app.'), 100);
				return;
			default:
				return send(res, 404, { error: `No such API: ${route}` });
		}
	} catch (e) {
		return send(res, 400, { error: e.message || String(e) });
	}
});

// ---------------------------------------------------------------- app window

function findAppBrowser() {
	const env = process.env;
	const candidates = [];
	if (process.platform === 'win32') {
		for (const base of [env['ProgramFiles(x86)'], env.ProgramFiles, env.LOCALAPPDATA].filter(Boolean)) {
			candidates.push(path.join(base, 'Microsoft', 'Edge', 'Application', 'msedge.exe'));
			candidates.push(path.join(base, 'Google', 'Chrome', 'Application', 'chrome.exe'));
			candidates.push(path.join(base, 'BraveSoftware', 'Brave-Browser', 'Application', 'brave.exe'));
		}
	} else if (process.platform === 'darwin') {
		candidates.push('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge', '/Applications/Chromium.app/Contents/MacOS/Chromium', '/Applications/Brave Browser.app/Contents/MacOS/Brave Browser');
	} else {
		for (const n of ['google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser', 'microsoft-edge', 'brave-browser']) { const p = findOnPath(n); if (p) candidates.push(p); }
	}
	return candidates.find((p) => fs.existsSync(p)) || null;
}

function openDefaultBrowser(url) {
	const [cmd, args] = process.platform === 'win32' ? ['rundll32', ['url.dll,FileProtocolHandler', url]] : process.platform === 'darwin' ? ['open', [url]] : ['xdg-open', [url]];
	try { spawn(cmd, args, { detached: true, stdio: 'ignore' }).unref(); return true; } catch { return false; }
}

function openApp(url) {
	const exe = !flag('--browser') && findAppBrowser();
	if (exe) {
		// A dedicated profile makes the window its own process, so closing it ends the converter.
		const profile = path.join(os.tmpdir(), 'smb-p8-converter-profile');
		const child = appWindow = spawn(exe, [`--app=${url}`, `--user-data-dir=${profile}`, '--no-first-run', '--no-default-browser-check', '--disable-features=Translate', '--window-size=1280,900'], { stdio: 'ignore' });
		child.on('error', () => { console.log('Could not start the app window; opening your default browser instead.'); openDefaultBrowser(url); });
		child.on('exit', () => { appWindow = null; if (!flag('--keep-alive')) shutdown('The converter window was closed.'); });
		return 'app';
	}
	return openDefaultBrowser(url) ? 'browser' : null;
}

let appWindow = null;
let stopping = false;
function shutdown(reason) {
	if (stopping) return;
	stopping = true;
	if (reason) console.log(reason);
	if (appWindow) { try { appWindow.kill(); } catch {} }
	server.close();
	setTimeout(() => process.exit(0), 50).unref();
}

process.on('SIGINT', () => shutdown('Stopped.'));

server.listen(PORT, '127.0.0.1', () => {
	boundPort = server.address().port;
	const url = `http://127.0.0.1:${boundPort}/#t=${TOKEN}`;
	console.log('PICO-8 Cart Converter is running.');
	console.log(`  Open: ${url}`);
	console.log('  Close the converter window (or press Ctrl+C here) to stop it.');
	if (!flag('--no-open')) {
		const how = openApp(url);
		if (!how) console.log('  Could not open a browser automatically; open the address above.');
		// In a normal browser tab we cannot see the tab close, so stop after 30 idle minutes instead.
		if (how === 'browser' && !flag('--keep-alive')) {
			setInterval(() => { if (Date.now() - lastSeen > 30 * 60 * 1000) shutdown('No activity for 30 minutes; stopping.'); }, 60 * 1000).unref();
		}
	}
});
