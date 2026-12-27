extends SceneTree
## Headless checks of the rules: godot --headless --path . --script tools/test/run_tests.gd
## Exits 0 when every check passes.

const DT := 1.0 / 60.0

var _fails := 0
var _checks := 0


func _init() -> void:
	_charge_stages()
	_heat_totals()
	_overheat()
	_vent_band()
	_dash_cost()
	_tank_movement()
	_limb_loss()
	_wave_order()
	_restart()
	_room_and_camera()
	_bot_clears_room()
	print("\n%d checks, %d failed" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)


func ok(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
	print("  %s  %s" % ["ok  " if cond else "FAIL", what])


func near(a: float, b: float, tol: float, what: String) -> void:
	ok(absf(a - b) <= tol, "%s (got %.3f, want %.3f)" % [what, a, b])


func new_sim() -> Sim:
	var s := Sim.new(Tuning.new(), 7)
	s.phase = Sim.Phase.FIGHT       # skip the intro and keep the room empty
	s.waves_on = false
	return s


func run(s: Sim, c: Controls, seconds: float) -> Array[Dictionary]:
	var seen: Array[Dictionary] = []
	var n := int(round(seconds / DT))
	for i in n:
		s.step(DT, c)
		seen.append_array(s.events)
		s.events.clear()
		c.dash = false
		c.cancel = false
		c.swap = false
	return seen


func count(evs: Array[Dictionary], t: String) -> int:
	var n := 0
	for e in evs:
		if e["t"] == t:
			n += 1
	return n


func find(evs: Array[Dictionary], t: String) -> Dictionary:
	for e in evs:
		if e["t"] == t:
			return e
	return {}


# Fires one shot at a stage and returns the events.
func shoot(s: Sim, stage: int) -> Array[Dictionary]:
	var c := Controls.new()
	c.trigger = 1.0
	var evs := run(s, c, s.T.time_to_stage(stage, s.bonus_ready) + 0.08)
	c.trigger = 0.0
	evs.append_array(run(s, c, 0.2))
	return evs


func _charge_stages() -> void:
	print("charge stages")
	var s := new_sim()
	var c := Controls.new()
	c.trigger = 1.0
	run(s, c, 0.3)
	ok(s.cstate == Sim.Cannon.CHARGING and s.stage == 0, "charging, no stage at 0.3 s")
	c.trigger = 0.0
	var evs := run(s, c, 0.1)
	ok(count(evs, "fizzle") == 1 and s.heat == 0.0 and s.shots == 0, "letting go early fizzles and costs nothing")
	c.trigger = 1.0
	run(s, c, 0.65)
	ok(s.stage == 1, "stage 1 at 0.6 s")
	run(s, c, 0.8)
	ok(s.stage == 2, "stage 2 at 1.4 s")
	evs = run(s, c, 1.0)
	ok(s.stage == 3, "stage 3 at 2.4 s")
	evs = run(s, c, 1.3)
	ok(count(evs, "overcharge_warn") == 1, "holding stage 3 gives a warning")
	ok(count(evs, "fire") == 1 and find(evs, "fire")["stage"] == 3, "and then fires by itself")
	s = new_sim()
	c = Controls.new()
	c.trigger = 0.3
	run(s, c, 0.2)
	ok(s.cstate == Sim.Cannon.IDLE, "a trigger at 0.3 is not a press")
	c.trigger = 0.4
	run(s, c, 0.2)
	ok(s.cstate == Sim.Cannon.CHARGING, "a trigger at 0.4 is")
	c.trigger = 0.25
	run(s, c, 0.2)
	ok(s.cstate == Sim.Cannon.CHARGING, "easing to 0.25 keeps the charge")
	c.cancel = true
	evs = run(s, c, 0.05)
	near(s.heat, 10.0, 0.01, "cancelling adds 10 heat")


func _heat_totals() -> void:
	print("heat")
	for st in [1, 2, 3]:
		var s := new_sim()
		var evs := shoot(s, st)
		ok(count(evs, "fire") == 1 and find(evs, "fire")["stage"] == st, "stage %d fires" % st)
		near(s.heat, [25.0, 50.0, 90.0][st - 1], 0.01, "stage %d adds its heat" % st)
	var s2 := new_sim()
	shoot(s2, 3)
	var c := Controls.new()
	run(s2, c, 1.3)       # beam, then the 0.8 s before cooling starts
	var t := 0.0
	while s2.heat > 0.0 and t < 20.0:
		run(s2, c, 0.1)
		t += 0.1
	ok(t > 6.5 and t < 9.0, "a stage 3 shot takes about 8 s to cool by waiting (%.1f s)" % (t + 1.3))
	# recoil
	for st in [1, 2, 3]:
		var s3 := new_sim()
		s3.pos = Vector3(0, 0, 5)
		s3.hull_yaw = 0.0
		s3.turret_yaw = 0.0
		s3.cam_yaw = 0.0
		var z := s3.pos.z
		shoot(s3, st)
		run(s3, Controls.new(), 1.5)
		near(s3.pos.z - z, [0.4, 1.2, 3.0][st - 1], 0.12, "stage %d slides her back" % st)


func _overheat() -> void:
	print("overheat")
	var s := new_sim()
	shoot(s, 2)
	var evs := shoot(s, 3)
	ok(count(evs, "fire") == 1, "a shot that reaches 100 still fires")
	evs.append_array(run(s, Controls.new(), 1.2))
	ok(s.cstate == Sim.Cannon.OVERHEAT and count(evs, "overheat") == 1, "then it overheats")
	var hot_at := s.time - 0.2
	var c := Controls.new()
	c.trigger = 1.0
	run(s, c, 0.3)
	ok(s.cstate == Sim.Cannon.OVERHEAT, "no firing while overheated")
	c.trigger = 0.0
	c.vent = true
	run(s, c, 0.3)
	ok(s.cstate == Sim.Cannon.OVERHEAT, "no venting while overheated")
	c.vent = false
	var h := s.heat
	c.dash = true
	evs = run(s, c, 0.1)
	ok(count(evs, "dash") == 0 and s.heat >= h - 2.0, "no dashing while overheated")
	c.move = Vector2(0, 1)
	run(s, c, 2.0)
	near(absf(s.speed), s.T.walk_speed * 0.6, 0.02, "she walks at 60%")
	while s.cstate == Sim.Cannon.OVERHEAT and s.time < 40.0:
		run(s, c, 0.1)
	var lasted := s.time - hot_at + s.T.rail_time
	ok(lasted > 10.0 and lasted < 12.0, "from the shot, overheat lasts about 11 s (%.1f s)" % lasted)


func _vent_band() -> void:
	print("vent")
	var s := new_sim()
	shoot(s, 3)
	run(s, Controls.new(), 1.1)
	var c := Controls.new()
	c.vent = true
	var evs := run(s, c, 0.2)
	ok(s.cstate == Sim.Cannon.VENTING and s.vent_band, "venting above 50 heat shows the band")
	c.move = Vector2(0, 1)
	run(s, c, 0.5)
	near(s.speed, 0.0, 0.01, "she cannot move while venting")
	var t := 0.7
	while s.cstate == Sim.Cannon.VENTING and t < 10.0:
		run(s, c, 0.05)
		t += 0.05
	ok(t < 3.0 and s.heat == 0.0, "a full vent clears stage 3 in under 3 s (%.2f s)" % t)
	# the perfect tap
	s = new_sim()
	shoot(s, 3)
	run(s, Controls.new(), 1.1)
	var r := RobotSim.new(s, 1, 0, 0.0)
	r.pos = s.pos + Vector3(1.8, 0, 0)
	r.st = RobotSim.St.WALK
	s.robots.append(r)
	c = Controls.new()
	c.vent = true
	while not s.vent_in_band:
		run(s, c, DT)
	c.trigger = 1.0
	evs = run(s, c, 0.05)
	ok(count(evs, "vent_perfect") == 1 and s.heat == 0.0, "tapping R2 in the band clears all heat")
	ok(r.st == RobotSim.St.DOWN, "and the steam knocks a robot down")
	ok(s.cstate == Sim.Cannon.IDLE and s.bonus_ready, "and the next charge is primed")
	c.vent = false
	c.trigger = 0.0
	run(s, c, 0.1)
	s.robots.clear()
	c.trigger = 1.0
	run(s, c, 0.6 * 0.7 + 0.05)
	ok(s.stage == 1, "the next charge is 30% faster")
	# the mistimed tap
	s = new_sim()
	shoot(s, 3)
	run(s, Controls.new(), 1.1)
	c = Controls.new()
	c.vent = true
	run(s, c, 0.3)
	c.trigger = 1.0
	evs = run(s, c, 0.05)
	ok(count(evs, "vent_miss") == 1 and s.vent_slow, "tapping outside the band slows the vent")
	c.trigger = 0.0
	var h := s.heat
	run(s, c, 1.0)
	near(h - s.heat, 20.0, 0.5, "to 20 a second")
	# letting go early
	c.vent = false
	run(s, c, 0.1)
	ok(s.cstate == Sim.Cannon.IDLE and s.heat > 0.0, "letting go stops the vent early")


func _dash_cost() -> void:
	print("dash")
	var s := new_sim()
	var c := Controls.new()
	c.dash = true
	var evs := run(s, c, 0.1)
	ok(count(evs, "dash") == 0 and count(evs, "dash_cough") == 1, "a cold cannon only coughs")
	s = new_sim()
	s.pos = Vector3(0, 0, 5)
	s.hull_yaw = 0.0
	s.turret_yaw = 0.0
	s.cam_yaw = 0.0
	shoot(s, 2)
	run(s, Controls.new(), 0.6)
	var start := s.pos
	c = Controls.new()
	c.move = Vector2(1, 0)
	c.dash = true
	evs = run(s, c, 0.02)
	ok(count(evs, "dash") == 1, "a hot cannon dashes")
	near(s.heat, 25.0, 0.5, "the dash burns 25 heat")
	c.move = Vector2.ZERO
	run(s, c, 0.6)
	near((s.pos - start).length(), 4.0, 0.35, "and carries her 4 m")
	ok(s.pos.x - start.x > 3.4, "in the stick's direction")
	c.dash = true
	evs = run(s, c, 0.05)
	ok(count(evs, "dash") == 0, "not again inside 1.2 s")


func _tank_movement() -> void:
	print("tank movement")
	var s := new_sim()
	s.pos = Vector3(0, 0, 0)
	s.hull_yaw = 0.0
	s.turret_yaw = 0.0
	s.cam_yaw = 0.0
	var c := Controls.new()
	c.move = Vector2(0, 1)
	run(s, c, 0.25)
	ok(s.speed > 0.6 and s.speed < 1.6, "she builds up speed (%.2f after 0.25 s)" % s.speed)
	run(s, c, 0.5)
	near(s.speed, 2.2, 0.02, "top speed 2.2")
	c.move = Vector2.ZERO
	run(s, c, 0.2)
	ok(s.speed > 0.3, "she slides when the stick is let go")
	run(s, c, 0.3)
	near(s.speed, 0.0, 0.01, "and stops inside 0.35 s")
	c.move = Vector2(1, 0)
	run(s, c, 0.4)
	near(rad_to_deg(absf(s.hull_yaw)), 44.0, 3.0, "her legs turn at 110 degrees a second")
	# reversing while aiming
	s = new_sim()
	s.pos = Vector3(0, 0, 0)
	s.hull_yaw = 0.0
	s.turret_yaw = 0.0
	s.cam_yaw = 0.0
	c = Controls.new()
	c.aim = true
	c.move = Vector2(0, -1)
	run(s, c, 1.5)
	ok(absf(s.hull_yaw) < 0.1 and s.pos.z > 0.8 and s.speed < 0.0, "stick back while aiming backs her up")
	# the cannon lags the camera
	s = new_sim()
	c = Controls.new()
	c.aim = true
	run(s, c, 0.3)
	var y0 := s.turret_yaw
	c.look = Vector2(1, 0)
	run(s, c, 0.1)
	c.look = Vector2.ZERO
	s.cam_yaw = wrapf(y0 - 1.2, -PI, PI)
	run(s, c, 0.25)
	near(rad_to_deg(absf(wrapf(s.turret_yaw - y0, -PI, PI))), 140.0 * 0.25 + 9.0, 12.0, "the cannon swings at about 140 degrees a second")
	ok(absf(wrapf(s.turret_yaw - s.cam_yaw, -PI, PI)) > 0.2, "so it trails the camera")


func _limb_loss() -> void:
	print("robot")
	var s := new_sim()
	var r := RobotSim.new(s, 1, 1, 0.0)
	r.pos = Vector3(0, 0, 0)
	r.yaw = 0.0
	r.st = RobotSim.St.WALK
	s.robots.append(r)
	r.take_hit("arm_l", 1, r.pos, Vector3(0, 0, -1))
	ok(r.has["arm_l"] and r.st == RobotSim.St.STAGGER, "a pulse staggers it and leaves the arm")
	r.take_hit("arm_l", 2, r.pos, Vector3(0, 0, -1))
	ok(not r.has["arm_l"] and r.alive, "a lance cuts the arm off")
	ok(count(s.events, "limb") == 1, "and says so")
	r.take_hit("leg_r", 2, r.pos, Vector3(0, 0, -1))
	ok(r.crawling() and r._top_speed() == s.T.robot_crawl, "losing a leg makes it crawl at 0.7")
	r.take_hit("head", 2, r.pos, Vector3(0, 0, -1))
	ok(not r.alive and s.kills == 1, "a lance to the head destroys it")
	r = RobotSim.new(s, 2, 1, 0.0)
	r.st = RobotSim.St.WALK
	s.robots.append(r)
	r.take_hit("core", 1, r.pos, Vector3(0, 0, -1))
	r.take_hit("core", 1, r.pos, Vector3(0, 0, -1))
	ok(r.alive, "two pulses to the chest do not")
	r.take_hit("core", 1, r.pos, Vector3(0, 0, -1))
	ok(not r.alive, "a third does")
	# the rail goes through two in a line
	s = new_sim()
	s.pos = Vector3(0, 0, 8)
	s.hull_yaw = 0.0
	s.turret_yaw = 0.0
	s.cam_yaw = 0.0
	s.cam_pitch = 0.0
	s.cannon_pitch = 0.0
	for i in 2:
		var q := RobotSim.new(s, 10 + i, 1, 0.0)
		q.pos = Vector3(0.4, 0, 0.0 - i * 4.0)
		q.yaw = PI
		q.st = RobotSim.St.RECOVER
		q.st_t = -99.0
		s.robots.append(q)
	s.cam_pitch = 0.05
	shoot(s, 3)
	run(s, Controls.new(), 1.2)
	ok(s.kills == 2 and s.best_multi == 2, "a rail through two robots destroys both (kills %d, best %d)" % [s.kills, s.best_multi])
	# a slam hurts
	s = new_sim()
	s.pos = Vector3(0, 0, 0)
	var a := RobotSim.new(s, 20, 1, 0.0)
	a.pos = Vector3(0, 0, -1.9)
	a.yaw = PI
	a.st = RobotSim.St.WALK
	s.robots.append(a)
	var evs := run(s, Controls.new(), 1.6)
	ok(count(evs, "windup") == 1 and count(evs, "slam") == 1, "in reach it winds up, then slams")
	near(s.hp, 65.0, 0.01, "for 35 of her 100 health")
	run(s, Controls.new(), 0.1)
	a.alive = false
	run(s, Controls.new(), 9.0)
	ok(s.hp > 90.0, "her health comes back after 5 s without damage")


func _wave_order() -> void:
	print("waves")
	var s := Sim.new(Tuning.new(), 3)
	var c := Controls.new()
	var evs := run(s, c, 2.5)
	ok(s.phase == Sim.Phase.FIGHT and s.wave == 0 and s.live_robots() == 1, "wave 1 is one robot")
	var sizes: Array[int] = []
	var pipes_ok := true
	for w in 3:
		ok(s.wave == w, "wave %d is live" % (w + 1))
		sizes.append(s.live_robots())
		var used := {}
		for r in s.robots:
			if r.alive:
				if used.has(r.pipe):
					pipes_ok = false
				used[r.pipe] = true
				r._die("lance")
		evs = run(s, c, 3.0)
	ok(sizes == [1, 2, 3], "waves are 1, 2, then 3 robots")
	ok(pipes_ok, "each robot of a wave comes from a different pipe")
	ok(s.phase == Sim.Phase.CLEAR, "then the room is clear")


func _restart() -> void:
	print("restart")
	var s := Sim.new(Tuning.new(), 3)
	var c := Controls.new()
	run(s, c, 2.5)
	s.hp = 10.0
	s.hurt(35.0, Vector3(1, 0, 0), 1)
	ok(s.phase == Sim.Phase.DEAD, "she can fall")
	ok(s.T.restart_delay <= 2.0, "the restart comes inside 2 s")
	s.reset()
	ok(s.phase == Sim.Phase.INTRO and s.hp == 100.0 and s.heat == 0.0 and s.robots.is_empty() and s.wave == -1,
		"a restart puts everything back")


func _room_and_camera() -> void:
	print("room and camera")
	var s := new_sim()
	var w := s.world
	# the rib on the west wall at z = 0 stands 1.05 m out of it
	var hit := w.ray(Vector3(-15.0, 1.5, 0.0), Vector3(-1, 0, 0), 20.0)
	near(hit["dist"], 5.0 - World.RIB_FOOT, 0.001, "a beam stops at the foot of a rib")
	ok(hit["kind"] == "wall", "and scars it as it would a wall")
	var beside := w.ray(Vector3(-15.0, 1.5, 3.0), Vector3(-1, 0, 0), 20.0)
	near(beside["dist"], 5.0, 0.001, "between two ribs it reaches the wall")
	var p := w.resolve(Vector3(-19.4, 0, 0.1), s.T.player_radius, false)
	ok(p.x >= -World.HALF_X + World.RIB_FOOT + s.T.player_radius - 0.001 or absf(p.z) >= 0.75 + s.T.player_radius - 0.001,
		"she cannot stand inside a rib")
	# out in the open the camera hangs back at its full length and level with her shoulder
	s.pos = Vector3(0, 0, 4.0)
	s.hull_yaw = 0.0
	s.turret_yaw = 0.0
	s.cam_yaw = 0.0
	s.cam_pitch = 0.0
	var c := Controls.new()
	run(s, c, 1.0)
	near(s.cam_arm, s.T.cam_dist, 0.01, "in the open the camera hangs back 3.6 m")
	near(s.cam_lift, 0.0, 0.001, "and does not climb")
	# with her back against the south wall there is no room behind her
	s.pos = Vector3(4.0, 0, World.HALF_Z - s.T.player_radius)
	run(s, c, 1.0)
	ok(s.cam_arm < 0.5, "with her back to a wall the camera closes in (%.2f m)" % s.cam_arm)
	near(s.cam_lift, s.T.cam_lift, 0.001, "and climbs to look over her helmet")
	ok(absf(s.cam_pos.x) < World.HALF_X - 0.13 and absf(s.cam_pos.z) < World.HALF_Z - 0.13, "without leaving the room")
	# the same against a rib and against a wreck
	s.pos = Vector3(-World.HALF_X + World.RIB_FOOT + s.T.player_radius, 0, 0.0)
	s.cam_yaw = -PI * 0.5
	s.hull_yaw = -PI * 0.5
	s.turret_yaw = -PI * 0.5
	run(s, c, 1.0)
	ok(Sim.dir_of(s.cam_yaw).x > 0.99, "(facing east, away from the west wall)")
	ok(s.cam_pos.x > -World.HALF_X + World.RIB_FOOT + 0.13, "against a rib the camera stays in front of it")


func _bot_clears_room() -> void:
	print("bot")
	var wins := 0
	for seed_value in [1, 2, 3]:
		var s := Sim.new(Tuning.new(), seed_value)
		var bot := Bot.new(s)
		var t := 0.0
		while s.phase != Sim.Phase.CLEAR and s.phase != Sim.Phase.DEAD and t < 300.0:
			s.advance(DT, bot.think(DT))
			s.events.clear()
			t += DT
		print("    seed %d: %s in %.0f s, %d shots, hp %.0f, best multi %d, perfect vents %d" % [seed_value,
			"clear" if s.phase == Sim.Phase.CLEAR else ("dead" if s.phase == Sim.Phase.DEAD else "timeout"),
			s.fight_time, s.shots, s.hp, s.best_multi, s.perfect_vents])
		if s.phase == Sim.Phase.CLEAR:
			wins += 1
	ok(wins == 3, "the bot clears all three waves on three seeds (%d of 3)" % wins)
