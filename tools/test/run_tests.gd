extends SceneTree
## Headless checks of the rules: godot --headless --path . --script tools/test/run_tests.gd
## Exits 0 when every check passes.
##
## The first twelve are the acceptance tests of the Heavy Rail gunplay brief,
## in its order. The timing ones run at 30, 60 and 120 steps a second.

const RATES: Array[float] = [30.0, 60.0, 120.0]

var dt := 1.0 / 60.0
var _fails := 0
var _checks := 0


func _init() -> void:
	_raise_and_release()
	_swap_ten_times()
	_doorway()
	_barrel_through_wall()
	_two_cross()
	_held_trigger()
	_buffered_press()
	_look_during_recoil()
	_reload_interrupted()
	_three_in_a_line()
	_cycle_time()
	_last_round()
	_impact_table()
	_sprint_and_inputs()
	_strafe_and_twist()
	_carrier_bolt()
	_wave_order()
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
	ok(absf(a - b) <= tol, "%s (got %.4f, want %.4f)" % [what, a, b])


# ------------------------------------------------------------------ helpers

## An empty room: she stands in the middle facing north with nothing about.
func new_sim() -> Sim:
	var s := Sim.new(Tuning.new(), 7)
	s.phase = Sim.Phase.FIGHT       # skip the intro and keep the room empty
	s.waves_on = false
	s.assist_profile = Sim.Assist.MANUAL
	s.world.solids.clear()
	place(s, Vector3.ZERO, 0.0)
	s.need_release = false
	return s


func place(s: Sim, at: Vector3, yaw: float) -> void:
	s.pos = at
	s.hull_yaw = yaw
	s.turret_yaw = yaw
	s.cam_yaw = yaw
	s.cam_pitch = 0.0
	settle(s)


func settle(s: Sim) -> void:
	s._update_camera(0.0)
	s._find_reticle()
	s._find_lane()


func box(s: Sim, x: float, z: float, half_x: float, half_z: float, height: float) -> void:
	s.world.solids.append({"pos": Vector2(x, z), "half": Vector2(half_x, half_z), "yaw": 0.0, "height": height})


func robot(s: Sim, kind: String, at: Vector3, yaw := PI) -> RobotSim:
	var r := RobotSim.new(s, s.next_id, 0, 0.0, kind)
	s.next_id += 1
	r.pos = at
	r.yaw = yaw            # PI faces south, toward a player in the middle
	r.st = RobotSim.St.WALK
	r.frozen = true
	s.robots.append(r)
	return r


## Turns the view until the centre of the screen is on a point.
func aim_at(s: Sim, p: Vector3) -> void:
	for i in 6:
		var to := p - s.cam_pos
		s.cam_yaw = Sim.yaw_of(to)
		s.cam_pitch = Sim.pitch_of(to) - s.recoil_pitch
		settle(s)


## Degrees between the centre of the screen and a point.
func off_centre(s: Sim, p: Vector3) -> float:
	return rad_to_deg(s.view_dir().angle_to(p - s.cam_pos))


func run(s: Sim, c: Controls, seconds: float) -> Array[Dictionary]:
	var seen: Array[Dictionary] = []
	var n := int(round(seconds / dt))
	for i in n:
		s.step(dt, c)
		seen.append_array(s.events)
		s.events.clear()
		c.swap = false
		c.precision = false
		c.reload = false
		c.sprint = false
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


## Brings the cannon up and waits until a shot could leave.
func ready(s: Sim, c: Controls) -> void:
	c.aim = true
	c.trigger = 0.0
	run(s, c, 0.5)


## One press and release. Returns the events of the press and the next 50 ms.
func press(s: Sim, c: Controls) -> Array[Dictionary]:
	c.trigger = 1.0
	var evs := run(s, c, dt)
	c.trigger = 0.0
	evs.append_array(run(s, c, 0.05))
	return evs


# ------------------------------------------------- 1 to 12: the brief's tests

func _raise_and_release() -> void:
	print("1. raise on a mark and release")
	var s := new_sim()
	var c := Controls.new()
	# a board 15 m off with the mark on its face
	box(s, 0.0, -15.5, 4.0, 0.5, 4.0)
	var mark := Vector3(1.5, 1.6, -15.0)
	aim_at(s, mark)
	c.aim = true
	s.step(dt, c)
	ok(s.view != Sim.View.FREE, "the cannon is ready on the step aim is pressed")
	ok(count(s.events, "ready_up") == 1, "and says so at once, for the reticle")
	run(s, c, 0.5)
	ok(off_centre(s, mark) < 0.15, "raised: the mark is still at the centre (%.3f deg off)" % off_centre(s, mark))
	near(s.cam_fov, s.T.ready_fov, 0.01, "the view has closed to the ready field")
	c.aim = false
	run(s, c, 0.5)
	ok(off_centre(s, mark) < 0.15, "lowered: the mark is still at the centre (%.3f deg off)" % off_centre(s, mark))
	near(s.cam_fov, s.T.cam_fov, 0.01, "the view has opened again")


