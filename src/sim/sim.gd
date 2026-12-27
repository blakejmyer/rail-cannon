class_name Sim
extends RefCounted
## The rules of RailCannon, with no scenery: the astronaut, her cannon and its
## heat, the camera, the robots and the three waves. The game view draws from
## these fields and plays the events; the headless tests and the test bot
## drive it directly.
##
## Angles are radians. Yaw 0 faces north (-Z) and grows turning left. The
## water surface is y = 0.

enum Phase { INTRO, FIGHT, CLEAR, DEAD }
enum Cannon { IDLE, CHARGING, PREFIRE, BEAM, VENTING, OVERHEAT }

var T: Tuning
var world := World.new()
var rng := RandomNumberGenerator.new()
## What happened this step, for the view and the sound: dictionaries with a
## "t" type. The owner clears it after reading.
var events: Array[Dictionary] = []

var phase := Phase.INTRO
var time := 0.0
var phase_t := 0.0

# ------------------------------------------------------------ the astronaut
var pos := Vector3.ZERO
## Signed speed along the way her legs face.
var speed := 0.0
var hull_yaw := 0.0
var turret_yaw := 0.0
var cannon_pitch := 0.0
var reversing := false
var hp := 100.0
var since_hurt := 99.0
## Recoil and knock-back: a velocity that dies away.
var slide := Vector3.ZERO
var slide_tau := 0.2
var dash_t := 0.0
var dash_dir := Vector3.ZERO
var dash_cd := 0.0
var step_dist := 0.0
var step_foot := 0
## Metres per second she is really covering, for the walk cycle.
var ground_speed := 0.0
var turning := 0.0

# ------------------------------------------------------------------ camera
var cam_yaw := 0.0
var cam_pitch := 0.0
## +1 looks over her right shoulder, -1 her left.
var cam_side := 1.0
var cam_side_k := 1.0
var aim_k := 0.0
var zoom_k := 0.0
var cam_arm := 3.6
var cam_lift := 0.0
var cam_pos := Vector3.ZERO
var cam_fov := 60.0
var cam_aspect := 2.1
var aim_assist_on := true
var invert_y := false
var assist_slow := 0.0

# ------------------------------------------------------------------ cannon
var cstate := Cannon.IDLE
var heat := 0.0
var charge_t := 0.0
var stage := 0
var over_t := 0.0
var over_warned := false
var since_shot := 99.0
var prefire_t := 0.0
var fire_stage := 0
var beam_t := 0.0
var beam_stage := 0
var beam_from := Vector3.ZERO
var beam_to := Vector3.ZERO
var beam_dir := Vector3.FORWARD
var beam_len := 0.0
## A perfect vent is waiting to speed up the next charge, or doing so now.
var bonus_ready := false
var bonus_on := false
var vent_t := 0.0
var vent_band := false
var vent_slow := false
var vent_in_band := false
var trig_down := false
var trig_pressed := false
var trig_released := false
## The trigger has been let go since it last started a charge or tapped a vent,
## so holding it will start the next charge as soon as the cannon is free.
var trig_armed := true
## Where the cannon is pointing right now: the bracket on the HUD.
var aim_point := Vector3.ZERO
var aim_robot := -1
var aim_part := ""
var aim_dist := 0.0

# ------------------------------------------------------------ robots, waves
var robots: Array[RobotSim] = []
var wave := -1
var wave_t := 0.0
var wave_live := false
var next_id := 1
## The tests switch the waves off to try one rule at a time.
var waves_on := true

# ----------------------------------------------------------------- pacing
var freeze_t := 0.0
var reflex_t := 0.0
var reflex_cd := 0.0
var time_scale := 1.0

# ------------------------------------------------------------------ stats
var fight_time := 0.0
var shots := 0
var kills := 0
var best_multi := 0
var limbs_cut := 0
var perfect_vents := 0
var _shot_kills := 0
var _beam_done := {}
var _pending := Controls.new()


func _init(tuning: Tuning, seed_value: int = 1) -> void:
	T = tuning
	rng.seed = seed_value
	reset()


