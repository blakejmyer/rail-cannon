class_name Sound
extends Node3D
## All the game's sound. Every sound is a short recording made by
## tools/audio/make_sounds.py, with the hall's echo already in it, because a
## browser plays these as plain samples with no effects.
##
## Two kinds: steady sounds whose loudness and pitch follow the rules every
## frame (the charge whine, the vent, the alarm, the beam) and single sounds
## set off by events (a shot, a footstep, a slam). Robots and impacts are
## played from where they are in the room, so a robot winding up behind her
## is heard behind her.
##
## Nothing is set to loop: a browser restarts a looping sample late enough to
## tick. The steady sounds are kept going in one of three ways (see KIND).

const LOOPS := ["drone", "charge_lo", "charge_mid", "charge_hi", "vent", "alarm", "beam", "servo"]
const SHOTS := [
	"clunk1", "clunk2", "clunk3", "fire1", "fire2", "fire3", "fizzle", "cancel", "tick", "warn", "vent_band", "vent_perfect",
	"vent_miss", "vent_done", "overheat", "overheat_end", "impact", "steam", "step1", "step2", "dash", "dash_cough", "hurt",
	"dead", "reflex", "swap", "robot_step", "robot_windup", "robot_slam", "robot_ram", "robot_hit", "robot_limb", "robot_dead",
	"robot_down", "robot_stagger", "robot_spawn", "ui_move", "ui_ok", "ui_back", "wave", "clear", "start",
]
## How each steady sound is kept going.
##   grain: the file swells from nothing and back; a fresh copy starts every
##          half length, so one is always rising as the last one fades
##   long:  the file outlasts any use of it, and is simply played
##   beat:  the file is one bar of a rhythm, started again as each bar ends
const KIND := {"drone": "grain", "vent": "grain", "servo": "grain", "charge_lo": "long", "charge_mid": "long", "charge_hi": "long",
	"beam": "long", "alarm": "beat"}
## How loud each is at full, as a fraction.
const LOOP_GAIN := {"drone": 0.5, "charge_lo": 0.36, "charge_mid": 0.3, "charge_hi": 0.32, "vent": 0.55, "alarm": 0.36, "beam": 0.6,
	"servo": 0.1}

var _streams := {}
var _loops := {}
var _level := {}
var _on := {}
var _next := {}
var _turn := {}
var _flat: Array[AudioStreamPlayer] = []
var _world: Array[AudioStreamPlayer3D] = []
var _flat_i := 0
var _world_i := 0
var _later: Array = []
var _duck := 0.0
var _tick_t := 0.0
var _rng := RandomNumberGenerator.new()
var _slow := 1.0
var _awake := false


func setup(_view: GameView) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# a browser has no limiter: leave room for a shot, a slam and the alarm to land together
	AudioServer.set_bus_volume_db(0, -5.0)
	for n: String in LOOPS + SHOTS:
		_streams[n] = load("res://assets/sfx/%s.wav" % n)
	for n: String in LOOPS:
		var voices: Array[AudioStreamPlayer] = []
		for i in (3 if KIND[n] == "grain" else 1):
			var p := AudioStreamPlayer.new()
			p.stream = _streams[n]
			p.volume_db = -60.0
			add_child(p)
			voices.append(p)
		_loops[n] = voices
		_level[n] = 0.0
		_on[n] = false
		_next[n] = 0.0
		_turn[n] = 0
	for i in 12:
		var p2 := AudioStreamPlayer.new()
		add_child(p2)
		_flat.append(p2)
	for i in 12:
		var p3 := AudioStreamPlayer3D.new()
		p3.unit_size = 9.0
		p3.max_distance = 80.0
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.attenuation_filter_cutoff_hz = 20500.0
		p3.panning_strength = 1.3
		p3.max_db = 0.0
		add_child(p3)
		_world.append(p3)


## Hands every sound to the browser before the fight, so the first shot does
## not wait for its sound to be prepared.
func warm_up() -> void:
	if not OS.has_feature("web"):
		return
	for n: String in _streams:
		AudioServer.register_stream_as_sample(_streams[n])


func begin() -> void:
	_later.clear()
	one("start", -4.0)


## A single sound that comes from no particular place: hers, or the menu's.
func one(n: String, db := 0.0, pitch := 1.0) -> void:
	var p := _flat[_flat_i]
	_flat_i = (_flat_i + 1) % _flat.size()
	p.stream = _streams[n]
	p.volume_db = db
	p.pitch_scale = pitch * _slow
	p.play()