func _swap_ten_times() -> void:
	print("2. swap shoulder ten times at 15 m")
	var s := new_sim()
	var c := Controls.new()
	box(s, 0.0, -15.5, 4.0, 0.5, 4.0)
	var mark := Vector3(0.0, 1.5, -15.0)
	ready(s, c)
	aim_at(s, mark)
	var worst := 0.0
	for i in 10:
		c.swap = true
		run(s, c, 0.4)
		worst = maxf(worst, off_centre(s, mark))
		near(s.side_k, -1.0 if i % 2 == 0 else 1.0, 0.001, "swap %d settled on the %s shoulder" % [i + 1, "left" if i % 2 == 0 else "right"])
	ok(worst < 0.15, "the mark came back to the centre every time (worst %.4f deg)" % worst)
	near(s.shoulder, 1.0, 0.001, "ten swaps end on the shoulder they began on")
	c.aim = false
	run(s, c, 0.3)
	c.swap = true
	run(s, c, 0.3)
	c.aim = true
	run(s, c, 0.4)
	near(s.side_k, -1.0, 0.001, "the shoulder chosen is kept between raises")


func _doorway() -> void:
	print("3. aim past a doorway from both sides")
	for side: float in [1.0, -1.0]:
		var s := new_sim()
		var c := Controls.new()
		# a wall across the room at z = -4 with a gap from x = -0.8 to 0.8
		box(s, -6.8, -4.0, 6.0, 0.15, 4.0)
		box(s, 6.8, -4.0, 6.0, 0.15, 4.0)
		var far := robot(s, "scout", Vector3(0.0, 0, -14.0))
		s.shoulder = side
		var blocked := 0
		var crossed := 0
		var late := 0
		var fired := 0
		# she walks across behind the gap, always aiming through it at the far robot
		for i in 30:
			place(s, Vector3(-1.5 + i * 0.1, 0, -1.6), 0.0)
			c.aim = true
			c.trigger = 0.0
			run(s, c, 0.4)
			aim_at(s, far.core_point())
			far.alive = true
			s.mag = 4
			s.wstate = Sim.Weapon.IDLE
			s.next_shot_t = 0.0
			run(s, c, 0.15)
			var lane := s.lane
			var before := s.mag
			var evs := press(s, c)
			var shot := find(evs, "shot")
			if lane != "clear":
				blocked += 1
				if not shot.is_empty() or s.mag != before or count(evs, "blocked") != 1:
					crossed += 1
				# stepping clear afterwards must not let that press go
				place(s, Vector3(0.0, 0, -1.6), 0.0)
				aim_at(s, far.core_point())
				if count(run(s, c, 0.5), "shot") > 0:
					late += 1
			elif not shot.is_empty():
				fired += 1
				var first: Dictionary = (shot["contacts"] as Array)[0]
				var reach := ((first["pos"] as Vector3) - (shot["from"] as Vector3)).length()
				if s.world.ray(shot["from"], shot["dir"], reach - 0.3)["kind"] != "none":
					crossed += 1
		var name := "right" if side > 0.0 else "left"
		ok(blocked > 0 and fired > 0, "%s shoulder: some places were blocked (%d) and some clear (%d)" % [name, blocked, fired])
		ok(crossed == 0, "%s shoulder: no round crossed the wall and no blocked press spent one" % name)
		ok(late == 0, "%s shoulder: a blocked press never fired after stepping clear" % name)


func _barrel_through_wall() -> void:
	print("4. barrel through a thin wall at 3 m")
	var s := new_sim()
	var c := Controls.new()
	# a thin wall the barrel reaches through, and a robot 3 m off beyond it
	box(s, 0.0, -0.95, 3.0, 0.04, 3.0)
	var r := robot(s, "scout", Vector3(0.4, 0, -3.0))
	ready(s, c)
	aim_at(s, r.core_point())
	run(s, c, 0.2)
	ok(s.muzzle().z < -0.99, "the muzzle is beyond the wall (z %.2f)" % s.muzzle().z)
	ok(s.lane == "mount", "the sweep from the mount finds the wall (lane: %s)" % s.lane)
	var evs := press(s, c)
	ok(count(evs, "shot") == 0 and s.mag == s.T.mag_size, "the press fires nothing and spends nothing")
	ok(count(evs, "blocked") == 1, "one blocked cue for the press")
	ok(r.alive, "the robot beyond the wall is untouched")