func reset() -> void:
	events.clear()
	phase = Phase.INTRO
	time = 0.0
	phase_t = 0.0
	pos = world.player_start
	speed = 0.0
	hull_yaw = world.player_start_yaw
	turret_yaw = hull_yaw
	cam_yaw = hull_yaw
	cam_pitch = deg_to_rad(-4.0)
	cannon_pitch = cam_pitch
	reversing = false
	hp = T.health
	since_hurt = 99.0
	slide = Vector3.ZERO
	dash_t = 0.0
	dash_cd = 0.0
	step_dist = 0.0
	ground_speed = 0.0
	cam_side_k = cam_side
	aim_k = 0.0
	zoom_k = 0.0
	cam_arm = T.cam_dist
	cam_lift = 0.0
	cstate = Cannon.IDLE
	heat = 0.0
	charge_t = 0.0
	stage = 0
	since_shot = 99.0
	bonus_ready = false
	bonus_on = false
	trig_down = false
	trig_armed = true
	robots.clear()
	wave = -1
	wave_t = 0.0
	wave_live = false
	freeze_t = 0.0
	reflex_t = 0.0
	reflex_cd = 0.0
	time_scale = 1.0
	fight_time = 0.0
	shots = 0
	kills = 0
	best_multi = 0
	limbs_cut = 0
	perfect_vents = 0
	_update_camera(0.0)
	_update_aim()


func emit(e: Dictionary) -> void:
	events.append(e)


# ----------------------------------------------------------------- vectors

static func dir_of(yaw: float, pitch: float = 0.0) -> Vector3:
	var c := cos(pitch)
	return Vector3(-sin(yaw) * c, sin(pitch), -cos(yaw) * c)


static func right_of(yaw: float) -> Vector3:
	return Vector3(cos(yaw), 0, -sin(yaw))


static func yaw_of(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)


func cam_dir() -> Vector3:
	return dir_of(cam_yaw, cam_pitch)


func cannon_dir() -> Vector3:
	return dir_of(turret_yaw, cannon_pitch)


## How far the torso is turned from the legs.
func twist() -> float:
	return wrapf(turret_yaw - hull_yaw, -PI, PI)


## The harness point the cannon hangs from, low at her right hip. She hoists
## it to her waist to aim, which also brings it into the over-shoulder view.
func cannon_pivot() -> Vector3:
	return pos + Vector3(0, 0.78 + 0.24 * aim_k, 0) + right_of(turret_yaw) * 0.36 + dir_of(turret_yaw) * 0.12


func muzzle() -> Vector3:
	return cannon_pivot() + cannon_dir() * 1.32


func aiming() -> bool:
	return aim_k > 0.5


## True while the torso and cannon should follow the camera exactly.
func aim_mode(c: Controls) -> bool:
	return c.aim or cstate == Cannon.CHARGING or cstate == Cannon.PREFIRE or cstate == Cannon.BEAM or since_shot < 0.7


func overheated() -> bool:
	return cstate == Cannon.OVERHEAT


func heat_frac() -> float:
	return clampf(heat / T.heat_max, 0.0, 1.0)


## 0 to 1 through the whole charge, for lights and sound.
func charge_frac() -> float:
	if cstate != Cannon.CHARGING:
		return 0.0
	return clampf(charge_t / T.time_to_stage(3, bonus_on), 0.0, 1.0)


## Whether a point is inside the camera's view.
func on_screen(p: Vector3) -> bool:
	var to := p - cam_pos
	var f := cam_dir()
	var depth := to.dot(f)
	if depth < 0.3:
		return false
	var r := right_of(cam_yaw)
	var u := r.cross(f)
	var half_v := tan(deg_to_rad(cam_fov) * 0.5)
	return absf(to.dot(u)) / depth < half_v * 0.96 and absf(to.dot(r)) / depth < half_v * cam_aspect * 0.96


func live_robots() -> int:
	var n := 0
	for r in robots:
		if r.alive:
			n += 1
	return n


func robot_by_id(id: int) -> RobotSim:
	for r in robots:
		if r.id == id:
			return r
	return null


# ---------------------------------------------------------------- stepping

