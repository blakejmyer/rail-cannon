class_name Menu
extends Control
## The title, the pause menu with its tuning and options pages, and the
## room-clear card. Worked with the d-pad or left stick, A to choose, B to go
## back; on a desktop the arrow keys, Enter and Escape do the same.

signal start
signal resume
signal restart
signal remap
signal lines_changed
## A small sound is wanted: "move", "ok" or "back".
signal cue(kind: String)

enum Page { NONE, TITLE, PAUSE, TUNING, OPTIONS, PAD, CLEAR }

const PAUSE_ITEMS := ["RESUME", "RESTART ROOM", "TUNING", "OPTIONS", "CONTROLLER"]
const OPTION_ITEMS := ["AIM ASSISTANCE", "AIM BUTTON", "RELOAD WHEN EMPTY", "CAMERA KICK AND SHAKE", "INVERT LOOK UP / DOWN",
	"FIRING DEBUG OVERLAY", "FPS AND CONTROLLER READOUT", "PICTURE"]
const ASSIST_NAMES := ["MANUAL", "ASSISTED", "BODY LOCK"]
const CONTROLS := [
	["LEFT STICK", "MOVE"], ["RIGHT STICK", "LOOK"], ["L2", "HOLD TO READY THE CANNON"], ["R2", "PRESS TO FIRE ONE SHOT"],
	["X", "RELOAD"], ["R1", "PRECISION, WHILE READY"], ["R3", "SWAP SHOULDER"],
	["L3", "SPRINT"], ["MENU", "PAUSE AND TUNING"],
]

var page := Page.NONE
var sim: Sim
var panel: PadPanel
## Why the game paused itself, shown above the menu.
var reason := ""
var stats := {}
## How many lines the 3D picture is drawn at right now.
var lines_now := 448

var _sel := 0
var _t := 0.0
var _page_t := 0.0
var _repeat := 0.0
var _stick_was := Vector2.ZERO
var _copied := 0.0
var _keys := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS


func open(p: Page) -> void:
	page = p
	_sel = 0
	_page_t = 0.0
	visible = p != Page.NONE
	if panel != null:
		panel.visible = p == Page.PAD or (p == Page.TITLE and not G.pad.connected())
	queue_redraw()


func _key(k: Key) -> bool:
	var now := Input.is_physical_key_pressed(k)
	var was: bool = _keys.get(k, false)
	_keys[k] = now
	return now and not was


