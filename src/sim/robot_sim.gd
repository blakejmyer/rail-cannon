class_name RobotSim
extends RefCounted
## One industrial walker: where it is, what it has left and what it is doing.
## Pure rules, no scenery: robot_view.gd draws it from these fields.
##
## It faces along yaw (0 is north, -Z). In its own space +X is its right,
## +Y up and -Z ahead. Its right arm is "arm_r".

enum St { EMERGE, WALK, WINDUP, SLAM, RECOVER, STAGGER, DOWN, RAM_WINDUP, RAM, DEAD }

const LIMBS: Array[String] = ["arm_l", "arm_r", "leg_l", "leg_r"]

var id := 0
var pos := Vector3.ZERO
var yaw := 0.0
var st := St.EMERGE
var st_t := 0.0
## What it still has. Losing "head" or "core" destroys it.
var has := {"arm_l": true, "arm_r": true, "leg_l": true, "leg_r": true}
var armor := 3
var pipe := 0
var alive := true
var dead_t := 0.0
## What destroyed it: "lance", "rail", "pulse" or "scrap".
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
## Whether this attack's wind-up began where the player could not see it.
var windup_offscreen := false

var _sim: Sim
var _step_side := 0


func _init(sim: Sim, robot_id: int, from_pipe: int, delay: float) -> void:
	_sim = sim
	id = robot_id
	pipe = from_pipe
	wait = delay
	armor = sim.T.robot_armor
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


## 0 standing, 1 flat on the ground: eased by the view.
func low() -> bool:
	return crawling() or st == St.DOWN


func attacking() -> bool:
	return st == St.WINDUP or st == St.RAM_WINDUP or st == St.RAM


## How far through a wind-up it is, 0 to 1.
func windup_k() -> float:
	if st == St.WINDUP:
		return clampf(st_t / _sim.T.robot_windup, 0.0, 1.0)
	if st == St.RAM_WINDUP:
		return clampf(st_t / _sim.T.robot_ram_windup, 0.0, 1.0)
	return 0.0


func to_world(local: Vector3) -> Vector3:
	return pos + right() * local.x + Vector3.UP * local.y - forward() * local.z


## The capsules a beam can hit: [part, a, b, radius] in world space.
func shapes() -> Array:
	var out: Array = []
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
	var k := 0.62 if st == St.DOWN else 1.0
	out.append(["core", to_world(Vector3(0, 1.3 * k, 0)), to_world(Vector3(0, 2.0 * k, 0)), 0.5])
	out.append(["head", to_world(Vector3(0, 2.38 * k, -0.16)), to_world(Vector3(0, 2.46 * k, -0.2)), 0.24])
	var lift := windup_k() if st == St.WINDUP else 0.0
	if has["arm_l"]:
		out.append(["arm_l", to_world(Vector3(-0.86, 2.0 * k, 0)), to_world(Vector3(-0.95, (0.9 + lift * 1.7) * k, -lift * 0.5)), 0.27])
	if has["arm_r"]:
		out.append(["arm_r", to_world(Vector3(0.86, 2.0 * k, 0)), to_world(Vector3(0.95, (0.9 + lift * 1.7) * k, -lift * 0.5)), 0.27])
	if has["leg_l"]:
		out.append(["leg_l", to_world(Vector3(-0.42, 1.15 * k, 0)), to_world(Vector3(-0.46, 0.1, 0)), 0.23])
	if has["leg_r"]:
		out.append(["leg_r", to_world(Vector3(0.42, 1.15 * k, 0)), to_world(Vector3(0.46, 0.1, 0)), 0.23])
	return out


## Where to point to hit its head and its chest.
func head_point() -> Vector3:
	if crawling():
		return to_world(Vector3(0, 1.0, -0.9))
	return to_world(Vector3(0, 2.42 * (0.62 if st == St.DOWN else 1.0), -0.18))


func core_point() -> Vector3:
	if crawling():
		return to_world(Vector3(0, 0.72, -0.05))
	return to_world(Vector3(0, 1.65 * (0.62 if st == St.DOWN else 1.0), 0))


## The nearest capsule the ray passes through: {part, dist, pos} or {}.
func hit_test(origin: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	if not alive:
		return {}
	var best := {}
	var best_d := max_dist
	for s: Array in shapes():
		var d := _ray_capsule(origin, dir, s[1], s[2], s[3])
		if d >= 0.0 and d < best_d:
			best_d = d
			best = {"part": s[0], "dist": d, "pos": origin + dir * d}
	return best


## Smallest angle, in radians, between the ray and its head, chest or hips.
func angle_from(origin: Vector3, dir: Vector3) -> float:
	var best := PI
	for p: Vector3 in [head_point(), core_point()]:
		var to := p - origin
		if to.dot(dir) <= 0.0:
			continue
		best = minf(best, dir.angle_to(to))
	return best


static func _ray_capsule(o: Vector3, d: Vector3, a: Vector3, b: Vector3, r: float) -> float:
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
	st_t += dt
	var T := _sim.T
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
			if arms() == 0 and legs() == 0:
				_die("scrap")
				return
			var steer := want + _sim.world.steer_round(pos, want, T.robot_radius, 3.5) + _crowd()
			steer.y = 0.0
			steer = steer.normalized() if steer.length() > 0.01 else want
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
		St.WINDUP:
			_turn_to(want, T.robot_windup_turn, dt)
			if arms() == 0 and not crawling():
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
			if st_t >= T.robot_stagger:
				_go(St.WALK)
		St.DOWN:
			if st_t >= T.robot_down:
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
	windup_offscreen = not _sim.on_screen(core_point())
	_sim.emit({"t": "windup", "id": id, "pos": pos, "offscreen": windup_offscreen, "ram": next == St.RAM_WINDUP})
	if windup_offscreen:
		_sim.reflex()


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

## A cannon shot lands on one of its parts. stage is 1, 2 or 3.
func take_hit(part: String, stage: int, at: Vector3, dir: Vector3) -> void:
	if not alive:
		return
	flash = 1.0
	_sim.emit({"t": "robot_hit", "id": id, "part": part, "pos": at, "stage": stage, "dir": dir})
	var flat := Vector3(dir.x, 0, dir.z).normalized()
	if part == "head" or part == "core":
		if stage >= 2:
			push = flat * 3.0
			_die("rail" if stage == 3 else "lance")
			return
		armor -= 1
		if armor <= 0:
			push = flat * 2.0
			_die("pulse")
			return
	elif stage >= 2 and has.get(part, false):
		has[part] = false
		_sim.limbs_cut += 1
		_sim.emit({"t": "limb", "id": id, "limb": part, "pos": at, "dir": dir})
		if arms() == 0 and legs() == 0:
			_die("scrap")
			return
	# every hit that does not kill it knocks it out of what it was doing
	if st != St.DOWN:
		push = flat * (1.6 if stage == 1 else 2.4)
		if wait <= 0.0:
			_go(St.STAGGER)
			if stage >= 2:
				st_t = -0.25
			_sim.emit({"t": "robot_stagger", "id": id})


## The steam of a perfect vent throws it down.
func knock_down(from: Vector3) -> void:
	if not alive:
		return
	var away := pos - from
	away.y = 0.0
	push = away.normalized() * 4.5
	flash = 0.6
	_go(St.DOWN)
	_sim.emit({"t": "robot_down", "id": id, "pos": pos})