## One frame of real time. Handles the hit freeze and the slow motion, then
## runs the rules.
func advance(real_dt: float, c: Controls) -> void:
	real_dt = minf(real_dt, 0.05)
	# presses must survive a frozen frame
	_pending.dash = _pending.dash or c.dash
	_pending.cancel = _pending.cancel or c.cancel
	_pending.swap = _pending.swap or c.swap
	reflex_cd = maxf(reflex_cd - real_dt, 0.0)
	if freeze_t > 0.0:
		freeze_t -= real_dt
		return
	var want_scale := 1.0
	if reflex_t > 0.0:
		reflex_t -= real_dt
		want_scale = T.reflex_scale
	time_scale = move_toward(time_scale, want_scale, real_dt * (8.0 if want_scale < time_scale else 2.5))
	c.dash = _pending.dash
	c.cancel = _pending.cancel
	c.swap = _pending.swap
	_pending.dash = false
	_pending.cancel = false
	_pending.swap = false
	step(real_dt * time_scale, c, real_dt)


## The rules for dt seconds of game time. look_dt is the real time the camera
## and the cannon's swing use, so aiming stays quick during slow motion.
func step(dt: float, c: Controls, look_dt: float = -1.0) -> void:
	if look_dt < 0.0:
		look_dt = dt
	time += dt
	phase_t += dt
	since_shot += dt
	since_hurt += dt
	dash_cd = maxf(dash_cd - dt, 0.0)
	var was_down := trig_down
	if trig_down:
		trig_down = c.trigger > T.trigger_release
	else:
		trig_down = c.trigger >= T.trigger_press
	trig_pressed = trig_down and not was_down
	trig_released = was_down and not trig_down
	if not trig_down:
		trig_armed = true
	var alive := phase != Phase.DEAD

	if alive:
		_look(c, look_dt)
		_swing(c, look_dt)
		_cannon(c, dt)
		_move(c, dt)
		_cool(dt)
		if hp < T.health and since_hurt > T.regen_delay:
			hp = minf(hp + T.regen_rate * dt, T.health)
	else:
		_coast(dt)
	for r in robots:
		r.step(dt)
	_update_camera(look_dt)
	_update_aim()
	if cstate == Cannon.BEAM:
		_beam(dt)
	_waves(dt)


func _look(c: Controls, dt: float) -> void:
	if c.swap:
		cam_side = -cam_side
		emit({"t": "swap", "side": cam_side})
	cam_side_k = move_toward(cam_side_k, cam_side, dt * 5.0)
	var want_aim := 1.0 if c.aim else 0.0
	aim_k = move_toward(aim_k, want_aim, dt / maxf(T.aim_ease, 0.01))
	zoom_k = move_toward(zoom_k, 1.0 if (c.zoom and c.aim) else 0.0, dt * 6.0)
	var v := c.look
	var mag := v.length()
	var out := Vector2.ZERO
	if mag > T.stick_deadzone:
		var k := pow(clampf((mag - T.stick_deadzone) / (1.0 - T.stick_deadzone), 0.0, 1.0), T.stick_curve)
		out = v / mag * k
	var rate := lerpf(T.stick_speed, T.aim_stick_speed, aim_k)
	rate = lerpf(rate, rate * 0.55, zoom_k)
	# aim assist only ever slows the stick: it never moves the view
	var slow := 0.0
	if aim_assist_on and mag > T.stick_deadzone:
		var near := PI
		var o := cam_pos
		var d := cannon_dir()
		for r in robots:
			if r.alive and r.wait <= 0.0:
				near = minf(near, r.angle_from(o, d))
		var limit := deg_to_rad(T.aim_assist_angle)
		if near < limit:
			slow = T.aim_assist * (1.0 - near / limit * 0.5)
	assist_slow = move_toward(assist_slow, slow, dt * 6.0)
	rate *= 1.0 - assist_slow
	cam_yaw = wrapf(cam_yaw - out.x * deg_to_rad(rate) * dt - c.look_delta.x, -PI, PI)
	var py := out.y * (-1.0 if invert_y else 1.0)
	cam_pitch = clampf(cam_pitch + py * deg_to_rad(rate) * T.pitch_speed * dt - c.look_delta.y,
		deg_to_rad(T.pitch_min), deg_to_rad(T.pitch_max))