## A single sound from a place in the room.
func at(n: String, pos: Vector3, db := 0.0, pitch := 1.0) -> void:
	var p := _world[_world_i]
	_world_i = (_world_i + 1) % _world.size()
	p.stream = _streams[n]
	p.position = pos
	p.volume_db = db
	p.pitch_scale = pitch * _slow
	p.play()


func _vary(amount := 0.06) -> float:
	return 1.0 + _rng.randf_range(-amount, amount)


func on_event(e: Dictionary, sim: Sim) -> void:
	match e["t"]:
		"stage":
			one("clunk%d" % int(e["n"]), -3.0)
		"cancel":
			one("cancel", -4.0)
		"fizzle":
			one("fizzle", -4.0)
		"overcharge_warn":
			one("warn", -5.0)
		"release":
			# a breath of silence before the shot
			_duck = sim.T.prefire + 0.02
		"fire":
			var s: int = e["stage"]
			one("fire%d" % s, [-5.0, -2.0, 0.0][s - 1], _vary(0.03))
		"impact":
			if e["kind"] == "water":
				at("steam", e["pos"], -2.0, _vary())
			else:
				at("impact", e["pos"], -2.0, _vary())
		"robot_hit":
			at("robot_hit", e["pos"], -2.0, _vary())
		"limb":
			at("robot_limb", e["pos"], 0.0, _vary(0.04))
		"robot_stagger":
			var r := sim.robot_by_id(e["id"])
			if r != null:
				at("robot_stagger", r.pos + Vector3(0, 1.5, 0), -2.0)
		"robot_down":
			at("robot_down", e["pos"], 0.0)
		"robot_dead":
			at("robot_dead", (e["pos"] as Vector3) + Vector3(0, 1.2, 0), 0.0, _vary(0.04))
		"robot_step":
			at("robot_step", e["pos"], -4.0, _vary(0.08))
		"windup":
			# louder when she cannot see it: this sound is the warning
			at("robot_windup", (e["pos"] as Vector3) + Vector3(0, 1.8, 0), 0.0 if e["offscreen"] else -3.0, 1.25 if e["ram"] else 1.0)
		"ram":
			at("robot_ram", e["pos"], -1.0)
		"slam":
			at("robot_slam", e["pos"], 0.0, _vary(0.04))
		"spawn":
			var r2 := sim.robot_by_id(e["id"])
			var mouth: Vector3 = sim.world.pipes[e["pipe"]]["mouth"]
			_later.append([r2.wait if r2 != null else 0.0, "robot_spawn", mouth + Vector3(0, 2.0, 0), 0.0, _vary(0.1)])
		"wave":
			one("wave", -5.0)
		"clear":
			one("clear", -3.0)
		"hurt":
			one("hurt", 0.0, _vary(0.04))
		"dead":
			one("dead", -2.0)
		"reflex":
			one("reflex", -3.0)
		"dash":
			one("dash", -2.0, _vary(0.04))
		"dash_cough":
			one("dash_cough", -5.0)
		"step":
			one("step1" if e["foot"] == 1 else "step2", -6.0 if e["heavy"] else -10.0, _vary(0.07))
		"swap":
			one("swap", -8.0)
		"vent_band":
			one("vent_band", -3.0)
		"vent_perfect":
			one("vent_perfect", 0.0)
		"vent_miss":
			one("vent_miss", -4.0)
		"vent_done":
			one("vent_done", -6.0)
		"overheat":
			one("overheat", 0.0)
		"overheat_end":
			one("overheat_end", -5.0)


## The menu's own small sounds.
func cue(kind: String) -> void:
	match kind:
		"move":
			one("ui_move", -10.0)
		"ok":
			one("ui_ok", -8.0)
		"back":
			one("ui_back", -8.0)


func _loop(n: String, want: float, pitch: float, dt: float, quick := 14.0) -> void:
	var now: float = lerpf(_level[n], want, 1.0 - exp(-dt * quick))
	if want <= 0.0 and now < 0.004:
		now = 0.0
	_level[n] = now
	var voices: Array[AudioStreamPlayer] = _loops[n]
	if now <= 0.0:
		if _on[n]:
			_on[n] = false
			for p in voices:
				p.stop()
		return
	var length: float = (_streams[n] as AudioStream).get_length()
	var db := linear_to_db(now * float(LOOP_GAIN[n]))
	pitch = maxf(pitch, 0.05)
	var kind: String = KIND[n]
	var fresh: bool = not _on[n]
	_on[n] = true
	match kind:
		"grain":
			if fresh:
				# one copy already at its height and one just starting: full strength at once
				_next[n] = length * 0.5
				_voice(n, db, pitch, length * 0.5)
				_voice(n, db, pitch, 0.0)
			else:
				_next[n] -= dt * pitch
				if _next[n] <= 0.0:
					_next[n] += length * 0.5
					_voice(n, db, pitch, 0.0)
		"beat":
			_next[n] -= dt * pitch
			if fresh or _next[n] <= 0.0:
				_next[n] = length
				_voice(n, db, pitch, 0.0)
		_:
			if fresh or not voices[0].playing:
				_voice(n, db, pitch, 0.0)
	for p in voices:
		p.volume_db = db
		p.pitch_scale = pitch


