class_name Hud
extends Control
## The HUD, drawn at the window's full sharpness over the small 3D picture.
## It stays out of the way: a dot where the camera looks, a bracket where the
## cannon is really pointing, a small heat bar, and words only when they help.

var sim: Sim
var view: GameView
## 0 hides the HUD, 1 shows it.
var show_k := 0.0
var want_show := true

var _banner := ""
var _banner_sub := ""
var _banner_t := 9.0
var _warn_t := 9.0
var _band_t := 9.0
var _miss_t := 9.0
var _miss_early := false
var _perfect_t := 9.0
var _kill_t := 9.0
var _kill_text := ""
var _cough_t := 9.0
var _t := 0.0
var _used := {"charge": false, "vent": false, "aim": false, "dash": false}
var _cracks: Array = []
var _fps := 60.0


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
	_warn_t = 9.0
	_kill_t = 9.0


func on_event(e: Dictionary) -> void:
	match e["t"]:
		"wave":
			_banner = "WAVE %d" % (int(e["n"]) + 1)
			_banner_sub = "%d ROBOT%s" % [e["count"], "" if int(e["count"]) == 1 else "S"]
			_banner_t = 0.0
		"overcharge_warn":
			_warn_t = 0.0
		"vent_band":
			_band_t = 0.0
		"vent_miss":
			_miss_t = 0.0
			_miss_early = sim.heat > sim.T.vent_band_hi
		"vent_perfect":
			_perfect_t = 0.0
			_used["vent"] = true
		"dash":
			_used["dash"] = true
		"dash_cough":
			_cough_t = 0.0
		"fire":
			_used["charge"] = true
		"limb":
			_kill_text = "LIMB CUT"
			_kill_t = 0.0
		"robot_dead":
			_kill_text = {"rail": "RAILED", "lance": "DESTROYED", "pulse": "BROKEN", "scrap": "SCRAPPED"}.get(e["cause"], "DESTROYED")
			_kill_t = 0.0


