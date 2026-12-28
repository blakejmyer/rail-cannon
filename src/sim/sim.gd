class_name Sim
extends RefCounted
## The rules of RailCannon, with no scenery: the Tanker, her rail cannon, the
## camera, the robots and the three waves. The game view draws from these
## fields and plays the events; the headless tests and the test bot drive it
## directly.
##
## The cannon follows the Heavy Rail gunplay brief. It is always charged: hold
## aim to bring it ready, and each fresh press of the trigger fires the one
## round that is ready. The next takes T.cycle seconds to seat. A shot goes
## from the muzzle to the point under the centre of the screen, and is refused
## if the barrel is in scenery or scenery stands in that lane.
##
## Each step runs in the brief's order: input edges and forced cancels, weapon
## timers, sprint / aim / shoulder / precision, look and movement, camera,
## weapon pose and firing lane, then the trigger.
##
## Angles are radians. Yaw 0 faces north (-Z) and grows turning left. The
## water surface is y = 0.

enum Phase { INTRO, FIGHT, CLEAR, DEAD }
enum View { FREE, SHOULDER, PRECISION }
enum Weapon { IDLE, CYCLING, RELOADING, EMPTY }
enum Assist { MANUAL, ASSISTED, LOCK }

## From the hand on the grip up to the bore, and along it to the muzzle.
const BORE_UP := 0.157
const BORE_LENGTH := 1.035
## How steeply the cannon hangs when it is not ready.
## The nearest the cannon will converge on, in metres ahead of her.
const SWING_NEAR := 6.0
const CARRY_PITCH := -0.42

var T: Tuning
var world := World.new()
var rng := RandomNumberGenerator.new()
## What happened this step, for the view and the sound: dictionaries with a
## "t" type. The owner clears it after reading.
var events: Array[Dictionary] = []

var phase := Phase.INTRO
var time := 0.0
var phase_t := 0.0

# ---------------------------------------------------------------- the Tanker
var pos := Vector3.ZERO
var vel := Vector3.ZERO
## Her speed along the way her legs face, and to their right.
var speed := 0.0
var strafe := 0.0
var hull_yaw := 0.0
## Where her upper body points the cannon.
var turret_yaw := 0.0
var cannon_pitch := 0.0
var sprinting := false
var hp := 100.0
var since_hurt := 99.0
var stun_t := 0.0
## Knock-back: a velocity that dies away.
var slide := Vector3.ZERO
var step_dist := 0.0
var step_foot := 0
## Metres per second she is really covering, for the walk cycle.
var ground_speed := 0.0
var turning := 0.0

# -------------------------------------------------------------------- view
var view := View.FREE
var cam_yaw := 0.0
var cam_pitch := 0.0
## +1 looks over her right shoulder, -1 her left. Kept between raises.
var shoulder := 1.0
## The blends behind the framing, each eased when it is used: cannon ready,
## precision, and which shoulder (-1 to 1).
var aim_k := 0.0
var prec_k := 0.0
var side_k := 1.0
var cam_arm := 3.0
var cam_side_room := 1.0
var cam_arm_room := 9.0
var cam_lift := 0.0
var cam_pos := Vector3.ZERO
var cam_fov := 60.0
var cam_aspect := 2.1
## The temporary kick from a shot, radians. It is added to the view and never
## to cam_pitch, so nothing the player did with the stick is lost.
var recoil_pitch := 0.0
## While the framing blends, this point stays where it was on the screen.
var anchor_on := false
var anchor_point := Vector3.ZERO
var anchor_blocked := false

# ------------------------------------------------------------------ options
var assist_profile := Assist.ASSISTED
var invert_y := false
var aim_toggle := false
var auto_reload := true
## Reduced camera motion: the view does not kick; the cannon still does.
var still_camera := false

# -------------------------------------------------------------- assistance
## The one correction a fresh raise may make.
var assist_id := -1
var assist_point := Vector3.ZERO
var assist_left := 0.0
var assist_budget := 0.0
## Degrees it has turned the view since the cannon came up.
var assist_turned := 0.0
var assist_slow_k := 0.0
var lock_id := -1
var corrections := 0

# ------------------------------------------------------------------ cannon
var wstate := Weapon.IDLE
var mag := 4
var reserve := 12
var shot_id := 0
var last_shot_t := -99.0
## The earliest moment the next shot may leave.
var next_shot_t := 0.0
## When the cannon came up, and the earliest a shot may follow that.
var raise_t := 0.0
var ready_t := 0.0
var lowered_t := -99.0
## The cannon points within T.align degrees of the mark.
var aligned := false
## A press waiting for the cannon to be ready: when it was made, or -1.
var pending_t := -1.0
var reload_id := 0
var reload_t := 0.0
var reload_len := 0.0
var reload_from_empty := false
var reload_moved := false
var reload_wanted := false
var dry_t := 0.0
## Why the last press did not fire, for the readout.
var reject := ""
var trig_down := false
var trig_pressed := false
## After a pause, a lost pad or a death the trigger must be let go before it counts.
var need_release := false

# ------------------------------------------------------ what she is aiming at
## The point under the centre of the screen.
var reticle_point := Vector3.ZERO
var reticle_dist := 0.0
## "none" (open air), "world", or the robot zone there.
var reticle_zone := "none"
var reticle_robot := -1
## The lane from the muzzle to that point: "clear", "mount" (the barrel is in
## scenery), "behind" (the point is nearer than the muzzle) or "scenery"
## (something stands in the way). lane_point is where it stops.
var lane := "clear"
var lane_point := Vector3.ZERO
## What a shot fired now would touch first: "none", "world" or a robot zone.
var lane_zone := "none"
var lane_robot := -1

