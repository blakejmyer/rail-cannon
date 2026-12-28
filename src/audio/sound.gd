class_name Sound
extends Node3D
## All the game's sound. Every sound is a short recording made by
## tools/audio/make_sounds.py, with the hall's echo already in it, because a
## browser plays these as plain samples with no effects.
##
## Two kinds: steady sounds whose loudness and pitch follow the rules every
## frame (the hall, her suit turning) and single sounds set off by events.
## A shot is three of those: the crack as it leaves, the machine taking the
## blow, and, late, the latch when the next round is ready. What the shot
## strikes answers with its own sound: a bell for a shield, a crunch for
## something it can break, a tick for armour, a dull knock for the room. Robots and impacts are
## played from where they are in the room, so a robot winding up behind her
## is heard behind her.
##
## Nothing is set to loop: a browser restarts a looping sample late enough to
## tick. The steady sounds are kept going in one of three ways (see KIND).

const LOOPS := ["drone", "servo"]
const SHOTS := [
	"rail_crack", "rail_thunk", "rail_slide", "rail_latch", "impact", "steam", "hit_shield", "shield_break", "hit_armor",
	"blocked", "unavailable", "dry", "reload_open", "reload_out", "reload_in", "reload_done", "resupply",
	"ready_up", "ready_down", "precision", "step1", "step2", "hurt", "dead", "swap",
	"robot_step", "robot_windup", "robot_slam", "robot_ram", "robot_hit", "robot_limb", "robot_dead",
	"robot_stagger", "robot_spawn", "carrier_charge", "bolt", "bolt_hit", "ui_move", "ui_ok", "ui_back", "wave", "clear", "start",
]
## How each steady sound is kept going.
##   grain: the file swells from nothing and back; a fresh copy starts every
##          half length, so one is always rising as the last one fades
##   long:  the file outlasts any use of it, and is simply played
##   beat:  the file is one bar of a rhythm, started again as each bar ends
const KIND := {"drone": "grain", "servo": "grain"}
## How loud each is at full, as a fraction.
const LOOP_GAIN := {"drone": 0.5, "servo": 0.1}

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
		"shot":
			one("rail_crack", 0.0, _vary(0.03))
			one("rail_thunk", -3.0, _vary(0.03))
			# the hatch starts back 220 ms into the cycle
			_later.append([0.22 * sim.T.cycle / 0.85, "rail_slide", Vector3.INF, -9.0, 0.5 / maxf(0.54 * sim.T.cycle / 0.85, 0.1)])
			for c: Dictionary in e["contacts"]:
				if c["kind"] != "world":
					continue
				if c["surface"] == "water":
					at("steam", c["pos"], -2.0, _vary())
				else:
					at("impact", c["pos"], -1.0, _vary())
		"latch":
			one("rail_latch", -5.0)
		"blocked":
			one("blocked", -6.0)
		"unavailable":
			one("unavailable", -10.0)
		"dry", "empty":
			one("dry", -6.0)
		"ready_up":
			one("ready_up", -9.0)
		"ready_down":
			one("ready_down", -11.0)
		"precision":
			one("precision", -8.0, 1.0 if e["on"] else 0.8)
		"reload_start":
			one("reload_open", -5.0)
			_later.append([float(e["len"]) * 0.26, "reload_out", Vector3.INF, -6.0, 1.0])
		"reload_transfer":
			one("reload_in", -3.0)
		"reload_done":
			one("reload_done", -5.0)
		"reload_cancel":
			# whatever was about to sound for this reload is dropped
			var keep: Array = []
			for q: Array in _later:
				if not (q[1] as String).begins_with("reload"):
					keep.append(q)
			_later = keep
			one("unavailable", -8.0)
		"resupply":
			one("resupply", -5.0)
		"robot_hit":
			match e["outcome"]:
				"fracture":
					at("hit_shield", e["pos"], 0.0, _vary(0.03))
				"shield_break":
					at("shield_break", e["pos"], 0.0)
				"actuator":
					at("robot_limb", e["pos"], 0.0, 1.15)
					at("shield_break", e["pos"], -4.0, 1.2)
				"stop":
					at("hit_armor", e["pos"], -1.0, _vary())
				_:
					at("robot_hit", e["pos"], -1.0, _vary())
		"limb":
			at("robot_limb", e["pos"], 0.0, _vary(0.04))
		"robot_dead":
			at("robot_dead", (e["pos"] as Vector3) + Vector3(0, 1.2, 0), 0.0, _vary(0.04))
		"robot_step":
			at("robot_step", e["pos"], -4.0, _vary(0.08))
		"windup":
			if e["ranged"]:
				at("carrier_charge", (e["pos"] as Vector3) + Vector3(0, 1.6, 0), 0.0, 1.4 / maxf(sim.T.carrier_windup, 0.2))
			else:
				at("robot_windup", (e["pos"] as Vector3) + Vector3(0, 1.8, 0), -1.0, 1.25 if e["ram"] else 1.0)
		"bolt":
			at("bolt", e["from"], 0.0, _vary(0.04))
		"bolt_hit":
			at("bolt_hit", e["pos"], -2.0, _vary())
		"ram":
			at("robot_ram", e["pos"], -1.0)
		"slam":
			at("robot_slam", e["pos"], 0.0, _vary(0.04))
		"spawn":
			var r2 := sim.robot_by_id(e["id"])
			var mouth: Vector3 = sim.world.pipes[e["pipe"]]["mouth"]
			_later.append([r2.wait if r2 != null else 0.0, "robot_spawn", mouth + Vector3(0, 2.0, 0), 0.0, _vary(0.1) * (0.85 if e["kind"] == "carrier" else 1.0)])
		"wave":
			one("wave", -5.0)
		"clear":
			one("clear", -3.0)
		"hurt":
			one("hurt", 0.0, _vary(0.04))
		"dead":
			one("dead", -2.0)
		"step":
			one("step1" if e["foot"] == 1 else "step2", -6.0 if e["heavy"] else -10.0, _vary(0.07))
		"swap":
			one("swap", -8.0)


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
	_loop("drone", 0.45 if paused else 1.0, 1.0, dt, 2.0)
	var i := 0
	while i < _later.size():
		var q: Array = _later[i]
		q[0] -= dt if live else 0.0
		if q[0] <= 0.0:
			if q[2] == Vector3.INF:
				one(q[1], q[3], q[4])
			else:
				at(q[1], q[2], q[3], q[4])
			_later.remove_at(i)
		else:
			i += 1
	var turn := clampf(absf(sim.turning) / deg_to_rad(sim.T.hull_turn), 0.0, 1.0) if live and sim.phase != Sim.Phase.DEAD else 0.0
	_loop("servo", turn, 0.85 + 0.3 * turn, dt, 10.0)