## The cannon chases the camera. It is heavy: it has a top speed.
func _swing(c: Controls, dt: float) -> void:
	var rate := T.swing
	if cstate == Cannon.BEAM and beam_stage == 3:
		rate = T.swing_beam
	elif cstate == Cannon.CHARGING and stage >= 3:
		rate = T.swing_stage3
	elif cstate == Cannon.CHARGING and stage == 2:
		rate = lerpf(T.swing, T.swing_stage3, 0.5)
	var step_max := deg_to_rad(rate) * dt
	var want_yaw := cam_yaw
	var want_pitch := cam_pitch
	if not aim_mode(c):
		# carried: it may trail up to a quarter turn from the legs, no further
		var off := clampf(wrapf(cam_yaw - hull_yaw, -PI, PI), -deg_to_rad(100.0), deg_to_rad(100.0))
		want_yaw = hull_yaw + off
	var dy := wrapf(want_yaw - turret_yaw, -PI, PI)
	var dp := want_pitch - cannon_pitch
	var gap := Vector2(dy, dp).length()
	if gap <= step_max or gap < 0.00001:
		turret_yaw = want_yaw
		cannon_pitch = want_pitch
	else:
		turret_yaw = wrapf(turret_yaw + dy / gap * step_max, -PI, PI)
		cannon_pitch += dp / gap * step_max


# ------------------------------------------------------------------ cannon

func _cannon(c: Controls, dt: float) -> void:
	match cstate:
		Cannon.IDLE:
			if phase == Phase.CLEAR:
				pass
			elif trig_down and trig_armed:
				trig_armed = false
				cstate = Cannon.CHARGING
				charge_t = 0.0
				stage = 0
				over_t = 0.0
				over_warned = false
				bonus_on = bonus_ready
				emit({"t": "charge_start", "bonus": bonus_on})
			elif c.vent and heat > 0.5 and dash_t <= 0.0:
				cstate = Cannon.VENTING
				vent_t = 0.0
				vent_band = heat > T.vent_band_from
				vent_slow = false
				vent_in_band = false
				emit({"t": "vent_start", "band": vent_band})
		Cannon.CHARGING:
			charge_t += dt
			var s := 0
			for i in 3:
				if charge_t >= T.time_to_stage(i + 1, bonus_on):
					s = i + 1
			if s > stage:
				stage = s
				emit({"t": "stage", "n": stage})
			if c.cancel:
				heat = minf(heat + T.cancel_heat, T.heat_max)
				since_shot = 0.0
				cstate = Cannon.IDLE
				bonus_ready = false
				emit({"t": "cancel"})
				if heat >= T.heat_max:
					_overheat()
			elif not trig_down:
				if stage == 0:
					cstate = Cannon.IDLE
					emit({"t": "fizzle"})
				else:
					_release(stage)
			elif stage >= 3:
				over_t += dt
				if not over_warned and over_t >= T.overcharge_hold * 0.3:
					over_warned = true
					emit({"t": "overcharge_warn"})
				if over_t >= T.overcharge_hold:
					_release(3)
		Cannon.PREFIRE:
			prefire_t -= dt
			if prefire_t <= 0.0:
				_shoot()
		Cannon.BEAM:
			pass
		Cannon.VENTING:
			vent_t += dt
			if trig_down and trig_armed:
				trig_armed = false
				if vent_band and heat <= T.vent_band_hi and heat >= T.vent_band_lo:
					_perfect_vent()
					return
				if not vent_slow:
					vent_slow = true
					vent_band = false
					emit({"t": "vent_miss"})
			if vent_t >= T.vent_plant:
				heat = maxf(heat - (T.vent_slow_rate if vent_slow else T.vent_rate) * dt, 0.0)
			var in_band := vent_band and heat <= T.vent_band_hi and heat >= T.vent_band_lo
			if in_band and not vent_in_band:
				emit({"t": "vent_band"})
			vent_in_band = in_band
			if heat <= 0.0:
				cstate = Cannon.IDLE
				emit({"t": "vent_done"})
			elif not c.vent:
				cstate = Cannon.IDLE
				emit({"t": "vent_stop"})
		Cannon.OVERHEAT:
			heat = maxf(heat - T.overheat_cool * dt, 0.0)
			if heat <= 0.0:
				cstate = Cannon.IDLE
				emit({"t": "overheat_end"})


