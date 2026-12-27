class_name Bot
extends RefCounted
## A simple player for the tests: it reads the same Sim a person would and
## answers with the same Controls. It backs away from robots, charges a lance
## at the nearest head, vents when it is safe and dashes out of a slam.

var sim: Sim
var c := Controls.new()
var _hold := 0.0
var _vent_tapped := false
var _dash_wait := 0.0
var _want_stage := 2


func _init(s: Sim) -> void:
	sim = s


func think(dt: float) -> Controls:
	c.dash = false
	c.cancel = false
	c.swap = false
	c.look = Vector2.ZERO
	c.move = Vector2.ZERO
	c.vent = false
	_dash_wait = maxf(_dash_wait - dt, 0.0)
	var target: RobotSim = null
	var near := 1.0e9
	var danger: RobotSim = null
	for r in sim.robots:
		if not r.alive or r.wait > 0.0:
			continue
		var d := (r.pos - sim.pos).length()
		if d < near:
			near = d
			target = r
		if r.attacking() and d < 4.5:
			danger = r
	c.aim = target != null
	var want_fire := false
	if target != null:
		var p := target.head_point() if not target.crawling() else target.core_point()
		var to := p - sim.cam_pos
		var want_yaw := Sim.yaw_of(to)
		var want_pitch := asin(clampf(to.normalized().y, -1.0, 1.0))
		var ey := wrapf(want_yaw - sim.cam_yaw, -PI, PI)
		var ep := want_pitch - sim.cam_pitch
		# stick right turns right, which lowers yaw
		c.look.x = clampf(-ey * 6.0, -1.0, 1.0)
		c.look.y = clampf(ep * 9.0, -1.0, 1.0)
		var on := sim.aim_robot == target.id and (sim.aim_part == "head" or sim.aim_part == "core")
		want_fire = on
		# keep a gap: walk backward away from it, but not into a wall. The
		# further out she is, the harder the open middle pulls.
		var out := Vector3(sim.pos.x, 0, sim.pos.z)
		var home := -out.normalized() * clampf((out.length() - 4.0) / 5.0, 0.0, 1.3)
		var go := Vector3.ZERO
		if near < 7.0:
			var away := sim.pos - target.pos
			away.y = 0.0
			go = away.normalized() + home
		elif near > 9.0:
			go = home
		if go.length() > 0.3:
			go = go.normalized()
			c.move = Vector2(go.dot(Sim.right_of(sim.cam_yaw)), go.dot(Sim.dir_of(sim.cam_yaw)))
		if danger != null and _dash_wait <= 0.0 and sim.heat >= sim.T.dash_heat and sim.dash_cd <= 0.0:
			c.dash = true
			_dash_wait = 1.5
	else:
		# nothing to shoot: walk back to the open middle
		var out2 := Vector3(sim.pos.x, 0, sim.pos.z)
		if out2.length() > 4.0:
			var go2 := -out2.normalized()
			c.move = Vector2(go2.dot(Sim.right_of(sim.cam_yaw)), go2.dot(Sim.dir_of(sim.cam_yaw)))
	match sim.cstate:
		Sim.Cannon.IDLE:
			var safe := near > 8.0
			if _vent_tapped:
				# let go after the tap, as a thumb would
				_vent_tapped = false
				c.trigger = 0.0
			elif sim.heat > 45.0 and safe:
				c.vent = true
				c.trigger = 0.0
			elif target != null and (sim.heat + sim.T.stage_heat[1] <= 100.0 or sim.heat < 30.0):
				c.trigger = 1.0
			else:
				c.trigger = 0.0
		Sim.Cannon.CHARGING:
			c.trigger = 1.0
			if sim.stage >= _want_stage and (want_fire or sim.over_t > 0.8):
				c.trigger = 0.0
			elif sim.stage >= 3 and want_fire:
				c.trigger = 0.0
		Sim.Cannon.VENTING:
			c.vent = near > 5.0 or sim.heat > 70.0
			c.trigger = 0.0
			if sim.vent_in_band and not _vent_tapped:
				c.trigger = 1.0
				_vent_tapped = true
		_:
			c.trigger = 0.0
	return c