# ------------------------------------------------------------ robots, waves
var robots: Array[RobotSim] = []
var bolts: Array[Dictionary] = []
var wave := -1
var wave_t := 0.0
var wave_live := false
var next_id := 1
## The tests switch the waves off to try one rule at a time.
var waves_on := true

# ------------------------------------------------------------------ stats
var fight_time := 0.0
var shots := 0
var kills := 0
var best_multi := 0
var limbs_cut := 0
var shields_broken := 0
var _shot_kills := 0
var _aim_was := false
var _aim_on := false
## Aim was held when a sprint began: it must be pressed afresh.
var _aim_stale := false
## The sprint is being held on a key, not clicked on.
var _sprint_held := false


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
	vel = Vector3.ZERO
	speed = 0.0
	strafe = 0.0
	hull_yaw = world.player_start_yaw
	turret_yaw = hull_yaw
	cam_yaw = hull_yaw
	cam_pitch = deg_to_rad(-4.0)
	cannon_pitch = CARRY_PITCH
	sprinting = false
	hp = T.health
	since_hurt = 99.0
	stun_t = 0.0
	slide = Vector3.ZERO
	step_dist = 0.0
	ground_speed = 0.0
	view = View.FREE
	aim_k = 0.0
	prec_k = 0.0
	side_k = shoulder
	cam_arm = T.cam_dist
	cam_side_room = 1.0
	cam_arm_room = 9.0
	cam_lift = 0.0
	recoil_pitch = 0.0
	anchor_on = false
	assist_id = -1
	assist_left = 0.0
	assist_turned = 0.0
	assist_slow_k = 0.0
	lock_id = -1
	corrections = 0
	wstate = Weapon.IDLE
	mag = T.mag_size
	reserve = T.reserve
	shot_id = 0
	last_shot_t = -99.0
	next_shot_t = 0.0
	lowered_t = -99.0
	aligned = false
	pending_t = -1.0
	reload_t = 0.0
	reload_wanted = false
	dry_t = 0.0
	reject = ""
	trig_down = false
	need_release = true
	_aim_was = false
	_aim_on = false
	_aim_stale = false
	_sprint_held = false
	robots.clear()
	bolts.clear()
	wave = -1
	wave_t = 0.0
	wave_live = false
	fight_time = 0.0
	shots = 0
	kills = 0
	best_multi = 0
	limbs_cut = 0
	shields_broken = 0
	_update_camera(0.0)
	_find_reticle()
	_find_lane()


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


static func pitch_of(dir: Vector3) -> float:
	return asin(clampf(dir.normalized().y, -1.0, 1.0))


static func smooth(k: float) -> float:
	return k * k * (3.0 - 2.0 * k)


## Where the camera looks, recoil included: the reticle is the centre of this.
func view_dir() -> Vector3:
	return dir_of(cam_yaw, cam_pitch + recoil_pitch)


func cannon_dir() -> Vector3:
	return dir_of(turret_yaw, cannon_pitch)


## How far the torso is turned from the legs.
func twist() -> float:
	return wrapf(turret_yaw - hull_yaw, -PI, PI)


func aiming() -> bool:
	return view != View.FREE


## Where her hand holds the cannon, at her right hip. She lifts it to aim.
func cannon_pivot() -> Vector3:
	var k := smooth(aim_k)
	return pos + Vector3(0, lerpf(T.carry_height, T.ready_height, k), 0) \
		+ right_of(turret_yaw) * T.cannon_side + dir_of(turret_yaw) * lerpf(0.04, 0.14, k)


## The back of the bore, above the hand: where the cannon is carried from.
func mount() -> Vector3:
	return cannon_pivot() + Vector3(0, BORE_UP, 0)


func muzzle() -> Vector3:
	return mount() + cannon_dir() * BORE_LENGTH


## Seconds since the last shot, as a share of the cycle: 0 just fired, 1 ready.
func cycle_k() -> float:
	return clampf((time - last_shot_t) / maxf(T.cycle, 0.001), 0.0, 1.0)


func reload_k() -> float:
	if wstate != Weapon.RELOADING:
		return 0.0
	return clampf(reload_t / maxf(reload_len, 0.001), 0.0, 1.0)


## Everything but the trigger says a shot may leave now.
func can_fire() -> bool:
	return view != View.FREE and wstate == Weapon.IDLE and mag > 0 and stun_t <= 0.0 \
		and time >= ready_t - 0.00001 and time >= next_shot_t - 0.00001 and aligned


## The aim assistance in force: a mouse is always manual.
func profile(c: Controls) -> Assist:
	return Assist.MANUAL if c.mouse else assist_profile


## Whether a point is inside the camera's view.
func on_screen(p: Vector3) -> bool:
	var to := p - cam_pos
	var f := view_dir()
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

## One frame of real time.
func advance(real_dt: float, c: Controls) -> void:
	step(minf(real_dt, 0.05), c)


## Forgets any press that is waiting and makes the trigger need letting go:
## for a pause, a lost pad or the window losing focus.
func clear_input() -> void:
	pending_t = -1.0
	need_release = true