func _two_cross() -> void:
	print("5. two enemies cross")
	for who: int in [Sim.Assist.MANUAL, Sim.Assist.ASSISTED]:
		var s := new_sim()
		var c := Controls.new()
		s.assist_profile = who
		var a := robot(s, "scout", Vector3(-1.2, 0, -12.0))
		var b := robot(s, "scout", Vector3(1.4, 0, -16.0))
		aim_at(s, Vector3(0.0, 1.6, -12.0))
		var held := s.reticle_point
		c.aim = true
		var after_raise := Vector2.ZERO
		var steps := int(2.0 / dt)
		for i in steps:
			a.pos.x += 1.2 * dt
			b.pos.x -= 1.4 * dt
			s.step(dt, c)
			s.events.clear()
			if i == int(0.3 / dt):
				after_raise = Vector2(s.cam_yaw, s.cam_pitch)
		var later := rad_to_deg((Vector2(s.cam_yaw, s.cam_pitch) - after_raise).length())
		if who == Sim.Assist.MANUAL:
			ok(s.corrections == 0, "manual: no correction")
			ok(off_centre(s, held) < 0.15, "manual: the point that was under the mark is still under it after the raise (%.3f deg off)" % off_centre(s, held))
			ok(later < 0.001, "manual: the view does not turn while they cross")
		else:
			ok(s.corrections == 1, "assisted: one correction as the cannon comes up (%d)" % s.corrections)
			ok(s.assist_turned <= s.T.assist_cap + 0.001 and s.assist_turned > 0.1, "of no more than %.1f deg (%.2f)" % [s.T.assist_cap, s.assist_turned])
			ok(later < 0.001, "and nothing after it while they cross (%.4f deg)" % later)
		# precision never jumps to a new target
		c.precision = true
		run(s, c, 0.3)
		var before2 := Vector2(s.cam_yaw, s.cam_pitch)
		for i in int(1.0 / dt):
			a.pos.x -= 1.2 * dt
			b.pos.x += 1.4 * dt
			s.step(dt, c)
			s.events.clear()
		ok(rad_to_deg((Vector2(s.cam_yaw, s.cam_pitch) - before2).length()) < 0.01, "%s in precision: the view stays where it was put" % ("manual" if who == Sim.Assist.MANUAL else "assisted"))


func _held_trigger() -> void:
	print("6. hold the trigger")
	var s := new_sim()
	var c := Controls.new()
	ready(s, c)
	c.trigger = 1.0
	var evs := run(s, c, s.T.cycle * 3.0 + 0.3)
	ok(count(evs, "shot") == 1, "held across three cycles: exactly one shot (%d)" % count(evs, "shot"))
	var s2 := new_sim()
	var c2 := Controls.new()
	c2.trigger = 1.0
	run(s2, c2, 0.3)
	c2.aim = true
	var evs2 := run(s2, c2, 1.5)
	ok(count(evs2, "shot") == 0 and s2.mag == s2.T.mag_size, "held before raising: no shot")


func _buffered_press() -> void:
	print("7. a press just before the cannon is ready")
	for rate in RATES:
		dt = 1.0 / rate
		for early: float in [0.06, 0.15]:
			for cancel: bool in [false, true]:
				var s := new_sim()
				var c := Controls.new()
				ready(s, c)
				press(s, c)
				var t0 := s.last_shot_t
				# wait until `early` before the next round is ready, then press
				while s.time + dt < t0 + s.T.cycle - early - 0.00001:
					s.step(dt, c)
				s.events.clear()
				c.trigger = 1.0
				var evs := run(s, c, dt)
				c.trigger = 0.0
				if cancel:
					c.aim = false
				evs.append_array(run(s, c, 0.4))
				var n := count(evs, "shot")
				var what := "%d a second, pressed %d ms early%s" % [int(rate), int(early * 1000.0), ", then aim let go" if cancel else ""]
				if early < s.T.buffer and not cancel:
					ok(n == 1, "%s: fires once" % what)
					near(s.last_shot_t - t0, s.T.cycle, dt + 0.0001, "  on the step the round is ready")
				else:
					ok(n == 0, "%s: no shot" % what)
	dt = 1.0 / 60.0
	# during the raise, too
	var s3 := new_sim()
	var c3 := Controls.new()
	c3.aim = true
	run(s3, c3, s3.T.min_raise - 0.05)
	c3.trigger = 1.0
	var evs3 := run(s3, c3, dt)
	c3.trigger = 0.0
	evs3.append_array(run(s3, c3, 0.3))
	ok(count(evs3, "shot") == 1, "pressed 50 ms before the raise is done: fires once")
	near(s3.last_shot_t - s3.raise_t, s3.T.min_raise, dt + 0.0001, "  %d ms after raising" % int(s3.T.min_raise * 1000.0))


func _look_during_recoil() -> void:
	print("8. move the look stick during recoil")
	for rate in RATES:
		dt = 1.0 / rate
		var s := new_sim()
		var c := Controls.new()
		ready(s, c)
		c.trigger = 1.0
		s.step(dt, c)
		c.trigger = 0.0
		ok(s.shots == 1, "%d a second: a shot is away" % int(rate))
		var yaw0 := s.cam_yaw
		var pitch0 := s.cam_pitch
		c.look = Vector2(0.6, 0.4)
		var peak := 0.0
		var n := int(round(0.3 / dt))
		for i in n:
			s.step(dt, c)
			peak = maxf(peak, rad_to_deg(s.recoil_pitch))
		# what the stick alone should have done in that time
		var T := s.T
		var k := pow((c.look.length() - T.stick_deadzone) / (1.0 - T.stick_deadzone), T.stick_curve)
		var out := c.look.normalized() * k
		var want_yaw := yaw0 - out.x * deg_to_rad(T.stick_h) * T.ready_look * n * dt
		var want_pitch := pitch0 + out.y * deg_to_rad(T.stick_v) * T.ready_look * n * dt
		near(peak, T.recoil, 0.12, "  the view kicked up about %.1f deg" % T.recoil)
		ok(absf(rad_to_deg(s.recoil_pitch)) < 0.0001, "  and the kick is gone by 300 ms")
		var err := rad_to_deg(Vector2(wrapf(s.cam_yaw - want_yaw, -PI, PI), s.cam_pitch - want_pitch).length())
		ok(err < 0.1, "  the view is where the stick put it (%.4f deg off)" % err)
	dt = 1.0 / 60.0