func _process(dt: float) -> void:
	_t += dt
	_page_t += dt
	_copied = maxf(_copied - dt, 0.0)
	if page == Page.NONE:
		return
	queue_redraw()
	var pad := G.pad
	# the left stick works the menu as the d-pad does
	var stick := Vector2(roundf(pad.move.x * 0.75), roundf(pad.move.y * 0.75))
	var up: bool = pad.pressed["up"] or _key(KEY_UP) or (stick.y > 0.0 and _stick_was.y <= 0.0)
	var down: bool = pad.pressed["down"] or _key(KEY_DOWN) or (stick.y < 0.0 and _stick_was.y >= 0.0)
	var left: bool = pad.pressed["left"] or _key(KEY_LEFT) or (stick.x < 0.0 and _stick_was.x >= 0.0)
	var right: bool = pad.pressed["right"] or _key(KEY_RIGHT) or (stick.x > 0.0 and _stick_was.x <= 0.0)
	_stick_was = stick
	var ok: bool = pad.pressed["accept"] or _key(KEY_ENTER) or _key(KEY_SPACE)
	var back: bool = pad.pressed["cancel"] or _key(KEY_ESCAPE) or _key(KEY_BACKSPACE)
	var menu_btn: bool = pad.pressed["pause"]
	# a held direction repeats on a slider
	var held := 0
	if pad.down["left"] or Input.is_physical_key_pressed(KEY_LEFT) or stick.x < 0.0:
		held = -1
	elif pad.down["right"] or Input.is_physical_key_pressed(KEY_RIGHT) or stick.x > 0.0:
		held = 1
	if held == 0:
		_repeat = 0.0
	else:
		_repeat += dt
	var step := 0
	if left:
		step = -1
	elif right:
		step = 1
	elif _repeat > 0.4:
		_repeat -= 0.07
		step = held
	if _page_t < 0.25:
		return
	if page != Page.TITLE and page != Page.CLEAR:
		if back or menu_btn:
			cue.emit("back")
		elif ok or (step != 0 and page == Page.TUNING):
			cue.emit("ok" if ok else "move")
	match page:
		Page.TITLE:
			if panel != null:
				panel.visible = not pad.connected()
			if not pad.needs_setup() and (pad.any_pressed or _key(KEY_ENTER)):
				start.emit()
		Page.PAUSE:
			_move(up, down, PAUSE_ITEMS.size())
			if back or menu_btn:
				resume.emit()
			elif ok:
				match _sel:
					0: resume.emit()
					1: restart.emit()
					2: open(Page.TUNING)
					3: open(Page.OPTIONS)
					4: open(Page.PAD)
		Page.TUNING:
			var n := Tuning.SLIDERS.size()
			_move(up, down, n + 2)
			if menu_btn:
				resume.emit()
			elif back:
				_leave(2)
			elif _sel < n and step != 0:
				G.tuning.nudge(_sel, step)
				G.tuning.save()
			elif ok and _sel == n:
				G.show_copy(G.tuning.export_text())
				_copied = 2.5
			elif ok and _sel == n + 1:
				G.tuning.reset()
				G.tuning.save()
		Page.OPTIONS:
			_move(up, down, OPTION_ITEMS.size())
			if menu_btn:
				resume.emit()
			elif back:
				_leave(3)
			elif ok or left or right:
				match _sel:
					0: G.settings["assist"] = posmod(int(G.settings["assist"]) + (-1 if left else 1), 3)
					1: G.settings["aim_toggle"] = not G.settings["aim_toggle"]
					2: G.settings["auto_reload"] = not G.settings["auto_reload"]
					3: G.settings["still_camera"] = not G.settings["still_camera"]
					4: G.settings["invert_y"] = not G.settings["invert_y"]
					5: G.settings["overlay"] = not G.settings["overlay"]
					6: G.settings["readout"] = not G.settings["readout"]
					7:
						G.settings["render_height"] = {448: 360, 360: 288}.get(lines_now, 448)
						G.auto_lowered = false
						G.lines_chosen = true
						lines_changed.emit()
				G.save_settings()
		Page.PAD:
			if menu_btn:
				resume.emit()
			elif back:
				_leave(4)
			elif ok:
				remap.emit()
		Page.CLEAR:
			if _page_t > 1.0 and (ok or menu_btn):
				restart.emit()


func _move(up: bool, down: bool, count: int) -> void:
	if up:
		_sel = (_sel + count - 1) % count
		cue.emit("move")
	elif down:
		_sel = (_sel + 1) % count
		cue.emit("move")


func _leave(to_item: int) -> void:
	open(Page.PAUSE)
	_sel = to_item
	_page_t = 1.0


