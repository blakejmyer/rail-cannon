class_name World
extends RefCounted
## The room as numbers: its bounds, the pipe mouths the robots walk out of and
## the wrecks that break up sight lines. The rules (sim.gd) and the scenery
## (room_view.gd) both read this, so what blocks a shot is what you see.
##
## Ground is the water surface at y = 0. North is -Z. The room is HALF_X * 2
## wide and HALF_Z * 2 deep.

const HALF_X := 20.0
const HALF_Z := 15.0
const CEILING := 20.0
const PIPE_LENGTH := 18.0
## How far each pipe sits into the water.
const PIPE_SINK := 0.9

## Each pipe: mouth (centre of the opening at water level), dir (unit vector
## out of the pipe, into the room) and radius.
var pipes: Array[Dictionary] = [
	{"mouth": Vector3(-12.2, 0, -HALF_Z), "dir": Vector3(0, 0, 1), "radius": 5.6},
	{"mouth": Vector3(0.4, 0, -HALF_Z), "dir": Vector3(0, 0, 1), "radius": 4.2},
	{"mouth": Vector3(11.6, 0, -HALF_Z), "dir": Vector3(0, 0, 1), "radius": 4.9},
	{"mouth": Vector3(HALF_X, 0, -4.6), "dir": Vector3(-1, 0, 0), "radius": 5.0},
	{"mouth": Vector3(HALF_X, 0, 7.4), "dir": Vector3(-1, 0, 0), "radius": 4.0},
]

## Each wreck is a box standing in the water: pos and half are (x, z).
var wrecks: Array[Dictionary] = [
	{"pos": Vector2(-7.5, -2.5), "half": Vector2(2.3, 1.3), "yaw": 0.35, "height": 2.5, "kind": 0},
	{"pos": Vector2(5.5, 3.0), "half": Vector2(1.6, 1.6), "yaw": -0.25, "height": 3.3, "kind": 1},
	{"pos": Vector2(-2.5, 8.5), "half": Vector2(2.7, 1.0), "yaw": 1.35, "height": 1.7, "kind": 2},
	{"pos": Vector2(11.5, -6.5), "half": Vector2(1.8, 2.5), "yaw": 0.6, "height": 2.9, "kind": 3},
]

## The ribs that climb the walls and lean in over the hall: base (on the wall,
## at water level), inward (unit, into the room) and width.
var ribs: Array[Dictionary] = []
## How far the foot of a rib stands out of its wall, and how high it is solid.
## Above that it leans in over the hall, well out of reach.
const RIB_FOOT := 1.05
const RIB_SOLID_HEIGHT := 8.0

## Every box that stops a walker, a beam and the camera: the wrecks and the
## feet of the ribs.
var solids: Array[Dictionary] = []

var player_start := Vector3(-11.0, 0.0, 9.5)
## Facing north-east, toward the middle pipe.
var player_start_yaw := -0.75


func _init() -> void:
	for z: float in [-12.0, -6.0, 0.0, 6.0, 12.0]:
		ribs.append({"base": Vector3(-HALF_X, 0, z), "inward": Vector3(1, 0, 0), "width": 1.0})
	for x: float in [-16.0, -8.0, 0.0, 8.0, 16.0]:
		ribs.append({"base": Vector3(x, 0, HALF_Z), "inward": Vector3(0, 0, -1), "width": 1.0})
	for x2: float in [-5.2, 5.65]:
		ribs.append({"base": Vector3(x2, 0, -HALF_Z), "inward": Vector3(0, 0, 1), "width": 0.8})
	ribs.append({"base": Vector3(HALF_X, 0, 1.9), "inward": Vector3(-1, 0, 0), "width": 0.8})
	solids.append_array(wrecks)
	for rb: Dictionary in ribs:
		var inward: Vector3 = rb["inward"]
		var c: Vector3 = (rb["base"] as Vector3) + inward * RIB_FOOT * 0.5
		var half_w: float = float(rb["width"]) * 0.75
		var half := Vector2(RIB_FOOT * 0.5, half_w) if absf(inward.x) > 0.5 else Vector2(half_w, RIB_FOOT * 0.5)
		solids.append({"pos": Vector2(c.x, c.z), "half": half, "yaw": 0.0, "height": RIB_SOLID_HEIGHT, "rib": true})


