class_name Bot
extends RefCounted
## A simple player for the tests and the recorded run: it reads the same Sim
## a person would and answers with the same Controls. It keeps its distance,
## brings the cannon up, puts the mark on the part that counts and presses
## the trigger once for each shot.

var sim: Sim
var c := Controls.new()
var _held := false
var _on_shield := 0.0
var _blind := 0.0
var _round := 1.0


func _init(s: Sim) -> void:
	sim = s


func think(dt: float) -> Controls:
	c.swap = false
	c.precision = false
	c.reload = false
	c.sprint = false
	c.look = Vector2.ZERO
	c.move = Vector2.ZERO
	var target: RobotSim = null
	var near := 1.0e9
	var shooter: RobotSim = null
	for r in sim.robots:
		if not r.alive or r.wait > 0.0:
			continue
		var d := (r.pos - sim.pos).length()
		# a carrier winding up comes first: breaking its shot is worth a round
		var rank := d - (6.0 if r.st == RobotSim.St.AIM else 0.0)
		if rank < near:
			near = rank
			target = r
		if r.st == RobotSim.St.AIM:
			shooter = r
	c.aim = target != null
	var fire := false
	if target != null:
		var dist := (target.pos - sim.pos).length()
		var p := target.core_point()
		var wanted := ["core", "head"]
		if target.kind == "carrier" and target.shield and target.shield_open < 0.5:
			p = target.actuator_point() + Vector3(0, 0.06, 0)
			wanted = ["actuator", "core"]
			# if the joint will not come into view, the shield breaks on the third hit
			_on_shield += dt
			if _on_shield > 2.5:
				p = target.core_point()
				wanted.append("shield")
		else:
			_on_shield = 0.0
		var to := p - sim.cam_pos
		var ey := wrapf(Sim.yaw_of(to) - sim.cam_yaw, -PI, PI)
		var ep := Sim.pitch_of(to) - sim.cam_pitch
		# stick right turns right, which lowers yaw
		c.look.x = clampf(-ey * 9.0, -1.0, 1.0)
		c.look.y = clampf(ep * 12.0, -1.0, 1.0)
		fire = sim.can_fire() and sim.lane == "clear" and sim.lane_robot == target.id and wanted.has(sim.lane_zone)
		# keep a gap, but not into a wall: the further out she is, the harder
		# the open middle pulls
		var out := Vector3(sim.pos.x, 0, sim.pos.z)
		var home := -out.normalized() * clampf((out.length() - 4.0) / 5.0, 0.0, 1.3)
		var go := Vector3.ZERO
		if shooter != null:
			# side-step the bolt
			var line := shooter.pos - sim.pos
			go = Vector3(-line.z, 0, line.x).normalized() + home * 0.5
		elif dist < 6.5:
			var away := sim.pos - target.pos
			away.y = 0.0
			go = away.normalized() + home
		elif dist > 12.0 and target.kind == "scout":
			go = home
		if not sim._sees(sim.cam_pos, p) and shooter == null:
			# something stands between: walk round it
			_blind += dt
			if _blind > 0.4:
				var line2 := target.pos - sim.pos
				go = Vector3(-line2.z, 0, line2.x).normalized() * _round + home * 0.6
		else:
			_blind = 0.0
		if go.length() > 0.3:
			go = go.normalized()
			c.move = Vector2(go.dot(Sim.right_of(sim.cam_yaw)), go.dot(Sim.dir_of(sim.cam_yaw)))
	else:
		# nothing to shoot: walk back to the open middle
		var out2 := Vector3(sim.pos.x, 0, sim.pos.z)
		if out2.length() > 4.0:
			var go2 := -out2.normalized()
			c.move = Vector2(go2.dot(Sim.right_of(sim.cam_yaw)), go2.dot(Sim.dir_of(sim.cam_yaw)))
	# one press for one shot: let go, then press
	if _held:
		_held = false
		c.trigger = 0.0
	elif fire:
		_held = true
		c.trigger = 1.0
	else:
		c.trigger = 0.0
	return c