func _release(s: int) -> void:
	fire_stage = s
	prefire_t = T.prefire
	cstate = Cannon.PREFIRE
	emit({"t": "release", "stage": s})


func _shoot() -> void:
	var s := fire_stage
	shots += 1
	since_shot = 0.0
	bonus_ready = false
	bonus_on = false
	_shot_kills = 0
	_beam_done.clear()
	heat = minf(heat + T.stage_heat[s - 1], T.heat_max)
	beam_stage = s
	beam_t = 0.0
	_aim_beam()
	emit({"t": "fire", "stage": s, "from": beam_from, "dir": beam_dir})
	freeze_t = T.stage_freeze[s - 1] * T.freeze
	var back := -Vector3(beam_dir.x, 0, beam_dir.z).normalized()
	if s < 3:
		slide_tau = 0.14 if s == 1 else 0.2
		slide += back * (T.stage_recoil[s - 1] * T.recoil / slide_tau)
	cstate = Cannon.BEAM
	_beam_hits(true)
	if s == 1:
		_end_beam()


func _end_beam() -> void:
	emit({"t": "beam_end", "stage": beam_stage})
	best_multi = maxi(best_multi, _shot_kills)
	if heat >= T.heat_max:
		_overheat()
	else:
		cstate = Cannon.IDLE


func _overheat() -> void:
	heat = T.heat_max
	cstate = Cannon.OVERHEAT
	emit({"t": "overheat"})


func _perfect_vent() -> void:
	heat = 0.0
	cstate = Cannon.IDLE
	bonus_ready = true
	perfect_vents += 1
	var down := 0
	for r in robots:
		if r.alive and r.wait <= 0.0 and (r.pos - pos).length() <= T.blast_radius + T.robot_radius:
			r.knock_down(pos)
			down += 1
	emit({"t": "vent_perfect", "pos": pos, "down": down})


## Points the beam from the muzzle at what the bracket is on.
func _aim_beam() -> void:
	beam_from = muzzle()
	var to := aim_point - beam_from
	if to.length() > 1.5 and to.normalized().dot(cannon_dir()) > 0.5:
		beam_dir = to.normalized()
	else:
		beam_dir = cannon_dir()


## Everything the beam is touching this frame.
func _beam_hits(first: bool) -> void:
	var wall := world.ray(beam_from, beam_dir, T.beam_range)
	var end: float = wall["dist"]
	if beam_stage == 3:
		# the rail passes through every robot on the line
		for r in robots:
			if not r.alive:
				continue
			for s: Array in r.shapes():
				var key := "%d:%s" % [r.id, s[0]]
				if _beam_done.has(key):
					continue
				var d := RobotSim._ray_capsule(beam_from, beam_dir, s[1], s[2], s[3])
				if d >= 0.0 and d < end:
					_beam_done[key] = true
					r.take_hit(s[0], 3, beam_from + beam_dir * d, beam_dir)
					if not r.alive:
						break
	elif first:
		var best := {}
		var who: RobotSim = null
		for r in robots:
			var h := r.hit_test(beam_from, beam_dir, end)
			if not h.is_empty() and (best.is_empty() or h["dist"] < best["dist"]):
				best = h
				who = r
		if who != null:
			end = best["dist"]
			who.take_hit(best["part"], beam_stage, best["pos"], beam_dir)
			wall = {"kind": "robot", "normal": -beam_dir}
	beam_len = end
	beam_to = beam_from + beam_dir * end
	if wall["kind"] != "none" and wall["kind"] != "robot":
		emit({"t": "impact" if first else "scorch", "pos": beam_to, "normal": wall["normal"],
			"kind": wall["kind"], "stage": beam_stage})