func _draw() -> void:
	if page == Page.NONE:
		return
	var s := UI.scale(self)
	var mid := size * 0.5
	var safe := G.insets
	var bottom := size.y - maxf(safe.w, 12.0 * s) - 16.0 * s
	match page:
		Page.TITLE:
			_draw_title(s, mid, bottom)
		Page.PAUSE:
			_shade(0.62)
			_heading(s, "PAUSED", reason)
			_list(s, PAUSE_ITEMS, [], mid.x, 250.0 * s)
			_foot(s, bottom, "A  CHOOSE      B  BACK TO THE FIGHT")
			if G.is_web and not G.standalone():
				UI.text(self, Vector2(mid.x, bottom - 36.0 * s), "FULL SCREEN: SHARE BUTTON, THEN  ADD TO HOME SCREEN", 17.0 * s, UI.DIM,
					HORIZONTAL_ALIGNMENT_CENTER)
		Page.TUNING:
			_shade(0.5)
			_draw_tuning(s, bottom)
		Page.OPTIONS:
			_shade(0.62)
			_heading(s, "OPTIONS", "")
			var lines := lines_now
			var values := [ASSIST_NAMES[int(G.settings["assist"])], "TOGGLE" if G.settings["aim_toggle"] else "HOLD",
				_on_off(G.settings["auto_reload"]), "REDUCED" if G.settings["still_camera"] else "FULL", _on_off(G.settings["invert_y"]),
				_on_off(G.settings["overlay"]), _on_off(G.settings["readout"]),
				"%d LINES%s" % [lines, "  (LOWERED: SLOW FRAMES)" if G.auto_lowered else ""]]
			_list(s, OPTION_ITEMS, values, mid.x, 196.0 * s, 54.0 * s)
			var notes := ["MANUAL: NO HELP.  ASSISTED: ONE SMALL CORRECTION AS THE CANNON COMES UP.  BODY LOCK: FOLLOWS ONE ROBOT'S BODY.",
				"HOLD L2 TO KEEP THE CANNON UP, OR PRESS ONCE TO RAISE AND AGAIN TO LOWER.", "", "", "", "", "", ""]
			if notes[_sel] != "":
				UI.text(self, Vector2(mid.x, bottom - 30.0 * s), notes[_sel], 15.0 * s, UI.BONE, HORIZONTAL_ALIGNMENT_CENTER)
			_foot(s, bottom, "A  CHANGE      B  BACK")
		Page.PAD:
			_shade(0.62)
			_heading(s, "CONTROLLER", "A  SET UP THE BUTTONS AGAIN      B  BACK")
			var y := 176.0 * s
			for row: Array in CONTROLS:
				UI.text(self, Vector2(mid.x - 16.0 * s, y), row[0], 18.0 * s, UI.AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
				UI.text(self, Vector2(mid.x + 16.0 * s, y), row[1], 18.0 * s, UI.BONE)
				y += 25.0 * s
		Page.CLEAR:
			_draw_clear(s, mid, bottom)


func _on_off(v: bool) -> String:
	return "ON" if v else "OFF"


func _shade(a: float) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.02, a * clampf(_page_t / 0.15, 0.0, 1.0)))