func pipe_centre_y(i: int) -> float:
	return float(pipes[i]["radius"]) - PIPE_SINK


## Where a robot stands d metres inside pipe i (negative d is out in the room).
func pipe_point(i: int, d: float) -> Vector3:
	var p: Dictionary = pipes[i]
	return (p["mouth"] as Vector3) - (p["dir"] as Vector3) * d


# ------------------------------------------------------------------- rays

## The first thing a ray meets. Returns dist, pos, normal and kind: "wall",
## "pipe" (inside one), "wreck", "water", "ceiling", or "none" past max_dist.
func ray(origin: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var best := max_dist
	var normal := Vector3.ZERO
	var kind := "none"
	# water and ceiling
	if dir.y < -0.00001:
		var t := -origin.y / dir.y
		if t > 0.0 and t < best:
			var hit := origin + dir * t
			if _inside_room(hit) or _pipe_at_floor(hit) >= 0:
				best = t
				normal = Vector3.UP
				kind = "water"
	elif dir.y > 0.00001:
		var t2 := (CEILING - origin.y) / dir.y
		if t2 > 0.0 and t2 < best:
			best = t2
			normal = Vector3.DOWN
			kind = "ceiling"
	# the four walls, each with its pipe mouths cut out
	var walls: Array = [
		[Vector3(0, 0, -HALF_Z), Vector3(0, 0, 1)],
		[Vector3(HALF_X, 0, 0), Vector3(-1, 0, 0)],
		[Vector3(0, 0, HALF_Z), Vector3(0, 0, -1)],
		[Vector3(-HALF_X, 0, 0), Vector3(1, 0, 0)],
	]
	for w: Array in walls:
		var n: Vector3 = w[1]
		var denom := dir.dot(n)
		if denom >= -0.00001:
			continue
		var t3 := ((w[0] as Vector3) - origin).dot(n) / denom
		if t3 <= 0.0 or t3 >= best:
			continue
		var hit2 := origin + dir * t3
		var pi := _pipe_at_wall(hit2, n)
		if pi < 0:
			best = t3
			normal = n
			kind = "wall"
		else:
			var inner := _ray_in_pipe(pi, origin, dir, t3)
			if inner["dist"] < best:
				best = inner["dist"]
				normal = inner["normal"]
				kind = "pipe"
	for wr: Dictionary in solids:
		var r := _ray_box(origin, dir, wr)
		if r.x >= 0.0 and r.x < best:
			best = r.x
			kind = "wall" if wr.has("rib") else "wreck"
			normal = _box_normal(origin + dir * r.x, wr)
	return {"dist": best, "pos": origin + dir * best, "normal": normal, "kind": kind}


func _inside_room(p: Vector3) -> bool:
	return absf(p.x) <= HALF_X and absf(p.z) <= HALF_Z


## The pipe whose mouth, on the wall with this inward normal, contains p.
func _pipe_at_wall(p: Vector3, n: Vector3) -> int:
	for i in pipes.size():
		var pipe: Dictionary = pipes[i]
		if (pipe["dir"] as Vector3).dot(n) < 0.99:
			continue
		var c: Vector3 = (pipe["mouth"] as Vector3) + Vector3(0, pipe_centre_y(i), 0)
		var d := p - c
		d -= n * d.dot(n)
		if d.length() < float(pipe["radius"]):
			return i
	return -1


## The pipe whose flooded floor holds p (a point at water level outside the room).
func _pipe_at_floor(p: Vector3) -> int:
	for i in pipes.size():
		var pipe: Dictionary = pipes[i]
		var axis: Vector3 = pipe["dir"]
		var rel := p - (pipe["mouth"] as Vector3)
		var along := -rel.dot(axis)
		if along < 0.0 or along > PIPE_LENGTH:
			continue
		var side := (rel + axis * along).length()
		var r: float = pipe["radius"]
		var cy := pipe_centre_y(i)
		if side < sqrt(maxf(r * r - cy * cy, 0.0)):
			return i
	return -1


## A ray that has entered pipe i at distance t_in: where it meets the inside
## of the tube or the dark at its far end.
func _ray_in_pipe(i: int, origin: Vector3, dir: Vector3, t_in: float) -> Dictionary:
	var pipe: Dictionary = pipes[i]
	var axis: Vector3 = -(pipe["dir"] as Vector3)      # pointing down the pipe
	var c: Vector3 = (pipe["mouth"] as Vector3) + Vector3(0, pipe_centre_y(i), 0)
	var r: float = pipe["radius"]
	var best := t_in + PIPE_LENGTH * 2.0
	var normal := -axis
	# the end of the pipe
	var da := dir.dot(axis)
	if da > 0.00001:
		best = t_in + PIPE_LENGTH / da
	# the tube wall: |(o + d t) - axis part| = r
	var oc := origin - c
	var o_perp := oc - axis * oc.dot(axis)
	var d_perp := dir - axis * da
	var a := d_perp.length_squared()
	if a > 0.000001:
		var b := 2.0 * o_perp.dot(d_perp)
		var cc := o_perp.length_squared() - r * r
		var disc := b * b - 4.0 * a * cc
		if disc >= 0.0:
			var t := (-b + sqrt(disc)) / (2.0 * a)
			if t > t_in and t < best:
				best = t
				var hit := origin + dir * t - c
				normal = -(hit - axis * hit.dot(axis)).normalized()
	return {"dist": best, "normal": normal}


## x = distance to the box along the ray, or -1.
func _ray_box(origin: Vector3, dir: Vector3, wr: Dictionary) -> Vector2:
	var pos: Vector2 = wr["pos"]
	var half: Vector2 = wr["half"]
	var yaw: float = wr["yaw"]
	var c := cos(yaw)
	var s := sin(yaw)
	var ox := origin.x - pos.x
	var oz := origin.z - pos.y
	var lo := Vector3(ox * c - oz * s, origin.y, ox * s + oz * c)
	var ld := Vector3(dir.x * c - dir.z * s, dir.y, dir.x * s + dir.z * c)
	var mn := Vector3(-half.x, -1.0, -half.y)
	var mx := Vector3(half.x, float(wr["height"]), half.y)
	var t0 := 0.0
	var t1 := 1.0e9
	for k in 3:
		if absf(ld[k]) < 0.000001:
			if lo[k] < mn[k] or lo[k] > mx[k]:
				return Vector2(-1, 0)
		else:
			var a := (mn[k] - lo[k]) / ld[k]
			var b := (mx[k] - lo[k]) / ld[k]
			t0 = maxf(t0, minf(a, b))
			t1 = minf(t1, maxf(a, b))
			if t0 > t1:
				return Vector2(-1, 0)
	return Vector2(t0, t1)


func _box_normal(p: Vector3, wr: Dictionary) -> Vector3:
	var pos: Vector2 = wr["pos"]
	var half: Vector2 = wr["half"]
	var yaw: float = wr["yaw"]
	var c := cos(yaw)
	var s := sin(yaw)
	var ox := p.x - pos.x
	var oz := p.z - pos.y
	var lx := ox * c - oz * s
	var lz := ox * s + oz * c
	if p.y > float(wr["height"]) - 0.02:
		return Vector3.UP
	var n := Vector3.ZERO
	if half.x - absf(lx) < half.y - absf(lz):
		n = Vector3(signf(lx), 0, 0)
	else:
		n = Vector3(0, 0, signf(lz))
	return Vector3(n.x * c + n.z * s, 0, -n.x * s + n.z * c)


# ---------------------------------------------------------------- walking

## Pushes a standing circle out of the walls, the wrecks and the feet of the
## ribs. Robots pass through the pipe mouths; she does not.
func resolve(p: Vector3, radius: float, pipes_open: bool) -> Vector3:
	var out := p
	for wr: Dictionary in solids:
		out = _push_from_box(out, radius, wr)
	var in_pipe := -1
	if pipes_open:
		in_pipe = _pipe_lane(out, radius)
	if in_pipe >= 0:
		# keep to the flooded strip down the middle of the pipe
		var pipe: Dictionary = pipes[in_pipe]
		var axis: Vector3 = pipe["dir"]
		var rel := out - (pipe["mouth"] as Vector3)
		var along := rel.dot(axis)
		var side_v := rel - axis * along
		var r: float = pipe["radius"]
		var cy := pipe_centre_y(in_pipe)
		var lane := maxf(sqrt(maxf(r * r - cy * cy, 0.0)) - radius, 0.2)
		if side_v.length() > lane:
			side_v = side_v.normalized() * lane
		along = maxf(along, -PIPE_LENGTH + radius)
		out = (pipe["mouth"] as Vector3) + axis * along + side_v
	else:
		out.x = clampf(out.x, -HALF_X + radius, HALF_X - radius)
		out.z = clampf(out.z, -HALF_Z + radius, HALF_Z - radius)
	return out


## The pipe a circle is inside, or stepping into through its mouth.
func _pipe_lane(p: Vector3, radius: float) -> int:
	for i in pipes.size():
		var pipe: Dictionary = pipes[i]
		var axis: Vector3 = pipe["dir"]
		var rel := p - (pipe["mouth"] as Vector3)
		var along := rel.dot(axis)
		if along > radius:
			continue
		var side := (rel - axis * along).length()
		var r: float = pipe["radius"]
		var cy := pipe_centre_y(i)
		if side < sqrt(maxf(r * r - cy * cy, 0.0)):
			return i
	return -1


func _push_from_box(p: Vector3, radius: float, wr: Dictionary) -> Vector3:
	var pos: Vector2 = wr["pos"]
	var half: Vector2 = wr["half"]
	var yaw: float = wr["yaw"]
	var c := cos(yaw)
	var s := sin(yaw)
	var ox := p.x - pos.x
	var oz := p.z - pos.y
	var lx := ox * c - oz * s
	var lz := ox * s + oz * c
	var qx := clampf(lx, -half.x, half.x)
	var qz := clampf(lz, -half.y, half.y)
	var dx := lx - qx
	var dz := lz - qz
	var d2 := dx * dx + dz * dz
	if d2 >= radius * radius:
		return p
	if d2 > 0.000001:
		var d := sqrt(d2)
		lx = qx + dx / d * radius
		lz = qz + dz / d * radius
	else:
		# the centre is inside the box: leave by the nearest face
		if half.x - absf(lx) < half.y - absf(lz):
			lx = (half.x + radius) * (1.0 if lx >= 0.0 else -1.0)
		else:
			lz = (half.y + radius) * (1.0 if lz >= 0.0 else -1.0)
	return Vector3(pos.x + lx * c + lz * s, p.y, pos.y - lx * s + lz * c)


## How far a robot at p should lean sideways to walk round the wrecks and rib
## feet on its way along dir (unit, on the ground). Returns a steering push to add to dir.
func steer_round(p: Vector3, dir: Vector3, radius: float, look: float) -> Vector3:
	var push := Vector3.ZERO
	for wr: Dictionary in solids:
		var pos: Vector2 = wr["pos"]
		var half: Vector2 = wr["half"]
		var rr := half.length() * 0.85 + radius
		var to := Vector3(pos.x - p.x, 0, pos.y - p.z)
		var ahead := to.dot(dir)
		if ahead < -rr or ahead > look + rr:
			continue
		var side := to - dir * ahead
		var gap := side.length()
		if gap > rr:
			continue
		var away := -side.normalized() if gap > 0.01 else Vector3(dir.z, 0, -dir.x)
		push += away * (1.0 - gap / rr) * (1.0 - clampf(ahead / (look + rr), 0.0, 1.0)) * 2.2
	return push