func _reload_interrupted() -> void:
	print("9. interrupt a reload before and after the rounds change hands")
	for after: bool in [false, true]:
		var s := new_sim()
		var c := Controls.new()
		ready(s, c)
		press(s, c)
		run(s, c, 1.0)
		press(s, c)
		run(s, c, 1.0)
		var total := s.T.mag_size + s.T.reserve
		c.reload = true
		var evs := run(s, c, s.T.reload_partial * (0.8 if after else 0.4))
		ok(s.wstate == Sim.Weapon.RELOADING, "a reload is under way")
		var mag0 := s.mag
		s.hurt(1.0, Vector3(0, 0, 1), -1)
		c.trigger = 1.0
		evs.append_array(run(s, c, dt))
		c.trigger = 0.0
		ok(count(evs, "shot") == 0, "%s: no shot from the press that follows the hit" % ("after" if after else "before"))
		ok(s.mag + s.reserve == total - 2, "  magazine and spare still add up to what was not fired (%d + %d)" % [s.mag, s.reserve])
		if after:
			ok(s.mag == s.T.mag_size and s.wstate == Sim.Weapon.RELOADING, "  the rounds are in, and the seating is still to do")
			var left := s.reload_len - s.reload_t
			c.trigger = 1.0
			var evs2 := run(s, c, dt)
			c.trigger = 0.0
			ok(count(evs2, "shot") == 0, "  no shot before it seats")
			evs2.append_array(run(s, c, s.T.stun_time + left + 0.1))
			ok(s.wstate == Sim.Weapon.IDLE and count(evs2, "reload_done") == 1, "  it finishes seating by itself")
			ok(count(evs, "reload_transfer") + count(evs2, "reload_transfer") == 1, "  the rounds changed hands once")
		else:
			ok(s.mag == mag0 and s.mag == s.T.mag_size - 2 and s.wstate == Sim.Weapon.IDLE, "  the counts are untouched and the reload is off")
			ok(count(evs, "reload_transfer") == 0 and count(evs, "reload_cancel") == 1, "  nothing changed hands")
			run(s, c, 0.6)
			c.reload = true
			run(s, c, s.T.reload_partial + 0.1)
			ok(s.mag == s.T.mag_size and s.mag + s.reserve == total - 2, "  asked again, it reloads in full")
	# a full magazine, and no spare rounds
	var s3 := new_sim()
	var c3 := Controls.new()
	c3.reload = true
	ok(count(run(s3, c3, 0.2), "reload_start") == 0, "no reload on a full magazine")
	s3.mag = 2
	s3.reserve = 0
	c3.reload = true
	ok(count(run(s3, c3, 0.2), "reload_start") == 0, "no reload with nothing spare")
	# asked for during the cycle: it waits for the round to seat
	var s4 := new_sim()
	var c4 := Controls.new()
	ready(s4, c4)
	press(s4, c4)
	c4.reload = true
	var evs4 := run(s4, c4, 0.3)
	ok(count(evs4, "reload_start") == 0, "a reload asked for during the cycle waits")
	evs4 = run(s4, c4, s4.T.cycle)
	ok(count(evs4, "reload_start") == 1, "and starts when the cycle ends")
	near(s4.reload_len, s4.T.reload_partial, 0.001, "a reload with rounds left is the short one")


func _three_in_a_line() -> void:
	print("10. line up three soft targets")
	var s := new_sim()
	var c := Controls.new()
	var a := robot(s, "scout", Vector3(0.6, 0, -8.0))
	var b := robot(s, "scout", Vector3(0.6, 0, -11.0))
	var d := robot(s, "scout", Vector3(0.6, 0, -14.0))
	ready(s, c)
	aim_at(s, a.core_point())
	run(s, c, 0.2)
	var evs := press(s, c)
	var shot := find(evs, "shot")
	ok(not a.alive and not b.alive and d.alive, "the first two are disabled, the third is untouched")
	ok(count(evs, "robot_hit") == 2, "each of the two was hit once")
	ok((shot["contacts"] as Array).size() == 2, "the shot records two contacts, in order")
	ok(s.best_multi == 2, "and counts as a double")
	# a shield first stops everything behind it
	var s2 := new_sim()
	var c2 := Controls.new()
	var car := robot(s2, "carrier", Vector3(0.6, 0, -8.0))
	var behind := robot(s2, "scout", Vector3(0.6, 0, -11.0))
	ready(s2, c2)
	aim_at(s2, car.core_point())
	run(s2, c2, 0.2)
	ok(s2.lane_zone == "shield", "head on, a carrier shows its shield (%s)" % s2.lane_zone)
	var evs2 := press(s2, c2)
	ok(car.alive and behind.alive and count(evs2, "robot_hit") == 1, "a shield first: nothing behind it is hit")
	# a carrier's core, from the side, lets the shot on to one more
	var s3 := new_sim()
	var c3 := Controls.new()
	var car3 := robot(s3, "carrier", Vector3(0.6, 0, -8.0), PI * 0.5)
	var behind3 := robot(s3, "scout", Vector3(0.6, 0, -11.0))
	ready(s3, c3)
	aim_at(s3, car3.core_point())
	run(s3, c3, 0.2)
	press(s3, c3)
	ok(not car3.alive and not behind3.alive, "a carrier's core from the side: it and the one behind are disabled")


