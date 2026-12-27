// Screenshots of every state the plan asks for, from the real web build in
// Chromium at phone landscape size, played through the simulated gamepad:
// idle, aiming, each charge stage, the stage 3 beam, venting, overheat, a
// severed limb, plus the title and the menus.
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
	console.log(name.padEnd(16), `${s.mode} ${s.cannon} stage ${s.stage} heat ${s.heat} robots ${s.robots} limbs ${s.limbs} draws ${s.draws} tris ${s.tris}`);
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

(async () => {
	let errors = [];

	// the title, then one fight against a robot that stands still
	let g = await play('dummy=9&still=1&god=1');
	await g.wait(1200);
	await shot(g, '01_title');
	await start(g);
	await shot(g, '02_idle');
	await g.pad({ buttons: { [B.l2]: 1 } });
	await g.wait(1500);
	await shot(g, '03_aiming');
	await g.pad({ buttons: { [B.l2]: 1, [B.r2]: 1 } });
	await until(g, 'stage 1', (s) => s.stage === 1);
	await g.wait(150);
	await shot(g, '04_stage1');
	await until(g, 'stage 2', (s) => s.stage === 2);
	await g.wait(150);
	await shot(g, '05_stage2');
	await until(g, 'stage 3', (s) => s.stage === 3);
	await g.wait(400);
	await shot(g, '06_stage3');
	await g.pad({ buttons: { [B.l2]: 1 } });
	await until(g, 'the beam', (s) => s.cannon === 'BEAM');
	await g.wait(500);
	await shot(g, '07_rail_beam');
	await until(g, 'the beam to end', (s) => s.cannon === 'IDLE');
	await g.pad({});
	await g.wait(1200);
	await shot(g, '08_hot');
	// vent: hold X, and tap R2 when the heat is inside the bright band
	await g.pad({ buttons: { [B.x]: 1 } });
	await until(g, 'venting', (s) => s.cannon === 'VENTING');
	await g.wait(900);
	await shot(g, '09_venting');
	await g.pad({});
	await g.wait(600);
	// overheat: a rail fired on top of what is left
	await g.pad({ buttons: { [B.r2]: 1 } });
	await until(g, 'stage 3 again', (s) => s.stage === 3 && s.cannon === 'CHARGING');
	await g.pad({});
	await until(g, 'overheat', (s) => s.cannon === 'OVERHEAT');
	await g.wait(900);
	await shot(g, '12_overheat');
	// the pause menu and its tuning page
	await g.pad({ buttons: { [B.start]: 1 } });
	await until(g, 'the pause menu', (s) => s.page === 'PAUSE');
	await g.pad({});
	await g.wait(500);
	await shot(g, '13_pause');
	for (let i = 0; i < 2; i++) {
		await g.pad({ buttons: { [B.down]: 1 } });
		await g.wait(350);
		await g.pad({});
		await g.wait(350);
	}
	await g.pad({ buttons: { [B.a]: 1 } });
	await until(g, 'the tuning page', (s) => s.page === 'TUNING');
	await g.pad({});
	await g.wait(500);
	await g.pad({ buttons: { [B.right]: 1 } });
	await g.wait(350);
	await g.pad({});
	await g.wait(400);
	await shot(g, '14_tuning');
	errors = errors.concat(await g.close());

	// the vent, slowed down so the bright band can be photographed: hold X,
	// then tap R2 while the heat is inside the band
	g = await play('nowaves=1&heat=64&set=vent_rate:5');
	await start(g);
	await g.pad({ buttons: { [B.x]: 1 } });
	await until(g, 'the band', (s) => s.cannon === 'VENTING' && s.heat <= 39.0);
	await shot(g, '10_vent_band');
	await g.pad({ buttons: { [B.x]: 1, [B.r2]: 1 } });
	await until(g, 'the perfect vent', (s) => s.vents >= 1);
	await g.wait(300);
	await shot(g, '11_vent_perfect');
	errors = errors.concat(await g.close());

	// a lance through a limb
	g = await play('dummy=8&still=1&god=1');
	await start(g);
	await g.pad({ buttons: { [B.l2]: 1, [B.r2]: 1 } });
	await until(g, 'stage 2', (s) => s.stage === 2);
	await g.wait(200);
	await g.pad({ buttons: { [B.l2]: 1 } });
	await until(g, 'the limb to come off', (s) => s.limbs >= 1);
	await g.wait(350);
	await shot(g, '15_severed_limb');
	await g.wait(2500);
	await shot(g, '16_one_arm_less');
	errors = errors.concat(await g.close());

	// two robots walking in to strike
	g = await play('dummy=6,9&god=1');
	await start(g);
	await g.wait(4500);
	await shot(g, '17_robots_close');
	await g.wait(2500);
	await shot(g, '18_slam');
	errors = errors.concat(await g.close());

	console.log(errors.length ? 'ERRORS:\n' + errors.slice(0, 20).join('\n') : 'no console errors');
})().catch((e) => {
	console.error('FAILED', e.message);
	process.exit(1);
});