func _voice(n: String, db: float, pitch: float, from: float) -> void:
	var voices: Array[AudioStreamPlayer] = _loops[n]
	var p := voices[_turn[n] % voices.size()]
	_turn[n] += 1
	p.volume_db = db
	p.pitch_scale = pitch
	p.play(from)


## Every frame: sets the loops from the state of the cannon and the room.
## live is false on the title and in the menus.
func frame(sim: Sim, dt: float, live: bool, paused: bool) -> void:
	if not _awake:
		# nothing may sound until the start cover has been tapped
		if not G.started():
			return
		_awake = true
	_slow = lerpf(0.78, 1.0, clampf((sim.time_scale - 0.35) / 0.65, 0.0, 1.0)) if live else 1.0
	_loop("drone", 0.45 if paused else 1.0, 1.0, dt, 2.0)
	var i := 0
	while i < _later.size():
		var q: Array = _later[i]
		q[0] -= dt * (sim.time_scale if live else 0.0)
		if q[0] <= 0.0:
			at(q[1], q[2], q[3], q[4])
			_later.remove_at(i)
		else:
			i += 1
	_duck = maxf(_duck - dt, 0.0)
	var charging := live and sim.cstate == Sim.Cannon.CHARGING and _duck <= 0.0
	var quick := 60.0 if _duck > 0.0 or not live else 14.0
	if charging:
		var k := sim.charge_frac()
		var over := clampf(sim.over_t / sim.T.overcharge_hold, 0.0, 1.0) if sim.stage >= 3 else 0.0
		_loop("charge_lo", 0.45 + 0.55 * k, (0.8 + 0.55 * k + 0.15 * over) * _slow, dt)
		_loop("charge_mid", clampf(k * 2.6 - 0.15, 0.0, 1.0), (0.78 + 0.62 * k + 0.2 * over) * _slow, dt)
		_loop("charge_hi", (0.25 if sim.stage == 2 else 0.0) + (1.0 if sim.stage >= 3 else 0.0), (0.9 + 0.25 * k + 0.35 * over) * _slow, dt)
	else:
		_loop("charge_lo", 0.0, 0.8, dt, quick)
		_loop("charge_mid", 0.0, 0.8, dt, quick)
		_loop("charge_hi", 0.0, 0.9, dt, quick)
	var venting := live and sim.cstate == Sim.Cannon.VENTING and sim.vent_t >= sim.T.vent_plant
	_loop("vent", (1.0 if venting else 0.0), (1.12 if venting and sim.vent_in_band else (0.82 if sim.vent_slow else 1.0)) * _slow, dt, 18.0)
	_loop("alarm", 1.0 if live and sim.cstate == Sim.Cannon.OVERHEAT else 0.0, 1.0, dt, 30.0)
	var beaming := live and sim.cstate == Sim.Cannon.BEAM and sim.beam_stage >= 2
	_loop("beam", 1.0 if beaming else 0.0, (1.25 if sim.beam_stage == 2 else 0.8) * _slow, dt, 40.0)
	var turn := clampf(absf(sim.turning) / deg_to_rad(sim.T.hull_turn), 0.0, 1.0) if live and sim.phase != Sim.Phase.DEAD else 0.0
	_loop("servo", turn, 0.85 + 0.3 * turn, dt, 10.0)
	# hot metal ticks as it cools, faster the hotter it is
	if live and sim.heat > 6.0 and sim.cstate == Sim.Cannon.IDLE and sim.since_shot > sim.T.cool_delay:
		_tick_t -= dt
		if _tick_t <= 0.0:
			var h := sim.heat_frac()
			one("tick", -16.0 + 8.0 * h, _rng.randf_range(0.8, 1.35))
			_tick_t = _rng.randf_range(0.07, 0.42) / (0.35 + h)
	else:
		_tick_t = 0.25
