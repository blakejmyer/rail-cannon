class_name Hud
extends Control
## The HUD, drawn at the window's full sharpness over the small 3D picture.
##
## The reticle is the centre of the screen and nothing else: a point that is
## there the moment the cannon comes up. Around it, shapes (never colour
## alone) say what a press of the trigger would do:
##
##   two ticks        apart while the next round seats, home when it is ready
##   a barred cross   the lane is blocked; nothing will fire
##   a struck box     the magazine is empty
##   a small mark     what the shot would reach: a chevron for a shield, a
##                    filled diamond for something it can break, a square
##                    for armour. Only shown when the lane really gets there.
##
## In precision all of it is fainter, and the marks are left out.

var sim: Sim
var view: GameView
## 0 hides the HUD, 1 shows it.
var show_k := 0.0
var want_show := true

var _banner := ""
var _banner_sub := ""
var _banner_t := 9.0
var _kill_t := 9.0
var _kill_text := ""
var _note_t := 9.0
var _note := ""
var _block_t := 9.0
var _dry_t := 9.0
var _latch_t := 9.0
var _t := 0.0
var _used := {"fire": false, "reload": false, "precision": false, "sprint": false}
var _cracks: Array = []
var _fps := 60.0
var _last_shot := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# visor cracks: three sets of branching lines, one more for each quarter of health lost
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for corner: Vector2 in [Vector2(0.04, 0.1), Vector2(0.97, 0.85), Vector2(0.9, 0.06)]:
		var lines: Array = []
		for b in 5:
			var p := corner
			var a := rng.randf() * TAU
			var pts := PackedVector2Array([p])
			for i in 6:
				a += rng.randf_range(-0.7, 0.7)
				p += Vector2(cos(a), sin(a) * 1.8) * rng.randf_range(0.02, 0.05)
				pts.append(p)
			lines.append(pts)
		_cracks.append(lines)


func reset() -> void:
	_banner_t = 9.0
	_kill_t = 9.0
	_note_t = 9.0
	_block_t = 9.0
	_dry_t = 9.0
	_last_shot = {}


func on_event(e: Dictionary) -> void:
	match e["t"]:
		"wave":
			_banner = "WAVE %d" % (int(e["n"]) + 1)
			_banner_sub = "%d ROBOT%s" % [e["count"], "" if int(e["count"]) == 1 else "S"]
			_banner_t = 0.0
		"shot":
			_used["fire"] = true
			_last_shot = e
		"blocked":
			_block_t = 0.0
		"dry":
			_dry_t = 0.0
		"latch":
			_latch_t = 0.0
		"reload_start":
			_used["reload"] = true
		"precision":
			_used["precision"] = true
		"sprint":
			_used["sprint"] = true
		"resupply":
			_note = "THE SUIT HAS MADE %d ROUNDS" % int(e["rounds"])
			_note_t = 0.0
		"limb":
			_kill_text = "LIMB CUT"
			_kill_t = 0.0
		"robot_hit":
			match e["outcome"]:
				"fracture":
					_kill_text = "SHIELD CRACKED  %d / %d" % [e["fractures"], sim.T.shield_hits]
					_kill_t = 0.0
				"shield_break", "actuator":
					_kill_text = "SHIELD DOWN"
					_kill_t = 0.0
		"robot_dead":
			_kill_text = "SCRAPPED" if e["cause"] == "scrap" else "DISABLED"
			_kill_t = 0.0


func _process(dt: float) -> void:
	_t += dt
	_banner_t += dt
	_kill_t += dt
	_note_t += dt
	_block_t += dt
	_dry_t += dt
	_latch_t += dt
	_fps = lerpf(_fps, Engine.get_frames_per_second(), 0.1)
	show_k = move_toward(show_k, 1.0 if want_show else 0.0, dt * 4.0)
	queue_redraw()


