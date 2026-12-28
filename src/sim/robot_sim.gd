class_name RobotSim
extends RefCounted
## One industrial walker: where it is, what it has left and what it is doing.
## Pure rules, no scenery: robot_view.gd draws it from these fields.
##
## It faces along yaw (0 is north, -Z). In its own space +X is its right,
## +Y up and -Z ahead. Its right arm is "arm_r".

enum St { EMERGE, WALK, WINDUP, SLAM, RECOVER, STAGGER, RAM_WINDUP, RAM, AIM, DEAD }

const LIMBS: Array[String] = ["arm_l", "arm_r", "leg_l", "leg_r"]

var id := 0
## "scout": bare, one shot to the body ends it. "carrier": a shield on its
## left arm covers its body from the front; the joint that holds the shield
## shows beside it.
var kind := "scout"
## The carrier's shield: still held, how many times it has been hit, and how
## far (0 to 1) a hit has knocked it aside for the moment.
var shield := false
var fractures := 0
var shield_open := 0.0
var shot_cd := 0.0
var aim_at := Vector3.ZERO
var pos := Vector3.ZERO
var yaw := 0.0
var st := St.EMERGE
var st_t := 0.0
## What it still has. Losing "head" or "core" destroys it.
var has := {"arm_l": true, "arm_r": true, "leg_l": true, "leg_r": true}
var pipe := 0
var alive := true
var dead_t := 0.0
## What destroyed it: "rail" or "scrap".
var cause := ""
## Distance walked, for footfalls and the walk cycle.
var walk_dist := 0.0
var speed := 0.0
## Seconds before it leaves its starting place deep in the pipe.
var wait := 0.0
var push := Vector3.ZERO
var ram_dir := Vector3.ZERO
var ram_hit := false
var flash := 0.0

## Held still, for the tests and the practice dummies.
var frozen := false

var _sim: Sim
var _step_side := 0


func _init(sim: Sim, robot_id: int, from_pipe: int, delay: float, what := "scout") -> void:
	_sim = sim
	id = robot_id
	pipe = from_pipe
	wait = delay
	kind = what
	shield = kind == "carrier"
	pos = sim.world.pipe_point(pipe, 11.0)
	var d: Vector3 = sim.world.pipes[pipe]["dir"]
	yaw = atan2(-d.x, -d.z)


func forward() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))


func right() -> Vector3:
	return Vector3(cos(yaw), 0, -sin(yaw))


func arms() -> int:
	return int(has["arm_l"]) + int(has["arm_r"])


func legs() -> int:
	return int(has["leg_l"]) + int(has["leg_r"])


func crawling() -> bool:
	return legs() < 2


func low() -> bool:
	return crawling()


func attacking() -> bool:
	return st == St.WINDUP or st == St.RAM_WINDUP or st == St.RAM or st == St.AIM


## How far through a wind-up it is, 0 to 1.
func windup_k() -> float:
	if st == St.WINDUP:
		return clampf(st_t / _sim.T.robot_windup, 0.0, 1.0)
	if st == St.RAM_WINDUP:
		return clampf(st_t / _sim.T.robot_ram_windup, 0.0, 1.0)
	if st == St.AIM:
		return clampf(st_t / _sim.T.carrier_windup, 0.0, 1.0)
	return 0.0


func to_world(local: Vector3) -> Vector3:
	return pos + right() * local.x + Vector3.UP * local.y - forward() * local.z