func _cycle_time() -> void:
	print("11. time the cycle")
	for rate in RATES:
		dt = 1.0 / rate
		var s := new_sim()
		var c := Controls.new()
		ready(s, c)
		# press every other step: the next shot leaves on the first press that may
		var times: Array[float] = []
		var latch := -1.0
		for i in int(1.2 / dt) + 4:
			c.trigger = 1.0 if i % 2 == 0 else 0.0
			s.step(dt, c)
			for e in s.events:
				if e["t"] == "shot":
					times.append(e["time"])
				elif e["t"] == "latch" and latch < 0.0:
					latch = s.time
			s.events.clear()
		ok(times.size() == 2, "%d a second: two shots in 1.2 s of pressing" % int(rate))
		if times.size() == 2:
			ok(times[1] - times[0] >= s.T.cycle - 0.0001 and times[1] - times[0] <= s.T.cycle + 2.0 * dt + 0.0001,
				"  the second left %.0f ms after the first" % ((times[1] - times[0]) * 1000.0))
			ok(latch >= times[0] + s.T.cycle - 0.0001 and latch <= times[0] + s.T.cycle + dt + 0.0001,
				"  the latch sounded when the round was ready (%.0f ms)" % ((latch - times[0]) * 1000.0))
	dt = 1.0 / 60.0
	var s2 := new_sim()
	var c2 := Controls.new()
	ready(s2, c2)
	press(s2, c2)
	run(s2, c2, s2.T.cycle * 0.5 - 0.05)
	near(s2.cycle_k(), 0.5, 0.03, "halfway through, the HUD's cycle reads half")


func _last_round() -> void:
	print("12. the last round with nothing spare")
	var s := new_sim()
	var c := Controls.new()
	s.mag = 1
	s.reserve = 0
	ready(s, c)
	var evs := press(s, c)
	evs.append_array(run(s, c, 4.0))
	ok(count(evs, "shot") == 1 and s.wstate == Sim.Weapon.EMPTY, "after it the cannon is empty and stays empty")
	ok(count(evs, "latch") == 0, "no ready sound")
	ok(count(evs, "reload_start") == 0, "no reload begins")
	var evs2 := press(s, c)
	ok(count(evs2, "shot") == 0 and count(evs2, "dry") == 1, "a press gives the dry click and nothing else")
	# with rounds spare, the empty reload starts by itself and is the long one
	var s2 := new_sim()
	var c2 := Controls.new()
	s2.mag = 1
	ready(s2, c2)
	press(s2, c2)
	var evs3 := run(s2, c2, s2.T.cycle + 0.1)
	ok(count(evs3, "reload_start") == 1 and count(evs3, "latch") == 0, "with rounds spare it reloads after the cycle, with no ready sound first")
	near(s2.reload_len, s2.T.reload_empty, 0.001, "the reload from empty is the long one")
	evs3 = run(s2, c2, s2.T.reload_empty)
	ok(s2.mag == s2.T.mag_size and s2.reserve == s2.T.reserve - s2.T.mag_size and count(evs3, "latch") == 1, "it takes only what was missing, then sounds ready")


# ---------------------------------------------------------------- the rest