func _draw() -> void:
	if sim == null or show_k <= 0.01:
		return
	var s := UI.scale(self)
	var a := show_k
	var T := sim.T
	var safe := G.insets
	var left := safe.x + 28.0 * s
	var right := size.x - safe.z - 28.0 * s
	var top := safe.y + 22.0 * s
	var bottom := size.y - maxf(safe.w, 10.0 * s) - 18.0 * s
	var mid := size * 0.5
	var alive := sim.phase != Sim.Phase.DEAD
	var blink := 0.5 + 0.5 * sin(_t * 14.0)
	_draw_cracks(s, a)
	if alive and sim.phase != Sim.Phase.CLEAR:
		_draw_reticle(s, a, mid)
		_draw_threats(s, a)
	if G.settings["overlay"]:
		_draw_overlay(s, left, top)

	# ---- rounds, bottom right: one bar for each in the magazine, then the spare count
	var reloading := sim.wstate == Sim.Weapon.RELOADING
	var bw := 22.0 * s
	var bh := 38.0 * s
	var gap := 7.0 * s
	var spare := "%d" % sim.reserve
	var spare_w := UI.text_width(spare, 40.0 * s)
	var x0 := right - spare_w - 18.0 * s - T.mag_size * (bw + gap)
	draw_rect(Rect2(x0 - 10.0 * s, bottom - bh - 8.0 * s, right - x0 + 20.0 * s, bh + 16.0 * s), Color(0.03, 0.03, 0.03, 0.55 * a))
	for i in T.mag_size:
		var r := Rect2(x0 + i * (bw + gap), bottom - bh, bw, bh)
		var full := i < sim.mag
		# while a reload is past the hand-over the bars are in but still dim
		var col := UI.BONE if full else UI.DIM
		if reloading and full and sim.reload_moved:
			col = UI.AMBER
		if full:
			draw_rect(r, Color(col, a))
		else:
			draw_rect(r, Color(col, 0.5 * a), false, 2.0 * s)
	UI.text_shadow(self, Vector2(right, bottom - 4.0 * s), spare, 40.0 * s, Color(UI.BONE if sim.reserve > 0 else UI.RED, a),
		HORIZONTAL_ALIGNMENT_RIGHT)
	var label := "RAIL"
	var label_col := UI.DIM
	if reloading:
		label = "RELOADING"
		label_col = UI.AMBER
	elif sim.mag <= 0:
		label = "EMPTY" if sim.reserve > 0 else "NO ROUNDS"
		label_col = UI.RED.lerp(UI.BONE, blink * 0.5)
	UI.text_shadow(self, Vector2(x0 - 6.0 * s, bottom - bh - 16.0 * s), label, 20.0 * s, Color(label_col, a))
	if reloading:
		var k := sim.reload_k()
		var rw := right - x0 + 6.0 * s
		draw_rect(Rect2(x0 - 6.0 * s, bottom + 10.0 * s, rw, 4.0 * s), Color(0, 0, 0, 0.5 * a))
		draw_rect(Rect2(x0 - 6.0 * s, bottom + 10.0 * s, rw * k, 4.0 * s), Color(UI.AMBER, a))
		# the mark where the rounds change hands
		draw_rect(Rect2(x0 - 6.0 * s + rw * T.reload_transfer - 1.0 * s, bottom + 7.0 * s, 2.0 * s, 10.0 * s), Color(UI.BONE, a))

	# ---- advice, above the rounds
	var say := ""
	var say_col := UI.BONE
	if not alive:
		pass
	elif _note_t < 3.0:
		say = _note
		say_col = UI.COOL
	elif sim.mag <= 0 and sim.reserve <= 0 and not reloading:
		say = "KEEP MOVING  -  THE SUIT IS MAKING ROUNDS"
		say_col = UI.RED
	elif sim.phase == Sim.Phase.FIGHT or sim.phase == Sim.Phase.INTRO:
		if not _used["fire"]:
			say = "HOLD  L2  TO READY,  PRESS  R2  TO FIRE"
		elif not _used["reload"] and sim.mag <= 2:
			say = "X  RELOADS"
		elif not _used["precision"] and sim.wave >= 1 and sim.view == Sim.View.SHOULDER:
			say = "R1  PRECISION     R3  SWAP SHOULDER"
		elif not _used["sprint"] and sim.wave >= 1 and sim.view == Sim.View.FREE:
			say = "CLICK  L3  TO SPRINT"
	if say != "":
		UI.text_shadow(self, Vector2(right, bottom - bh - 48.0 * s), say, 23.0 * s, Color(say_col, a), HORIZONTAL_ALIGNMENT_RIGHT)

	# ---- the wave banner and the count of what is left
	if _banner_t < 3.0:
		var k2 := clampf(_banner_t / 0.25, 0.0, 1.0) * clampf((3.0 - _banner_t) / 0.6, 0.0, 1.0)
		UI.text_shadow(self, Vector2(mid.x, top + 86.0 * s), _banner, 64.0 * s, Color(UI.AMBER, k2 * a), HORIZONTAL_ALIGNMENT_CENTER)
		UI.text_shadow(self, Vector2(mid.x, top + 122.0 * s), _banner_sub, 24.0 * s, Color(UI.BONE, k2 * a), HORIZONTAL_ALIGNMENT_CENTER)
	if sim.phase == Sim.Phase.FIGHT and sim.wave >= 0:
		UI.text_shadow(self, Vector2(right, top + 20.0 * s), "WAVE %d / %d" % [sim.wave + 1, T.waves.size()], 22.0 * s,
			Color(UI.DIM, a), HORIZONTAL_ALIGNMENT_RIGHT)
		var n := 0
		for r2 in sim.robots:
			if not r2.alive:
				continue
			n += 1
			var o := Vector2(right - n * 20.0 * s, top + 32.0 * s)
			if r2.kind == "carrier":
				# a carrier's box wears a bar on its left while it has its shield
				draw_rect(Rect2(o, Vector2(14, 14) * s), Color(UI.COOL, 0.9 * a))
				if r2.shield:
					draw_rect(Rect2(o - Vector2(4, 2) * s, Vector2(3, 18) * s), Color(UI.BONE, a))
			else:
				draw_rect(Rect2(o, Vector2(14, 14) * s), Color(UI.AMBER, 0.9 * a))
	if _kill_t < 1.4 and sim.view != Sim.View.PRECISION:
		var k3 := clampf((1.4 - _kill_t) / 0.5, 0.0, 1.0)
		UI.text_shadow(self, Vector2(mid.x, mid.y - 120.0 * s - _kill_t * 20.0 * s), _kill_text, 30.0 * s, Color(UI.BONE, k3 * a),
			HORIZONTAL_ALIGNMENT_CENTER)
	if not alive:
		var k4 := clampf(sim.phase_t / 0.5, 0.0, 1.0)
		UI.text_shadow(self, Vector2(mid.x, mid.y), "SUIT BREACH", 70.0 * s, Color(UI.RED, k4), HORIZONTAL_ALIGNMENT_CENTER)
		UI.text_shadow(self, Vector2(mid.x, mid.y + 44.0 * s), "RESTARTING", 24.0 * s, Color(UI.BONE, k4), HORIZONTAL_ALIGNMENT_CENTER)
	if G.settings["readout"]:
		var st := view.stats()
		UI.text_shadow(self, Vector2(left, bottom - 22.0 * s), "%d FPS   %d LINES   %d DRAWS   %d TRIS" % [int(round(_fps)), view.render_height,
			st["draws"], st["tris"]], 18.0 * s, Color(UI.BONE, 0.9))
		var pad := G.pad
		UI.text_shadow(self, Vector2(left, bottom), "%s   L %.2f %.2f   R %.2f %.2f   L2 %.2f   R2 %.2f" % [
			pad.name.left(28) if pad.connected() else "NO CONTROLLER", pad.move.x, pad.move.y, pad.look.x, pad.look.y, pad.aim, pad.fire],
			16.0 * s, Color(UI.BONE, 0.8))