func step(dt: float, c: Controls) -> void:
	time += dt
	phase_t += dt
	since_hurt += dt
	var alive := phase != Phase.DEAD
	_edges(c, dt)
	_weapon_timers(dt)
	if alive:
		_requests(c)
		_look(c, dt)
		_move(c, dt)
		if hp < T.health and since_hurt > T.regen_delay:
			hp = minf(hp + T.regen_rate * dt, T.health)
	else:
		_coast(dt)
	for r in robots:
		r.step(dt)
	_bolts(dt)
	_recoil()
	_update_camera(dt)
	_find_reticle()
	_swing(dt)
	_find_lane()
	if alive:
		_trigger()
	_waves(dt)


func _edges(c: Controls, dt: float) -> void:
	stun_t = maxf(stun_t - dt, 0.0)
	var was := trig_down
	if trig_down:
		trig_down = c.trigger > T.trigger_release
	else:
		trig_down = c.trigger >= T.trigger_press
	trig_pressed = trig_down and not was
	if need_release:
		trig_pressed = false
		if not trig_down:
			need_release = false


# ------------------------------------------------------------ weapon timers

func _weapon_timers(dt: float) -> void:
	match wstate:
		Weapon.CYCLING:
			if time >= next_shot_t - 0.00001:
				var over := time - next_shot_t
				if mag > 0:
					wstate = Weapon.IDLE
					emit({"t": "latch"})
				else:
					wstate = Weapon.EMPTY
					dry_t = 0.0
					emit({"t": "empty"})
				if reload_wanted or (mag == 0 and auto_reload):
					_begin_reload(over)
		Weapon.RELOADING:
			# a hit or a sprint holds a reload where it is
			if stun_t <= 0.0 and not sprinting:
				reload_t += dt
			if not reload_moved and reload_t >= reload_len * T.reload_transfer:
				reload_moved = true
				var moved := mini(T.mag_size - mag, reserve)
				mag += moved
				reserve -= moved
				emit({"t": "reload_transfer", "id": reload_id, "moved": moved})
			if reload_t >= reload_len:
				wstate = Weapon.IDLE if mag > 0 else Weapon.EMPTY
				next_shot_t = minf(next_shot_t, time)
				emit({"t": "reload_done", "id": reload_id})
				if wstate == Weapon.IDLE:
					emit({"t": "latch"})
		Weapon.EMPTY:
			dry_t += dt
			if auto_reload and reserve > 0 and stun_t <= 0.0 and not sprinting and dry_t >= 0.25:
				_begin_reload(0.0)
			elif reserve <= 0 and waves_on and phase == Phase.FIGHT and dry_t >= T.dry_resupply:
				# nothing left at all: the suit makes a few rounds so the room can be finished
				reserve += T.dry_rounds
				dry_t = 0.0
				emit({"t": "resupply", "rounds": T.dry_rounds})
		Weapon.IDLE:
			if reload_wanted:
				_begin_reload(0.0)


func _request_reload() -> void:
	if mag >= T.mag_size or reserve <= 0 or wstate == Weapon.RELOADING:
		return
	if wstate == Weapon.CYCLING:
		# wait for the round that is seating
		reload_wanted = true
		return
	_begin_reload(0.0)


## Starts a reload that is already `over` seconds old.
func _begin_reload(over: float) -> void:
	reload_wanted = false
	if mag >= T.mag_size or reserve <= 0 or stun_t > 0.0 or sprinting:
		return
	reload_id += 1
	reload_from_empty = mag == 0
	reload_len = T.reload_empty if reload_from_empty else T.reload_partial
	reload_t = maxf(over, 0.0)
	reload_moved = false
	wstate = Weapon.RELOADING
	pending_t = -1.0
	emit({"t": "reload_start", "id": reload_id, "empty": reload_from_empty, "len": reload_len})


## A hit or a sprint breaks into a reload. Before the rounds have changed
## hands it is as if it never began; after, only the seating is left to do.
func _break_reload() -> void:
	reload_wanted = false
	if wstate != Weapon.RELOADING or reload_moved:
		return
	wstate = Weapon.IDLE if mag > 0 else Weapon.EMPTY
	dry_t = 0.0
	emit({"t": "reload_cancel", "id": reload_id})


# ------------------------------------------------- sprint, aim, shoulder, zoom

func _requests(c: Controls) -> void:
	var moving := c.move.length() > 0.4
	var aim_pressed := c.aim and not _aim_was
	_aim_was = c.aim
	if not c.aim:
		_aim_stale = false

	# sprint: a click starts it and it lasts while she keeps moving; on a
	# keyboard it lasts while the key is down
	var want_sprint := sprinting
	if c.sprint and moving and stun_t <= 0.0:
		want_sprint = true
	if c.sprint_hold and moving and stun_t <= 0.0 and not _aim_on:
		want_sprint = true
		_sprint_held = true
	elif _sprint_held and not c.sprint_hold:
		want_sprint = false
	if sprinting and not moving:
		want_sprint = false
	if not want_sprint:
		_sprint_held = false
	if aim_pressed and sprinting:
		# a fresh press of aim brakes a sprint
		want_sprint = false
	if want_sprint and not sprinting:
		sprinting = true
		_aim_stale = c.aim
		pending_t = -1.0
		_break_reload()
		emit({"t": "sprint", "on": true})
	elif sprinting and not want_sprint:
		sprinting = false
		emit({"t": "sprint", "on": false})

	if aim_toggle:
		if aim_pressed:
			_aim_on = not _aim_on
	else:
		_aim_on = c.aim
	var want_aim := _aim_on and not sprinting and not _aim_stale and phase != Phase.CLEAR
	if want_aim and view == View.FREE:
		_raise(c)
	elif not want_aim and view != View.FREE:
		_lower()
		if aim_toggle:
			_aim_on = false

	if c.precision and view != View.FREE:
		view = View.PRECISION if view == View.SHOULDER else View.SHOULDER
		_anchor()
		# precision is the player's own aim: assistance lets go
		assist_left = 0.0
		lock_id = -1
		emit({"t": "precision", "on": view == View.PRECISION})
	if c.swap:
		shoulder = -shoulder
		_anchor()
		emit({"t": "swap", "side": shoulder})
	if c.reload:
		_request_reload()