func _impact_table() -> void:
	print("what a shot does")
	var s := new_sim()
	var c := Controls.new()
	var car := robot(s, "carrier", Vector3(0.6, 0, -9.0))
	ready(s, c)
	for i in 3:
		aim_at(s, car.core_point())
		run(s, c, 1.3)
		car.shield_open = 0.0
		settle(s)
		var evs := press(s, c)
		var hit := find(evs, "robot_hit")
		if i < 2:
			ok(hit["outcome"] == "fracture" and car.shield and car.fractures == i + 1, "shield hit %d cracks it" % (i + 1))
			ok(car.st == RobotSim.St.STAGGER, "  and staggers the carrier")
		else:
			ok(hit["outcome"] == "shield_break" and not car.shield, "the third breaks it")
	ok(car.alive, "the carrier is still alive behind its broken shield")
	c.reload = true
	run(s, c, 3.0)
	aim_at(s, car.core_point())
	run(s, c, 0.2)
	press(s, c)
	ok(not car.alive, "and one shot to its core disables it")

	var s2 := new_sim()
	var c2 := Controls.new()
	var car2 := robot(s2, "carrier", Vector3(0.6, 0, -9.0))
	ready(s2, c2)
	aim_at(s2, car2.actuator_point() + Vector3(0, 0.06, 0))
	run(s2, c2, 0.2)
	ok(s2.lane_zone == "actuator", "the joint that holds the shield shows beside it (%s)" % s2.lane_zone)
	var evs2 := press(s2, c2)
	ok(find(evs2, "robot_hit")["outcome"] == "actuator" and not car2.shield and car2.alive, "a hit there drops the shield for good")
	near(s2.T.shield_stagger, 1.1, 0.001, "the stagger is 1.1 s")
	# a struck shield swings aside, and comes back
	var s3 := new_sim()
	var c3 := Controls.new()
	var car3 := robot(s3, "carrier", Vector3(0.6, 0, -9.0))
	car3.frozen = false
	s3.pos = Vector3(0, 0, 30.0)       # out of its reach, so it only recovers
	car3.take_shot("shield", car3.core_point(), Vector3(0, 0, -1))
	run(s3, c3, s3.T.cycle)
	ok(car3.shield_open > 0.9, "when the next round is ready the struck shield is still aside")
	run(s3, c3, 0.5)
	ok(car3.shield_open < 0.05 and car3.st != RobotSim.St.STAGGER, "an intact shield comes back")
	# a scout's limb
	var s4 := new_sim()
	var c4 := Controls.new()
	var sc := robot(s4, "scout", Vector3(0.6, 0, -9.0))
	ready(s4, c4)
	aim_at(s4, sc.to_world(Vector3(-0.44, 0.6, 0)))
	run(s4, c4, 0.2)
	press(s4, c4)
	ok(sc.alive and not sc.has["leg_l"] and sc.crawling(), "a scout's leg: it is cut off and the scout crawls")
	# scenery
	var s5 := new_sim()
	var c5 := Controls.new()
	box(s5, 0.0, -10.0, 4.0, 0.5, 4.0)
	ready(s5, c5)
	var shot := find(press(s5, c5), "shot")
	var con: Array = shot["contacts"]
	ok(con.size() == 1 and con[0]["kind"] == "world", "aimed at a wall on purpose: the shot is allowed and stops there")
	# open air
	var s6 := new_sim()
	var c6 := Controls.new()
	ready(s6, c6)
	s6.cam_pitch = 0.3
	run(s6, c6, 0.2)
	var shot6 := find(press(s6, c6), "shot")
	var con6: Array = shot6["contacts"]
	ok(con6.size() == 1 and con6[0]["kind"] == "world" and (shot6["to"] as Vector3).y > 4.0, "into the roof: it stops at the roof")


func _sprint_and_inputs() -> void:
	print("sprint, toggles and lost input")
	var s := new_sim()
	var c := Controls.new()
	c.move = Vector2(0, 1)
	c.sprint = true
	run(s, c, 2.0)
	ok(s.sprinting and s.vel.length() > s.T.walk_speed * 1.3, "a click of the stick sprints (%.2f m/s)" % s.vel.length())
	c.trigger = 1.0
	ok(count(run(s, c, 0.2), "shot") == 0, "the trigger does nothing in a sprint")
	c.trigger = 0.0
	c.aim = true
	run(s, c, 0.3)
	ok(not s.sprinting and s.view == Sim.View.SHOULDER, "a fresh press of aim brakes the sprint and brings the cannon up")
	c.sprint = true
	run(s, c, 0.2)
	ok(s.sprinting and s.view == Sim.View.FREE, "sprinting again lowers the cannon, though aim is still held")
	c.move = Vector2.ZERO
	run(s, c, 0.5)
	ok(not s.sprinting and s.view == Sim.View.FREE, "stopping ends the sprint; the stale aim does not come back")
	c.aim = false
	run(s, c, 0.1)
	c.aim = true
	run(s, c, 0.3)
	ok(s.view == Sim.View.SHOULDER, "until aim is pressed afresh")
	# a queued press is cleared by a sprint
	press(s, c)
	run(s, c, s.T.cycle - 0.05)
	c.trigger = 1.0
	c.move = Vector2(0, 1)
	c.sprint = true
	var evs := run(s, c, dt)
	c.trigger = 0.0
	evs.append_array(run(s, c, 0.5))
	ok(count(evs, "shot") == 0, "a press waiting for the round is dropped when she sprints")
	# precision
	var s2 := new_sim()
	var c2 := Controls.new()
	ready(s2, c2)
	c2.precision = true
	run(s2, c2, 0.4)
	near(s2.cam_fov, s2.T.precision_fov, 0.01, "a tap of R1 while ready is the precision view")
	c2.aim = false
	run(s2, c2, 0.4)
	c2.aim = true
	run(s2, c2, 0.4)
	ok(s2.view == Sim.View.SHOULDER, "letting aim go leaves precision")
	# aim as a toggle
	var s3 := new_sim()
	var c3 := Controls.new()
	s3.aim_toggle = true
	c3.aim = true
	run(s3, c3, 0.1)
	c3.aim = false
	run(s3, c3, 0.3)
	ok(s3.view == Sim.View.SHOULDER, "with the toggle on, one press of aim keeps the cannon up")
	c3.aim = true
	run(s3, c3, 0.1)
	ok(s3.view == Sim.View.FREE, "and the next lowers it")
	# pause, lost pad: the press is forgotten and the trigger must be let go
	var s4 := new_sim()
	var c4 := Controls.new()
	ready(s4, c4)
	press(s4, c4)
	run(s4, c4, s4.T.cycle - 0.05)
	c4.trigger = 1.0
	run(s4, c4, dt)
	s4.clear_input()
	var evs4 := run(s4, c4, 1.0)
	ok(count(evs4, "shot") == 0, "after a pause a held trigger does not fire")
	c4.trigger = 0.0
	run(s4, c4, 0.1)
	ok(count(press(s4, c4), "shot") == 1, "let go and pressed again, it does")
	# reduced camera motion
	var s5 := new_sim()
	var c5 := Controls.new()
	s5.still_camera = true
	ready(s5, c5)
	c5.trigger = 1.0
	s5.step(dt, c5)
	s5.step(dt, c5)
	s5.step(dt, c5)
	ok(s5.shots == 1 and s5.recoil_pitch == 0.0, "with reduced camera motion the view does not kick")