func _draw_reticle(s: float, a: float, mid: Vector2) -> void:
	var T := sim.T
	if sim.view == Sim.View.FREE:
		# walking free: only a faint point, so the eye knows where the cannon will come up
		draw_circle(mid, 2.0 * s, Color(1, 1, 1, 0.35 * a))
		return
	var precise := sim.view == Sim.View.PRECISION
	var q := a * (0.6 if precise else 1.0)
	var w := (1.5 if precise else 2.5) * s
	var reloading := sim.wstate == Sim.Weapon.RELOADING
	var empty := sim.mag <= 0 and not reloading
	var blocked := sim.lane != "clear"
	# the point: always the exact centre
	draw_circle(mid, (3.4 if not precise else 2.6) * s, Color(0, 0, 0, 0.6 * a))
	draw_circle(mid, (2.4 if not precise else 1.7) * s, Color(1, 1, 1, a))

	# the two ticks: thrown apart by the shot, they come home as the round seats
	var age := CannonView.shot_age(sim)
	var c := T.cycle / 0.85
	var home := (13.0 if not precise else 9.0) * s
	var away := 0.0
	if age < T.cycle:
		away = 1.0 - smoothstep(0.52 * c, 0.76 * c, age)
	if reloading:
		away = 1.0
	if sim.time < sim.ready_t:
		# still coming up
		away = maxf(away, clampf((sim.ready_t - sim.time) / maxf(T.min_raise, 0.001), 0.0, 1.0))
	var ready := away <= 0.001 and sim.can_fire() and not blocked
	var tick_col := Color(1, 1, 1, q) if ready else Color(UI.DIM, 0.9 * q)
	var pulse := maxf(1.0 - _latch_t / 0.18, 0.0)
	var reach := home + 20.0 * s * away
	var tick := (9.0 + 3.0 * pulse) * s
	if not empty:
		for sx: float in [-1.0, 1.0]:
			var p0 := mid + Vector2(sx * reach, 0)
			draw_line(p0 + Vector2(sx * 1.0 * s, 0), p0 + Vector2(sx * (tick + 1.0 * s), 0), Color(0, 0, 0, 0.5 * q), w + 2.0 * s)
			draw_line(p0, p0 + Vector2(sx * tick, 0), tick_col, w)
			if not ready:
				# an open end while it is not ready: a shape, not only a dimmer line
				draw_line(p0 + Vector2(sx * tick, -4.0 * s), p0 + Vector2(sx * tick, 4.0 * s), tick_col, w)

	if empty:
		# a struck box: no rounds
		var hot := maxf(1.0 - _dry_t / 0.3, 0.0)
		var col := Color(UI.RED.lerp(Color.WHITE, hot), q)
		var b := Rect2(mid + Vector2(-11, 12) * s, Vector2(22, 12) * s)
		draw_rect(b, col, false, w)
		draw_line(b.position + Vector2(-3, 15) * s, b.end + Vector2(3, -15) * s, col, w)
	elif blocked:
		# a barred cross over the point, and a mark on whatever is in the way
		var hot2 := maxf(1.0 - _block_t / 0.3, 0.0)
		var col2 := Color(UI.RED.lerp(Color.WHITE, hot2), q)
		var r := (9.0 + 4.0 * hot2) * s
		draw_line(mid + Vector2(-r, -r), mid + Vector2(r, r), col2, w)
		draw_line(mid + Vector2(-r, r), mid + Vector2(r, -r), col2, w)
		draw_line(mid + Vector2(-r - 4.0 * s, r + 6.0 * s), mid + Vector2(r + 4.0 * s, r + 6.0 * s), col2, w)
		var at := view.project(sim.lane_point)
		if at.z > 0.0 and Vector2(at.x, at.y).distance_to(mid) > 14.0 * s:
			var o := Vector2(at.x, at.y)
			draw_rect(Rect2(o - Vector2(5, 5) * s, Vector2(10, 10) * s), col2, false, w)
			draw_line(mid, o, Color(col2, 0.3 * q), 1.5 * s)
	elif not precise and sim.lane_robot >= 0:
		# what the shot would reach, above the point
		var o2 := mid + Vector2(0, -24.0 * s)
		match sim.lane_zone:
			"shield":
				for i in 2:
					var y := o2.y - i * 6.0 * s
					draw_polyline(PackedVector2Array([Vector2(o2.x - 9.0 * s, y + 5.0 * s), Vector2(o2.x, y - 3.0 * s), Vector2(o2.x + 9.0 * s, y + 5.0 * s)]),
						Color(UI.COOL, q), w)
			"armor":
				draw_rect(Rect2(o2 - Vector2(6, 6) * s, Vector2(12, 12) * s), Color(UI.DIM, q), false, w)
			_:
				var d := 7.0 * s
				draw_colored_polygon(PackedVector2Array([o2 + Vector2(0, -d), o2 + Vector2(d, 0), o2 + Vector2(0, d), o2 + Vector2(-d, 0)]),
					Color(UI.HOT, q))
	# body lock: brackets on the robot it holds
	if sim.lock_id >= 0:
		var held := sim.robot_by_id(sim.lock_id)
		if held != null:
			var at2 := view.project(held.core_point())
			if at2.z > 0.0:
				var p := Vector2(at2.x, at2.y)
				var r2 := 30.0 * s
				for sx2: float in [-1.0, 1.0]:
					draw_polyline(PackedVector2Array([p + Vector2(sx2 * (r2 - 8.0 * s), -r2), p + Vector2(sx2 * r2, -r2),
						p + Vector2(sx2 * r2, r2), p + Vector2(sx2 * (r2 - 8.0 * s), r2)]), Color(UI.AMBER, q), w)