func _raise(c: Controls) -> void:
	view = View.SHOULDER
	raise_t = time
	ready_t = time + T.min_raise
	assist_turned = 0.0
	_anchor()
	if profile(c) != Assist.MANUAL and time - lowered_t >= T.assist_rearm:
		_acquire(profile(c) == Assist.LOCK)
	emit({"t": "ready_up"})


func _lower() -> void:
	view = View.FREE
	pending_t = -1.0
	assist_left = 0.0
	assist_id = -1
	lock_id = -1
	lowered_t = time
	_anchor()
	emit({"t": "ready_down"})


## Keeps the point under the reticle where it is while the framing changes.
func _anchor() -> void:
	anchor_on = true
	anchor_blocked = false
	anchor_point = reticle_point


# -------------------------------------------------------------------- look

func _look(c: Controls, dt: float) -> void:
	var v := c.look
	var mag := v.length()
	var out := Vector2.ZERO
	if mag > T.stick_deadzone:
		var k := pow(clampf((mag - T.stick_deadzone) / (1.0 - T.stick_deadzone), 0.0, 1.0), T.stick_curve)
		out = v / mag * k
	if invert_y:
		out.y = -out.y
	var scale := lerpf(lerpf(1.0, T.ready_look, aim_k), T.precision_look, prec_k)
	var who := profile(c)

	# crossing a robot's outline slows the stick a little. It never turns the view.
	var slow := 0.0
	if who != Assist.MANUAL and view != View.FREE and mag > T.stick_deadzone and mag < T.flick:
		var gap := PI
		var o := cam_pos
		var d := view_dir()
		for r in robots:
			if r.alive and r.wait <= 0.0:
				gap = minf(gap, r.angle_gap(o, d))
		var strength := minf(T.assist_slow, T.precision_slow) if view == View.PRECISION else T.assist_slow
		slow = strength * (1.0 - smoothstep(0.0, deg_to_rad(T.assist_margin), gap))
	assist_slow_k = move_toward(assist_slow_k, slow, dt * 3.0)
	scale *= 1.0 - assist_slow_k

	# stick rates are per second; a mouse's movement is already a distance
	var turn := Vector2(-out.x * deg_to_rad(T.stick_h) * scale * dt - c.look_delta.x,
		out.y * deg_to_rad(T.stick_v) * scale * dt - c.look_delta.y)

	# the one correction after a fresh raise
	if assist_left > 0.0:
		var target := robot_by_id(assist_id)
		var to := assist_point - cam_pos
		var err := Vector2(wrapf(yaw_of(to) - cam_yaw, -PI, PI), pitch_of(to) - cam_pitch)
		var opposed := turn.length() > 0.0001 and turn.normalized().dot(err.normalized()) < -0.3
		if target == null or not target.alive or opposed or err.length() < 0.0005 \
				or view == View.PRECISION or not _sees(cam_pos, assist_point):
			assist_left = 0.0
		else:
			var give := minf(assist_budget * minf(dt, assist_left) / T.assist_time, err.length())
			give = minf(give, deg_to_rad(T.assist_cap) - deg_to_rad(assist_turned))
			if give > 0.0:
				var by := err.normalized() * give
				turn += by
				assist_turned += rad_to_deg(give)
			assist_left -= dt

	# body lock: the view follows one torso until something breaks it
	if lock_id >= 0:
		var held := robot_by_id(lock_id)
		if held == null or not held.alive or view != View.SHOULDER or mag >= T.flick or not _sees(cam_pos, held.core_point()):
			lock_id = -1
			emit({"t": "lock", "on": false})
		else:
			var to2 := held.core_point() - cam_pos
			var err2 := Vector2(wrapf(yaw_of(to2) - cam_yaw, -PI, PI), pitch_of(to2) - cam_pitch)
			turn += err2.limit_length(deg_to_rad(T.lock_rate) * dt)

	cam_yaw = wrapf(cam_yaw + turn.x, -PI, PI)
	cam_pitch = clampf(cam_pitch + turn.y, deg_to_rad(T.pitch_min), deg_to_rad(T.pitch_max))


