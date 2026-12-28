// Drives the real web build in headless Chromium at phone landscape size,
// with a simulated standard gamepad standing in for the Backbone.
//
//   const { open } = require('./lib');
//   const g = await open({ params: 'nocover=1' });
//   await g.pad({ buttons: { 7: 1 } });     // hold R2
//   await g.shot('charging.png');
//   await g.close();                        // returns the console errors seen
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const ROOT = path.resolve(__dirname, '..', '..');
const WEB = path.join(ROOT, 'build', 'web');
const OUT = path.join(ROOT, 'build', 'shots');
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.pck': 'application/octet-stream',
	'.png': 'image/png', '.json': 'application/json', '.ttf': 'font/ttf' };

function serve() {
	return new Promise((resolve) => {
		const server = http.createServer((req, res) => {
			let p = decodeURIComponent(req.url.split('?')[0]);
			if (p === '/') p = '/index.html';
			const file = path.join(WEB, p);
			if (!file.startsWith(WEB) || !fs.existsSync(file)) {
				res.writeHead(404);
				res.end();
				return;
			}
			res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream' });
			fs.createReadStream(file).pipe(res);
		});
		server.listen(0, '127.0.0.1', () => resolve(server));
	});
}

// Standard-layout button numbers, as the browser reports them.
const B = { a: 0, b: 1, x: 2, y: 3, l1: 4, r1: 5, l2: 6, r2: 7, back: 8, start: 9, l3: 10, r3: 11, up: 12, down: 13, left: 14, right: 15 };

async function open(opts = {}) {
	fs.mkdirSync(OUT, { recursive: true });
	const server = await serve();
	const port = server.address().port;
	const browser = await chromium.launch({
		args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--enable-webgl',
			'--autoplay-policy=no-user-gesture-required', '--mute-audio'],
	});
	const context = await browser.newContext({
		viewport: opts.viewport || { width: 844, height: 390 },
		deviceScaleFactor: opts.scale || 1,
		hasTouch: true,
		isMobile: false,
	});
	const page = await context.newPage();
	const errors = [];
	const logs = [];
	page.on('console', (m) => {
		const t = m.text();
		logs.push(t);
		if (m.type() === 'error' || /SCRIPT ERROR|ERROR:|USER ERROR|shader/i.test(t)) errors.push(t);
	});
	page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
	await page.addInitScript((standard) => {
		// count the sounds the game starts, by length, so a test can tell which played
		window.__audio = { starts: 0, byLength: {} };
		if (window.AudioBufferSourceNode) {
			const start = AudioBufferSourceNode.prototype.start;
			AudioBufferSourceNode.prototype.start = function (...args) {
				window.__audio.starts++;
				const d = this.buffer ? this.buffer.duration.toFixed(2) : '?';
				window.__audio.byLength[d] = (window.__audio.byLength[d] || 0) + 1;
				return start.apply(this, args);
			};
		}
		window.__pad = { axes: [0, 0, 0, 0], buttons: new Array(17).fill(0), on: false };
		const fake = () => ({
			id: standard ? 'Backbone One (STANDARD GAMEPAD)' : 'Mystery Pad (Vendor: 1234 Product: abcd)',
			index: 0, connected: true, mapping: standard ? 'standard' : '', timestamp: performance.now(),
			axes: window.__pad.axes.slice(),
			buttons: window.__pad.buttons.map((v) => ({ pressed: v > 0.5, touched: v > 0, value: v })),
		});
		navigator.getGamepads = () => (window.__pad.on ? [fake(), null, null, null] : [null, null, null, null]);
		window.__connectPad = () => {
			window.__pad.on = true;
			const e = new Event('gamepadconnected');
			e.gamepad = fake();
			window.dispatchEvent(e);
		};
	}, opts.standard !== false);
	await page.goto(`http://127.0.0.1:${port}/index.html?${opts.params || ''}`);
	await page.waitForFunction(() => window.rc && window.rc.loaded, null, { timeout: 120000 });
	const g = {
		page, errors, logs, B,
		wait: (ms) => page.waitForTimeout(ms),
		tap: async () => { await page.mouse.click(400, 200); },
		connect: async () => { await page.evaluate(() => window.__connectPad()); await page.waitForTimeout(120); },
		// set sticks and buttons: { lx, ly, rx, ry, buttons: { 7: 1 } }; unspecified buttons are released
		pad: async (s = {}) => {
			await page.evaluate((st) => {
				const p = window.__pad;
				p.axes = [st.lx || 0, st.ly || 0, st.rx || 0, st.ry || 0];
				p.buttons = new Array(17).fill(0);
				for (const k in (st.buttons || {})) p.buttons[k] = st.buttons[k];
			}, s);
		},
		shot: async (name) => {
			const file = path.join(OUT, name);
			await page.screenshot({ path: file });
			return file;
		},
		eval: (fn, arg) => page.evaluate(fn, arg),
		close: async () => {
			await browser.close();
			server.close();
			return errors;
		},
	};
	return g;
}

module.exports = { open, B, OUT };