func _beam(dt: float) -> void:
	beam_t += dt
	var length := T.lance_time if beam_stage == 2 else T.rail_time
	_aim_beam()
	if beam_stage == 3:
		# the rail shoves her backward for as long as it burns
		var k := clampf(beam_t / length, 0.0, 1.0)
		var back := -Vector3(beam_dir.x, 0, beam_dir.z).normalized()
		var v := T.stage_recoil[2] * T.recoil / length * (1.6 - 1.2 * k)
		pos = world.resolve(pos + back * v * dt, T.player_radius, false)
		_beam_hits(false)
	else:
		var wall := world.ray(beam_from, beam_dir, T.beam_range)
		var end: float = wall["dist"]
		for r in robots:
			var h := r.hit_test(beam_from, beam_dir, end)
			if not h.is_empty():
				end = h["dist"]
		beam_len = end
		beam_to = beam_from + beam_dir * end
	if beam_t >= length:
		_end_beam()


func _cool(dt: float) -> void:
	if cstate == Cannon.IDLE and since_shot >= T.cool_delay and heat > 0.0:
		heat = maxf(heat - T.cool_rate * dt, 0.0)


# ---------------------------------------------------------------- movement

func _move(c: Controls, dt: float) -> void:
	var before := pos
	var planted := cstate == Cannon.VENTING
	var railing := cstate == Cannon.BEAM and beam_stage == 3
	var stick := c.move.limit_length(1.0)
	var mag := stick.length()
	if mag < 0.12:
		mag = 0.0
	var flat_f := dir_of(cam_yaw)
	var flat_r := right_of(cam_yaw)
	var want := (flat_f * stick.y + flat_r * stick.x)
	want = want.normalized() if mag > 0.0 else Vector3.ZERO

	# the dash burns heat to throw her four metres
	if c.dash and dash_t <= 0.0 and not planted and not railing and cstate != Cannon.OVERHEAT:
		if dash_cd <= 0.0 and heat >= T.dash_heat:
			heat -= T.dash_heat
			dash_t = T.dash_time
			dash_cd = T.dash_cooldown
			dash_dir = want if mag > 0.0 else dir_of(hull_yaw) * (-1.0 if reversing else 1.0)
			emit({"t": "dash", "dir": dash_dir, "pos": pos})
		elif dash_cd <= 0.0:
			dash_cd = 0.45
			emit({"t": "dash_cough"})
	elif c.dash and cstate == Cannon.OVERHEAT:
		emit({"t": "dash_cough"})

	var top := T.walk_speed
	if cstate == Cannon.OVERHEAT:
		top = T.walk_speed * T.overheat_speed
	elif cstate == Cannon.CHARGING or cstate == Cannon.PREFIRE:
		top = T.stage3_speed if stage >= 3 else T.charge_speed
	elif aim_mode(c):
		top = lerpf(T.walk_speed, T.aim_speed, maxf(aim_k, 1.0 if since_shot < 0.7 else 0.0))
	var target := 0.0
	var old_yaw := hull_yaw
	var in_aim := aim_mode(c)
	if planted or railing:
		mag = 0.0
	if mag > 0.0:
		var want_yaw := yaw_of(want)
		var off_cam := absf(wrapf(want_yaw - cam_yaw, -PI, PI))
		# pulled back while aiming: she backs up instead of turning her back
		if in_aim:
			reversing = off_cam > deg_to_rad(100.0 if not reversing else 80.0)
		else:
			reversing = false
		var face := want_yaw + (PI if reversing else 0.0)
		if in_aim:
			var lim := deg_to_rad(80.0)
			face = cam_yaw + clampf(wrapf(face - cam_yaw, -PI, PI), -lim, lim)
		hull_yaw = rotate_toward(hull_yaw, face, deg_to_rad(T.hull_turn) * dt)
		var push_dir := dir_of(hull_yaw) * (-1.0 if reversing else 1.0)
		var align := clampf((push_dir.dot(want) - 0.25) / 0.6, 0.0, 1.0)
		target = top * mag * align * (-T.reverse_speed if reversing else 1.0)
	else:
		# standing: the legs shuffle round when the torso twists too far
		var tw := twist()
		var lim2 := deg_to_rad(T.twist_limit)
		if absf(tw) > lim2 and not planted:
			hull_yaw = rotate_toward(hull_yaw, turret_yaw - signf(tw) * lim2 * 0.6, deg_to_rad(T.hull_turn) * dt)
	hull_yaw = wrapf(hull_yaw, -PI, PI)
	turning = wrapf(hull_yaw - old_yaw, -PI, PI) / maxf(dt, 0.0001)
	var gaining := absf(target) > absf(speed) and (absf(speed) < 0.01 or signf(target) == signf(speed))
	var rate := T.walk_speed / T.accel_time if gaining else T.walk_speed / T.stop_time
	if planted:
		rate *= 3.0
	speed = move_toward(speed, target, rate * dt)

	if dash_t > 0.0:
		var u := 1.0 - dash_t / T.dash_time
		var v := T.dash_dist / T.dash_time * 1.5 * (1.0 - u * u)
		pos += dash_dir * v * minf(dt, dash_t)
		dash_t -= dt
		speed = move_toward(speed, 0.0, rate * dt)
	else:
		pos += dir_of(hull_yaw) * speed * dt
	if slide.length_squared() > 0.00001:
		pos += slide * dt
		slide *= exp(-dt / slide_tau)
	pos = world.resolve(pos, T.player_radius, false)
	pos.y = 0.0
	# keep her out of the robots
	for r in robots:
		if not r.alive or r.wait > 0.0:
			continue
		var away := pos - r.pos
		away.y = 0.0
		var d := away.length()
		var need := T.player_radius + T.robot_radius * (0.75 if not r.crawling() else 0.6)
		if d < need and d > 0.001:
			pos += away / d * (need - d)
	var moved := pos - before
	moved.y = 0.0
	ground_speed = moved.length() / maxf(dt, 0.0001)
	if dash_t <= 0.0 and absf(speed) > 0.15 or absf(turning) > 0.6:
		step_dist += absf(speed) * dt + absf(turning) * 0.22 * dt
		if step_dist >= T.stride:
			step_dist -= T.stride
			step_foot = 1 - step_foot
			emit({"t": "step", "foot": step_foot, "pos": pos + right_of(hull_yaw) * (0.16 if step_foot == 1 else -0.16),
				"heavy": absf(speed) > T.walk_speed * 0.8})