## Picks the torso a fresh raise may correct toward, if there is one: live,
## on screen, within range and a few degrees of the centre, in clear view and
## with a clear lane from the muzzle. The best score wins; ties go to the
## lower id.
func _acquire(lock: bool) -> void:
	assist_id = -1
	var best := 1.0e9
	var o := cam_pos
	var d := view_dir()
	for r in robots:
		if not r.alive or r.wait > 0.0:
			continue
		var p := r.core_point()
		var to := p - o
		var dist := to.length()
		var angle := rad_to_deg(d.angle_to(to))
		if dist > T.assist_range or angle > T.assist_angle or not on_screen(p):
			continue
		if not _sees(o, p) or not _sees(mount() + dir_of(yaw_of(to)) * BORE_LENGTH, p):
			continue
		var score := 0.8 * pow(angle / T.assist_angle, 2.0) + 0.2 * pow(dist / T.assist_range, 2.0)
		if score < best - 0.000001 or (absf(score - best) <= 0.000001 and r.id < assist_id):
			best = score
			assist_id = r.id
			assist_point = p
	if assist_id < 0:
		return
	if lock:
		lock_id = assist_id
		emit({"t": "lock", "on": true, "id": lock_id})
		return
	# no correction if the reticle is already on that robot
	if reticle_robot == assist_id:
		return
	var to2 := assist_point - o
	var err := Vector2(wrapf(yaw_of(to2) - cam_yaw, -PI, PI), pitch_of(to2) - cam_pitch).length()
	assist_budget = minf(err, deg_to_rad(T.assist_cap))
	assist_left = T.assist_time
	corrections += 1


## Nothing of the room stands between two points.
func _sees(from: Vector3, to: Vector3) -> bool:
	var gap := to - from
	var dist := gap.length()
	if dist < 0.01:
		return true
	return world.ray(from, gap / dist, dist)["kind"] == "none"


# ---------------------------------------------------------------- movement

func _move(c: Controls, dt: float) -> void:
	var before := pos
	var stick := c.move.limit_length(1.0)
	var mag := stick.length()
	if mag < 0.12 or stun_t > 0.0:
		mag = 0.0
	var want := dir_of(cam_yaw) * stick.y + right_of(cam_yaw) * stick.x
	want = want.normalized() if mag > 0.0 else Vector3.ZERO
	var old_yaw := hull_yaw
	if view != View.FREE:
		# ready: she strafes, facing where the cannon points. Her legs follow
		# her upper body once it has twisted far enough.
		var top := T.walk_speed * lerpf(T.ready_strafe, T.precision_strafe, prec_k)
		var target := want * top * mag
		var braking := target.length() < vel.length() - 0.01 or target.dot(vel) < 0.0
		vel = vel.move_toward(target, T.walk_speed * T.ready_strafe / (T.aim_stop_time if braking else T.aim_accel_time) * dt)
		var tw := twist()
		var lim := deg_to_rad(T.twist_limit)
		if absf(tw) > lim:
			hull_yaw = rotate_toward(hull_yaw, turret_yaw - signf(tw) * lim * 0.5, deg_to_rad(T.aim_hull_turn) * dt)
	else:
		# free: her legs turn to the way she is told to go, then carry her
		var top2 := T.sprint_speed if sprinting else T.walk_speed
		var ahead := 0.0
		if mag > 0.0:
			hull_yaw = rotate_toward(hull_yaw, yaw_of(want), deg_to_rad(T.sprint_turn if sprinting else T.hull_turn) * dt)
			ahead = top2 * (1.0 if sprinting else mag) * clampf((dir_of(hull_yaw).dot(want) - 0.25) / 0.6, 0.0, 1.0)
		var target2 := dir_of(hull_yaw) * ahead
		var gaining := target2.length() > vel.length()
		vel = vel.move_toward(target2, T.walk_speed / (T.accel_time if gaining else T.stop_time) * dt)
	hull_yaw = wrapf(hull_yaw, -PI, PI)
	turning = wrapf(hull_yaw - old_yaw, -PI, PI) / maxf(dt, 0.0001)
	speed = vel.dot(dir_of(hull_yaw))
	strafe = vel.dot(right_of(hull_yaw))

	pos += vel * dt
	if slide.length_squared() > 0.00001:
		pos += slide * dt
		slide *= exp(-dt / 0.2)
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
	if vel.length() > 0.15 or absf(turning) > 0.6:
		step_dist += vel.length() * dt + absf(turning) * 0.22 * dt
		var stride := T.stride * (1.3 if sprinting else 1.0)
		if step_dist >= stride:
			step_dist -= stride
			step_foot = 1 - step_foot
			emit({"t": "step", "foot": step_foot, "pos": pos + right_of(hull_yaw) * (0.16 if step_foot == 1 else -0.16),
				"heavy": sprinting or vel.length() > T.walk_speed * 0.8})


## After she falls: let everything settle.
func _coast(dt: float) -> void:
	vel = vel.move_toward(Vector3.ZERO, dt * 6.0)
	speed = 0.0
	strafe = 0.0
	if slide.length_squared() > 0.00001:
		pos = world.resolve(pos + slide * dt, T.player_radius, false)
		slide *= exp(-dt / 0.2)
	ground_speed = 0.0


func hurt(dmg: float, dir: Vector3, from_id: int) -> void:
	if phase != Phase.FIGHT:
		return
	hp -= dmg
	since_hurt = 0.0
	stun_t = T.stun_time
	pending_t = -1.0
	_break_reload()
	slide += Vector3(dir.x, 0, dir.z).normalized() * 6.5
	emit({"t": "hurt", "dmg": dmg, "dir": dir, "id": from_id, "hp": hp})
	if hp <= 0.0:
		hp = 0.0
		phase = Phase.DEAD
		phase_t = 0.0
		sprinting = false
		if view != View.FREE:
			_lower()
		need_release = true
		emit({"t": "dead"})