## The capsules a shot can hit: [zone, a, b, radius] in world space. A scout
## is all soft: "core", "head" and its limbs. A carrier has its "core" (body
## and head), the "actuator" that holds the shield, and "armor" (its legs and
## gun arm, which stop a shot and take no harm).
func shapes() -> Array:
	var out: Array = []
	if kind == "carrier":
		out.append(["core", to_world(Vector3(0, 1.12, 0)), to_world(Vector3(0, 2.0, 0)), 0.42])
		out.append(["core", to_world(Vector3(0, 2.38, -0.12)), to_world(Vector3(0, 2.44, -0.14)), 0.22])
		if shield:
			out.append(["actuator", actuator_point(), actuator_point() + Vector3(0, 0.12, 0), 0.2])
		out.append(["armor", to_world(Vector3(0.86, 2.0, 0)), to_world(Vector3(0.95, 1.5, -0.75)), 0.24])
		out.append(["armor", to_world(Vector3(-0.42, 1.15, 0)), to_world(Vector3(-0.46, 0.1, 0)), 0.23])
		out.append(["armor", to_world(Vector3(0.42, 1.15, 0)), to_world(Vector3(0.46, 0.1, 0)), 0.23])
		return out
	if crawling():
		out.append(["core", to_world(Vector3(0, 0.6, 0.35)), to_world(Vector3(0, 0.85, -0.45)), 0.5])
		out.append(["head", to_world(Vector3(0, 1.0, -0.85)), to_world(Vector3(0, 1.05, -0.95)), 0.24])
		if has["arm_l"]:
			out.append(["arm_l", to_world(Vector3(-0.8, 0.8, -0.45)), to_world(Vector3(-0.9, 0.2, -1.25)), 0.26])
		if has["arm_r"]:
			out.append(["arm_r", to_world(Vector3(0.8, 0.8, -0.45)), to_world(Vector3(0.9, 0.2, -1.25)), 0.26])
		if has["leg_l"]:
			out.append(["leg_l", to_world(Vector3(-0.4, 0.45, 0.6)), to_world(Vector3(-0.45, 0.2, 1.5)), 0.22])
		if has["leg_r"]:
			out.append(["leg_r", to_world(Vector3(0.4, 0.45, 0.6)), to_world(Vector3(0.45, 0.2, 1.5)), 0.22])
		return out
	out.append(["core", to_world(Vector3(0, 1.15, 0)), to_world(Vector3(0, 2.0, 0)), 0.5])
	out.append(["head", to_world(Vector3(0, 2.38, -0.16)), to_world(Vector3(0, 2.46, -0.2)), 0.24])
	var lift := windup_k() if st == St.WINDUP else 0.0
	if has["arm_l"]:
		out.append(["arm_l", to_world(Vector3(-0.86, 2.0, 0)), to_world(Vector3(-0.95, 0.9 + lift * 1.7, -lift * 0.5)), 0.27])
	if has["arm_r"]:
		out.append(["arm_r", to_world(Vector3(0.86, 2.0, 0)), to_world(Vector3(0.95, 0.9 + lift * 1.7, -lift * 0.5)), 0.27])
	if has["leg_l"]:
		out.append(["leg_l", to_world(Vector3(-0.42, 1.15, 0)), to_world(Vector3(-0.46, 0.1, 0)), 0.23])
	if has["leg_r"]:
		out.append(["leg_r", to_world(Vector3(0.42, 1.15, 0)), to_world(Vector3(0.46, 0.1, 0)), 0.23])
	return out


## The shield as a flat plate: centre, the directions along its width and
## height, and half of each. Head on it covers the body exactly; a hit knocks
## it out to the carrier's left for a moment.
func shield_plate() -> Dictionary:
	if not shield:
		return {}
	var turn := shield_open * 1.2
	var along := (right() * cos(turn) + forward() * sin(turn)).normalized()
	var hinge := to_world(Vector3(-0.85, 1.45, -0.75))
	return {"c": hinge + along * 0.65, "ax": along, "ay": Vector3.UP, "hx": 0.65, "hy": 1.1}


## The joint that holds the shield: it stands out past the shield's edge.
func actuator_point() -> Vector3:
	return to_world(Vector3(-1.08, 1.72, -0.5))


## Where the carrier's bolt leaves its right arm.
func gun_point() -> Vector3:
	return to_world(Vector3(0.95, 1.5, -0.85))


## Where to point to hit its head and its chest.
func head_point() -> Vector3:
	if crawling():
		return to_world(Vector3(0, 1.0, -0.9))
	return to_world(Vector3(0, 2.42, -0.18))


func core_point() -> Vector3:
	if crawling():
		return to_world(Vector3(0, 0.72, -0.05))
	return to_world(Vector3(0, 1.65, 0))


