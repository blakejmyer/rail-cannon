// The controller screen: no pad, a standard pad with things held, and an
// unknown pad that needs the setup screen.
const { open, B } = require('./lib');

(async () => {
	let g = await open({});
	await g.shot('pad_0_cover.png');
	await g.tap();
	await g.wait(400);
	await g.shot('pad_1_none.png');
	await g.connect();
	await g.pad({ lx: -0.8, ly: -0.6, rx: 0.7, ry: 0.2, buttons: { [B.r2]: 0.6, [B.a]: 1, [B.up]: 1, [B.start]: 1 } });
	await g.wait(400);
	await g.shot('pad_2_standard.png');
	let errors = await g.close();
	g = await open({ standard: false, params: 'nocover=1' });
	await g.connect();
	await g.pad({ buttons: { 3: 1 } });
	await g.wait(300);
	await g.pad({});
	await g.wait(900);
	await g.shot('pad_3_setup.png');
	errors = errors.concat(await g.close());
	console.log(errors.length ? 'ERRORS:\n' + errors.join('\n') : 'no console errors');
})();