func robot_destroyed(r: RobotSim) -> void:
	kills += 1
	_shot_kills += 1
	best_multi = maxi(best_multi, _shot_kills)
	emit({"t": "robot_dead", "id": r.id, "pos": r.pos, "cause": r.cause, "kind": r.kind})


# ------------------------------------------------------------------- bolts

## A carrier's shot: it flies straight and can be side-stepped.
func fire_bolt(from: Vector3, dir: Vector3, owner: int) -> void:
	bolts.append({"pos": from, "dir": dir, "life": 4.0, "id": owner})
	emit({"t": "bolt", "id": owner, "from": from, "dir": dir})


func _bolts(dt: float) -> void:
	var keep: Array[Dictionary] = []
	for b in bolts:
		var from: Vector3 = b["pos"]
		var dir: Vector3 = b["dir"]
		var reach := T.carrier_bolt_speed * dt
		var wall := world.ray(from, dir, reach)
		var stop: float = wall["dist"]
		# her body: an upright capsule
		var hit := RobotSim.ray_capsule(from, dir, pos + Vector3(0, 0.45, 0), pos + Vector3(0, 1.55, 0), 0.5)
		if phase != Phase.DEAD and hit >= 0.0 and hit <= stop:
			hurt(T.carrier_bolt, dir, b["id"])
			emit({"t": "bolt_hit", "pos": from + dir * hit, "normal": -dir, "kind": "player"})
			continue
		if wall["kind"] != "none":
			emit({"t": "bolt_hit", "pos": wall["pos"], "normal": wall["normal"], "kind": wall["kind"]})
			continue
		b["pos"] = from + dir * reach
		b["life"] = float(b["life"]) - dt
		if float(b["life"]) > 0.0:
			keep.append(b)
	bolts = keep


# ------------------------------------------------------------------ camera

## The kick from a shot: up over T.recoil_rise seconds, gone by T.recoil_settle.
func _recoil() -> void:
	var t := time - last_shot_t
	recoil_pitch = 0.0
	if still_camera or t < 0.0 or t >= T.recoil_settle:
		return
	var peak := deg_to_rad(T.recoil)
	if t < T.recoil_rise:
		recoil_pitch = peak * smooth(t / maxf(T.recoil_rise, 0.0001))
	else:
		recoil_pitch = peak * (1.0 - smooth((t - T.recoil_rise) / maxf(T.recoil_settle - T.recoil_rise, 0.0001)))


func _cam_pivot() -> Vector3:
	return pos + Vector3(0, T.cam_pivot, 0)


func _frame_side(aim: float, prec: float) -> float:
	return lerpf(lerpf(T.free_side, T.ready_side, aim), T.precision_side, prec)


func _frame_dist(aim: float, prec: float) -> float:
	return lerpf(lerpf(T.cam_dist, T.ready_dist, aim), T.precision_dist, prec)


## Where the camera would sit in open space for these blends and this view.
func _cam_ideal(aim: float, prec: float, side: float, yaw: float, pitch: float) -> Vector3:
	return _cam_pivot() + right_of(yaw) * _frame_side(aim, prec) * side - dir_of(yaw, pitch) * _frame_dist(aim, prec)