func _strafe_and_twist() -> void:
	print("movement with the cannon ready")
	var s := new_sim()
	var c := Controls.new()
	ready(s, c)
	c.move = Vector2(1, 0)
	run(s, c, 1.0)
	near(s.vel.length(), s.T.walk_speed * s.T.ready_strafe, 0.02, "she strafes at 65% of a walk")
	near(absf(wrapf(s.hull_yaw, -PI, PI)), 0.0, 0.01, "without turning her legs")
	ok(s.vel.x > 1.0 and absf(s.vel.z) < 0.01, "straight to the camera's right")
	c.move = Vector2.ZERO
	run(s, c, s.T.aim_stop_time + dt)
	ok(s.vel.length() < 0.01, "and stops within 110 ms")
	c.precision = true
	c.move = Vector2(1, 0)
	run(s, c, 1.0)
	near(s.vel.length(), s.T.walk_speed * s.T.precision_strafe, 0.02, "in precision, 45%")
	# twist: the upper body leads, the legs follow past 40 degrees
	var s2 := new_sim()
	var c2 := Controls.new()
	ready(s2, c2)
	s2.cam_yaw = deg_to_rad(30.0)
	run(s2, c2, 0.5)
	near(rad_to_deg(s2.twist()), 30.0, 3.5, "30 degrees round: her upper body turns, her legs stay")
	s2.cam_yaw = deg_to_rad(120.0)
	s2.step(dt, c2)
	ok(not s2.aligned, "a sudden turn of the view: the cannon is not on the mark yet")
	c2.trigger = 1.0
	s2.step(dt, c2)
	c2.trigger = 0.0
	ok(s2.shots == 0, "so a press then does not fire")
	run(s2, c2, 1.0)
	ok(s2.aligned and absf(rad_to_deg(s2.twist())) <= s2.T.twist_limit + 0.5, "her legs come round and the cannon lines up (twist %.0f)" % rad_to_deg(s2.twist()))
	# free: the tank walk
	var s3 := new_sim()
	var c3 := Controls.new()
	c3.move = Vector2(1, 0)
	run(s3, c3, 0.2)
	ok(s3.vel.length() < 0.6, "walking free, she turns her legs before she moves off")
	run(s3, c3, 2.0)
	near(s3.vel.length(), s3.T.walk_speed, 0.02, "then walks at full speed")
	near(rad_to_deg(s3.hull_yaw), -90.0, 1.0, "facing the way she was sent")


func _carrier_bolt() -> void:
	print("the carrier's shot")
	var s := new_sim()
	var c := Controls.new()
	var car := robot(s, "carrier", Vector3(0, 0, -12.0))
	car.frozen = false
	var evs := run(s, c, 0.9)
	var wind := find(evs, "windup")
	ok(not wind.is_empty() and wind["ranged"], "in range and facing her, it winds up a shot")
	var yaw0 := car.yaw
	c.move = Vector2(1, 0)
	evs = run(s, c, s.T.carrier_windup + 0.1)
	ok(count(evs, "bolt") == 1, "and fires after 1.4 s")
	ok(is_equal_approx(car.yaw, yaw0), "it did not turn while it wound up")
	evs = run(s, c, 1.2)
	ok(count(evs, "hurt") == 0, "walking sideways, she is clear of the bolt")
	near(s.hp, s.T.health, 0.01, "and unhurt")
	# standing still, it lands
	var s2 := new_sim()
	var c2 := Controls.new()
	var car2 := robot(s2, "carrier", Vector3(0, 0, -12.0))
	car2.frozen = false
	var evs2 := run(s2, c2, 3.4)
	ok(count(evs2, "hurt") == 1, "standing still, it hits her")
	near(s2.hp, s2.T.health - s2.T.carrier_bolt, 0.01, "for 25")
	# a shield hit during the wind-up breaks it off
	var s3 := new_sim()
	var c3 := Controls.new()
	var car3 := robot(s3, "carrier", Vector3(0.5, 0, -12.0))
	car3.frozen = false
	ready(s3, c3)
	run(s3, c3, 0.6)
	ok(car3.st == RobotSim.St.AIM, "a carrier is winding up")
	aim_at(s3, car3.core_point())
	run(s3, c3, 0.1)
	var evs3 := press(s3, c3)
	evs3.append_array(run(s3, c3, 1.0))
	ok(count(evs3, "bolt") == 0 and car3.alive, "a hit on its shield cancels the shot; it survives")