func _process(dt: float) -> void:
	_t += dt
	_banner_t += dt
	_warn_t += dt
	_band_t += dt
	_miss_t += dt
	_perfect_t += dt
	_kill_t += dt
	_cough_t += dt
	_fps = lerpf(_fps, Engine.get_frames_per_second(), 0.1)
	show_k = move_toward(show_k, 1.0 if want_show else 0.0, dt * 4.0)
	if sim != null and sim.aim_k > 0.6:
		_used["aim"] = true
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
	_draw_cracks(s, a)
	if alive and sim.phase != Sim.Phase.CLEAR:
		_draw_aim(s, a, mid)
		_draw_threats(s, a)
	# ---- the heat bar, bottom right: the cannon itself fills the bottom centre when she aims
	var bw := 300.0 * s
	var bh := 16.0 * s
	var bo := Vector2(right - bw, bottom - bh)
	var h := sim.heat_frac()
	var over := sim.cstate == Sim.Cannon.OVERHEAT
	var venting := sim.cstate == Sim.Cannon.VENTING
	var blink := 0.5 + 0.5 * sin(_t * 14.0)
	draw_rect(Rect2(bo - Vector2(3, 3) * s, Vector2(bw, bh) + Vector2(6, 6) * s), Color(0.03, 0.03, 0.03, 0.62 * a))
	var hot := UI.AMBER.lerp(UI.RED, smoothstep(0.6, 0.92, h))
	if venting:
		hot = UI.COOL
	if over:
		hot = UI.RED.lerp(Color(1, 0.8, 0.7), blink * 0.5)
	for i in 20:
		var x0 := bo.x + bw * i / 20.0
		var lit := (i + 0.5) / 20.0 <= h
		draw_rect(Rect2(x0 + 1.0 * s, bo.y, bw / 20.0 - 2.0 * s, bh), Color(hot, (0.95 if lit else 0.13) * a))
	# what the next shot of each size would cost, as ticks above the bar
	if not over and not venting:
		for st in 3:
			var at: float = (sim.heat + float(T.stage_heat[st])) / T.heat_max
			var c := UI.BONE if at <= 1.0 else UI.RED
			if at <= 1.25:
				var x := bo.x + bw * minf(at, 1.0)
				draw_rect(Rect2(x - 1.0 * s, bo.y - 9.0 * s, 2.0 * s, 6.0 * s), Color(c, 0.55 * a))
	# the vent band: let go of nothing, tap R2 while the bar is inside it
	if venting and sim.vent_band:
		var x1 := bo.x + bw * T.vent_band_lo / T.heat_max
		var x2 := bo.x + bw * T.vent_band_hi / T.heat_max
		var glow := 0.55 + 0.45 * blink if sim.vent_in_band else 0.6
		draw_rect(Rect2(x1, bo.y - 6.0 * s, x2 - x1, bh + 12.0 * s), Color(UI.COOL, 0.25 * glow * a))
		draw_rect(Rect2(x1, bo.y - 6.0 * s, x2 - x1, bh + 12.0 * s), Color(1, 1, 1, glow * a), false, 2.5 * s)
	var label := "HEAT"
	var label_col := UI.DIM
	if over:
		label = "OVERHEAT"
		label_col = UI.RED.lerp(UI.BONE, blink)
	elif venting:
		label = "VENTING"
		label_col = UI.COOL
	UI.text_shadow(self, Vector2(bo.x, bo.y - 12.0 * s), label, 20.0 * s, Color(label_col, a))
	if sim.bonus_ready:
		UI.text_shadow(self, Vector2(bo.x + bw, bo.y - 12.0 * s), "FAST CHARGE", 20.0 * s, Color(UI.COOL, a), HORIZONTAL_ALIGNMENT_RIGHT)
	elif sim.heat >= T.dash_heat and sim.dash_cd <= 0.0 and not over:
		UI.text_shadow(self, Vector2(bo.x + bw, bo.y - 12.0 * s), "DASH READY", 20.0 * s, Color(UI.DIM, 0.8 * a), HORIZONTAL_ALIGNMENT_RIGHT)
	# ---- words that need an answer now go under the crosshair; advice sits above the bar
	var cue := ""
	var cue_col := UI.BONE
	if not alive:
		pass
	elif venting and sim.vent_in_band:
		cue = "TAP  R2  NOW"
		cue_col = Color(1, 1, 1).lerp(UI.COOL, blink)
	elif _perfect_t < 1.6:
		cue = "PERFECT VENT"
		cue_col = UI.COOL
	elif _miss_t < 1.2:
		cue = "TOO EARLY" if _miss_early else "TOO LATE"
		cue_col = UI.RED
	elif _warn_t < 1.0 and sim.cstate == Sim.Cannon.CHARGING:
		cue = "RELEASE!"
		cue_col = UI.RED.lerp(UI.BONE, blink)
	if cue != "":
		UI.text_shadow(self, Vector2(mid.x, mid.y + 118.0 * s), cue, 34.0 * s, Color(cue_col, a), HORIZONTAL_ALIGNMENT_CENTER)
	# while venting, the same bar again under the crosshair, where her eyes are:
	# the heat runs down toward the bright band
	if venting and sim.vent_band and alive:
		var vw := 280.0 * s
		var vo := Vector2(mid.x - vw * 0.5, mid.y + 64.0 * s)
		var x1 := vo.x + vw * T.vent_band_lo / T.heat_max
		var x2 := vo.x + vw * T.vent_band_hi / T.heat_max
		var hx := vo.x + vw * h
		draw_rect(Rect2(vo - Vector2(3, 3) * s, Vector2(vw, 12.0 * s) + Vector2(6, 6) * s), Color(0.03, 0.03, 0.03, 0.6 * a))
		draw_rect(Rect2(vo, Vector2(vw * h, 12.0 * s)), Color(UI.COOL, 0.55 * a))
		var lit := 0.6 + 0.4 * blink if sim.vent_in_band else 0.75
		draw_rect(Rect2(x1, vo.y - 5.0 * s, x2 - x1, 22.0 * s), Color(1, 1, 1, 0.3 * lit * a))
		draw_rect(Rect2(x1, vo.y - 5.0 * s, x2 - x1, 22.0 * s), Color(1, 1, 1, lit * a), false, 2.5 * s)
		draw_rect(Rect2(hx - 2.0 * s, vo.y - 7.0 * s, 4.0 * s, 26.0 * s), Color(1, 1, 1, a))
	var say := ""
	var say_col := UI.BONE
	if not alive:
		pass
	elif over:
		say = "CANNON LOCKED  -  COOLING"
		say_col = UI.RED
	elif _cough_t < 1.2:
		say = "DASH NEEDS HEAT"
		say_col = UI.DIM
	elif venting:
		pass
	elif sim.phase == Sim.Phase.FIGHT or sim.phase == Sim.Phase.INTRO:
		if not _used["charge"]:
			say = "HOLD  R2  TO CHARGE,  LET GO TO FIRE"
		elif not _used["aim"]:
			say = "HOLD  L2  TO AIM"
		elif not _used["vent"] and sim.heat > 50.0 and sim.cstate == Sim.Cannon.IDLE:
			say = "HOLD  X  TO VENT,  TAP  R2  IN THE BAND"
		elif not _used["dash"] and sim.heat >= T.dash_heat and sim.wave >= 1:
			say = "A  DASHES,  AND BURNS HEAT"
	if say != "":
		UI.text_shadow(self, Vector2(right, bo.y - 44.0 * s), say, 23.0 * s, Color(say_col, a), HORIZONTAL_ALIGNMENT_RIGHT)
	# ---- the wave banner and the count of what is left
	if _banner_t < 3.0:
		var k := clampf(_banner_t / 0.25, 0.0, 1.0) * clampf((3.0 - _banner_t) / 0.6, 0.0, 1.0)
		UI.text_shadow(self, Vector2(mid.x, top + 86.0 * s), _banner, 64.0 * s, Color(UI.AMBER, k * a), HORIZONTAL_ALIGNMENT_CENTER)
		UI.text_shadow(self, Vector2(mid.x, top + 122.0 * s), _banner_sub, 24.0 * s, Color(UI.BONE, k * a), HORIZONTAL_ALIGNMENT_CENTER)
	if sim.phase == Sim.Phase.FIGHT and sim.wave >= 0:
		UI.text_shadow(self, Vector2(right, top + 20.0 * s), "WAVE %d / %d" % [sim.wave + 1, T.wave_sizes.size()], 22.0 * s,
			Color(UI.DIM, a), HORIZONTAL_ALIGNMENT_RIGHT)
		var n := sim.live_robots()
		for i in n:
			draw_rect(Rect2(right - (i + 1) * 20.0 * s, top + 32.0 * s, 14.0 * s, 14.0 * s), Color(UI.AMBER, 0.9 * a))
	if _kill_t < 1.4:
		var k2 := clampf((1.4 - _kill_t) / 0.5, 0.0, 1.0)
		UI.text_shadow(self, Vector2(mid.x, mid.y - 120.0 * s - _kill_t * 20.0 * s), _kill_text, 30.0 * s, Color(UI.BONE, k2 * a),
			HORIZONTAL_ALIGNMENT_CENTER)
	if sim.time_scale < 0.9:
		UI.text_shadow(self, Vector2(mid.x, top + 170.0 * s), "BEHIND YOU", 30.0 * s, Color(UI.RED, a * (0.6 + 0.4 * blink)),
			HORIZONTAL_ALIGNMENT_CENTER)
	if not alive:
		var k3 := clampf(sim.phase_t / 0.5, 0.0, 1.0)
		UI.text_shadow(self, Vector2(mid.x, mid.y), "SUIT BREACH", 70.0 * s, Color(UI.RED, k3), HORIZONTAL_ALIGNMENT_CENTER)
		UI.text_shadow(self, Vector2(mid.x, mid.y + 44.0 * s), "RESTARTING", 24.0 * s, Color(UI.BONE, k3), HORIZONTAL_ALIGNMENT_CENTER)
	if G.settings["readout"]:
		var st := view.stats()
		UI.text_shadow(self, Vector2(left, top + 16.0 * s), "%d FPS   %d LINES   %d DRAWS   %d TRIS" % [int(round(_fps)), view.render_height,
			st["draws"], st["tris"]], 18.0 * s, Color(UI.BONE, 0.9))
		var pad := G.pad
		UI.text_shadow(self, Vector2(left, top + 38.0 * s), "%s   L %.2f %.2f   R %.2f %.2f   L2 %.2f   R2 %.2f" % [
			pad.name.left(28) if pad.connected() else "NO CONTROLLER", pad.move.x, pad.move.y, pad.look.x, pad.look.y, pad.aim, pad.fire],
			16.0 * s, Color(UI.BONE, 0.8))