func _update_camera(dt: float) -> void:
	var a0 := smooth(aim_k)
	var p0 := smooth(prec_k)
	var s0 := side_k
	if dt > 0.0:
		var want_aim := 1.0 if view != View.FREE else 0.0
		aim_k = move_toward(aim_k, want_aim, dt / maxf(T.aim_blend if want_aim > aim_k else T.lower_blend, 0.001))
		prec_k = move_toward(prec_k, 1.0 if view == View.PRECISION else 0.0, dt / maxf(T.lower_blend, 0.001))
		side_k = move_toward(side_k, shoulder, dt * 2.0 / maxf(T.swap_blend, 0.001))
	else:
		aim_k = 1.0 if view != View.FREE else 0.0
		prec_k = 1.0 if view == View.PRECISION else 0.0
		side_k = shoulder
	var a1 := smooth(aim_k)
	var p1 := smooth(prec_k)
	var s1 := side_k

	# while the framing blends, turn the view just enough that the anchored
	# point keeps its place on the screen. Whatever the stick has added since
	# stays added.
	if anchor_on:
		var total := cam_pitch + recoil_pitch
		var from := anchor_point - _cam_ideal(a0, p0, s0, cam_yaw, total)
		var off_yaw := wrapf(cam_yaw - yaw_of(from), -PI, PI)
		var off_pitch := total - pitch_of(from)
		var yaw := cam_yaw
		var pitch := total
		for i in 4:
			var to := anchor_point - _cam_ideal(a1, p1, s1, yaw, pitch)
			yaw = yaw_of(to) + off_yaw
			pitch = pitch_of(to) + off_pitch
		var seen := anchor_point - _cam_ideal(a1, p1, s1, yaw, pitch)
		if from.length() < 1.0 or world.ray(anchor_point - seen, seen.normalized(), seen.length() - 0.3)["kind"] != "none":
			# scenery has come between: let the point go rather than turn through a wall
			anchor_on = false
			anchor_blocked = true
		else:
			cam_yaw = wrapf(yaw, -PI, PI)
			cam_pitch = clampf(pitch - recoil_pitch, deg_to_rad(T.pitch_min), deg_to_rad(T.pitch_max))
		var settled := is_equal_approx(aim_k, 1.0 if view != View.FREE else 0.0) \
			and is_equal_approx(prec_k, 1.0 if view == View.PRECISION else 0.0) and is_equal_approx(side_k, shoulder)
		if settled:
			anchor_on = false

	var f := view_dir()
	var r := right_of(cam_yaw)
	var pivot := _cam_pivot()
	var clear := T.probe_radius + T.probe_margin
	# the shoulder: pull in from scenery at once, ease back out
	var side := _frame_side(a1, p1) * s1
	if absf(side) > 0.001:
		var sh := world.ray(pivot, r * signf(side), absf(side) + clear)
		var room := maxf(float(sh["dist"]) - clear, 0.0)
		if room < cam_side_room or dt <= 0.0:
			cam_side_room = room
		else:
			cam_side_room = move_toward(cam_side_room, room, dt * T.ready_side / maxf(T.probe_extend, 0.001))
		side = signf(side) * minf(absf(side), cam_side_room)
	var from_shoulder := pivot + r * side
	# the boom behind her: the same
	var want := _frame_dist(a1, p1)
	var gap := float(world.ray(from_shoulder, -f, want + clear)["dist"])
	var room2 := maxf(gap - clear, clampf(gap - 0.13, 0.0, 0.3))
	if room2 < cam_arm_room or dt <= 0.0:
		cam_arm_room = room2
	else:
		cam_arm_room = move_toward(cam_arm_room, room2, dt * 5.0)
	cam_arm = minf(want, cam_arm_room)
	# squeezed against a wall the camera would sit on her helmet, so it climbs
	# and looks over it instead. It keeps looking the same way.
	var lift_want := T.cam_lift * smoothstep(0.3, 0.75, 1.0 - cam_arm / maxf(want, 0.01))
	cam_lift = lift_want if dt <= 0.0 else move_toward(cam_lift, lift_want, dt * 3.0)
	var top := from_shoulder + Vector3(0, cam_lift, 0)
	var arm := cam_arm
	if cam_lift > 0.01:
		var gap2 := float(world.ray(top, -f, cam_arm + clear)["dist"])
		arm = minf(arm, maxf(gap2 - clear, clampf(gap2 - 0.13, 0.0, 0.3)))
	cam_pos = top - f * arm
	cam_pos.y = maxf(cam_pos.y, 0.3)
	cam_fov = lerpf(lerpf(T.cam_fov, T.ready_fov, a1), T.precision_fov, p1)


# ------------------------------------------------- the mark and the firing lane

## The point under the centre of the screen: the first thing the camera's ray
## meets beyond her, or a point at full range.
func _find_reticle() -> void:
	var d := view_dir()
	# start beyond her so the ray cannot catch what is between her and the camera
	var o := cam_pos + d * (cam_arm + 0.5)
	var wall := world.ray(o, d, T.shot_range)
	var best: float = wall["dist"]
	reticle_zone = "world" if wall["kind"] != "none" else "none"
	reticle_robot = -1
	for r in robots:
		if not r.alive or r.wait > 0.0:
			continue
		var h := r.hit_test(o, d, best)
		if not h.is_empty():
			best = h["dist"]
			reticle_robot = r.id
			reticle_zone = h["zone"]
	reticle_point = o + d * best
	reticle_dist = best


## Her upper body swings the cannon onto the mark. It is quick but not
## instant, and a shot waits for it.
func _swing(dt: float) -> void:
	var want_yaw := hull_yaw
	var want_pitch := CARRY_PITCH
	if view != View.FREE and phase != Phase.DEAD:
		var to := _swing_point() - mount()
		want_yaw = yaw_of(to)
		want_pitch = pitch_of(to)
		# her waist only turns so far: past that the legs must come round
		var lim := deg_to_rad(T.twist_max)
		want_yaw = hull_yaw + clampf(wrapf(want_yaw - hull_yaw, -PI, PI), -lim, lim)
	var dy := wrapf(want_yaw - turret_yaw, -PI, PI)
	var dp := want_pitch - cannon_pitch
	var gap := Vector2(dy, dp).length()
	var step_max := deg_to_rad(T.swing) * dt
	if gap <= step_max or gap < 0.00001:
		turret_yaw = wrapf(want_yaw, -PI, PI)
		cannon_pitch = want_pitch
	else:
		turret_yaw = wrapf(turret_yaw + dy / gap * step_max, -PI, PI)
		cannon_pitch += dp / gap * step_max
	aligned = false
	if view != View.FREE:
		var to2 := _swing_point() - mount()
		aligned = to2.length() > 0.01 and rad_to_deg(cannon_dir().angle_to(to2)) <= T.align


## Where the cannon is swung to point: the mark, or, when the mark is on
## something right in front of her, a point further out along the same line
## of sight. Without this a wall at arm's length would wrench the barrel
## round to point at it. The shot itself always goes to the mark.
func _swing_point() -> Vector3:
	var d := view_dir()
	var along := (reticle_point - cam_pos).dot(d)
	return cam_pos + d * maxf(along, cam_arm + SWING_NEAR)


