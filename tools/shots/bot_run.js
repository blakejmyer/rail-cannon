// The test bot plays the real web build through all three waves. Reports
// what the game says about itself as it goes, and any console errors.
const { open } = require('./lib');

(async () => {
	const g = await open({ params: 'nocover=1&skip=1&bot=1&lines=448&seed=' + (process.argv[2] || '1') });
	let last = '';
	let st = {};
	const t0 = Date.now();
	while (Date.now() - t0 < 420000) {
		await g.wait(2000);
		st = await g.eval(() => window.rc.state || {});
		const line = `wave ${st.wave + 1} robots ${st.robots} kills ${st.kills} shots ${st.shots} hp ${st.hp} ${st.mode}/${st.phase}`;
		if (line !== last) console.log(Math.round((Date.now() - t0) / 1000) + 's', line, `fps ${st.fps} draws ${st.draws} tris ${st.tris}`);
		last = line;
		if (st.mode === 'CLEAR') break;
	}
	await g.wait(2500);
	await g.shot('bot_clear.png');
	const audio = await g.eval(() => window.__audio);
	console.log('sounds started:', audio.starts, JSON.stringify(audio.byLength));
	const errors = await g.close();
	console.log(st.mode === 'CLEAR' ? 'ROOM CLEARED' : 'DID NOT CLEAR');
	console.log(errors.length ? 'ERRORS:\n' + errors.slice(0, 20).join('\n') : 'no console errors');
})();