## Robots she cannot see: a chevron at the edge of the screen, red if it is
## about to strike.
func _draw_threats(s: float, a: float) -> void:
	var mid := size * 0.5
	for r in sim.robots:
		if not r.alive or r.wait > 0.0 or sim.on_screen(r.core_point()):
			continue
		var to := r.pos - sim.pos
		var ang := wrapf(Sim.yaw_of(to) - sim.cam_yaw, -PI, PI)
		var dir := Vector2(-sin(ang), -cos(ang))
		var edge := mid + Vector2(dir.x * (size.x * 0.5 - 70.0 * s), dir.y * (size.y * 0.5 - 70.0 * s))
		var hot := r.attacking()
		var col := Color(UI.RED, a * (0.7 + 0.3 * sin(_t * 18.0))) if hot else Color(UI.AMBER, 0.55 * a)
		var k := (26.0 if hot else 16.0) * s
		var side := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([edge + dir * k, edge - dir * k * 0.5 + side * k * 0.8, edge - dir * k * 0.5 - side * k * 0.8]), col)


func _draw_cracks(s: float, a: float) -> void:
	var lost := 1.0 - sim.hp / sim.T.health
	for i in _cracks.size():
		var need := 0.22 + i * 0.25
		if lost < need:
			continue
		var k := clampf((lost - need) / 0.12, 0.0, 1.0)
		for pts: PackedVector2Array in _cracks[i]:
			var line := PackedVector2Array()
			for p in pts:
				line.append(p * size)
			draw_polyline(line, Color(0.9, 0.95, 1.0, 0.5 * k * a), 2.0 * s)
			draw_polyline(line, Color(0, 0, 0, 0.35 * k * a), 5.0 * s)