## After she falls: let everything settle.
func _coast(dt: float) -> void:
	speed = move_toward(speed, 0.0, dt * 6.0)
	if slide.length_squared() > 0.00001:
		pos = world.resolve(pos + slide * dt, T.player_radius, false)
		slide *= exp(-dt / slide_tau)
	ground_speed = 0.0
	aim_k = move_toward(aim_k, 0.0, dt * 4.0)


func hurt(dmg: float, dir: Vector3, from_id: int) -> void:
	if phase != Phase.FIGHT:
		return
	hp -= dmg
	since_hurt = 0.0
	slide_tau = 0.2
	slide += Vector3(dir.x, 0, dir.z).normalized() * 6.5
	emit({"t": "hurt", "dmg": dmg, "dir": dir, "id": from_id, "hp": hp})
	if hp <= 0.0:
		hp = 0.0
		phase = Phase.DEAD
		phase_t = 0.0
		if cstate == Cannon.BEAM:
			emit({"t": "beam_end", "stage": beam_stage})
		cstate = Cannon.IDLE
		emit({"t": "dead"})


## A robot is winding up where she cannot see it: time slows so she can react.
func reflex() -> void:
	if reflex_cd > 0.0 or phase != Phase.FIGHT:
		return
	reflex_t = T.reflex_time
	reflex_cd = T.reflex_cooldown
	emit({"t": "reflex"})


func robot_destroyed(r: RobotSim) -> void:
	kills += 1
	_shot_kills += 1
	best_multi = maxi(best_multi, _shot_kills)
	emit({"t": "robot_dead", "id": r.id, "pos": r.pos, "cause": r.cause})


# ------------------------------------------------------------------ camera

