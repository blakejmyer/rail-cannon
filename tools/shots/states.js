// Screenshots of the states of the Heavy Rail gunplay, from the real web
// build in Chromium at phone landscape size, played through the simulated
// gamepad: free, ready, a shot, the cycle, a shield cracked and broken,
// precision, the other shoulder, a reload, empty, blocked by cover, the
// debug overlay, and the menus.
//
//   node tools/shots/states.js [scale]      pictures go to build/shots
const { open, B } = require('./lib');

const SCALE = Number(process.argv[2] || 2);
const state = (g) => g.eval(() => window.rc.state || {});

async function until(g, what, test, ms = 40000) {
	const t0 = Date.now();
	for (;;) {
		const s = await state(g);
		if (test(s)) return s;
		if (Date.now() - t0 > ms) throw new Error('timed out waiting for ' + what + ': ' + JSON.stringify(s));
		await g.wait(50);
	}
}

async function shot(g, name) {
	const s = await state(g);
	await g.shot(name + '.png');
	console.log(name.padEnd(20), `${s.mode} ${s.view} ${s.cannon} rounds ${s.mag}+${s.reserve} lane ${s.lane} shots ${s.shots} kills ${s.kills} shields ${s.shields} draws ${s.draws} tris ${s.tris}`);
}

async function play(params) {
	const g = await open({ params: 'nocover=1&lines=448&' + params, scale: SCALE });
	await until(g, 'the title', (s) => s.mode === 'TITLE');
	await g.connect();
	await g.wait(400);
	return g;
}

async function start(g) {
	await g.pad({ buttons: { [B.a]: 1 } });
	await until(g, 'the fight', (s) => s.mode === 'PLAY');
	await g.pad({});
	await until(g, 'her to settle', (s) => s.time > 1.0);
}

// One press of the trigger with these other buttons held, then let go.
async function fire(g, held = { [B.l2]: 1 }) {
	const before = (await state(g)).shots;
	await g.pad({ buttons: { ...held, [B.r2]: 1 } });
	await g.wait(120);
	await g.pad({ buttons: held });
	return before;
}

async function press(g, button, held = {}) {
	await g.pad({ buttons: { ...held, [button]: 1 } });
	await g.wait(300);
	await g.pad({ buttons: held });
	await g.wait(350);
}

(async () => {
	let errors = [];
	const aim = { [B.l2]: 1 };

	// the title, then a shield carrier that stands still
	let g = await play('dummy=9&calm=1&god=1&carrier=1&off=0.58');
	await g.wait(1200);
	await shot(g, '01_title');
	await start(g);
	await shot(g, '02_free');
	await g.pad({ buttons: aim });
	await until(g, 'the cannon up', (s) => s.view === 'SHOULDER');
	await g.wait(900);
	await shot(g, '03_ready');
	let n = await fire(g);
	await until(g, 'the shot', (s) => s.shots === n + 1);
	await shot(g, '04_shot');
	await g.wait(330);
	await shot(g, '05_cycling');
	await until(g, 'the next round', (s) => s.cannon === 'IDLE');
	await g.wait(250);
	await shot(g, '06_shield_cracked');
	for (let i = 0; i < 2; i++) {
		n = await fire(g);
		await until(g, 'the shot', (s) => s.shots === n + 1);
		await until(g, 'the next round', (s) => s.cannon === 'IDLE');
		await g.wait(250);
	}
	await until(g, 'the shield to break', (s) => s.shields === 1);
	await shot(g, '07_shield_broken');
	// precision, and its quieter reticle
	await press(g, B.r1, aim);
	await until(g, 'precision', (s) => s.view === 'PRECISION');
	await g.wait(500);
	await shot(g, '08_precision');
	n = await fire(g);
	await until(g, 'the carrier disabled', (s) => s.kills === 1);
	await g.wait(300);
	await shot(g, '09_disabled');
	// the magazine is empty: the reload starts itself after the cycle
	await until(g, 'the reload', (s) => s.cannon === 'RELOADING');
	await press(g, B.r1, aim);
	await g.wait(250);
	await shot(g, '10_reloading');
	await until(g, 'the reload to finish', (s) => s.cannon === 'IDLE' && s.mag === 4);
	await press(g, B.r3, aim);
	await g.wait(500);
	await shot(g, '11_left_shoulder');
	await press(g, B.r3, aim);
	// the pause menu, options and tuning
	await press(g, B.start);
	await until(g, 'the pause menu', (s) => s.page === 'PAUSE');
	await shot(g, '12_pause');
	for (let i = 0; i < 3; i++) await press(g, B.down);
	await press(g, B.a);
	await until(g, 'the options', (s) => s.page === 'OPTIONS');
	for (let i = 0; i < 5; i++) await press(g, B.down);
	await press(g, B.a);
	await shot(g, '13_options');
	await press(g, B.b);
	await press(g, B.up);
	await press(g, B.a);
	await until(g, 'the tuning page', (s) => s.page === 'TUNING');
	await press(g, B.right);
	await shot(g, '14_tuning');
	await press(g, B.left);
	await press(g, B.start);
	await until(g, 'the fight again', (s) => s.mode === 'PLAY');
	// the debug overlay, switched on in the options just now
	await g.pad({ buttons: aim });
	await g.wait(900);
	n = await fire(g);
	await until(g, 'the shot', (s) => s.shots === n + 1);
	await g.wait(500);
	await shot(g, '15_debug_overlay');
	errors = errors.concat(await g.close());

	// the last round with nothing spare
	g = await play('dummy=9&calm=1&god=1&off=0.58&mag=1,0');
	await start(g);
	await g.pad({ buttons: aim });
	await g.wait(900);
	n = await fire(g);
	await until(g, 'empty', (s) => s.cannon === 'EMPTY');
	await g.wait(900);
	await shot(g, '16_empty');
	errors = errors.concat(await g.close());

	// the barrel pushed into a tank: blocked, and a press spends nothing
	g = await play('nowaves=1&god=1&at=5.0,5.35,0');
	await start(g);
	await g.pad({ buttons: aim });
	await g.wait(900);
	n = await fire(g);
	await g.wait(150);
	await shot(g, '17_blocked');
	const s = await state(g);
	if (s.shots !== n || s.mag !== 4) throw new Error('a blocked press fired or spent a round: ' + JSON.stringify(s));
	errors = errors.concat(await g.close());

	// two carriers free to act: one winds up its shot
	g = await play('dummy=10,13&god=1&carrier=1');
	await start(g);
	await g.pad({ buttons: aim });
	await g.wait(2600);
	await shot(g, '18_carrier_aiming');
	await g.wait(1500);
	await shot(g, '19_bolt');
	errors = errors.concat(await g.close());

	console.log(errors.length ? 'ERRORS:\n' + errors.slice(0, 20).join('\n') : 'no console errors');
})().catch((e) => {
	console.error('FAILED', e.message);
	process.exit(1);
});