# ------------------------------------------------------------ debug overlay

func _line3(a: Vector3, b: Vector3, col: Color, width: float) -> void:
	var p := view.project(a)
	var q := view.project(b)
	if p.z > 0.0 and q.z > 0.0:
		draw_line(Vector2(p.x, p.y), Vector2(q.x, q.y), col, width)


func _mark3(at: Vector3, col: Color, r: float) -> void:
	var p := view.project(at)
	if p.z > 0.0:
		draw_arc(Vector2(p.x, p.y), r, 0.0, TAU, 16, col, 2.0)


## One switch in the options shows everything the firing rules are deciding.
func _draw_overlay(s: float, left: float, top: float) -> void:
	var w := 2.0 * s
	var ready := sim.view != Sim.View.FREE
	# the camera's ray, to the point under the reticle
	_line3(sim.cam_pos + sim.view_dir() * (sim.cam_arm + 0.5), sim.reticle_point, Color(1, 1, 1, 0.5), w)
	_mark3(sim.reticle_point, Color(1, 1, 1, 0.9), 6.0 * s)
	if ready:
		# the sweep from her body to the mount and on to the muzzle
		var m := sim.mount()
		var z := sim.muzzle()
		_line3(Vector3(sim.pos.x, m.y, sim.pos.z), m, Color(1.0, 0.9, 0.2, 0.9), w)
		_line3(m, z, Color(1.0, 0.9, 0.2, 0.9), w * 1.5)
		# the muzzle's ray, and the first thing in its way
		var clear := sim.lane == "clear"
		_line3(z, sim.lane_point, Color(0.3, 1.0, 0.4, 0.9) if clear else Color(1.0, 0.3, 0.2, 0.9), w)
		_mark3(sim.lane_point, Color(0.3, 1.0, 0.4) if clear else Color(1.0, 0.3, 0.2), 9.0 * s)
	# the last shot: where it stopped and the face it met
	if not _last_shot.is_empty():
		for c: Dictionary in _last_shot["contacts"]:
			var at: Vector3 = c["pos"]
			_mark3(at, Color(0.4, 0.8, 1.0), 5.0 * s)
			_line3(at, at + (c["normal"] as Vector3) * 0.6, Color(0.4, 0.8, 1.0), w)
			var p := view.project(at)
			if p.z > 0.0:
				UI.text_shadow(self, Vector2(p.x + 8.0 * s, p.y - 6.0 * s), "%s %s" % [c["zone"] if c["zone"] != "" else c["kind"], c["outcome"]],
					15.0 * s, Color(0.6, 0.9, 1.0))
	# the torso assistance picked on the last raise
	var cand := sim.robot_by_id(sim.assist_id)
	if cand != null and cand.alive:
		_mark3(cand.core_point(), Color(1.0, 0.5, 1.0), 16.0 * s)
	var lines := [
		"VIEW %s   WEAPON %s" % [Sim.View.keys()[sim.view], Sim.Weapon.keys()[sim.wstate]],
		"NEXT SHOT IN %.3f   ROUNDS %d + %d" % [maxf(maxf(sim.next_shot_t, sim.ready_t) - sim.time, 0.0), sim.mag, sim.reserve],
		"PRESS WAITING %s" % ("%.0f MS" % ((sim.time - sim.pending_t) * 1000.0) if sim.pending_t >= 0.0 else "NONE"),
		"ASSIST %s   CORRECTION %.2f DEG   SLOW %.0f%%" % [Sim.Assist.keys()[sim.assist_profile], sim.assist_turned, sim.assist_slow_k * 100.0],
		"SHOULDER %s   ALIGNED %s" % ["RIGHT" if sim.shoulder > 0.0 else "LEFT", "YES" if sim.aligned else "NO"],
		"LANE %s   ZONE %s" % [sim.lane.to_upper(), sim.lane_zone.to_upper()],
		"LAST REFUSAL %s" % (sim.reject.to_upper() if sim.reject != "" else "NONE"),
	]
	draw_rect(Rect2(left - 8.0 * s, top + 44.0 * s, 430.0 * s, lines.size() * 20.0 * s + 14.0 * s), Color(0, 0, 0, 0.55))
	for i in lines.size():
		UI.text(self, Vector2(left, top + 66.0 * s + i * 20.0 * s), lines[i], 16.0 * s, Color(0.85, 1.0, 0.85))
