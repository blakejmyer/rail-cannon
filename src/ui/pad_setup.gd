class_name PadSetup
extends Control
## Asks the player to press each control in turn and saves what the pad sent,
## for a controller the browser does not report with the standard layout.

signal finished(saved: bool)

var _step := 0
var _map := {}
var _rest := PackedFloat32Array()
var _need_release := true
var _settle := 0.0
var _held := 0.0
var _skip_hint := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func begin() -> void:
	_step = 0
	_map = {}
	_need_release = true
	_settle = 0.0
	visible = true


func _process(dt: float) -> void:
	if not visible:
		return
	queue_redraw()
	var pad := G.pad
	_skip_hint += dt
	if not pad.connected():
		return
	if Input.is_key_pressed(KEY_ESCAPE):
		visible = false
		finished.emit(false)
		return
	if _need_release:
		# wait for everything to be let go, then remember where the axes rest
		var quiet := true
		for b in Pad.RAW_BUTTONS:
			if pad.raw_button(b):
				quiet = false
		var now := pad.raw_rest()
		if _rest.size() == now.size():
			for i in now.size():
				if absf(now[i] - _rest[i]) > 0.08:
					quiet = false
		_rest = now
		_settle = _settle + dt if quiet else 0.0
		if _settle > 0.35:
			_need_release = false
			_held = 0.0
		return
	var act := pad.raw_active(_rest)
	if act.is_empty():
		_held = 0.0
		return
	_held += dt
	if _held < 0.12:
		return
	var control: String = Pad.CONTROLS[_step][0]
	_map[control] = act
	_step += 1
	_need_release = true
	_settle = 0.0
	if _step >= Pad.CONTROLS.size():
		_save()


func _save() -> void:
	# the stick directions asked for are up and right; the reader wants axes
	G.pad.maps[G.pad.name] = _map
	G.settings["pad_maps"] = G.pad.maps
	G.save_settings()
	visible = false
	finished.emit(true)


func _draw() -> void:
	var s := UI.scale(self)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.025, 0.02, 0.93))
	var c := size * 0.5
	UI.text(self, Vector2(c.x, c.y - 150.0 * s), "CONTROLLER SETUP", 22.0 * s, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	if not G.pad.connected():
		UI.text(self, c, "PRESS ANY BUTTON ON THE CONTROLLER", 34.0 * s, UI.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
		return
	if _step < Pad.CONTROLS.size():
		UI.text(self, Vector2(c.x, c.y - 96.0 * s), "%d OF %d" % [_step + 1, Pad.CONTROLS.size()], 18.0 * s, UI.DIM, HORIZONTAL_ALIGNMENT_CENTER)
		var col := UI.DIM if _need_release else UI.AMBER
		UI.text(self, c, Pad.CONTROLS[_step][1], 40.0 * s, col, HORIZONTAL_ALIGNMENT_CENTER)
		UI.text(self, Vector2(c.x, c.y + 54.0 * s), "LET GO OF EVERYTHING" if _need_release else "HOLD IT FOR A MOMENT",
			18.0 * s, UI.BONE, HORIZONTAL_ALIGNMENT_CENTER)
	var w := 520.0 * s
	var x0 := c.x - w * 0.5
	var n := Pad.CONTROLS.size()
	for i in n:
		var r := Rect2(x0 + w * i / n + 2.0 * s, c.y + 110.0 * s, w / n - 4.0 * s, 8.0 * s)
		draw_rect(r, UI.AMBER if i < _step else Color(UI.BONE, 0.2))