func _update_camera(dt: float) -> void:
	var f := cam_dir()
	var r := right_of(cam_yaw)
	var pivot := pos + Vector3(0, T.cam_height, 0)
	var side := lerpf(T.cam_side, T.aim_side, aim_k) * cam_side_k
	# keep the shoulder out of the walls
	if absf(side) > 0.01:
		var sdir := r * signf(side)
		var sh := world.ray(pivot, sdir, absf(side) + 0.35)
		side = signf(side) * minf(absf(side), maxf(float(sh["dist"]) - 0.35, 0.0))
	var shoulder := pivot + r * side
	var want := lerpf(T.cam_dist, T.aim_dist, aim_k)
	var back := world.ray(shoulder, -f, want + 0.35)
	var gap := float(back["dist"])
	var room := maxf(gap - 0.35, clampf(gap - 0.13, 0.0, 0.3))
	if dt <= 0.0:
		cam_arm = minf(want, room)
	else:
		cam_arm = minf(move_toward(cam_arm, want, dt * 5.0), room)
	# with something close behind her the camera would sit on her helmet, so
	# it climbs and looks over it instead. It keeps looking the same way, so
	# the crosshair does not move.
	var lift_want := T.cam_lift * (1.0 - smoothstep(0.8, 2.0, cam_arm))
	cam_lift = lift_want if dt <= 0.0 else move_toward(cam_lift, lift_want, dt * 3.0)
	var top := shoulder + Vector3(0, cam_lift, 0)
	var arm := cam_arm
	if cam_lift > 0.01:
		var gap2 := float(world.ray(top, -f, cam_arm + 0.35)["dist"])
		arm = minf(arm, maxf(gap2 - 0.35, clampf(gap2 - 0.13, 0.0, 0.3)))
	cam_pos = top - f * arm
	cam_pos.y = maxf(cam_pos.y, 0.3)
	cam_fov = lerpf(lerpf(T.cam_fov, T.aim_fov, aim_k), T.zoom_fov, zoom_k)


## Finds what the cannon is pointing at: the bracket.
func _update_aim() -> void:
	var d := cannon_dir()
	# start beyond her so the ray cannot catch what is between her and the camera
	var o := cam_pos + d * (cam_arm + 0.6)
	var wall := world.ray(o, d, T.beam_range)
	var best: float = wall["dist"]
	aim_robot = -1
	aim_part = ""
	for r in robots:
		var h := r.hit_test(o, d, best)
		if not h.is_empty():
			best = h["dist"]
			aim_robot = r.id
			aim_part = h["part"]
	aim_point = o + d * best
	aim_dist = best


# ------------------------------------------------------------------- waves

func _waves(dt: float) -> void:
	if not waves_on:
		return
	match phase:
		Phase.INTRO:
			if phase_t >= 2.2:
				phase = Phase.FIGHT
				phase_t = 0.0
				_spawn_wave(0)
		Phase.FIGHT:
			fight_time += dt
			if wave_live and live_robots() == 0:
				wave_live = false
				wave_t = 0.0
				emit({"t": "wave_clear", "n": wave})
			if not wave_live:
				wave_t += dt
				if wave + 1 >= T.wave_sizes.size():
					if wave_t >= 1.6 and cstate != Cannon.BEAM:
						phase = Phase.CLEAR
						phase_t = 0.0
						emit({"t": "clear"})
				elif wave_t >= T.wave_gap:
					_spawn_wave(wave + 1)


func _spawn_wave(n: int) -> void:
	wave = n
	wave_live = true
	var count: int = T.wave_sizes[n]
	var order: Array[int] = []
	for i in world.pipes.size():
		order.append(i)
	# shuffle with the game's own generator so a seed replays the same room
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := order[i]
		order[i] = order[j]
		order[j] = tmp
	var left: Array[RobotSim] = []
	for old in robots:
		if old.alive:
			left.append(old)
	robots = left
	for i in count:
		var r := RobotSim.new(self, next_id, order[i % order.size()], 0.4 + i * 1.6)
		next_id += 1
		robots.append(r)
		emit({"t": "spawn", "id": r.id, "pipe": r.pipe})
	emit({"t": "wave", "n": n, "count": count})