## The first zone the ray enters: {zone, dist, pos} or {}. Where the shield
## and something behind it are entered at the same place, the shield wins.
func hit_test(origin: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	if not alive:
		return {}
	var best := {}
	var best_d := max_dist
	var plate := shield_plate()
	if not plate.is_empty():
		var d0 := _ray_plate(origin, dir, plate)
		if d0 >= 0.0 and d0 < best_d:
			best_d = d0
			best = {"zone": "shield", "dist": d0, "pos": origin + dir * d0}
	for s: Array in shapes():
		var d := ray_capsule(origin, dir, s[1], s[2], s[3])
		if d >= 0.0 and d < best_d - (0.02 if best.get("zone", "") == "shield" else 0.0):
			best_d = d
			best = {"zone": s[0], "dist": d, "pos": origin + dir * d}
	return best


## How far outside its outline the ray passes, as an angle in radians: 0 or
## less means the ray crosses it.
func angle_gap(origin: Vector3, dir: Vector3) -> float:
	var best := PI
	for s: Array in shapes():
		for p: Vector3 in [s[1], s[2]]:
			var to := p - origin
			var along := to.dot(dir)
			if along <= 0.1:
				continue
			var miss := (to - dir * along).length() - float(s[3])
			best = minf(best, atan2(miss, along))
	return best


static func _ray_plate(o: Vector3, d: Vector3, plate: Dictionary) -> float:
	var ax: Vector3 = plate["ax"]
	var ay: Vector3 = plate["ay"]
	var n := ax.cross(ay)
	var denom := d.dot(n)
	if absf(denom) < 0.00001:
		return -1.0
	var c: Vector3 = plate["c"]
	var t := (c - o).dot(n) / denom
	if t < 0.0:
		return -1.0
	var p := o + d * t - c
	if absf(p.dot(ax)) > float(plate["hx"]) or absf(p.dot(ay)) > float(plate["hy"]):
		return -1.0
	return t


static func ray_capsule(o: Vector3, d: Vector3, a: Vector3, b: Vector3, r: float) -> float:
	# closest points between the ray and the capsule's spine
	var ab := b - a
	var ao := o - a
	var ab2 := ab.dot(ab)
	var abd := ab.dot(d)
	var denom := ab2 - abd * abd
	var s := 0.0
	if denom > 0.000001:
		s = clampf((ab.dot(ao) - abd * d.dot(ao)) / denom, 0.0, 1.0)
	var p := a + ab * s
	var t := (p - o).dot(d)
	if t < 0.0:
		return -1.0
	var gap2 := (o + d * t - p).length_squared()
	if gap2 > r * r:
		return -1.0
	return maxf(t - sqrt(r * r - gap2), 0.0)


# ------------------------------------------------------------------ rules

func step(dt: float) -> void:
	flash = maxf(flash - dt * 4.0, 0.0)
	if not alive:
		dead_t += dt
		return
	if wait > 0.0:
		wait -= dt
		return
	if frozen:
		return
	st_t += dt
	var T := _sim.T
	shot_cd = maxf(shot_cd - dt, 0.0)
	# a struck shield is thrown wide, then comes back just before it recovers
	var open := st == St.STAGGER and shield and st_t < T.shield_stagger - 0.12
	shield_open = move_toward(shield_open, 1.0 if open else 0.0, dt / (0.12 if open else 0.1))
	var target := _sim.pos
	var to := target - pos
	to.y = 0.0
	var dist := to.length()
	var want := to / dist if dist > 0.001 else forward()
	speed = 0.0
	# a shove from a hit or the steam dies away
	if push.length_squared() > 0.0001:
		pos += push * dt
		push = push.move_toward(Vector3.ZERO, dt * 9.0)
	match st:
		St.EMERGE:
			var d: Vector3 = _sim.world.pipes[pipe]["dir"]
			_turn_to(d, T.robot_turn, dt)
			_walk(d, _top_speed(), dt)
			if (pos - (_sim.world.pipes[pipe]["mouth"] as Vector3)).dot(d) > 1.6:
				_go(St.WALK)
		St.WALK:
			if kind == "scout" and arms() == 0 and legs() == 0:
				_die("scrap")
				return
			var steer := want + _sim.world.steer_round(pos, want, T.robot_radius, 3.5) + _crowd()
			steer.y = 0.0
			steer = steer.normalized() if steer.length() > 0.01 else want
			if kind == "carrier":
				# it keeps its shield to her, holds its distance and shoots
				_turn_to(steer if dist > T.carrier_hold else want, T.carrier_turn, dt)
				if dist > T.carrier_hold:
					_walk(forward(), T.carrier_speed * maxf(forward().dot(steer), 0.0), dt)
				if dist < T.robot_reach and forward().dot(want) > 0.6:
					_begin_windup(St.WINDUP)
				elif dist < T.carrier_range and shot_cd <= 0.0 and forward().dot(want) > 0.9 and st_t > 0.6 \
						and _sim._sees(gun_point(), _sim.pos + Vector3(0, 1.2, 0)):
					_begin_windup(St.AIM)
			else:
				_turn_to(steer, T.robot_turn * (0.6 if crawling() else 1.0), dt)
				var facing := maxf(forward().dot(steer), 0.0)
				var reach := T.robot_crawl_reach if crawling() else T.robot_reach
				if dist > reach * 0.85:
					_walk(forward(), _top_speed() * facing, dt)
				if arms() > 0:
					if dist < reach and forward().dot(want) > 0.6:
						_begin_windup(St.WINDUP)
				elif crawling():
					if dist < 1.5 and forward().dot(want) > 0.6:
						_begin_windup(St.WINDUP)
				elif dist < 8.0 and dist > 2.0 and forward().dot(want) > 0.9 and st_t > 0.8:
					_begin_windup(St.RAM_WINDUP)
				elif dist <= 2.0 and forward().dot(want) > 0.7 and st_t > 0.5:
					_begin_windup(St.RAM_WINDUP)
		St.AIM:
			# planted: it cannot turn while it winds up, which is the moment to step round it
			# it fixes on where she is a moment before it fires: keep moving and it misses
			if st_t < T.carrier_windup - T.carrier_commit:
				aim_at = _sim.pos + Vector3(0, 1.2, 0)
			if st_t >= T.carrier_windup:
				var from := gun_point()
				_sim.fire_bolt(from, (aim_at - from).normalized(), id)
				shot_cd = T.carrier_cooldown
				_go(St.RECOVER)
				st_t = T.robot_recover - T.carrier_recover
		St.WINDUP:
			_turn_to(want, T.robot_windup_turn, dt)
			if kind == "scout" and arms() == 0 and not crawling():
				_go(St.WALK)
			elif st_t >= (T.robot_windup if not crawling() else T.robot_windup * 0.85):
				_slam(dist, want)
		St.SLAM:
			if st_t >= 0.25:
				_go(St.RECOVER)
		St.RECOVER:
			if st_t >= T.robot_recover:
				_go(St.WALK)
		St.STAGGER:
			if st_t >= (T.shield_stagger if kind == "carrier" else T.robot_stagger):
				_go(St.WALK)
		St.RAM_WINDUP:
			_turn_to(want, T.robot_turn * 1.5, dt)
			if st_t >= T.robot_ram_windup:
				ram_dir = forward()
				ram_hit = false
				_go(St.RAM)
				_sim.emit({"t": "ram", "id": id, "pos": pos})
		St.RAM:
			_walk(ram_dir, T.robot_ram_speed, dt)
			if not ram_hit and dist < 1.35:
				ram_hit = true
				_sim.hurt(T.robot_ram, ram_dir, id)
				_sim.emit({"t": "slam", "id": id, "pos": pos + ram_dir * 0.8, "hit": true, "kind": "ram"})
			if st_t >= 1.5 or ram_hit:
				_go(St.RECOVER)
				st_t = -0.4       # a longer stumble after a charge
	pos = _sim.world.resolve(pos, T.robot_radius, true)
	pos.y = 0.0


func _top_speed() -> float:
	var T := _sim.T
	if legs() == 2:
		return T.robot_speed
	if legs() == 1:
		return T.robot_crawl
	return T.robot_drag


func _walk(dir: Vector3, v: float, dt: float) -> void:
	pos += dir * v * dt
	speed = v
	walk_dist += v * dt
	var stride := 0.95 if not crawling() else 0.6
	if st == St.RAM:
		stride = 1.3
	if walk_dist >= stride:
		walk_dist -= stride
		_step_side = 1 - _step_side
		_sim.emit({"t": "robot_step", "id": id, "pos": pos + right() * (0.45 if _step_side == 1 else -0.45),
			"crawl": crawling(), "run": st == St.RAM})


func _turn_to(dir: Vector3, deg_per_s: float, dt: float) -> void:
	var want := atan2(-dir.x, -dir.z)
	yaw = rotate_toward(yaw, want, deg_to_rad(deg_per_s) * dt)


## A push away from the other robots, so they do not walk as one.
func _crowd() -> Vector3:
	var out := Vector3.ZERO
	for o: RobotSim in _sim.robots:
		if o == self or not o.alive or o.wait > 0.0:
			continue
		var away := pos - o.pos
		away.y = 0.0
		var d := away.length()
		if d < 2.6 and d > 0.01:
			out += away / d * (1.0 - d / 2.6) * 1.6
	return out


func _begin_windup(next: St) -> void:
	_go(next)
	_sim.emit({"t": "windup", "id": id, "pos": pos, "ram": next == St.RAM_WINDUP, "ranged": next == St.AIM})


func _slam(dist: float, want: Vector3) -> void:
	var T := _sim.T
	var hit := false
	var kind := "slam"
	var dmg := T.robot_slam
	var reach := T.robot_slam_range
	if crawling():
		reach = T.robot_crawl_reach + 0.5
		dmg = T.robot_weak_slam if arms() > 0 else T.robot_bite
		kind = "swipe"
	elif arms() == 1:
		dmg = T.robot_weak_slam
	if dist < reach and rad_to_deg(forward().angle_to(want)) < T.robot_slam_arc:
		hit = true
		_sim.hurt(dmg, forward(), id)
	_sim.emit({"t": "slam", "id": id, "pos": pos + forward() * minf(dist, reach * 0.7), "hit": hit, "kind": kind})
	_go(St.SLAM)


func _go(next: St) -> void:
	st = next
	st_t = 0.0


func _die(why: String) -> void:
	if not alive:
		return
	alive = false
	cause = why
	st = St.DEAD
	st_t = 0.0
	_sim.robot_destroyed(self)


# --------------------------------------------------------------- being hit

## A rail shot enters one of its zones. Returns what came of it ("outcome")
## and whether the shot goes on through ("soft").
##
##   scout body or head    disabled; the shot goes on
##   scout limb            the limb is cut off; the shot goes on
##   carrier shield        its attack is broken off, it staggers, one more
##                         crack; the third breaks the shield. The shot stops.
##   carrier actuator      the shield falls for good, it staggers. The shot stops.
##   carrier core          disabled; the shot goes on
##   carrier armour        nothing; the shot stops
func take_shot(zone: String, at: Vector3, dir: Vector3) -> Dictionary:
	if not alive:
		return {"outcome": "none", "soft": true}
	flash = 1.0
	var flat := Vector3(dir.x, 0, dir.z).normalized()
	var outcome := "stop"
	var soft := false
	if zone == "shield":
		fractures += 1
		outcome = "fracture"
		if fractures >= _sim.T.shield_hits:
			shield = false
			outcome = "shield_break"
			_sim.shields_broken += 1
		push = flat * 1.6
		_go(St.STAGGER)
	elif zone == "actuator":
		shield = false
		outcome = "actuator"
		_sim.shields_broken += 1
		push = flat * 1.2
		_go(St.STAGGER)
	elif zone == "core" or zone == "head":
		outcome = "disable"
		soft = true
		push = flat * 3.0
	elif zone == "armor":
		outcome = "stop"
	elif has.get(zone, false):
		has[zone] = false
		outcome = "limb"
		soft = true
		_sim.limbs_cut += 1
		push = flat * 2.4
		if wait <= 0.0:
			_go(St.STAGGER)
	_sim.emit({"t": "robot_hit", "id": id, "kind": kind, "zone": zone, "pos": at, "dir": dir, "outcome": outcome,
		"fractures": fractures})
	if outcome == "disable":
		_die("rail")
	elif outcome == "limb":
		_sim.emit({"t": "limb", "id": id, "limb": zone, "pos": at, "dir": dir})
		if arms() == 0 and legs() == 0:
			_die("scrap")
	return {"outcome": outcome, "soft": soft}