func _wave_order() -> void:
	print("waves")
	var s := Sim.new(Tuning.new(), 3)
	var c := Controls.new()
	var evs := run(s, c, 2.5)
	ok(s.phase == Sim.Phase.FIGHT and count(evs, "spawn") == 2, "wave 1 is two scouts")
	for r in s.robots:
		r._die("rail")
	evs = run(s, c, 3.2)
	ok(s.wave == 1 and count(evs, "spawn") == 3, "wave 2 is three")
	var carriers := 0
	for r in s.robots:
		if r.kind == "carrier":
			carriers += 1
	ok(carriers == 1, "one of them a shield carrier")
	s.reserve = 3
	for r in s.robots:
		r._die("rail")
	evs = run(s, c, 3.2)
	ok(s.wave == 2 and count(evs, "spawn") == 4, "wave 3 is four")
	ok(s.reserve == s.T.reserve, "each wave starts with the spare rounds topped up")
	for r in s.robots:
		r._die("rail")
	evs = run(s, c, 2.5)
	ok(s.phase == Sim.Phase.CLEAR and count(evs, "clear") == 1, "then the room is clear")
	# nothing left at all: the suit makes a few rounds
	var s2 := Sim.new(Tuning.new(), 3)
	var c2 := Controls.new()
	run(s2, c2, 2.5)
	for r in s2.robots:
		r.frozen = true
	s2.mag = 0
	s2.reserve = 0
	s2.wstate = Sim.Weapon.EMPTY
	var evs2 := run(s2, c2, s2.T.dry_resupply + 3.0)
	ok(count(evs2, "resupply") == 1 and s2.mag == s2.T.dry_rounds, "dry with robots still about: a few rounds arrive after %d s" % int(s2.T.dry_resupply))
	s2.reset()
	ok(s2.mag == s2.T.mag_size and s2.reserve == s2.T.reserve and s2.robots.is_empty() and s2.phase == Sim.Phase.INTRO, "a restart puts everything back")


func _room_and_camera() -> void:
	print("the room and the camera")
	var s := Sim.new(Tuning.new(), 1)
	s.phase = Sim.Phase.FIGHT
	s.waves_on = false
	var c := Controls.new()
	near(s.cam_fov, 60.0, 0.01, "walking free: 60 degrees")
	near((s.cam_pos - s._cam_pivot()).length(), sqrt(3.0 * 3.0 + 0.35 * 0.35), 0.05, "3 m behind her")
	c.aim = true
	run(s, c, 0.5)
	near(s.cam_fov, 48.0, 0.01, "ready: 48 degrees")
	near(s.cam_arm, 1.85, 0.01, "1.85 m behind")
	c.precision = true
	run(s, c, 0.5)
	near(s.cam_fov, 32.0, 0.01, "precision: 32 degrees")
	near(s.cam_arm, 1.55, 0.01, "1.55 m behind")
	# backed into a corner, the camera stays inside the room and off her helmet
	c.precision = false
	c.aim = false
	place(s, Vector3(-18.9, 0, 13.9), -0.75)
	run(s, c, 1.0)
	var inside := absf(s.cam_pos.x) < World.HALF_X - 0.1 and absf(s.cam_pos.z) < World.HALF_Z - 0.1
	ok(inside, "in a corner the camera stays inside the room")
	ok(s.cam_lift > 0.3, "and climbs to look over her helmet")
	# a wall beside her: the shoulder pulls in at once and eases back out
	var s2 := new_sim()
	var c2 := Controls.new()
	ready(s2, c2)
	box(s2, 2.5, 0.0, 2.0, 6.0, 5.0)
	s2.step(dt, c2)
	var off := (s2.cam_pos - s2._cam_pivot()).dot(Sim.right_of(s2.cam_yaw))
	ok(off <= 0.5 - s2.T.probe_radius - s2.T.probe_margin + 0.001, "a wall 0.5 m to her right: the shoulder pulls in at once (%.2f m)" % off)
	s2.world.solids.clear()
	s2.step(dt, c2)
	var off2 := (s2.cam_pos - s2._cam_pivot()).dot(Sim.right_of(s2.cam_yaw))
	ok(off2 < s2.T.ready_side - 0.1, "the wall gone: it does not jump back")
	run(s2, c2, s2.T.probe_extend + 0.05)
	near((s2.cam_pos - s2._cam_pivot()).dot(Sim.right_of(s2.cam_yaw)), s2.T.ready_side, 0.005, "it is back out within 120 ms")


func _bot_clears_room() -> void:
	print("the bot plays the room")
	for seed_value: int in [1, 2, 3]:
		var s := Sim.new(Tuning.new(), seed_value)
		var b := Bot.new(s)
		var t := 0.0
		while t < 400.0 and s.phase != Sim.Phase.CLEAR and s.phase != Sim.Phase.DEAD:
			s.step(dt, b.think(dt))
			s.events.clear()
			t += dt
		ok(s.phase == Sim.Phase.CLEAR, "seed %d: cleared in %.0f s with %d shots, %d shields broken, hp %.0f" % [seed_value, s.fight_time, s.shots, s.shields_broken, s.hp])
