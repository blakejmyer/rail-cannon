// A first look at the real web build: the title, then the fight with a robot
// in front of her, driven through the simulated gamepad.
const { open, B } = require('./lib');

const state = (g) => g.eval(() => JSON.stringify(window.rc.state || {}));

(async () => {
	const g = await open({ params: 'dummy=8&still=1&lines=448' });
	await g.tap();
	await g.wait(1500);
	await g.shot('look_0_title.png');
	console.log('title', await state(g));
	await g.connect();
	await g.pad({ buttons: { [B.a]: 1 } });
	await g.wait(300);
	await g.pad({});
	await g.wait(2500);
	await g.shot('look_1_idle.png');
	console.log('idle', await state(g));
	await g.pad({ buttons: { [B.l2]: 1, [B.r2]: 1 } });
	await g.wait(2500);
	await g.shot('look_2_charge.png');
	console.log('charge', await state(g));
	await g.pad({ buttons: { [B.l2]: 1 } });
	await g.wait(250);
	await g.shot('look_3_fire.png');
	console.log('fire', await state(g));
	const errors = await g.close();
	console.log(errors.length ? 'ERRORS:\n' + errors.slice(0, 20).join('\n') : 'no console errors');
})();