## The dot is where the camera looks. The bracket is where the heavy cannon
## really points, and where the shot will go.
func _draw_aim(s: float, a: float, mid: Vector2) -> void:
	var aim := view.project(sim.aim_point)
	var p := Vector2(aim.x, aim.y) if aim.z > 0.0 else mid
	var charging := sim.cstate == Sim.Cannon.CHARGING
	var col := UI.BONE
	if sim.aim_robot >= 0:
		col = UI.HOT if (sim.aim_part == "head" or sim.aim_part == "core") else UI.AMBER
	if sim.cstate == Sim.Cannon.OVERHEAT:
		col = Color(UI.RED, 0.6)
	var r := (20.0 - 4.0 * sim.aim_k + (3.0 * sin(_t * 30.0) if charging and sim.stage >= 3 else 0.0)) * s
	var tick := 8.0 * s
	var w := 2.5 * s
	draw_circle(mid, 2.5 * s, Color(1, 1, 1, 0.85 * a))
	if p.distance_to(mid) > 6.0 * s:
		draw_line(mid, p, Color(1, 1, 1, 0.16 * a), 1.5 * s)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var c := p + Vector2(sx, sy) * r
			draw_line(c, c - Vector2(sx * tick, 0), Color(col, a), w)
			draw_line(c, c - Vector2(0, sy * tick), Color(col, a), w)
	# three pips under the bracket: one for each stage the charge has reached
	if charging or sim.cstate == Sim.Cannon.PREFIRE:
		var next := sim.T.time_to_stage(mini(sim.stage + 1, 3), sim.bonus_on)
		var prev := sim.T.time_to_stage(sim.stage, sim.bonus_on) if sim.stage > 0 else 0.0
		var k := clampf((sim.charge_t - prev) / maxf(next - prev, 0.01), 0.0, 1.0) if sim.stage < 3 else 1.0
		for i in 3:
			var o := p + Vector2((i - 1) * 16.0 * s, r + 14.0 * s)
			var c2 := CannonView.STAGE_COLORS[i]
			var fill := 1.0 if sim.stage > i else (k if sim.stage == i else 0.0)
			draw_rect(Rect2(o - Vector2(6, 4) * s, Vector2(12, 8) * s), Color(0, 0, 0, 0.5 * a))
			draw_rect(Rect2(o - Vector2(6, 4) * s, Vector2(12.0 * fill, 8) * s), Color(c2, a))
		if sim.stage >= 3:
			var hold := clampf(sim.over_t / sim.T.overcharge_hold, 0.0, 1.0)
			draw_arc(p, r + 6.0 * s, -PI * 0.5, -PI * 0.5 + TAU * hold, 40, Color(UI.RED, a), 3.0 * s)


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