## Checks the lane a shot would take. First the barrel itself, swept from her
## body out to the mount and on to the muzzle, which catches a barrel pushed
## through a thin wall. Then the line from the muzzle to the mark.
func _find_lane() -> void:
	lane = "clear"
	lane_point = reticle_point
	lane_zone = "none"
	lane_robot = -1
	if view == View.FREE:
		return
	var m := mount()
	var z := muzzle()
	var body := Vector3(pos.x, m.y, pos.z)
	for seg: Array in [[body, m], [m, z]]:
		var gap: Vector3 = (seg[1] as Vector3) - (seg[0] as Vector3)
		var hit := world.ray(seg[0], gap.normalized(), gap.length() + 0.06)
		if hit["kind"] != "none":
			lane = "mount"
			lane_point = hit["pos"]
			return
	var to := reticle_point - z
	var dist := to.length()
	if dist < 0.05 or to.dot(cannon_dir()) <= 0.0:
		lane = "behind"
		lane_point = z
		return
	var dir := to / dist
	var wall := world.ray(z, dir, dist)
	if wall["kind"] != "none" and float(wall["dist"]) < dist - 0.25:
		lane = "scenery"
		lane_point = wall["pos"]
		return
	# what the shot would touch first
	var best: float = dist + 0.3
	lane_zone = reticle_zone if reticle_robot < 0 else "none"
	for r in robots:
		if not r.alive or r.wait > 0.0:
			continue
		var h := r.hit_test(z, dir, best)
		if not h.is_empty():
			best = h["dist"]
			lane_robot = r.id
			lane_zone = h["zone"]
			lane_point = h["pos"]


# ----------------------------------------------------------------- trigger

func _trigger() -> void:
	if trig_pressed:
		if view == View.FREE or sprinting:
			pass                       # not ready: the press does nothing
		elif stun_t > 0.0:
			_refuse("stunned", "unavailable")
		elif wstate == Weapon.RELOADING:
			_refuse("reloading", "unavailable")
		elif wstate == Weapon.EMPTY:
			_refuse("empty", "dry")
			if reserve > 0:
				_request_reload()
		elif maxf(next_shot_t, ready_t) - time > T.buffer:
			# well before the cannon is ready: a quiet cue, nothing kept
			_refuse("cycling" if next_shot_t > ready_t else "raising", "unavailable")
		else:
			pending_t = time
	if pending_t < 0.0:
		return
	if can_fire():
		if lane != "clear":
			# a press against cover is thrown away: it must never fire later
			_refuse("blocked: " + lane, "blocked")
		else:
			_commit()
	elif time - pending_t > T.buffer + 0.00001:
		_refuse("late", "unavailable")


func _refuse(why: String, cue: String) -> void:
	pending_t = -1.0
	reject = why
	emit({"t": cue, "why": why})


## One shot: spend the round, find what it touches in order, then start the
## cycle and the recoil. Everything else learns of it from the one event.
func _commit() -> void:
	pending_t = -1.0
	reject = ""
	mag -= 1
	shot_id += 1
	shots += 1
	_shot_kills = 0
	var from := muzzle()
	var dir := (reticle_point - from).normalized()
	var contacts: Array[Dictionary] = []
	var done := {}
	var o := from
	var left := T.shot_range
	var pierced := 0
	var end := from + dir * left
	while true:
		var wall := world.ray(o, dir, left)
		var best: float = wall["dist"]
		var who: RobotSim = null
		var touch := {}
		for r in robots:
			if not r.alive or r.wait > 0.0 or done.has(r.id):
				continue
			var h := r.hit_test(o, dir, best)
			if not h.is_empty():
				best = h["dist"]
				who = r
				touch = h
		end = o + dir * best
		if who == null:
			if wall["kind"] != "none":
				contacts.append({"kind": "world", "surface": wall["kind"], "zone": "", "id": -1, "pos": end,
					"normal": wall["normal"], "outcome": "stop"})
			break
		done[who.id] = true
		var result := who.take_shot(touch["zone"], end, dir)
		contacts.append({"kind": who.kind, "zone": touch["zone"], "id": who.id, "pos": end, "normal": -dir,
			"outcome": result["outcome"]})
		if not result["soft"] or pierced >= T.pierce:
			break
		# through a soft target: on along the same line with what range is left
		pierced += 1
		left -= best
		o = end
	last_shot_t = time
	next_shot_t = time + T.cycle
	wstate = Weapon.CYCLING
	best_multi = maxi(best_multi, _shot_kills)
	emit({"t": "shot", "id": shot_id, "time": time, "from": from, "dir": dir, "to": end, "contacts": contacts,
		"next": next_shot_t, "mag": mag})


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
				if wave + 1 >= T.waves.size():
					if wave_t >= 1.6:
						phase = Phase.CLEAR
						phase_t = 0.0
						emit({"t": "clear"})
				elif wave_t >= T.wave_gap:
					_spawn_wave(wave + 1)


func _spawn_wave(n: int) -> void:
	wave = n
	wave_live = true
	var kinds: String = T.waves[n]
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
	for i in kinds.length():
		var r := RobotSim.new(self, next_id, order[i % order.size()], 0.4 + i * 1.6, "carrier" if kinds[i] == "c" else "scout")
		next_id += 1
		robots.append(r)
		emit({"t": "spawn", "id": r.id, "pipe": r.pipe, "kind": r.kind})
	# each wave starts with the spare rounds topped up
	if reserve < T.reserve:
		reserve = T.reserve
		emit({"t": "restock", "rounds": T.reserve})
	emit({"t": "wave", "n": n, "count": kinds.length()})