func _heading(s: float, title: String, sub: String) -> void:
	var top := G.insets.y + 92.0 * s
	UI.text(self, Vector2(size.x * 0.5, top), title, 56.0 * s, UI.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	if sub != "":
		UI.text(self, Vector2(size.x * 0.5, top + 36.0 * s), sub, 20.0 * s, UI.BONE, HORIZONTAL_ALIGNMENT_CENTER)


func _foot(s: float, bottom: float, words: String) -> void:
	UI.text(self, Vector2(size.x * 0.5, bottom), words, 19.0 * s, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)


func _list(s: float, items: Array, values: Array, cx: float, y0: float, pitch := 0.0) -> void:
	var w := 620.0 * s if values.size() > 0 else 380.0 * s
	if pitch <= 0.0:
		pitch = 62.0 * s
	for i in items.size():
		var y := y0 + i * pitch
		var r := Rect2(cx - w * 0.5, y - pitch * 0.58, w, pitch * 0.84)
		var on := i == _sel
		UI.chamfer(self, r, 10.0 * s, Color(UI.AMBER, 0.95) if on else Color(0.06, 0.05, 0.04, 0.78))
		var col := UI.INK if on else UI.BONE
		if values.size() > 0:
			UI.text(self, Vector2(r.position.x + 22.0 * s, y), items[i], 24.0 * s, col)
			UI.text(self, Vector2(r.end.x - 22.0 * s, y), values[i], 24.0 * s, col, HORIZONTAL_ALIGNMENT_RIGHT)
		else:
			UI.text(self, Vector2(cx, y), items[i], 26.0 * s, col, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_title(s: float, mid: Vector2, bottom: float) -> void:
	var pad := G.pad
	var a := clampf(_page_t / 0.6, 0.0, 1.0)
	draw_rect(Rect2(0, 0, size.x, size.y), Color(0.02, 0.02, 0.02, 0.25))
	UI.text_shadow(self, Vector2(mid.x, G.insets.y + 150.0 * s), "RAILCANNON", 110.0 * s, Color(UI.AMBER, a), HORIZONTAL_ALIGNMENT_CENTER)
	UI.text_shadow(self, Vector2(mid.x, G.insets.y + 192.0 * s), "ONE ROOM.  ONE CANNON.  ONE SHOT AT A TIME.", 22.0 * s, Color(UI.BONE, a),
		HORIZONTAL_ALIGNMENT_CENTER)
	var blink := 0.55 + 0.45 * sin(_t * 4.0)
	if pad.connected() and not pad.needs_setup():
		UI.text_shadow(self, Vector2(mid.x, bottom - 40.0 * s), "PRESS ANY BUTTON", 34.0 * s, Color(UI.BONE, blink), HORIZONTAL_ALIGNMENT_CENTER)
		# the controls, in two columns either side of her
		var y := 300.0 * s
		for i in CONTROLS.size():
			var row: Array = CONTROLS[i]
			var x := G.insets.x + 60.0 * s if i < 5 else size.x - G.insets.z - 60.0 * s
			var yy := y + (i if i < 5 else i - 5) * 50.0 * s
			var al := HORIZONTAL_ALIGNMENT_LEFT if i < 5 else HORIZONTAL_ALIGNMENT_RIGHT
			UI.text_shadow(self, Vector2(x, yy), row[0], 22.0 * s, Color(UI.AMBER, a), al)
			UI.text_shadow(self, Vector2(x, yy + 21.0 * s), row[1], 15.0 * s, Color(UI.BONE, a), al)
	else:
		UI.text_shadow(self, Vector2(mid.x, 250.0 * s), "CONNECT YOUR CONTROLLER, THEN PRESS ANY BUTTON ON IT", 24.0 * s, Color(UI.BONE, blink),
			HORIZONTAL_ALIGNMENT_CENTER)
		if not DisplayServer.is_touchscreen_available():
			UI.text_shadow(self, Vector2(mid.x, 284.0 * s), "OR PRESS ENTER TO PLAY WITH KEYBOARD AND MOUSE", 17.0 * s, Color(UI.DIM, a),
				HORIZONTAL_ALIGNMENT_CENTER)


func _draw_tuning(s: float, bottom: float) -> void:
	var T := G.tuning
	var n := Tuning.SLIDERS.size()
	var x0 := G.insets.x + 40.0 * s
	var w := 560.0 * s
	var top := G.insets.y + 60.0 * s
	draw_rect(Rect2(x0 - 20.0 * s, 0, w + 40.0 * s, size.y), Color(0.03, 0.03, 0.02, 0.8))
	UI.text(self, Vector2(x0, top), "TUNING", 40.0 * s, UI.AMBER)
	UI.text(self, Vector2(x0 + w, top), "LIVE AND SAVED", 16.0 * s, UI.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var row_h := minf(46.0 * s, (bottom - top - 150.0 * s) / n)
	for i in n:
		var sl: Array = Tuning.SLIDERS[i]
		var y := top + 50.0 * s + i * row_h
		var on := i == _sel
		var v: float = T.get(sl[0])
		var k := inverse_lerp(sl[2], sl[3], v)
		var dk := inverse_lerp(sl[2], sl[3], T.default_of(sl[0]))
		if on:
			draw_rect(Rect2(x0 - 12.0 * s, y - row_h * 0.62, w + 24.0 * s, row_h * 0.92), Color(UI.AMBER, 0.18))
		UI.text(self, Vector2(x0, y), sl[1], 20.0 * s, UI.AMBER if on else UI.BONE)
		var bx := x0 + 220.0 * s
		var bw := 240.0 * s
		draw_rect(Rect2(bx, y - 10.0 * s, bw, 6.0 * s), Color(1, 1, 1, 0.16))
		draw_rect(Rect2(bx, y - 10.0 * s, bw * k, 6.0 * s), UI.AMBER if on else UI.DIM)
		draw_rect(Rect2(bx + bw * dk - 1.0 * s, y - 15.0 * s, 2.0 * s, 16.0 * s), Color(1, 1, 1, 0.5))
		draw_rect(Rect2(bx + bw * k - 4.0 * s, y - 17.0 * s, 8.0 * s, 20.0 * s), UI.BONE)
		UI.text(self, Vector2(x0 + w, y), String.num(v, 2) + (" *" if T.is_changed(sl[0]) else ""), 20.0 * s,
			UI.COOL if T.is_changed(sl[0]) else UI.BONE, HORIZONTAL_ALIGNMENT_RIGHT)
	var y2 := top + 50.0 * s + n * row_h + 14.0 * s
	for j in 2:
		var on2 := _sel == n + j
		var r := Rect2(x0 + j * (w * 0.5 + 6.0 * s), y2 - 26.0 * s, w * 0.5 - 6.0 * s, 40.0 * s)
		UI.chamfer(self, r, 8.0 * s, Color(UI.AMBER, 0.95) if on2 else Color(0.1, 0.09, 0.08, 0.9))
		var words := ("COPIED" if _copied > 0.0 and not G.is_web else "COPY VALUES") if j == 0 else "RESET ALL"
		UI.text(self, Vector2(r.get_center().x, y2), words, 20.0 * s, UI.INK if on2 else UI.BONE, HORIZONTAL_ALIGNMENT_CENTER)
	UI.text(self, Vector2(x0, bottom), "LEFT / RIGHT  CHANGE      B  BACK      MENU  TRY IT", 16.0 * s, UI.DIM)


func _draw_clear(s: float, mid: Vector2, bottom: float) -> void:
	var a := clampf(_page_t / 0.5, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.02, 0.02, 0.55 * a))
	UI.text(self, Vector2(mid.x, G.insets.y + 150.0 * s), "ROOM CLEAR", 96.0 * s, Color(UI.AMBER, a), HORIZONTAL_ALIGNMENT_CENTER)
	var secs: float = stats.get("time", 0.0)
	var rows := [
		["TIME", "%d:%04.1f" % [int(secs) / 60, fmod(secs, 60.0)]],
		["SHOTS FIRED", str(stats.get("shots", 0))],
		["BEST MULTI-KILL", str(stats.get("multi", 0))],
		["LIMBS CUT", str(stats.get("limbs", 0))],
		["SHIELDS BROKEN", str(stats.get("shields", 0))],
	]
	var w := 460.0 * s
	for i in rows.size():
		var k := clampf((_page_t - 0.4 - i * 0.15) / 0.25, 0.0, 1.0)
		var y := 268.0 * s + i * 52.0 * s
		UI.text(self, Vector2(mid.x - w * 0.5, y), rows[i][0], 26.0 * s, Color(UI.DIM, k))
		UI.text(self, Vector2(mid.x + w * 0.5, y), rows[i][1], 34.0 * s, Color(UI.BONE, k), HORIZONTAL_ALIGNMENT_RIGHT)
		draw_rect(Rect2(mid.x - w * 0.5, y + 12.0 * s, w, 1.5 * s), Color(1, 1, 1, 0.12 * k))
	if _page_t > 1.0:
		UI.text(self, Vector2(mid.x, bottom - 20.0 * s), "A  PLAY AGAIN", 30.0 * s, Color(UI.BONE, 0.6 + 0.4 * sin(_t * 4.0)),
			HORIZONTAL_ALIGNMENT_CENTER)
